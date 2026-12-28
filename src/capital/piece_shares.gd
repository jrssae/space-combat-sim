class_name PieceShares
extends RefCounted
## Whose hull points went: a ship made of several has one total while they are joined, and each needs its own as they part
## (`JoinedPieces`). What the total lost since they last joined falls on each by what its own sections lost meanwhile. Pure.


## The points each has left, of `points` when they joined, with `change` on the total since (below 0: lost, above: mended). `weights` says how
## much of it each one's sections took; with none it falls on all by their points. Nobody goes below 0 or above `most`: what is too
## much for one falls on the others.
static func settled(points: PackedFloat64Array, most: PackedFloat64Array, weights: PackedFloat64Array, change: float) -> PackedFloat64Array:
	var out: PackedFloat64Array = points.duplicate()
	var left: float = absf(change)
	var way: float = signf(change)
	var by: PackedFloat64Array = weights.duplicate()
	for _round: int in 2 * points.size():
		if left <= 0.0:
			break
		var room := PackedFloat64Array()
		var total: float = 0.0
		for i: int in out.size():
			room.append(out[i] if way < 0.0 else most[i] - out[i])
			by[i] = by[i] if room[i] > 0.0 else 0.0
			total += by[i]
		if total <= 0.0:
			by = room  # whoever has any left
			for r: float in room:
				total += r
			if total <= 0.0:
				break
		var spread: float = left
		for i: int in out.size():
			var part: float = minf(spread * by[i] / total, room[i])
			out[i] += way * part
			left -= part
		left = maxf(left, 0.0)
	return out
