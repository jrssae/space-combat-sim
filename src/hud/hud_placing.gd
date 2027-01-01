class_name HudPlacing
extends RefCounted
## Finds room for the HUD's marks and their labels, pure: inside the window and clear of what already stands there. Rects in pixels.


## Where the way from `from` toward `dir` (unit) must stop: at the border of `area`, or before the first of `taken` on it.
static func edge_point(area: Rect2, from: Vector2, dir: Vector2, taken: Array[Rect2]) -> Vector2:
	var way: float = INF
	if absf(dir.x) > 1e-6:
		way = minf(way, ((area.end.x if dir.x > 0.0 else area.position.x) - from.x) / dir.x)
	if absf(dir.y) > 1e-6:
		way = minf(way, ((area.end.y if dir.y > 0.0 else area.position.y) - from.y) / dir.y)
	way = maxf(way, 0.0)
	for rect: Rect2 in taken:
		if rect.has_point(from):
			continue
		var solid := AABB(Vector3(rect.position.x, rect.position.y, -1.0), Vector3(rect.size.x, rect.size.y, 2.0))
		var met: Variant = solid.intersects_segment(Vector3(from.x, from.y, 0.0), Vector3(from.x + dir.x * way, from.y + dir.y * way, 0.0))
		if met != null:
			way = minf(way, from.distance_to(Vector2((met as Vector3).x, (met as Vector3).y)))
	return from + dir * way


## `rect` moved as little as it takes to lie inside `area`.
static func inside(rect: Rect2, area: Rect2) -> Rect2:
	var most: Vector2 = (area.end - rect.size).max(area.position)
	return Rect2(rect.position.clamp(area.position, most), rect.size)


## `rect` moved inside `area` and, by the shortest way that fits, off the rects of `taken`.
static func clear(rect: Rect2, area: Rect2, taken: Array[Rect2]) -> Rect2:
	var out: Rect2 = inside(rect, area)
	for other: Rect2 in taken:
		if not out.intersects(other):
			continue
		var best: float = INF
		var moved: Rect2 = out
		for to: Vector2 in [Vector2(other.position.x - out.size.x, out.position.y), Vector2(other.end.x, out.position.y),
				Vector2(out.position.x, other.position.y - out.size.y), Vector2(out.position.x, other.end.y)]:
			var tried := Rect2(to, out.size)
			if area.encloses(tried) and to.distance_to(out.position) < best and is_free(tried, taken):
				best = to.distance_to(out.position)
				moved = tried
		out = moved
	return out


## The free place for `rect` nearest to where it is, along the edges of `taken`; `rect` itself when the whole `area` is taken.
static func nearest_free(rect: Rect2, area: Rect2, taken: Array[Rect2]) -> Rect2:
	var xs: PackedFloat64Array = [rect.position.x]
	var ys: PackedFloat64Array = [rect.position.y]
	for other: Rect2 in taken:
		xs.append_array([other.position.x - rect.size.x, other.end.x])
		ys.append_array([other.position.y - rect.size.y, other.end.y])
	var best: float = INF
	var found: Rect2 = rect
	for x: float in xs:
		for y: float in ys:
			var tried := Rect2(Vector2(x, y), rect.size)
			var far: float = tried.position.distance_squared_to(rect.position)
			if far < best and area.encloses(tried) and is_free(tried, taken):
				best = far
				found = tried
	return found


static func is_free(rect: Rect2, taken: Array[Rect2]) -> bool:
	for other: Rect2 in taken:
		if rect.intersects(other):
			return false
	return true


## A place for a label of `size` beside `mark`, `gap` px off it: under it, over it, right or left of it, the first that is free, else the
## nearest free place to the first of them. Under and over it the label starts at the mark's left edge, or is `centred` on it.
static func beside(mark: Rect2, size: Vector2, gap: float, area: Rect2, taken: Array[Rect2], centred: bool = false) -> Rect2:
	var x: float = mark.get_center().x - size.x * 0.5 if centred else mark.position.x
	var y: float = mark.get_center().y - size.y * 0.5
	var first := Rect2()
	for at: Vector2 in [Vector2(x, mark.end.y + gap), Vector2(x, mark.position.y - gap - size.y),
			Vector2(mark.end.x + gap, y), Vector2(mark.position.x - gap - size.x, y)]:
		var tried: Rect2 = inside(Rect2(at, size), area)
		if first.size == Vector2.ZERO:
			first = tried
		if not tried.intersects(mark) and is_free(tried, taken):
			return tried
	return clear(first, area, taken + ([mark] as Array[Rect2]))
