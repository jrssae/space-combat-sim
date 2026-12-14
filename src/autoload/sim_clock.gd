extends Node
## SimClock autoload: the only gameplay clock (architecture §13, §14.3).
## 64-bit simulation time advanced by the physics delta (which already includes `Engine.time_scale`) times
## `warp`. Gameplay timers read `now()` or their own `delta`, never wall-clock time, so time warp can come later
## without hunting timers. `warp` is fixed at 1.0 in M1; time warp, a later milestone, replaces the setter with real warp.

signal warp_changed(warp: float)

var sim_time_s: float = 0.0
## Physics ticks since the last `reset`: what the native core's beats and seeded rolls count on (M10-T11 fix), so a scene plays
## the same whatever ran before its clock started; unlike `sim_time_s`, warp never makes it skip.
var ticks: int = 0
var warp: float = 1.0:
	set = set_warp


func _physics_process(delta: float) -> void:
	advance(delta)


func now() -> float:
	return sim_time_s


## Physics ticks in one second of sim time: the engine's tick rate over its time scale. A fast sim (a test's long flight)
## raises both together, so a tick stays 1/60 s of sim time, and a rate in hertz (a far ship's thinks) counts on this, not on
## the engine's ticks a real second.
func ticks_per_second() -> int:
	return maxi(1, roundi(float(Engine.physics_ticks_per_second) / maxf(Engine.time_scale, 0.001)))


## The sim time one physics tick covers, s: what a tick's `delta` is (the time scale in it), for code that has no `delta`
## to hand. Never `1 / physics_ticks_per_second`, which is a real second's share and wrong whenever the time scale is not 1.
func tick_s() -> float:
	return Engine.time_scale / float(Engine.physics_ticks_per_second)


func advance(delta: float) -> void:
	sim_time_s += delta * warp
	ticks += 1


func set_warp(value: float) -> void:
	if not is_equal_approx(value, 1.0):
		push_warning("SimClock: warp is fixed at 1.0 in M1 (requested %s)" % value)
		return
	if warp != value:
		warp = value
		warp_changed.emit(warp)


## Test and respawn helper; gameplay never rewinds time.
func reset(time_s: float = 0.0) -> void:
	sim_time_s = time_s
	ticks = 0
