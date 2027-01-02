class_name RepairAutopilotCase
extends RepairsCase
## Test fixture: the player's capital ship near her repair berth, and the autopilot that takes her in (`RepairAutopilot`).

const NOT_BUILT: String = "the babylon5_station_ref asset is not generated"

## The least room to the station and to other big ships on the way in, m, and the farthest from the berth.
var least_m: float = INF
var farthest_m: float = 0.0
var _seen: int = 0


func _autopilot() -> RepairAutopilot:
	return repairs.autopilot


func _source() -> FakeInputSource:
	return main.input_source as FakeInputSource


func _hold_x(keyboard: bool = false) -> void:
	_source().hold(InputAdapter.AUTOTRACK, 1.0, keyboard)
	await _ticks(ceili((AutopilotAbort.hold_s() + 0.1) * Engine.physics_ticks_per_second))
	_source().release(InputAdapter.AUTOTRACK)
	await _ticks(2)


# The ship `off` from her berth and at `velocity`, both in the station's frame, her bow turned `yaw` from the station's.
func _put(off: Vector3, velocity: Vector3 = Vector3.ZERO, yaw: float = 0.0) -> void:
	var s: Station = main.far_props.station
	(main.ship as FlownCapital).reset_to(Transform3D(s.global_basis * Basis(Vector3.UP, yaw), s.global_transform * (repairs.berth + off)))
	main.ship.linear_velocity = main.world.rest_velocity() + s.global_basis * velocity
	await _ticks(3)


# Engaged from there, she comes to rest at the berth with nothing touched, and the repairs begin.
func _comes_in(off: Vector3, velocity: Vector3, yaw: float = 0.0, limit_s: float = 150.0) -> void:
	var what: String = "%s from %s at %s" % [cap.type_id, off, velocity]
	if not repairs.is_on():
		assert_eq(repairs.ask(), &"repairs_come", what)
	await _put(off, velocity, yaw)
	assert_eq(_autopilot().take_hold(), "", what)
	var hull: float = cap.damageable.hull.hp
	least_m = INF
	farthest_m = 0.0
	var t0: float = SimClock.now()
	await _fly(limit_s, func() -> bool: return _working() or not _autopilot().flies(), _watch_way)
	assert_true(_working(), "%s: %s, %.0f m left" % [what, repairs.ended, repairs.distance_m()])
	assert_gt(least_m, 0.0, "%s: clear of everything" % what)
	assert_eq(cap.damageable.hull.hp, hull, "%s: unhurt" % what)
	gut.p("%s: %.0f s, %.0f m room, %.0f m off at most, %.0f m from the middle" % [what, SimClock.now() - t0, least_m, farthest_m, repairs.distance_m()])


func _watch_way() -> void:
	farthest_m = maxf(farthest_m, repairs.distance_m())
	_seen += 1
	if _seen % 12 != 0 or not is_instance_valid(cap):
		return
	var way: RepairWay = RepairWay.of(cap, main.far_props.station)
	way.look(main.world.rest_velocity())
	least_m = minf(least_m, way.room(cap.global_position, -cap.global_basis.z))


func _speed() -> float:
	return (cap.linear_velocity - main.world.rest_velocity()).length()
