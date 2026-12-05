class_name UlpCompare
extends RefCounted
## How far apart two results are in units in the last place (M9-T04, Q1). The native kernels take their transcendentals from
## the `libm` crate while GDScript calls the host's libm, so the live comparisons of the two allow a few ULP on the fields
## downstream of a `sin`, `atan2` or `exp` and stay bit for bit everywhere else.
##
## Floats are measured as 64-bit; vectors per component as 32-bit (the engine's `real_t`); arrays element by element. The
## distance is the count of representable values between the two, so -0.0 and 0.0 are 0 apart and a sign change counts both
## sides of zero. A `scale` counts values smaller than it in the ULP of `scale` instead: a result that cancels toward zero (a
## smoothed command, a unit vector's small component) carries the error of its operands, not of its own size.

const FAR: int = 9223372036854775807  # different types, sizes or a NaN against a number


## The largest distance between `a` and `b`, element by element.
static func distance(a: Variant, b: Variant, scale: float = 0.0) -> int:
	if typeof(a) != typeof(b):
		return FAR
	match typeof(a):
		TYPE_FLOAT:
			return distance64(a, b, scale)
		TYPE_VECTOR2:
			return maxi(distance32(a.x, b.x, scale), distance32(a.y, b.y, scale))
		TYPE_VECTOR3:
			return maxi(maxi(distance32(a.x, b.x, scale), distance32(a.y, b.y, scale)), distance32(a.z, b.z, scale))
		TYPE_VECTOR4:
			return maxi(maxi(distance32(a.x, b.x, scale), distance32(a.y, b.y, scale)),
					maxi(distance32(a.z, b.z, scale), distance32(a.w, b.w, scale)))
		TYPE_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_VECTOR3_ARRAY:
			if a.size() != b.size():
				return FAR
			var worst: int = 0
			for i: int in a.size():
				worst = maxi(worst, distance(a[i], b[i], scale))
			return worst
	return 0 if a == b else FAR


## Whether `a` and `b` are at most `ulps` apart.
static func within(a: Variant, b: Variant, ulps: int, scale: float = 0.0) -> bool:
	return distance(a, b, scale) <= ulps


## The distance of two 64-bit floats.
static func distance64(a: float, b: float, scale: float = 0.0) -> int:
	if is_nan(a) or is_nan(b):
		return 0 if is_nan(a) and is_nan(b) else FAR
	if maxf(absf(a), absf(b)) < scale:
		return ceili(absf(a - b) / ulp64(scale))
	var buffer := PackedFloat64Array([a, b]).to_byte_array()
	return _apart(_ordered(buffer.decode_s64(0), 0x7FFFFFFFFFFFFFFF), _ordered(buffer.decode_s64(8), 0x7FFFFFFFFFFFFFFF))


## The distance of two values as 32-bit floats.
static func distance32(a: float, b: float, scale: float = 0.0) -> int:
	if is_nan(a) or is_nan(b):
		return 0 if is_nan(a) and is_nan(b) else FAR
	if maxf(absf(a), absf(b)) < scale:
		return ceili(absf(a - b) / ulp32(scale))
	var buffer := PackedFloat32Array([a, b]).to_byte_array()
	return _apart(_ordered(buffer.decode_s32(0), 0x7FFFFFFF), _ordered(buffer.decode_s32(4), 0x7FFFFFFF))


## The gap from `x` (positive) to the next 64-bit float up.
static func ulp64(x: float) -> float:
	var buffer := PackedFloat64Array([x]).to_byte_array()
	buffer.encode_s64(0, buffer.decode_s64(0) + 1)
	return buffer.decode_double(0) - x


## The gap from `x` (positive) to the next 32-bit float up.
static func ulp32(x: float) -> float:
	var buffer := PackedFloat32Array([x]).to_byte_array()
	var narrow: float = buffer.decode_float(0)
	buffer.encode_s32(0, buffer.decode_s32(0) + 1)
	return buffer.decode_float(0) - narrow


# The float's bits as an integer that sorts as the floats do (negative floats count down from zero).
static func _ordered(bits: int, magnitude_mask: int) -> int:
	return -(bits & magnitude_mask) if bits < 0 else bits


# |x - y| without overflow for values on both sides of zero.
static func _apart(x: int, y: int) -> int:
	var low: int = mini(x, y)
	var high: int = maxi(x, y)
	if low < 0 and high > FAR + low:
		return FAR
	return high - low
