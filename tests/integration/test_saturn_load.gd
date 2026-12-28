extends TierHandoverCase
## A Saturn's spec is the ship fully loaded; every box or tank off its hull makes it lighter by that box's weight (`CargoWeights`),
## and its pilot, assist and the far tier plan with what is left. Real pooled ships; the cargo pods' own work is
## `test_freighter_cargo.gd`'s.

const START: Vector3 = Vector3(-3000.0, 0.0, 6000.0)
## Tonnes full and empty.
const TONNES: Dictionary = {
	&"saturn_3_freighter": [10165, 2635], &"saturn_4_transport": [14092, 4052], &"saturn_4_tanker": [21020, 9020],
	&"saturn_8_transport": [25560, 5480], &"saturn_8_tanker": [40320, 16320],
}


class ThrustAhead extends PilotBrain:
	func think(_p: Perception, _dt: float) -> PilotCommand:
		var cmd := PilotCommand.new()
		cmd.flight.main_left = 0.4
		cmd.flight.main_right = 0.4
		return cmd


func _saturn(type: StringName, brain: PilotBrain = null) -> Combatant:
	if not Hardpoints.load_file(ShipCatalog.spec_for(type).hardpoints_path()).valid:
		pending("%s is not generated (scripts/gen_assets.sh)" % type)
		return null
	if pool.free_count(type) == 0:
		pool.prepare(type, 1)
	return pool.acquire("SATURN", world.to_universe(START), Basis.IDENTITY, Vector3.ZERO, brain if brain != null else IdleBrain.new(), type)


func test_every_box_off_a_saturn_takes_its_weight_with_it() -> void:
	for type: StringName in TONNES:
		var c: Combatant = _saturn(type)
		if c == null:
			return
		var ship: Ship = c.ship
		var held: ShipCapability = ship.capability()
		var full_accel: float = held.a_main
		var all: PackedStringArray = FreighterCargo.cargo_names(ship)
		assert_same(ship.flown_spec(), ship.spec, "%s sets out full: its spec itself" % type)
		assert_almost_eq(ship.mass / 1000.0, float(TONNES[type][0]), 1.0, "%s full" % type)
		var last_inertia: Vector3 = ship.inertia
		for on: int in range(all.size() - 1, -1, -1):
			StationCall.record_blocks(ship, all.slice(0, on))
			StationCall.show(ship)
			var missing: int = all.size() - on
			assert_almost_eq(ship.mass, ship.spec.mass - missing * CargoWeights.box_kg(type), 2.0, "%s with %d boxes" % [type, on])
			assert_eq(ship.flown_spec().mass, ship.mass, "flown by what it weighs")
			assert_almost_eq(held.a_main, full_accel * ship.spec.mass / ship.mass, 0.001, "and planned for by it")
			for axis: int in 3:
				assert_true(ship.inertia[axis] <= last_inertia[axis] and ship.inertia[axis] >= ship.spec.inertia[axis] * ship.mass \
						/ ship.spec.mass * 0.999, "%s, %d boxes: axis %d turns easier, but not like a feather" % [type, on, axis])
			last_inertia = ship.inertia
		assert_almost_eq(ship.mass / 1000.0, float(TONNES[type][1]), 1.0, "%s empty" % type)
		StationCall.set_loaded(ship, true)
		assert_same(ship.flown_spec(), ship.spec, "%s loaded again: as built" % type)
		StationCall.set_loaded(ship, false)
		pool.release(c)
		var again: Combatant = _saturn(type)
		assert_same(again, c, "the same ship from the pool")
		assert_almost_eq(again.ship.mass, ship.spec.mass, 1.0, "handed out again full")
		pool.release(again)


func test_a_freighter_come_to_load_weighs_what_one_that_unloaded_does() -> void:
	var c: Combatant = _saturn(&"saturn_4_transport")
	if c == null:
		return
	StationCall.set_loaded(c.ship, false)
	var empty_kg: float = c.ship.mass
	StationCall.set_loaded(c.ship, true)
	var cargo: FreighterCargo = FreighterCargo.attach(c.ship, false)
	assert_eq(c.ship.mass, empty_kg)
	assert_lt(empty_kg, c.ship.spec.mass)
	cargo.restore()
	assert_eq(c.ship.mass, c.ship.spec.mass, "the hull whole again")


func test_a_saturn_far_away_flies_by_the_load_it_has_there() -> void:
	tier.set_physics_process(false)
	var type := &"saturn_4_tanker"
	var c: Combatant = _saturn(type, ThrustAhead.new())
	if c == null:
		return
	c.ship.reset_to(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -14000.0)))
	await _ticks(6)
	var id: int = c.ship.get_instance_id()
	assert_true(tier.demote_body(id), "parked")
	var gained: PackedFloat64Array = []
	for loaded: bool in [true, false]:
		StationCall.set_loaded(c.ship, loaded)
		await _ticks(6)
		var before: Vector3 = sim.core.tier_state(id)["velocity"]
		await _ticks(60)
		gained.append(((sim.core.tier_state(id)["velocity"] as Vector3) - before).length())
	assert_almost_eq(gained[1] / gained[0], 21020.0 / 9020.0, 0.03, "lighter by its tanks")


func test_every_cargo_vessel_has_its_boxes_weight() -> void:
	for type: StringName in ShipCatalog.types():
		if StationCall.is_cargo_vessel(type):
			assert_gt(CargoWeights.box_kg(type), 0.0, String(type))
	var pod: Dictionary = MeshAssets.read_manifest("brakiri_bokmai").get("pod", {})
	if not pod.is_empty():
		assert_eq(CargoWeights.box_kg(&"brakiri_bokmai"), float(pod["mass_kg"]), "the Bokmai's pod as its model has it")
