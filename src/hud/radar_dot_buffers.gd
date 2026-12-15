class_name RadarDotBuffers
extends RefCounted
## The radar's marks ready for the painter's multimeshes (M5-T34): `RadarModel.dot_buffers`' output for one surface, one
## multimesh per shape for the plain marks and one per shape for the hollow ones, and the backings. Each buffer is
## sized for the multimesh that takes it whole (`instances()`), and empty when there is nothing to draw.

## Floats per instance in a 2D multimesh with colours: a 2x3 transform padded to 8, then the colour.
const STRIDE: int = 12

## The plain marks (not on the rim, not selected), a buffer and a count per `RadarMarks` shape.
var plain: Array[PackedFloat32Array] = []
var plain_counts := PackedInt32Array()
## The hollow rim marks (not selected), by shape.
var rim: Array[PackedFloat32Array] = []
var rim_counts := PackedInt32Array()
## A dark backing under every contact; empty on a surface that draws none.
var backing := PackedFloat32Array()
var backing_count: int = 0


## How many instances `buffer` holds.
static func instances(buffer: PackedFloat32Array) -> int:
	return buffer.size() / STRIDE


## The `held` counts `RadarModel.dot_buffers` takes, in its order: the plain multimeshes by shape, the hollow ones by shape,
## then the backing.
static func held_order(plain_held: PackedInt32Array, rim_held: PackedInt32Array, backing_held: int) -> PackedInt32Array:
	var out := PackedInt32Array(plain_held)
	out.append_array(rim_held)
	out.append(backing_held)
	return out


## Every plain mark and every hollow one, all shapes together.
func plain_total() -> int:
	return _sum(plain_counts)


func rim_total() -> int:
	return _sum(rim_counts)


static func _sum(counts: PackedInt32Array) -> int:
	var total: int = 0
	for c: int in counts:
		total += c
	return total
