extends TestSteps
## The ship line-up beside Babylon 5 (M10-T64): `ship_showcase` parks every finalized hull, one row per faction, held still
## (an idle brain on the brakes for ships, a holding helm for capitals), at peace with the player. Skips, saying why, when a
## hull's asset is not generated.

const SHOWCASE: String = "res://data/scenarios/ship_showcase.json"
## Seconds the line-up is watched, as sim time at a raised step rate.
const WATCH_S: float = 60.0
const SPEED_UP: float = 4.0
## Most a held hull may stray, m. A capital's rotor turns about its own pivot, so the hull origin must not move at all.
const HELD_M: float = 0.5
## Clear space kept round the Asimov's box for a neighbour or a buoy, m: covers its box sitting up to 32 m off its origin and
## a small craft's own half length.
const ASIMOV_CLEAR_M: float = 100.0
## How far from every hull a `goto` to a buoy leaves the player, m.
const GOTO_CLEAR_M: float = 30.0

var _rate_backup: int = 60
var _scale_backup: float = 1.0


func before_each() -> void:
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	get_tree().paused = false


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup


func _skipped() -> bool:
	for type: StringName in ShipCatalog.data().finalized_ids():
		var dir: String = "res://assets/generated/%s/manifest.json" % ShipCatalog.entry_text(type, "asset")
		if not FileAccess.file_exists(dir):
			pending("%s is not generated (scripts/gen_assets.sh)" % type)
			return true
	return false


func _line_up() -> Main:
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SHOWCASE
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(3)
	return main


# Where every held body stands in universe terms (a rebase moves the scene, not the line-up), by node. A ship stands at its
# centre of mass: one that turns on the spot swings its origin round it without straying.
func _stands(main: Main) -> Dictionary:
	var out: Dictionary = {}
	for c: Combatant in main.scenario_ships:
		out[c.ship] = main.world.to_universe(c.ship.to_global(c.ship.center_of_mass))
	for cap: CapitalBody in main.scenario_capitals:
		out[cap] = main.world.to_universe(cap.global_position)
	return out


func test_the_catalogue_flags_what_the_line_up_must_hold() -> void:
	var finalized: Array[StringName] = ShipCatalog.data().finalized_ids()
	for type: StringName in [&"ea_omega", &"ea_nova", &"ea_hyperion", &"ea_asimov", &"ea_mining_transport", &"raider_strike_carrier", &"saturn_3_freighter", &"ea_panama"]:
		assert_has(finalized, type, "%s is finalized" % type)
	assert_does_not_have(finalized, &"capital_test_cruiser", "the test cruiser is not a finished hull")


func test_every_finalized_hull_is_in_the_line_up() -> void:
	if _skipped():
		return
	var main: Main = await _line_up()
	var present: Dictionary = {}
	for c: Combatant in main.scenario_ships:
		present[main.ships.type_of(c)] = true
	for cap: CapitalBody in main.scenario_capitals:
		present[cap.get_meta(&"line_up_type")] = true
	for type: StringName in ShipCatalog.data().finalized_ids():
		assert_true(present.has(type), "%s is parked in the line-up (add it to data/scenarios/ship_showcase.json)" % type)


func test_the_big_hulls_never_overlap_and_each_ship_has_a_name() -> void:
	if _skipped():
		return
	var main: Main = await _line_up()
	var caps: Array[CapitalBody] = main.scenario_capitals
	assert_gte(caps.size(), 5, "the carrier, Asimov, Omega, Nova and Hyperion")
	for i: int in caps.size():
		assert_false(caps[i].targetable.display_name.is_empty(), "%s has a contact name" % caps[i].get_meta(&"line_up_type"))
		for j: int in range(i + 1, caps.size()):
			# Their boxes must not meet, in one row or across two.
			var box: AABB = caps[i].global_transform * (caps[i] as CapitalShip).outline()
			assert_false(box.intersects(caps[j].global_transform * (caps[j] as CapitalShip).outline()), "%s and %s do not overlap" % [
					caps[i].get_meta(&"line_up_type"), caps[j].get_meta(&"line_up_type")])
	for c: Combatant in main.scenario_ships:
		assert_false(c.display_name.is_empty(), "%s has a contact name" % main.ships.type_of(c))
		assert_false(c.targetable == null, "%s can be targeted by name" % c.display_name)


func test_the_asimov_parks_clear_of_its_row_as_a_civilian() -> void:
	if _skipped():
		return
	var main: Main = await _line_up()
	var liner: CapitalShip = null
	for cap: CapitalBody in main.scenario_capitals:
		if cap.get_meta(&"line_up_type") == &"ea_asimov":
			liner = cap as CapitalShip
	assert_not_null(liner, "the Asimov is parked")
	if liner == null:
		return
	assert_true(liner.civilian, "a civilian liner (Q122): no wings, no orders")
	assert_true(liner.hangar == null or liner.hangar.stock.is_empty(), "it carries no craft to launch")
	var reach: Vector3 = liner.half_extents() + Vector3.ONE * ASIMOV_CLEAR_M
	var around: Array[Node3D] = []
	for c: Combatant in main.scenario_ships:
		around.append(c.ship)
	for buoy: NavBuoy in main.buoys:
		around.append(buoy)
	for cap: CapitalBody in main.scenario_capitals:
		if cap != liner:
			around.append(cap)
	for node: Node3D in around:
		var at: Vector3 = liner.to_local(node.global_position)
		var inside: bool = absf(at.x) < reach.x and absf(at.y) < reach.y and absf(at.z) < reach.z
		assert_false(inside, "%s stands clear of the Asimov (%.0f m along it)" % [node.name, at.z])


## The console's `goto` stands the player off a buoy, along the row: no buoy may bring them into a hull.
func test_goto_at_every_buoy_ends_clear_of_every_hull() -> void:
	if _skipped():
		return
	var main: Main = await _line_up()
	var goto_point := main.find_child("NavGoto", true, false) as NavGoto
	assert_gt(main.buoys.size(), 10, "a buoy for each faction")
	for buoy: NavBuoy in main.buoys:
		assert_eq(goto_point.go(buoy.display_name), "", buoy.display_name)
		var player: Vector3 = main.ship.global_position
		for cap: CapitalBody in main.scenario_capitals:
			var box: AABB = (cap as CapitalShip).outline()
			_assert_clear(cap, box, player, "%s from the %s" % [buoy.display_name, cap.get_meta(&"line_up_type")])
		for c: Combatant in main.scenario_ships:
			var size: Vector3 = FleetData.size_of(main.ships.type_of(c))
			_assert_clear(c.ship, AABB(-0.5 * size, size), player, "%s from %s" % [buoy.display_name, c.display_name])


func _assert_clear(hull: Node3D, box: AABB, player: Vector3, what: String) -> void:
	var at: Vector3 = hull.to_local(player)
	assert_gt(at.distance_to(at.clamp(box.position, box.end)), GOTO_CLEAR_M, what)


# The line-up's peace is the scenario's: once its scene is gone, the next world (a test's or a game's) has the file's
# relations again.
func test_the_line_up_peace_ends_with_its_scene() -> void:
	if _skipped():
		return
	var main: Main = await _line_up()
	assert_false(Factions.is_hostile(Factions.RAIDERS, Factions.EARTH_ALLIANCE), "at peace while the line-up runs")
	main.free()
	assert_true(Factions.is_hostile(Factions.RAIDERS, Factions.EARTH_ALLIANCE), "hostile again once it is gone")


## A hull turns to a hostile one it sees, so nobody parked here may have an enemy in the line-up, and each hull's own nose (its
## cockpit's way out, against its engines) still points ahead after the player has been among them.
func test_every_nose_points_ahead_and_stays_so_with_the_player_near() -> void:
	if _skipped():
		return
	var main: Main = await _line_up()
	var types: Dictionary = {}
	var factions: Dictionary = {}
	for c: Combatant in main.scenario_ships:
		types[c.ship] = main.ships.type_of(c)
	for cap: CapitalBody in main.scenario_capitals:
		types[cap] = cap.get_meta(&"line_up_type")
	for type: StringName in types.values():
		factions[StringName(ShipCatalog.entry_text(type, "faction"))] = true
	for a: StringName in factions:
		for b: StringName in factions:
			assert_false(Factions.is_hostile(a, b), "%s and %s are at peace in the line-up" % [a, b])
	var goto_point := main.find_child("NavGoto", true, false) as NavGoto
	for beacon: String in ["CENTAURI CIVILIAN", "RAIDERS MILITARY", "VREE MILITARY", "STATIONS"]:
		assert_eq(goto_point.go(beacon), "", beacon)
		await _ticks(240)
		for hull: Node3D in types:
			var file: String = "res://assets/generated/%s/hardpoints.json" % ShipCatalog.entry_text(types[hull], "asset")
			var points: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
			var way: Array = (points["cockpit_camera"] as Dictionary)["forward"]
			var nose: Vector3 = hull.global_basis * Vector3(way[0], way[1], way[2])
			assert_gt(nose.dot(Vector3.FORWARD), 0.999, "%s's nose ahead, the player at %s" % [types[hull], beacon])
			for pod: Dictionary in points.get("pods", []):
				var exhaust: Array = (pod.get("main", {}) as Dictionary).get("exhaust", [0, 0, 1])
				assert_lt(nose.dot(hull.global_basis * Vector3(exhaust[0], exhaust[1], exhaust[2])), 0.1, "%s's engine behind its nose" % types[hull])


func test_the_line_up_holds_still_and_nothing_fires_for_a_minute() -> void:
	if _skipped():
		return
	var main: Main = await _line_up()
	var hits: Array[String] = []
	for node: Node in get_tree().get_nodes_in_group("damageable"):
		var damageable := node as Damageable
		if damageable != null:
			damageable.hit_taken.connect(func(_info: HitInfo) -> void: hits.append(str(node.get_path())))
	var before: Dictionary = _stands(main)
	assert_gt(before.size(), 20, "the whole line-up is in play")
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < WATCH_S:
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	var after: Dictionary = _stands(main)
	var worst: float = 0.0
	for node: Node in before:
		var a: UniversePos = before[node]
		var b: UniversePos = after[node]
		var moved: float = Vector3(b.x - a.x, b.y - a.y, b.z - a.z).length()
		worst = maxf(worst, moved)
		assert_lt(moved, HELD_M, "%s stays where it was parked (%.2f m)" % [node.name, moved])
	for cap: CapitalBody in main.scenario_capitals:
		var ship := cap as CapitalShip
		if ship != null and ship.hangar != null:
			assert_eq(ship.hangar.sent, 0, "%s launches nothing" % cap.get_meta(&"line_up_type"))
	gut.p("line-up of %d hulls: the worst drift in %.0f s is %.3f m, %d hits" % [before.size(), WATCH_S, worst, hits.size()])
	assert_true(hits.is_empty(), "nothing fires in the line-up: %s" % [hits])


## The stations' level above Babylon 5: the beacon that names it takes a `goto`, the rings turn there as anywhere, and no gun of
## theirs has a side to fire at.
func test_the_stations_level_is_a_goto_away_and_its_rings_turn() -> void:
	if _skipped():
		return
	for type: String in ["narn_jadul", "io_transfer_station", "ea_asteroid_base"]:
		if not FileAccess.file_exists("res://assets/generated/%s/manifest.json" % type):
			pending("%s is not generated (scripts/gen_assets.sh)" % type)
			return
	var main: Main = await _line_up()
	var goto_point := main.find_child("NavGoto", true, false) as NavGoto
	assert_eq(goto_point.go("STATIONS"), "", "the beacon names the level")
	_assert_looks_along_the_line(main)
	var level: Array[CapitalShip] = []
	for cap: CapitalBody in main.scenario_capitals:
		if ShipCatalog.entry_text(cap.get_meta(&"line_up_type"), "role") in ["station", "platform"]:
			level.append(cap as CapitalShip)
	assert_eq(level.size(), 9, "six stations and three platforms")
	var angles: Dictionary = {}
	for hull: CapitalShip in level:
		for rotor: CapitalRotor in hull.rotors:
			if rotor.spin_rad_s != 0.0:  # a gun's housing waits for its target, and the asteroid's rock stands still
				angles[rotor] = rotor.angle
	assert_eq(angles.size(), 2, "the ring at Io and the blockade platform's ring of guns")
	await _ticks(60)
	for rotor: CapitalRotor in angles:
		assert_ne(rotor.angle, float(angles[rotor]), "%s of %s turns" % [rotor.name, rotor.get_parent().name])
	assert_eq(goto_point.go("STATIONS"), "", "again, the beacon turned meanwhile")
	_assert_looks_along_the_line(main)
	for hull: CapitalShip in level:
		var mooring := hull.get_node_or_null(NodePath(Mooring.NODE_NAME)) as Mooring
		if mooring != null:
			assert_true(mooring.free_sides().is_empty(), "%s's guns are held" % hull.targetable.display_name)


# A beacon turns on its mast; the player still ends ahead of it, the line of ships behind it in view.
func _assert_looks_along_the_line(main: Main) -> void:
	assert_gt((-main.ship.global_basis.z).dot(Vector3.BACK), 0.999, "facing down the line, whatever the beacon has turned")
