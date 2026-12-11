class_name BoltRowsCase
extends GutTest
## The shared setup of the bolt row tests: a bare core that owns its bolts, a seeded random vector, and the settings and
## statics each test leaves as it found them. Friendly fire stays off, as it was when the parity recordings were made.

const DELTA: float = 1.0 / 60.0
const SETTINGS: Array[StringName] = [&"perf_threads", &"friendly_fire"]

var _saved: Dictionary = {}


func before_each() -> void:
	for key: StringName in SETTINGS:
		_saved[key] = Settings.get_value(key)
	Settings.set_value(&"friendly_fire", false)  # the parity recordings were made with it off; on is the default now
	Factions.reset()
	ContactScan.invalidate()


func after_each() -> void:
	for key: StringName in SETTINGS:
		if _saved[key] != null:
			Settings.set_value(key, _saved[key])
	Factions.reset()
	ContactScan.invalidate()


# A bare core that owns its bolts, synced at `tick` with no nodes.
func _core(tick: int = 100) -> Object:
	var core: Object = NativeLib.instantiate(SimCore.NATIVE_CLASS)
	core.sync_in(tick, DELTA)
	return core


func _random_vec(rng: RandomNumberGenerator, scale: float) -> Vector3:
	return Vector3(rng.randf_range(-scale, scale), rng.randf_range(-scale, scale), rng.randf_range(-scale, scale))
