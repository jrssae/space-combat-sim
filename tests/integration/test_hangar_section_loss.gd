extends DockCase
## A carrier's bay goes with the section that holds it, on every kind of hangar in the real main scene: craft in sight on a covered deck (the
## Victory), a lift (the Nova), an open hall (the Omega), bays apart for launch and recovery (the Warlock), bays on both sides (the
## Hyperion, the Sharlin) and pads outside the hull (the raider and the Drakh carrier). The craft there are lost with it, whoever is on
## the way to it is turned away, and the captains' answers follow.

const FURY: StringName = &"starfury_ally"
const Order = CarrierWing.Order


# A carrier of `type` with its loadout aboard, sending nobody by itself.
func _carrier(type: StringName) -> CapitalShip:
	var cap: CapitalShip = await spawn_ship(type)
	if cap == null:
		return null
	cap.hangar.auto = false
	cap.hangar.stock_from_loadout()
	cap.hangar.prepare_pool()
	await wait_physics_frames(10)
	return cap


static func _aboard(h: CapitalHangar) -> int:
	var n: int = 0
	for type: StringName in h.stock:
		n += int(h.stock[type])
	return n


# The hangar's sections in its bays' order, each once.
static func _sections(h: CapitalHangar) -> Array[String]:
	var out: Array[String] = []
	for bay: String in h.bay_names():
		if not out.has(h.ship.damage.bay_sections[bay]):
			out.append(h.ship.damage.bay_sections[bay])
	return out


# The craft in `h`'s bays' hands on their way out that have not passed the mouth.
static func _in_the_hall(h: CapitalHangar) -> Array[Ship]:
	var out: Array[Ship] = []
	for entry: Dictionary in h.held_entries():
		if not bool(entry["returning"]) and not bool(entry["flying"]):
			out.append(entry["ship"])
	return out


func test_the_craft_aboard_are_gone_with_their_bays(type: StringName = use_parameters(
		[&"isa_victory", &"ea_nova", &"ea_omega", &"ea_warlock", &"ea_hyperion", &"minbari_sharlin", &"ea_explorer", &"narn_gquan"])) -> void:
	var cap: CapitalShip = await _carrier(type)
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	var full: int = _aboard(h)
	assert_gt(full, 0, "craft aboard")
	var sections: Array[String] = _sections(h)
	gut.p("%s: %d aboard, bays on %s" % [type, full, sections])
	for k: int in sections.size():
		var before: int = _aboard(h)
		blow(cap, sections[k])
		if k == sections.size() - 1:
			assert_eq(_aboard(h), 0, "the last bay takes all that are left")
		else:
			assert_between(_aboard(h), 1, before - 1, "one side's are gone, the other's not")
	assert_true(h.stands == null or h.stands.count() == 0, "nobody is seen")
	assert_eq([h.launch(FURY, 1), h.launch_wing(), h.queued_count()], [0, 0, 0], "nothing launches")
	await fly(2.0)
	assert_eq([h.sent, h.is_launching(), h.fighters_aboard()], [0, false, 0])


func test_a_launch_under_way_is_lost_with_its_bay_and_those_outside_fly_on(type: StringName = use_parameters(
		[&"isa_victory", &"ea_nova", &"ea_omega", &"ea_warlock"])) -> void:
	var cap: CapitalShip = await _carrier(type)
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	assert_gt(h.launch_wing(), 1)
	await fly(60.0, func() -> bool: return h.launches > 0 and not _in_the_hall(h).is_empty())
	var inside: Array[Ship] = _in_the_hall(h)
	assert_false(inside.is_empty(), "one is on its way out")
	var outside: Array[Ship] = []
	for entry: Dictionary in h.craft_out():
		if not inside.has(entry["ship"]):
			outside.append(entry["ship"])
	assert_false(outside.is_empty(), "and one is out already")
	blow(cap, _sections(h)[0])
	for craft: Ship in inside:
		assert_true(JumpCapability.is_destroyed(craft), "it is lost")
		assert_false(h.is_handling(craft), "and nobody holds it")
	assert_eq([_in_the_hall(h).size(), h.queued_count(), _aboard(h), h.out_count()], [0, 0, 0, outside.size()], "none is stuck, none waits")
	await fly(20.0)
	assert_eq(h.held_entries().size(), 0, "those outside are let go as ever")
	for craft: Ship in outside:
		assert_false(JumpCapability.is_destroyed(craft), "and live")
		assert_false(CarrierPads.driver_of(craft).in_passage, "their pilots have them")


func test_craft_on_their_way_to_a_lost_bay_go_to_the_other_side() -> void:
	var cap: CapitalShip = await _carrier(&"ea_hyperion")
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	assert_eq(h.launch(FURY, 6), 6)
	await fly(60.0, func() -> bool: return h.out_count() == 6 and h.held_entries().is_empty())
	await fly(5.0)
	assert_eq(h.recall_all(), 6)
	var said: Array[String] = []
	h.turned_away.connect(func(_craft: Ship, reason: String) -> void: said.append(reason))
	blow(cap, "hangar_r")
	assert_eq(said, ["Host has lost the bay", "Host has lost the bay", "Host has lost the bay"] as Array[String], "each is told why")
	assert_eq([h.out_count(), h.returning_count()], [6, 3], "nobody is lost out there")
	await fly(400.0, func() -> bool: return h.out_count() == 0)
	assert_eq([h.recoveries, h.fighters_aboard()], [6, 6], "all come home on the other side")
	for bay: String in ["bay_fury_1_r", "bay_fury_2_r", "bay_fury_3_r"]:
		assert_eq(int(h.held_in_bay.get(bay, 0)), 0, bay)


func test_craft_flying_home_to_a_bay_shot_off_by_itself_are_turned_away() -> void:
	var cap: CapitalShip = await _carrier(&"ea_omega")
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	h.launch_wing()
	await fly(60.0, func() -> bool: return h.out_count() == 8 and h.held_entries().is_empty())
	h.recall_all()
	var part: CapitalPart = cap.damage.bays["bay_fore"]
	cap.damage.hit_part("bay:bay_fore", part.max_hp + 1.0)
	assert_false(part.alive or cap.damage.sections["bow"].lost(), "the bay alone is gone")
	await fly(2.0)
	assert_eq([h.held_entries().size(), h.out_count(), h.fighters_aboard()], [0, 8, 24], "nobody waits outside it; those aboard live")


func test_with_no_bay_left_they_stay_out_and_a_jump_does_not_wait_for_them() -> void:
	var cap: CapitalShip = await _carrier(&"ea_omega")
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	h.launch_wing()
	await fly(60.0, func() -> bool: return h.out_count() == 8 and h.held_entries().is_empty())
	assert_eq(h.recall_all(), 8)
	await fly(1.0)
	blow(cap, "bow")
	assert_eq([h.held_entries().size(), h.out_count()], [0, 8], "let go")
	assert_eq(h.recall_all(), 0, "and called home no more")
	await fly(2.0)
	assert_eq(h.held_entries().size(), 0)
	assert_true(h.ready_to_jump(), "it has nobody to wait for")
	assert_eq(h.left_behind, 8)


func test_the_captain_answers_for_a_lost_bay() -> void:
	var cap: CapitalShip = await _carrier(&"ea_omega")
	if cap == null:
		return
	var h: CapitalHangar = cap.hangar
	cap.targetable.faction = Factions.EARTH_ALLIANCE
	assert_true(main.ship.targeting.select_by_name("Host"))
	await wait_physics_frames(2)
	assert_eq(main.capital_orders.run(&"launch", "1")["ok"], true)
	await fly(60.0, func() -> bool: return h.out_count() == 8 and h.held_entries().is_empty())
	blow(cap, "bow")
	var gone: PackedStringArray = ["Negative. We have lost our fighter bay."]
	for order: Array in [[&"launch", "2"], [&"launch", "all"], [&"recall", ""]]:
		assert_eq(main.capital_orders.run(order[0], order[1]), {"ok": false, "lines": gone}, "%s" % [order])
	assert_false(h.launch_held or h.recalling, "it tries nothing")


func test_the_players_wings_count_what_their_ship_lost() -> void:
	assert_eq(main.ship_swap.swap_to(&"ea_omega"), "")
	await wait_physics_frames(5)
	var cap: CapitalShip = (main.ship as FlownCapital).capital
	var h: CapitalHangar = cap.hangar
	h.stock_from_loadout()
	h.prepare_pool()
	assert_eq(h.wings.launch(0), 8)
	await fly(60.0, func() -> bool: return h.out_count() == 8 and h.held_entries().is_empty())
	blow(cap, "bow")
	var left: Array = WingPage.states(cap).map(func(w: Dictionary) -> Array: return [w["left"], w["aboard"], w["out"], w["lost"], w["ready"]])
	assert_eq(left, [[8, 0, 8, 0, 0], [0, 0, 0, 8, 0], [0, 0, 0, 8, 0], [0, 0, 0, 8, 0]], "the wing out is whole, the others are lost")
	assert_eq(h.wings.give(0, Order.RECALL), {"ok": false, "line": "%s: NO BAY LEFT" % h.wings.list[0].wing.name.to_upper()})
	assert_ne(h.wings.list[0].order, Order.RECALL)
	assert_true(h.wings.give(0, Order.FORM_UP)["ok"], "it flies on")
	assert_eq(h.wings.launch(), 0)


func test_visitors_are_turned_away_from_a_lost_bay() -> void:
	var cap: CapitalShip = await spawn_ship(&"isa_victory")
	if cap == null:
		return
	var why: Array[String] = []
	var visitor: Combatant = main.ship_docks.send_craft(cap.dock, &"ea_atmo_shuttle", -1, why)
	var second: Combatant = main.ship_docks.send_craft(cap.dock, &"centauri_sentri", -1, why)
	assert_true(visitor != null and second != null, "sent: %s" % [why])
	if visitor == null or second == null:
		return
	await wait_physics_frames(3)
	var said: Array[String] = []
	cap.dock.gave_up.connect(func(_craft: Ship, reason: String) -> void: said.append(reason))
	blow(cap, "bay")
	await wait_physics_frames(3)
	assert_eq(said, ["Host has lost its docking bay", "Host has lost its docking bay"] as Array[String])
	assert_eq(cap.dock.entries().size(), 0)
	assert_eq(cap.dock.refusal(visitor.ship), "Host has lost its docking bay")
	assert_null(main.ship_docks.send_craft(cap.dock, &"ea_atmo_shuttle", -1, why))


func test_a_ship_whole_again_uses_its_bays_again() -> void:
	var cap: CapitalShip = await _carrier(&"isa_victory")
	if cap == null:
		return
	blow(cap, "bay")
	assert_eq(cap.hangar.stock_from_loadout(), 0, "no room for anybody")
	cap.damageable.restore()
	assert_eq(cap.hangar.stock_from_loadout(), 14)
	assert_eq(cap.hangar.launch_wing(), 6)
	await fly(60.0, func() -> bool: return cap.hangar.out_count() == 6 and not cap.hangar.is_launching())
	assert_eq(cap.hangar.out_count(), 6)


func test_pads_go_with_their_section(type: StringName = use_parameters(pad_hulls())) -> void:
	CapitalHangar.stocked_on_spawn = true
	var cap: CapitalShip = await spawn_ship(type)
	if cap == null:
		return
	var cradles: CarrierCradles = cap.pads.cradles
	await fly(3.0, func() -> bool: return cap.pads.docked_count() == cradles.count())
	if CarrierComplement.of(cap) != null:
		CarrierComplement.of(cap).enabled = false  # nobody launches by itself
	if cap.pads.docked_count() == 0:
		_put_on_pads(cap, 6)  # its own fighter is a warship no pool builds
	var full: int = cap.pads.docked_count()
	assert_gt(full, 4)
	var sent: Array[Ship] = []
	cap.pads.launched.connect(func(craft: Ship) -> void: sent.append(craft))
	assert_eq(cap.pads.launch_all(1), 1)
	await fly(30.0, func() -> bool: return cap.pads.busy_count() == 0 and not sent.is_empty())
	assert_eq(sent.size(), 1)
	if sent.size() != 1:
		return
	var out: Ship = sent[0]
	var section: String = cradles.sections[0]
	var here: int = 0
	for index: int in cradles.on_section(section):
		here += int(cradles.states[index] == CarrierCradles.State.DOCKED)
	blow(cap, section)
	var left: int = full - 1 - here
	assert_eq([cap.pads.lost_docked, cap.pads.docked_count()], [here, left])
	for index: int in cradles.on_section(section):
		assert_eq(cradles.states[index], CarrierCradles.State.LOST)
	assert_eq(cap.pads.launch_all(), left, "the others still launch")
	await fly(60.0, func() -> bool: return cap.pads.busy_count() == 0 and cap.pads.docked_count() == 0)
	assert_eq([cap.pads.docked_count(), cap.pads.busy_count()], [0, 0], "and none is stuck")
	var stands: bool = cap.pads.free_count() > 0
	assert_eq(cap.pads.recall(out), stands, "a pad that stands takes one home, and with none left nobody comes")
	if stands:
		assert_ne(cradles.sections[cap.pads.cradle_of(out)], section)


# `count` fighters from the pool on the free pads of `cap`.
func _put_on_pads(cap: CapitalShip, count: int) -> void:
	var pool: ShipPool = ShipPool.for_tree(get_tree())
	pool.prepare(FURY, count)
	for k: int in count:
		var index: int = cap.pads.cradles.first_in(CarrierCradles.State.FREE)
		var c: Combatant = HangarCraft.acquire(pool, main.world, cap, cap, cap.pads.cradles, index, FURY, k, 0)
		assert_true(c != null and cap.pads.dock_now(c.ship))
