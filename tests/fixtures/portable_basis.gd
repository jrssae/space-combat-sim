class_name PortableBasis
extends RefCounted
## Test fixture (M9-T05): `Basis.from_euler` (and `Basis(axis, angle)`, M9-T20) with Linux's bits on every platform, for the
## parity tests whose seeded inputs are turned bases (`test_ram_sweep_cull`, `test_body_registry`, `test_sim_core`'s crowds,
## `test_capital_helm_parity`). The engine takes the 32-bit sine and cosine from the host's libm, whose last bits differ
## between glibc and Windows' runtime. Here they are the 64-bit `sin` and `cos` rounded to 32 bits (alike on any libm accurate
## to an ULP), except for the angles where glibc's 32-bit value is an ULP off that: those are stored
## (`tests/fixtures/parity/engine_trig.json`, one case per test file). The rest is the engine's own `Basis` products in its
## order (`Basis::set_euler`, YXZ; `Basis::set_axis_angle`), which need no libm.
##
## On Linux the engine's basis is returned, so the recordings see exactly what they were taken with, and each portable basis
## is compared with it (`mismatches`); a test calls `begin` first and `finish` last. In the Windows mode the portable basis is
## returned. A recording run (`SCS_RECORD_FIXTURES=1`) stores the angles it met that need an entry.

const FIXTURE: String = "engine_trig"

## Portable bases that differed from the engine's since `begin` (Linux only).
static var mismatches: int = 0

static var _table: Dictionary = {}  # an angle's 32-bit hex -> "sine cosine" (32-bit hex) as glibc gives them
static var _loaded: bool = false
static var _learned: Dictionary = {}  # entries this run found missing


## Starts a test's count of mismatches and its entries to record.
static func begin() -> void:
	mismatches = 0
	_learned.clear()


## Writes the entries this test met as case `case` when recording; otherwise the mismatches since `begin` plus the angles
## that needed an entry the table lacks (M9-T21: on Linux those still pass, but Windows would turn them with other bits).
## 0 off Linux.
static func finish(case: String) -> int:
	if ParityFixture.recording():
		var keys: Array = _learned.keys()
		keys.sort()
		var entries: Dictionary = {}
		for key: Variant in keys:
			entries[key] = _learned[key]
		ParityFixture.record(FIXTURE, case, entries)
		_loaded = false
		return mismatches
	var count: int = mismatches + missing()
	# A later test that forgets `begin` must not inherit this one's count.
	mismatches = 0
	_learned.clear()
	return count


## The angles met since `begin` that needed an entry the table lacks (M9-T21; Linux only, outside a recording).
static func missing() -> int:
	return _learned.size()


## `Basis.from_euler(euler)` (YXZ, the default order), Linux's bits everywhere (see the header).
static func from_euler(euler: Vector3) -> Basis:
	var x: Vector2 = _sin_cos(euler.x)
	var y: Vector2 = _sin_cos(euler.y)
	var z: Vector2 = _sin_cos(euler.z)
	var x_turn := Basis(Vector3(1.0, 0.0, 0.0), Vector3(0.0, x.y, x.x), Vector3(0.0, -x.x, x.y))
	var y_turn := Basis(Vector3(y.y, 0.0, -y.x), Vector3(0.0, 1.0, 0.0), Vector3(y.x, 0.0, y.y))
	var z_turn := Basis(Vector3(z.y, z.x, 0.0), Vector3(-z.x, z.y, 0.0), Vector3(0.0, 0.0, 1.0))
	var portable: Basis = y_turn * x_turn * z_turn
	if not ParityFixture.exact():
		return portable
	var engine: Basis = Basis.from_euler(euler)
	if portable != engine:
		mismatches += 1
	return engine


## `Basis(axis, angle)` (axis normalized), Linux's bits everywhere (M9-T20, `test_capital_helm_parity`). The engine's
## `Basis::set_axis_angle` in its own 32-bit steps: each product and sum is rounded to 32 bits, which a 64-bit step followed by
## that rounding gives exactly.
static func from_axis_angle(axis: Vector3, angle: float) -> Basis:
	var turn: Vector2 = _sin_cos(_f32(angle))
	var sine: float = turn.x
	var cosine: float = turn.y
	var sq := Vector3(_f32(axis.x * axis.x), _f32(axis.y * axis.y), _f32(axis.z * axis.z))
	var t: float = _f32(1.0 - cosine)
	var diagonal := Vector3(_f32(sq.x + _f32(cosine * _f32(1.0 - sq.x))), _f32(sq.y + _f32(cosine * _f32(1.0 - sq.y))),
			_f32(sq.z + _f32(cosine * _f32(1.0 - sq.z))))
	var xy: float = _f32(_f32(axis.x * axis.y) * t)
	var xz: float = _f32(_f32(axis.x * axis.z) * t)
	var yz: float = _f32(_f32(axis.y * axis.z) * t)
	var zs: float = _f32(axis.z * sine)
	var ys: float = _f32(axis.y * sine)
	var xs: float = _f32(axis.x * sine)
	# Columns of the engine's rows: [0][1] = xy - zs, [1][0] = xy + zs, [0][2] = xz + ys, [2][0] = xz - ys, [1][2] = yz - xs,
	# [2][1] = yz + xs.
	var portable := Basis(Vector3(diagonal.x, xy + zs, xz - ys), Vector3(xy - zs, diagonal.y, yz + xs),
			Vector3(xz + ys, yz - xs, diagonal.z))
	if not ParityFixture.exact():
		return portable
	var engine := Basis(axis, angle)
	if portable != engine:
		mismatches += 1
	return engine


# The 32-bit sine and cosine of a 32-bit angle as glibc gives them (a `Vector2` holds them at that width).
static func _sin_cos(angle: float) -> Vector2:
	var key: String = _hex(angle)
	var stored: Variant = null if ParityFixture.recording() else _entries().get(key)  # a recording learns every entry again
	if stored != null:
		return Vector2(_from_hex(String(stored).left(8)), _from_hex(String(stored).right(8)))
	var rounded := Vector2(sin(angle), cos(angle))
	if ParityFixture.exact():
		var engine: Basis = Basis.from_euler(Vector3(angle, 0.0, 0.0))  # its x turn alone: (0, cos, sin) in the y column
		if engine.y.z != rounded.x or engine.y.y != rounded.y:
			_learned[key] = "%s %s" % [_hex(engine.y.z), _hex(engine.y.y)]
			return Vector2(engine.y.z, engine.y.y)
	return rounded


static func _entries() -> Dictionary:
	if not _loaded:
		_table.clear()
		var path: String = ParityFixture.DIR + FIXTURE + ".json"
		if FileAccess.file_exists(path):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if data is Dictionary:
				for case: Variant in (data as Dictionary).values():
					_table.merge(case as Dictionary)
		_loaded = true
	return _table


# `value` rounded to 32 bits, as the engine's `real_t` holds it.
static func _f32(value: float) -> float:
	return PackedFloat32Array([value])[0]


static func _hex(value: float) -> String:
	return PackedFloat32Array([value]).to_byte_array().hex_encode()


static func _from_hex(text: String) -> float:
	return text.hex_decode().to_float32_array()[0]
