extends GutTest
## Every plume the player's ship draws stands at its nozzle on the hull, in every frame: by hand, under the braking assist, turning,
## strafing, across the World's rebases, in the chase and the cockpit view. The pose compared is the one the engine hands to the
## renderer: a mesh is drawn on its parent's pose as the frame ends, so the parent must be drawn on the hull's.

## How far a plume's root may stand from the hull's nozzle, m, and its axis from the nozzle's.
const OFF_M: float = 0.02
const AXIS_DOT: float = 0.9999
## The core disc stands this far out of the nozzle at most, m.
const CORE_OUT_M: float = 0.06
const PULSE_FRAMES: int = 10

var main: Main
var source: FakeInputSource
var watch: PlumeWatch


## Looks at the plumes last in every frame, after the plumes' pass.
class PlumeWatch extends Node:
	var ship: Node3D = null
	var visuals: ThrusterVisuals = null
	var worst_m: float = 0.0
	var worst: String = ""
	var least_dot: float = 1.0
	var seen: Dictionary[int, int] = {}
	var light_off_m: float = 0.0

	func _init() -> void:
		process_priority = 100000

	func _process(_delta: float) -> void:
		if ship == null or visuals == null:
			return
		var hull: Transform3D = ship.get_global_transform_interpolated()
		for i: int in visuals.glow_count():
			if not visuals.glow_shown(i):
				continue
			seen[i] = int(seen.get(i, 0)) + 1
			var nozzle: Transform3D = hull * _nozzle(i)
			for mesh: MeshInstance3D in [visuals.cone(i), visuals.core(i)]:
				var drawn: Transform3D = mesh.get_parent_node_3d().get_global_transform_interpolated() * mesh.transform
				var off: Vector3 = drawn.origin - nozzle.origin
				var out: float = off.dot(nozzle.basis.y)
				var at: float = off.length() if mesh == visuals.cone(i) else (off - nozzle.basis.y * clampf(out, 0.0, CORE_OUT_M)).length()
				if at > worst_m:
					worst_m = at
					worst = "%s, frame %d" % [visuals.glow(i).name, Engine.get_process_frames()]
			least_dot = minf(least_dot, visuals.cone(i).get_parent_node_3d().get_global_transform_interpolated().basis.y.normalized()
					.dot(nozzle.basis.y))
			var light: LightEmitter = visuals.nozzle_light(i)
			if light != null and light.follow():
				light_off_m = maxf(light_off_m, light.position.distance_to(nozzle * Vector3(0.0, EmitterCurves.NOZZLE_OFFSET_M, 0.0)))

	# The nozzle on the hull, +Y along its exhaust, from the hull's own data.
	func _nozzle(index: int) -> Transform3D:
		var layout: ThrusterLayout = (ship as Ship).get_layout()
		if index < layout.nozzle_count():
			return Transform3D(PlumeMeshes.plume_basis(layout.nozzle_exhausts[index]), layout.nozzle_positions[index])
		var port: Dictionary = layout.rcs_nozzles[index - layout.nozzle_count()]
		return Transform3D(PlumeMeshes.plume_basis(port["exhaust"]), port["position"])


func before_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = true
	ContactScan.invalidate()
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.waves_auto_start = false
	add_child_autofree(main)
	watch = PlumeWatch.new()
	add_child_autofree(watch)
	await _frames(3)
	watch.ship = main.ship
	watch.visuals = main.thrusters
	main.ship.linear_velocity = main.ship.global_transform.basis * Vector3(12.0, -4.0, -90.0)


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
		await get_tree().process_frame


# Presses `actions` in short pulses with rests between them, as the assist and a careful pilot do.
func _pulses(actions: Array[StringName], count: int = 4) -> void:
	for pulse: int in count:
		for action: StringName in actions:
			source.hold(action)
		await _frames(PULSE_FRAMES)
		source.release_all()
		await _frames(PULSE_FRAMES * 5)


func _assert_clean(what: String) -> void:
	assert_gt(watch.seen.size(), 0, "%s: plumes were drawn" % what)
	assert_lt(watch.worst_m, OFF_M, "%s: every plume at its nozzle (worst: %s)" % [what, watch.worst])
	assert_gt(watch.least_dot, AXIS_DOT, "%s: along its exhaust" % what)
	assert_lt(watch.light_off_m, OFF_M, "%s: its light with it" % what)


func _retro_plumes_seen() -> int:
	var layout: ThrusterLayout = main.ship.get_layout()
	var n: int = 0
	for i: int in layout.nozzle_count():
		n += 1 if not ThrusterLayout.is_main_group(layout.nozzle_groups[i]) and watch.seen.has(i) else 0
	return n


# --- by hand and by the assist ----------------------------------------------------------------------------------------


func test_retros_pulsed_by_hand() -> void:
	await _pulses([&"retro_left", &"retro_right"])
	_assert_clean("the retros by hand")
	assert_eq(_retro_plumes_seen(), 4, "every retro fired")


func test_the_braking_assist_while_turning() -> void:
	for pulse: int in 4:
		source.hold(&"brake")
		source.hold(&"yaw_right", 0.8)
		source.hold(&"strafe_up", 0.6)
		await _frames(PULSE_FRAMES)
		source.release(&"brake")
		await _frames(PULSE_FRAMES)
		source.release_all()
		await _frames(PULSE_FRAMES * 4)
	_assert_clean("the assist's braking")
	assert_gt(watch.seen.size(), 4, "with the attitude jets")


func test_mains_and_strafing() -> void:
	await _pulses([&"main_left", &"strafe_left", &"pitch_up"])
	await _pulses([&"main_right", &"strafe_down", &"roll_right"])
	_assert_clean("a main, a strafe and a turn")


# --- the World moving under it ----------------------------------------------------------------------------------------


func test_across_rebases_of_the_world() -> void:
	for pulse: int in 3:
		await _pulses([&"retro_left", &"retro_right"], 1)
		main.world.rebase(main.ship.position)
		await _pulses([&"retro_left"], 1)
		main.world.boost(main.ship.linear_velocity)
		await _pulses([&"retro_right"], 1)
	_assert_clean("across rebases")


func test_a_rebase_while_they_burn() -> void:
	source.hold(&"retro_left")
	source.hold(&"retro_right")
	for i: int in 4:
		await _frames(5)
		main.world.rebase(main.ship.position)
	source.release_all()
	await _frames(PULSE_FRAMES)
	_assert_clean("a rebase in the burn")


# --- the views ----------------------------------------------------------------------------------------------------------


func test_in_both_views() -> void:
	for view: String in ["cockpit", "chase", "cockpit"]:
		DebugConsole.registry.execute("camera " + view)
		await _pulses([&"retro_left", &"retro_right", &"yaw_left"], 2)
	_assert_clean("cockpit and chase")
