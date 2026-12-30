extends DockCase
## The exiles' warship comes apart in a fight and joins again, in the real main scene: its lower two parts leave as warships of their own
## with the damage they took on the ship, and bring back what they took outside; the ship without them is drawn, hit and flown as what is
## left; a lost piece stays gone until repair, and the hull shows it; without the upper one the others fight on alone; the captain parts
## it against two warships or one on its flank while its hull is good; the menu's orders reach the pieces, and in a fight they follow the
## ship through its jump point.

const EXILE: StringName = &"varn_exile"
const CORNER: int = 0
const BRIDGE: int = 1
const LOWER_GUN_R: String = "lower_gun_r"
const UPPER_GUN_L: String = "upper_gun_l"

var joined: JoinedPieces = null


func before_each() -> void:
	await super()
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	super()


func _exile(auto: bool = false, side: StringName = Factions.EARTH_ALLIANCE) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(EXILE, side, "Exile", rest)
	assert_not_null(cap, "generated (scripts/gen_assets.sh)")
	joined = WarshipRacks.of(cap) as JoinedPieces
	assert_not_null(joined, "it is made of pieces")
	joined.auto = auto
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * 9000.0), nose)
	cap.set_course(Vector3.ZERO, rest)
	_quiet(cap)
	await wait_physics_frames(3)
	return cap


func _quiet(cap: CapitalShip) -> void:
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)


# A silent warship that cannot die, `at` in the exile ship's frame.
func _hostile(cap: CapitalShip, at: Vector3, called: String = "Target") -> CapitalShip:
	var enemy: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.RAIDERS, called, main.world.rest_velocity())
	enemy.hangar.empty()
	main.world.spawn(enemy, main.world.to_universe(cap.global_transform * at), cap.global_basis)
	enemy.set_course(Vector3.ZERO, main.world.rest_velocity())
	enemy.damageable.invulnerable = true
	_quiet(enemy)
	return enemy


func _part(cap: CapitalShip) -> void:
	assert_eq(joined.launch(), 2, "both may leave")
	await fly(40.0, func() -> bool: return joined.waiting_count() == 0 and joined.busy_count() == 0)
	assert_eq([joined.out_count(), joined.aboard()], [2, 0])
	for hull: CapitalShip in joined.craft_out():
		_quiet(hull)
	assert_almost_eq(cap.linear_velocity, main.world.rest_velocity(), Vector3.ONE * 3.0, "and the ship lies where it did")


func _join() -> void:
	joined.recall()
	await fly(300.0, func() -> bool: return joined.out_count() == 0)
	assert_eq([joined.out_count(), joined.aboard()], [0, 2], "joined again: %s" % joined.describe())
	await wait_process_frames(4)


func _piece(index: int) -> CapitalShip:
	for hull: CapitalShip in joined.craft_out():
		if joined.rack_of(hull) == index:
			return hull
	return null


# A blow of `points` on section `section` of `cap`, past what keeps the ships here alive.
func _blow(cap: CapitalShip, section: String, points: float) -> void:
	var removed: float = cap.damage.hit(section, cap.damage.sections[section].box.get_center(), points)
	cap.damageable.hull.apply(removed)


func _sections(cap: CapitalShip) -> Dictionary:
	var out: Dictionary = {}
	for name: String in cap.damage.sections:
		out[name] = [snappedf(cap.damage.sections[name].hp, 0.01), cap.damage.sections[name].state]
	return out


func test_the_drives_sound_lighter_while_it_is_parted() -> void:
	var cap: CapitalShip = await _exile()
	var drives: CapitalDrives = main.audio._capitals.drives
	assert_eq(CapitalDrives._sound_of(cap), &"engine_gravitic_medium", "whole")
	var slot := CapitalDrives.Slot.new()  # one that plays the whole ship's sound as it parts
	slot.node = AudioStreamPlayer3D.new()
	main.audio.add_child(slot.node)
	slot.ship_id = cap.get_instance_id()
	slot.sound = &"engine_gravitic_medium"
	slot.granted = true
	drives._slots.append(slot)
	await _part(cap)
	assert_eq(CapitalDrives._sound_of(cap), &"engine_gravitic_small", "what is left")
	for hull: CapitalShip in joined.craft_out():
		assert_eq(CapitalDrives._sound_of(hull), &"engine_gravitic_small", "and each that left")
	drives._rerank()
	assert_false(slot.granted, "the whole ship's sound lets go")
	assert_eq(drives._ships[cap.get_instance_id()], &"engine_gravitic_small")
	await _join()
	assert_eq(CapitalDrives._sound_of(cap), &"engine_gravitic_medium", "and joined again it sounds whole")


func test_it_comes_apart_and_joins_again_and_nothing_heals() -> void:
	var cap: CapitalShip = await _exile()
	var whole: float = cap.damageable.hull.max_hp
	var shapes: Array = cap.get_children().filter(func(n: Node) -> bool: return n is CollisionShape3D)
	_blow(cap, "lower_hull_r", 0.05 * whole)
	_blow(cap, "upper_hull_l", 0.02 * whole)
	cap.damage.hit_mount("light_lower_in_l", cap.damage.mounts["light_lower_in_l"].max_hp)
	cap.damageable.hull.hp = cap.damage.hull_hp
	var before: Dictionary = _sections(cap)
	var points: float = cap.damageable.hull.hp
	await _part(cap)
	var corner: CapitalShip = _piece(CORNER)
	var bridge: CapitalShip = _piece(BRIDGE)
	assert_eq([corner.type_id, bridge.type_id], [&"varn_exile_corner", &"varn_exile_bridge"])
	assert_eq(corner.damageable.hull.max_hp + bridge.damageable.hull.max_hp + cap.damageable.hull.max_hp, whole, "each has its part of the hull")
	assert_almost_eq(corner.damageable.hull.hp + bridge.damageable.hull.hp + cap.damageable.hull.hp, points, 0.01, "and nothing heals")
	assert_almost_eq(corner.damageable.hull.max_hp - corner.damageable.hull.hp, 0.05 * whole, 1.0, "what hit the lower starboard one went with it")
	assert_almost_eq(corner.damage.sections["lower_hull_r"].hp, float(before["lower_hull_r"][0]), 0.01, "section by section")
	assert_false(bridge.mount_works("light_lower_in_l"), "a lost gun is lost on the piece")
	assert_true(bridge.mount_works("light_lower_out_l"))
	assert_eq(cap.damage.live_mounts().size(), 6, "the ship has the upper guns left")
	assert_eq(cap.damage.live_engines().size(), 4, "and the upper drives")
	assert_eq(cap.damage.engine_share(), 1.0, "none of its own missing")
	assert_eq(cap.sections.pieces.size(), 6, "it is hit where it still is")
	assert_eq(shapes.filter(func(n: CollisionShape3D) -> bool: return not n.disabled).size(), cap.sections.shapes_of(CapitalSections.HULL).size())
	assert_almost_eq(cap.mass + corner.mass + bridge.mass, load("res://assets/ships/varn_exile.tres").mass, 1e6, "three masses make the ship's")
	assert_almost_eq(cap.spec.pod_main_thrust * 4.0 / cap.mass, 8.0, 0.05, "it pulls as before")
	var drawn: AABB = cap.hull_piece.mesh().get_aabb()
	assert_gt(drawn.position.y, -150.0, "and its lower half is drawn no more")
	_blow(bridge, "lower_hull_l", 0.04 * whole)
	await _join()
	assert_almost_eq(cap.damageable.hull.hp, points - 0.04 * whole, 0.01, "what the port one took outside comes home with it")
	assert_eq(cap.damageable.hull.max_hp, whole)
	var after: Dictionary = _sections(cap)
	for name: String in before:
		var lost: float = 0.04 * whole if name == "lower_hull_l" else 0.0
		assert_almost_eq(float(after[name][0]), float(before[name][0]) - lost, 0.1, name)
	assert_false(cap.mount_works("light_lower_in_l"), "and the lost gun stays lost")
	assert_eq(cap.damage.live_mounts().size(), 11)
	assert_lt(cap.hull_piece.mesh().get_aabb().position.y, -350.0, "drawn whole")
	assert_eq(cap.sections.pieces.size(), 11)


func test_a_lost_piece_stays_gone_until_the_ship_is_repaired() -> void:
	var cap: CapitalShip = await _exile()
	var whole: float = cap.damageable.hull.max_hp
	await _part(cap)
	var corner: CapitalShip = _piece(CORNER)
	corner.damageable.invulnerable = false
	corner.damageable.kill()
	await wait_physics_frames(3)
	assert_eq([joined.lost, joined.out_count()], [1, 1])
	await _join_one()
	assert_eq(cap.damageable.hull.max_hp, whole, "the whole ship's hull is still the measure")
	assert_almost_eq(cap.damageable.hull.fraction(), 0.8, 0.001, "and shows what is missing")
	assert_eq(cap.sections.pieces.size(), 9)
	assert_false(cap.mount_works("plasma_lower_r"))
	assert_true(cap.mount_works("plasma_lower_l"))
	assert_eq(joined.launch(), 1, "only one may leave now")
	await fly(40.0, func() -> bool: return joined.waiting_count() == 0 and joined.busy_count() == 0)
	await _join_one()
	cap.damageable.restore()
	await wait_physics_frames(2)
	assert_true(joined.is_whole(), "repaired, it has all three again")
	assert_eq([cap.damageable.hull.fraction(), cap.damage.live_mounts().size(), cap.sections.pieces.size()], [1.0, 12, 11])


func _join_one() -> void:
	joined.recall()
	await fly(300.0, func() -> bool: return joined.out_count() == 0)
	assert_eq([joined.out_count(), joined.aboard()], [0, 1])


func test_without_the_upper_one_the_others_fight_on_alone() -> void:
	var cap: CapitalShip = await _exile()
	await _part(cap)
	var both: Array[CapitalShip] = joined.craft_out()
	cap.damageable.invulnerable = false
	cap.damageable.kill()
	await fly(5.0)
	for hull: CapitalShip in both:
		assert_true(is_instance_valid(hull) and hull.visible and not hull.is_hulk(), "each is a ship of its own")
		assert_false(WarshipRacks.takes_home(hull), "with nobody to join")
		assert_true(CapitalBrains.of(main.world).ships().has(hull), "and its own captain")
	assert_eq(joined.launch(), 0)


func test_the_captain_parts_it_against_two_or_a_flanker_and_joins_after() -> void:
	var cap: CapitalShip = await _exile(true)
	var ahead: CapitalShip = _hostile(cap, Vector3(0.0, 0.0, -9000.0))
	await wait_physics_frames(3)
	assert_false(joined.wants_to_part(), "one ahead is no reason")
	var second: CapitalShip = _hostile(cap, Vector3(1500.0, 0.0, -9000.0), "Second")
	assert_true(joined.wants_to_part(), "two are")
	second.global_position = cap.global_transform * Vector3(0.0, 0.0, -60000.0)
	assert_false(joined.wants_to_part(), "one of them far away is none")
	ahead.global_position = cap.global_transform * Vector3(9000.0, 0.0, 0.0)
	assert_true(joined.wants_to_part(), "nor is it to be taken from the side")
	cap.damageable.hull.hp = 0.39 * cap.damageable.hull.max_hp
	assert_false(joined.wants_to_part(), "but a badly hurt ship stays together")
	cap.damageable.hull.hp = cap.damageable.hull.max_hp
	await fly(60.0, func() -> bool: return joined.sent == 2 and joined.busy_count() == 0)
	assert_eq(joined.sent, 2, "so it parts by itself")
	joined.calm_s = 3.0
	ahead.damageable.invulnerable = false
	ahead.damageable.kill()
	second.damageable.invulnerable = false
	second.damageable.kill()
	await fly(300.0, func() -> bool: return joined.is_whole())
	assert_true(joined.is_whole(), "and the fight over, it is one ship again: %s" % joined.describe())


func test_the_pieces_never_ram_the_ship_or_each_other() -> void:
	var cap: CapitalShip = await _exile()
	var rammed: Array[StringName] = []
	cap.damageable.hit_taken.connect(func(info: HitInfo) -> void: rammed.append(info.cause))
	await _part(cap)
	for hull: CapitalShip in joined.craft_out():
		hull.damageable.hit_taken.connect(func(info: HitInfo) -> void: rammed.append(info.cause))
	await _join()
	await _part(cap)
	assert_eq(rammed, [] as Array[StringName])


func test_in_a_fight_they_follow_it_through_its_jump_point() -> void:
	var cap: CapitalShip = await _exile(true)
	var enemy: CapitalShip = _hostile(cap, Vector3(9000.0, 0.0, 0.0))
	await _part(cap)
	assert_ne(joined.threat, Vector2i.ZERO)
	var both: Array[CapitalShip] = joined.craft_out()
	assert_false(both.any(func(hull: CapitalShip) -> bool: return JumpCapability.can_open(hull)), "neither opens one itself")
	var gone: Array[String] = []
	CapitalBrains.of(main.world).withdrew.connect(func(ship: CapitalShip, via: StringName) -> void:
		gone.append("%s %s" % [ship.targetable.display_name, via]))
	cap.release_helm()
	cap.jump_drive.recharge_s = 0.0
	cap.surfaces.core.capital_set_orders(cap.get_instance_id(), 0, 0, false, true)
	await fly(240.0, func() -> bool: return gone.size() == 3)
	assert_eq(gone.size(), 3, "all three are gone: %s; %s" % [gone, joined.describe()])
	assert_true(is_instance_valid(enemy))


# The HUD's severity of each weapon kind, turrets first (`WireDamage.MOUNT_KINDS`).
func _turret_severity(cap: CapitalShip) -> float:
	var severities: PackedFloat32Array = WireDamage.capital_severities(cap.damage)
	return severities[cap.damage.sections.size()]


# Everything the HUD says of `cap`'s turrets: the wireframe's share, the pick's count and state, the status row's count.
func _turrets(cap: CapitalShip) -> Dictionary:
	var entry: Dictionary = CapitalSubsystems.find(CapitalSubsystems.list(cap.damage), CapitalSubsystems.TURRETS)
	# A gun told to hold counts as not working: the status row is read with the ship free to fire, for that moment only.
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var held: bool = guns.is_held(cap)
	guns.hold(cap, false)
	var counted: PackedInt64Array = CapitalStatus.counts(cap)
	guns.hold(cap, held)
	return {"hurt": snappedf(_turret_severity(cap), 0.0001), "picks": [entry["live"], entry["total"]],
			"row": [counted[CapitalStatus.Count.WORKING], counted[CapitalStatus.Count.TURRETS]]}


# The points left of mount `name` on `cap`, 0 to 1.
func _mount_left(cap: CapitalShip, name: String) -> float:
	var mount: CapitalMount = cap.damage.mounts[name]
	return mount.hp / mount.max_hp if mount.alive else 0.0


func _hurt_mount(cap: CapitalShip, name: String, share: float) -> void:
	cap.damage.hit_mount(name, share * cap.damage.mounts[name].max_hp)
	cap.damageable.hull.hp = cap.damage.hull_hp


func test_parting_leaves_an_unhurt_ship_unhurt() -> void:
	var cap: CapitalShip = await _exile()
	var whole: Dictionary = {"hurt": 0.0, "picks": [12, 12], "row": [12, 12]}
	assert_eq(_turrets(cap), whole)
	var wire_key: String = HudWires.hull_key_of(cap)
	await _part(cap)
	await wait_process_frames(4)
	assert_eq(_turrets(cap), {"hurt": 0.0, "picks": [6, 6], "row": [6, 6]}, "what flies by itself is no part of it")
	var severities: PackedFloat32Array = WireDamage.capital_severities(cap.damage)
	assert_eq(Array(severities).max(), 0.0, "nothing of it shows hurt: %s" % severities)
	var damage: WireDamage = WireDamage.for_capital(cap.damage)
	assert_eq(damage.zone_count, 6 + WireDamage.MOUNT_KINDS.size(), "a zone a section it still has")
	assert_eq(damage.marks.size(), 6, "a mark a gun it still has")
	assert_ne(HudWires.hull_key_of(cap), wire_key, "and the wireframe is drawn again")
	for part: Dictionary in HudWires.parts_of(cap):
		var drawn: AABB = (part["transform"] as Transform3D) * (part["mesh"] as Mesh).get_aabb()
		assert_gt(drawn.position.y, -150.0, "without the lower half")
	assert_eq(ShipLife.of(cap).share, 1.0)
	assert_eq([cap.damage.live_mounts().size(), cap.damage.mounts.size()], [6, 6])
	assert_eq([cap.damage.live_engines().size(), cap.damage.engines.size(), cap.damage.engine_share()], [4, 4, 1.0])
	var keys: PackedStringArray = CapitalBrainSpec.points(cap)["keys"]
	for key: String in keys:
		assert_false("lower" in key, "its captain and its attackers aim at nothing of it: %s" % key)
	assert_false(WeldWork.can_be_mended(cap, null), "and there is nothing to mend")
	for index: int in [CORNER, BRIDGE]:
		var hull: CapitalShip = _piece(index)
		assert_eq(_turrets(hull), {"hurt": 0.0, "picks": [3, 3], "row": [3, 3]}, "%s's own" % hull.type_id)
		assert_eq(ShipLife.of(hull).share, 1.0)
	await _join()
	assert_eq(_turrets(cap), whole, "joined again")
	assert_eq(HudWires.hull_key_of(cap), wire_key)
	assert_eq(cap.damage.sections.size(), 11)


func test_a_hurt_turret_shows_the_same_before_and_after_parting() -> void:
	var cap: CapitalShip = await _exile()
	_hurt_mount(cap, "light_upper_in_r", 0.5)
	_hurt_mount(cap, "light_lower_in_l", 0.25)
	_hurt_mount(cap, "light_lower_out_r", 1.0)
	var before: Dictionary = {"hurt": snappedf(1.75 / 12.0, 0.0001), "picks": [11, 12], "row": [11, 12]}
	assert_eq(_turrets(cap), before)
	await _part(cap)
	assert_eq(_turrets(cap), {"hurt": snappedf(0.5 / 6.0, 0.0001), "picks": [6, 6], "row": [6, 6]}, "its own alone")
	assert_almost_eq(_mount_left(cap, "light_upper_in_r"), 0.5, 0.001)
	var corner: CapitalShip = _piece(CORNER)
	var bridge: CapitalShip = _piece(BRIDGE)
	assert_almost_eq(_mount_left(bridge, "light_lower_in_l"), 0.75, 0.001, "as hurt on the ship it is on now")
	assert_eq(_turrets(bridge), {"hurt": snappedf(0.25 / 3.0, 0.0001), "picks": [3, 3], "row": [3, 3]})
	assert_eq(_turrets(corner), {"hurt": snappedf(1.0 / 3.0, 0.0001), "picks": [2, 3], "row": [2, 3]}, "a lost gun is lost on the piece")
	_hurt_mount(bridge, "light_lower_out_l", 0.5)
	await _join()
	assert_eq(_turrets(cap), {"hurt": snappedf(2.25 / 12.0, 0.0001), "picks": [11, 12], "row": [11, 12]}, "and what it took outside")
	assert_almost_eq(_mount_left(cap, "light_lower_in_l"), 0.75, 0.001)
	assert_almost_eq(_mount_left(cap, "light_lower_out_l"), 0.5, 0.001)
	assert_false(cap.mount_works("light_lower_out_r"), "the lost one stays lost")


func test_a_lost_piece_still_counts_as_lost() -> void:
	var cap: CapitalShip = await _exile()
	await _part(cap)
	var corner: CapitalShip = _piece(CORNER)
	corner.damageable.invulnerable = false
	corner.damageable.kill()
	await wait_physics_frames(3)
	assert_eq(joined.lost, 1, joined.describe())
	# Its guns are gone for good; those of the one still out are not the ship's to count.
	assert_eq(_turrets(cap), {"hurt": snappedf(3.0 / 9.0, 0.0001), "picks": [6, 9], "row": [6, 9]})
	await _join_one()
	assert_eq(_turrets(cap), {"hurt": snappedf(3.0 / 12.0, 0.0001), "picks": [9, 12], "row": [9, 12]})
