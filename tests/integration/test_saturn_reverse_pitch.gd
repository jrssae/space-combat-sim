extends GutTest
## A Saturn reversing on its lower drums' caps (Q131): the caps sit below the thrust line, so the reverse thrust pitches the
## ship. With the assist on, the pitch thrusters (RCS) hold the nose level and their ports show it; with it off, the nose
## drops (the maintainer, 2026-12-04: off-centre thrust tips the ship, the assist answers it as a pilot would).

const SECONDS: float = 10.0
const LEVEL_TOLERANCE_DEG: float = 0.1
const ASSIST_OFF_MIN_DEG: float = 2.0


## Holds both bumpers for `SECONDS`; returns the nose's final pitch (degrees, up positive), the strongest RCS pitch
## level asked, and the strongest glow on a port tagged to pitch the nose up.
func _reverse(type: StringName, assist: bool) -> Dictionary:
	var world := WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	var spec: ShipSpec = ShipCatalog.spec_for(type)
	var ship: Ship = Ship.create(spec, world)
	world.spawn(ship, world.to_universe(Vector3.ZERO), Basis.IDENTITY)
	assert_true(ship.get_layout().valid, "%s has a thruster layout (run scripts/gen_assets.sh)" % type)
	await get_tree().physics_frame
	ship.assist_on = assist
	var cmd := FlightCommand.new()
	cmd.retro_left = 1.0
	cmd.retro_right = 1.0
	ship.set_flight_command(cmd)
	var pitch_level: float = 0.0
	var pitch_up_glow: float = 0.0
	var layout: ThrusterLayout = ship.get_layout()
	for i: int in roundi(SECONDS * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		var out: FlightOutput = ship.get_flight_output()
		pitch_level = maxf(pitch_level, absf(out.rcs_torque_level.x))
		var glow: PackedFloat64Array = ThrusterGlowLevels.targets(layout, out)
		for k: int in layout.rcs_nozzles.size():
			if (layout.rcs_nozzles[k]["tags"] as PackedStringArray).has("pitch_up"):
				pitch_up_glow = maxf(pitch_up_glow, glow[layout.nozzle_count() + k])
	var forward: Vector3 = ship.forward()
	return {"pitch": rad_to_deg(asin(clampf(forward.y, -1.0, 1.0))), "level": pitch_level, "glow": pitch_up_glow}


## One ship a test: the core serves one world per tree.
func _holds_level(type: StringName) -> void:
	var r: Dictionary = await _reverse(type, true)
	gut.p("%s, assist on: pitch %.4f deg after %.0f s, RCS pitch level %.3f, pitch-up glow %.3f" % [type, r.pitch, SECONDS, r.level, r.glow])
	assert_lt(absf(r.pitch), LEVEL_TOLERANCE_DEG, "%s holds the nose" % type)
	assert_gt(r.level, 0.0, "%s holds it with its pitch thrusters" % type)
	assert_lt(r.level, 1.0, "%s's pitch thrusters have authority to spare" % type)
	assert_gt(r.glow, 0.0, "%s's pitch-up ports fire" % type)


func _drops_nose(type: StringName) -> void:
	var r: Dictionary = await _reverse(type, false)
	gut.p("%s, assist off: pitch %.4f deg after %.0f s" % [type, r.pitch, SECONDS])
	assert_lt(r.pitch, -ASSIST_OFF_MIN_DEG, "%s's caps sit below the thrust line, so the nose drops" % type)


func test_a_saturn_4_with_the_assist_on_holds_its_nose_level() -> void:
	await _holds_level(&"saturn_4_transport")


func test_a_saturn_3_with_the_assist_on_holds_its_nose_level() -> void:
	await _holds_level(&"saturn_3_freighter")


func test_a_saturn_4_with_the_assist_off_drops_its_nose() -> void:
	await _drops_nose(&"saturn_4_transport")


func test_a_saturn_3_with_the_assist_off_drops_its_nose() -> void:
	await _drops_nose(&"saturn_3_freighter")
