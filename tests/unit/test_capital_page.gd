extends GutTest
## The comms menu's rings for a capital the player flies (Q207), without the game around them: TURRETS only where a weapon fires by
## itself and MINES where it lays some, the order in force marked, entries that carry their ship, and every line readable in the smallest window.

## How many weapons take the turrets' orders on each hull the player may fly; 0 shows no TURRETS.
const TURRETS: Dictionary[StringName, int] = {
	&"ea_omega": 20, &"ea_nova": 10, &"ea_hyperion": 6, &"ea_warlock": 24, &"brakiri_avioki": 4, &"centauri_vorchan": 6, &"centauri_vorchan_ii": 6,
	&"centauri_primus": 8, &"centauri_primus_driver": 6, &"minbari_sharlin": 15, &"isa_whitestar": 0, &"isa_victory": 19, &"narn_gquan": 0, &"drakh_raider": 0,
	&"drazi_sunhawk": 0, &"drazi_stormfalcon": 0, &"drazi_warbird": 0, &"vree_xill": 1, &"varn_exile": 8,
	&"shadow_battlecrab": 1, &"shadow_battlecrab_1500": 1, &"shadow_battlecrab_2000": 1, &"shadow_scout": 0,
	&"raider_strike_carrier": 0, &"ea_asimov": 0, &"ea_mining_transport": 0, &"ea_earthforce_one": 0, &"ea_explorer": 0, &"drakh_carrier": 6, &"vorlon_destroyer": 0, &"vorlon_heavy_cruiser": 0,
}
const LAYS_MINES: Array[StringName] = [&"narn_gquan"]
## The hulls that go by jumpgate only, or fade: they never show JUMP POINT.
const NO_JUMP_POINT: Array[StringName] = [&"ea_nova", &"centauri_vorchan", &"ea_asimov", &"ea_mining_transport", &"ea_earthforce_one", &"drakh_raider", &"vree_xill", &"drazi_sunhawk", &"drazi_warbird",
	&"shadow_battlecrab", &"shadow_battlecrab_1500", &"shadow_battlecrab_2000", &"shadow_scout"]
## The hulls that fade instead, and those whose hold the pilot opens.
const FADES: Array[StringName] = [&"shadow_battlecrab", &"shadow_battlecrab_1500", &"shadow_battlecrab_2000", &"shadow_scout"]
const OPENS_HOLD: Array[StringName] = [&"ea_mining_transport"]
const SMALLEST: Vector2 = Vector2(960.0, 540.0)
## The most entries the design gives a ship's first ring.
const MOST_SYSTEMS: int = 5

var ship: CapitalShip = null


func after_each() -> void:
	if ship != null:
		ship.pilot = null
		ship.free()
		ship = null


# A hull as the player flies it: a pilot aboard, so what is locked ahead is on the trigger.
func _flown(type: StringName, seat: FlownCapital) -> CapitalShip:
	var made: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "T", Vector3.ZERO)
	made.pilot = seat
	return made


func _labels(entries: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in entries:
		out.append(str(entry["label"]))
	return out


func test_a_ring_shows_only_what_the_hull_has() -> void:
	var seat := FlownCapital.new()
	for type: StringName in FreeFlightShips.types():
		if not ShipCatalog.is_capital(type):
			continue
		var cap: CapitalShip = _flown(type, seat)
		assert_true(TURRETS.has(type), "%s is in this test's table" % type)
		assert_eq(TurretOrders.weapons_of(cap), TURRETS.get(type, -1), "%s: weapons that take the orders" % type)
		var expected: Array[String] = []
		if TURRETS.get(type, 0) > 0:
			expected.append("MAIN WEAPON" if type == &"vree_xill" else "TURRETS")
		if not NO_JUMP_POINT.has(type):
			expected.append("JUMP POINT")
		elif FADES.has(type):
			expected.append("FADE TO HYPERSPACE")
		if LAYS_MINES.has(type):
			expected.append("MINES")
		if OPENS_HOLD.has(type):
			expected.append("HOLD")
		assert_eq(_labels(CapitalPage.systems(cap, TurretOrders.Order.AT_WILL, "")), expected, "%s: its ring" % type)
		cap.pilot = null
		cap.free()
	seat.free()


func test_the_turrets_ring_marks_the_order_in_force_and_names_the_target() -> void:
	ship = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "T", Vector3.ZERO)
	var ring: Array[Dictionary] = CapitalPage.turret_ring(ship, TurretOrders.Order.AT_WILL, "Vorchan 2")
	assert_eq(_labels(ring), ["ON MY TARGET", "CEASE FIRE", "AT WILL"] as Array[String])
	assert_eq(ring.map(func(e: Dictionary) -> String: return e["sub"]), ["", "", "now"])
	assert_string_starts_with(ring[0]["detail"], "Vorchan 2;")
	ring = CapitalPage.turret_ring(ship, TurretOrders.Order.MY_TARGET, "")
	assert_eq(ring.map(func(e: Dictionary) -> String: return e["sub"]), ["now: none selected", "", ""])
	ring = CapitalPage.turret_ring(ship, TurretOrders.Order.MY_TARGET, "Vorchan 2")
	assert_eq(ring[0]["sub"], "now")
	assert_eq(CapitalPage.systems(ship, TurretOrders.Order.CEASE_FIRE, "")[0]["sub"], "cease fire")


## `mines` as `MineLayers.standing` gives them: live, arming, safe, the most, whether it lays them safe.
func test_the_mines_entry_says_what_one_press_does() -> void:
	ship = CapitalShip.create(&"narn_gquan", Factions.EARTH_ALLIANCE, "T", Vector3.ZERO)
	var safe: int = CapitalPage.MINES_SAFE
	var live: int = CapitalPage.MINES_LIVE
	for case: Array in [[[4, 4, 0, 12, 0], "make 8 safe", safe], [[0, 0, 8, 12, 1], "make 8 live", live], [[0, 0, 8, 12, 0], "make 8 live", live],
			[[0, 4, 8, 12, 0], "make 12 safe", safe], [[0, 0, 0, 12, 0], "none laid", safe], [[0, 0, 0, 12, 1], "none laid", live]]:
		var entry: Dictionary = CapitalPage.mines_entry(ship, PackedInt64Array(case[0]))
		assert_eq(entry["sub"], case[1], str(case[0]))
		assert_eq(CapitalPage.read(entry["payload"]), {"ship": ship, "system": CapitalPage.MINES, "order": case[2]}, str(case[0]))


# What `OwnJumpPoint.state` says of a point, `open_s` -1 with none open.
func _jump(open_s: float, drive_s: float, crew := Vector2i.ZERO, docking := false) -> Dictionary:
	return {"open_s": open_s, "going": false, "crew": crew, "docking": docking, "edge_m": 900.0, "near_edge": false, "drive_s": drive_s,
			"drive": 0.5, "recharge_s": 90.0}


func test_the_jump_point_opens_in_one_press_and_then_has_a_page() -> void:
	ship = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "T", Vector3.ZERO)
	for case: Array in [[_jump(-1.0, 0.0), "open it"], [_jump(-1.0, 41.2), "drive 42 s"]]:
		var entry: Dictionary = CapitalPage.jump_entry(ship, case[0])
		assert_eq(entry["sub"], case[1])
		assert_eq(CapitalPage.read(entry["payload"]), {"ship": ship, "system": CapitalPage.JUMP, "order": CapitalPage.JUMP_OPEN})
	var open: Dictionary = CapitalPage.jump_entry(ship, _jump(89.4, 80.0, Vector2i(13, 16)))
	assert_eq(open["sub"], "open 90 s")
	assert_false(open.has("payload"), "one press more: it is open already")
	var ring: Array[Dictionary] = (open["page"] as Dictionary)["entries"]
	assert_eq(_labels(ring), ["GO THROUGH", "CLOSE IT"] as Array[String])
	assert_eq(ring[0]["sub"], "13 of 16 formed up")
	assert_eq([CapitalPage.read(ring[0]["payload"])["order"], CapitalPage.read(ring[1]["payload"])["order"]], [CapitalPage.JUMP_GO, CapitalPage.JUMP_CLOSE])
	assert_string_contains(ring[1]["detail"], "90 s again")
	assert_eq(CapitalPage.crew_text(_jump(50.0, 0.0)), "all aboard")
	assert_eq(CapitalPage.crew_text(_jump(50.0, 0.0, Vector2i(2, 5), true)), "5 coming home")


func test_a_called_jump_has_a_page_that_opens_the_point_or_calls_it_off() -> void:
	ship = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "T", Vector3.ZERO)
	var called: Dictionary = _jump(-1.0, 0.0, Vector2i(3, 16)).merged({"called": true, "allies": 1})
	var entry: Dictionary = CapitalPage.jump_entry(ship, called)
	assert_eq([entry["sub"], entry.has("payload")], ["called", false])
	var ring: Array[Dictionary] = (entry["page"] as Dictionary)["entries"]
	assert_eq(_labels(ring), ["OPEN NOW", "CALL IT OFF"] as Array[String])
	assert_eq(ring[0]["sub"], "3 of 16 formed up, 1 ally")
	assert_eq([CapitalPage.read(ring[0]["payload"])["order"], CapitalPage.read(ring[1]["payload"])["order"]], [CapitalPage.JUMP_OPEN, CapitalPage.JUMP_CLOSE])
	assert_eq(CapitalPage.crew_text(_jump(50.0, 0.0).merged({"allies": 2})), "all aboard, 2 allies")


func test_the_fade_is_one_press_that_may_be_called_off_until_the_ship_fades() -> void:
	ship = CapitalShip.create(&"shadow_battlecrab", &"shadows", "T", Vector3.ZERO)
	var entry: Dictionary = CapitalPage.fade_entry(ship, {})
	assert_eq(CapitalPage.read(entry["payload"]), {"ship": ship, "system": CapitalPage.FADE, "order": CapitalPage.FADE_OUT})
	entry = CapitalPage.fade_entry(ship, {"stage": OwnFade.Stage.CALLED, "crew": Vector2i(2, 6), "docking": false})
	assert_false(entry.has("payload"), "called, it has a page")
	assert_eq(_labels(entry["page"]["entries"]), ["GO NOW", "CALL IT OFF"] as Array[String])
	assert_eq(entry["page"]["entries"][0]["sub"], "2 of 6 formed up")
	assert_eq(entry["page"]["entries"].map(func(e: Dictionary) -> int: return CapitalPage.read(e["payload"])["order"]), [CapitalPage.FADE_OUT, CapitalPage.FADE_STAY])
	entry = CapitalPage.fade_entry(ship, {"stage": OwnFade.Stage.LEAVING})
	assert_eq([entry["sub"], CapitalPage.read(entry["payload"])["order"]], ["call it off", CapitalPage.FADE_STAY])


func test_the_hold_entry_says_what_one_press_does() -> void:
	ship = CapitalShip.create(&"ea_mining_transport", Factions.EARTH_ALLIANCE, "T", Vector3.ZERO)
	var entry: Dictionary = CapitalPage.hold_entry(ship)
	assert_eq([entry["sub"], CapitalPage.read(entry["payload"])], ["open it", {"ship": ship, "system": CapitalPage.HOLD, "order": CapitalPage.HOLD_OPEN}])
	ship.poses.order_open(true)
	entry = CapitalPage.hold_entry(ship)
	assert_eq([entry["sub"], CapitalPage.read(entry["payload"])["order"]], ["close it", CapitalPage.HOLD_CLOSE])


func test_an_entry_carries_the_ship_it_is_for() -> void:
	ship = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "T", Vector3.ZERO)
	var payload: String = CapitalPage.turret_ring(ship, TurretOrders.Order.AT_WILL, "")[1]["payload"]
	assert_true(CapitalPage.is_payload(payload))
	for other: Variant in ["capital:hold", "station:grid", AiContext.Order.COVER_ME, CommsMenu.PAYLOAD_DOCK]:
		assert_false(CapitalPage.is_payload(other), "%s is another's" % other)
	assert_false(CapitalOrders.is_payload(payload) or StationCommands.is_payload(payload))
	assert_eq(CapitalPage.read(payload), {"ship": ship, "system": CapitalPage.TURRETS, "order": TurretOrders.Order.CEASE_FIRE})
	ship.free()
	ship = null
	assert_eq(CapitalPage.read(payload), {}, "nobody to order")


## Every line fits its slice in the smallest window without being cut, on the fullest first ring the design allows.
func test_every_line_fits_in_the_smallest_window() -> void:
	ship = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "T", Vector3.ZERO)
	var font: Font = HudPainter.font()
	var s: float = RadialLayout.outer_radius(SMALLEST) / RadialLayout.OUTER_PX
	var first: Array[Dictionary] = []
	for order: TurretOrders.Order in TurretOrders.NAMES:
		first.append_array(CapitalPage.systems(ship, order, ""))
	for mines: PackedInt64Array in [[8, 4, 0, 12, 0], [0, 0, 12, 12, 1], [0, 0, 0, 12, 0], [0, 0, 0, 12, 1]] as Array[PackedInt64Array]:
		first.append(CapitalPage.mines_entry(ship, mines))
	for title: String in [CommsMenuDirector.STATION_TITLE, "EAS THEMISTOCLES"]:
		first.append(CapitalPage.guest({"title": title, "entries": []}))
	var open: Dictionary = _jump(120.0, 90.0, Vector2i(48, 48))
	var called: Dictionary = _jump(-1.0, 0.0, Vector2i(48, 48)).merged({"called": true, "allies": 3})
	for jump: Dictionary in [_jump(-1.0, 120.0), called, open]:
		first.append(CapitalPage.jump_entry(ship, jump))
	var rings: Array = [[first, MOST_SYSTEMS], [CapitalPage.jump_ring(ship, open), 2], [CapitalPage.called_ring(ship, called), 2]]
	for stage: OwnFade.Stage in [OwnFade.Stage.HERE, OwnFade.Stage.CALLED, OwnFade.Stage.LEAVING] as Array[OwnFade.Stage]:
		var fade: Dictionary = CapitalPage.fade_entry(ship, {"stage": stage, "crew": Vector2i(6, 6), "docking": false})
		rings.append([[fade] as Array[Dictionary], MOST_SYSTEMS])
		if fade.has("page"):
			rings.append([fade["page"]["entries"], 2])
	var miner: CapitalShip = CapitalShip.create(&"ea_mining_transport", Factions.EARTH_ALLIANCE, "T", Vector3.ZERO)
	for opens: bool in [false, true]:
		miner.poses.order_open(opens)
		rings.append([[CapitalPage.hold_entry(miner)] as Array[Dictionary], MOST_SYSTEMS])
	miner.free()
	for order: TurretOrders.Order in TurretOrders.NAMES:
		var ring: Array[Dictionary] = CapitalPage.turret_ring(ship, order, "EAS THEMISTOCLES BEAM EMITTERS")
		rings.append([ring, ring.size()])
	for ring: Array in rings:
		var room: float = RadialMenuView.label_room(SMALLEST, ring[1])
		for entry: Dictionary in ring[0]:
			_check_fits(font, str(entry["label"]), RadialMenuView.LABEL_PX * s, s, room)
			_check_fits(font, str(entry["sub"]), RadialMenuView.SUB_PX * s, s, room)
			_check_fits(font, str(entry.get("detail", "")), RadialMenuView.SUB_PX * s, s, SMALLEST.x * 0.5)


func _check_fits(font: Font, text: String, px: float, s: float, room: float) -> void:
	var fitted: Array = RadialMenuView.fit_lines(font, text, px, RadialMenuView.LEAST_PX * s, room)
	for line: String in fitted[0]:
		var width: float = font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fitted[1]).x
		assert_lte(width, room, "'%s' at %d px in %.0f px" % [line, fitted[1], room])
