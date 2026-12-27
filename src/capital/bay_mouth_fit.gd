class_name BayMouthFit
extends RefCounted
## Which craft fit through a capital's bay mouth to its visitors' berth, and how high each flies there (the Asimov's shuttle bay).
## Pure: the mouth's corners come from the bay's `aperture_outline` (x to starboard, y up from the deck), a craft's size from its
## collision shapes seen from ahead, its wings folded when it has a fold.
##
## A visitor flies straight in on the bay's middle line at its own best height, where the mouth's frame is farthest from it. It fits
## with `MARGIN_M` to spare all round and `DECK_GAP_M` over the deck, when the berth is wide and long enough for it.

## Room kept between a craft and the mouth's frame, m: the docking autopilot flies the lane within less than one.
const MARGIN_M: float = 2.0
## Room kept between a craft and the hall's deck, m.
const DECK_GAP_M: float = 1.0
## The widest and longest craft that passes the ship's own two in their berths, m.
const MAX_WIDTH_M: float = 37.0
const MAX_LENGTH_M: float = 41.0
# Halvings of the height's range: a tenth of a millimeter.
const STEPS: int = 40

var outline := PackedVector2Array()

var _answers: Dictionary = {}  # craft -> what `measure` said


## The mouth of `bay` (a `bays` entry of a hull's hardpoints), or null when it gives no outline.
static func of_bay(bay: Dictionary) -> BayMouthFit:
	var raw: Variant = bay.get("aperture_outline")
	if not (raw is Array) or (raw as Array).size() < 3:
		return null
	var fit := BayMouthFit.new()
	for corner: Variant in raw as Array:
		fit.outline.append(Vector2(float(corner[0]), float(corner[1])))
	return fit


## Whether a craft (a catalogue type or an asset) fits.
func fits(craft: String) -> bool:
	return bool(of_craft(craft)["fits"])


## What a craft that does not fit the bay called `place` is told.
static func refusal(craft: String, place: String) -> String:
	var hull_name: String = ShipCatalog.entry_text(StringName(craft), "name")
	return "the %s is too big for the %s" % [hull_name if not hull_name.is_empty() else craft, place.to_lower()]


## What `measure` says of a craft (a catalogue type or an asset), kept after the first time.
func of_craft(craft: String) -> Dictionary:
	if not _answers.has(craft):
		var spec: ShipSpec = ShipCatalog.spec_for(StringName(craft)) if ShipCatalog.has_type(StringName(craft)) else null
		_answers[craft] = measure(DockingBayFit.folded_shapes(spec.asset_id if spec != null else craft))
	return _answers[craft]


## How a craft with these collision shapes (`Hardpoints.collision`) passes the mouth: `fits`, `height_m` (its origin over the deck),
## `aft_m` (its stern behind its origin) and `clear_m` (the room to the mouth's frame at that height).
func measure(collision: Array[Dictionary]) -> Dictionary:
	if collision.is_empty():
		return {"fits": false, "height_m": 0.0, "aft_m": 0.0, "clear_m": -INF}
	var points := PackedVector2Array()
	for entry: Dictionary in collision:
		points.append_array(DockingBayFit.front_outline(entry))
	var box := Rect2(points[0], Vector2.ZERO)
	for p: Vector2 in points:
		box = box.expand(p)
	# The room to each edge grows or shrinks evenly with the height, so the least of them has one top: halve the range round it.
	var low: float = DECK_GAP_M - box.position.y
	var high: float = maxf(low, box.size.y + _top())
	for step: int in STEPS:
		var third: float = (high - low) / 3.0
		if _clear(points, low + third) < _clear(points, high - third):
			low += third
		else:
			high -= third
	var clear: float = _clear(points, low)
	var reach: Vector2 = DockingBayFit.reach_of(collision)
	var width: float = 2.0 * maxf(absf(box.position.x), absf(box.end.x))
	return {"fits": clear >= MARGIN_M and width <= MAX_WIDTH_M and reach.x + reach.y <= MAX_LENGTH_M, "height_m": low, "aft_m": reach.y,
			"clear_m": clear}


# The least room between the points, lifted by `height`, and the mouth's edges; negative when one lies outside.
func _clear(points: PackedVector2Array, height: float) -> float:
	var middle := Vector2.ZERO
	for corner: Vector2 in outline:
		middle += corner / float(outline.size())
	var least: float = INF
	for i: int in outline.size():
		var a: Vector2 = outline[i]
		var inward: Vector2 = (outline[(i + 1) % outline.size()] - a).orthogonal().normalized()
		if inward.dot(middle - a) < 0.0:
			inward = -inward
		for p: Vector2 in points:
			least = minf(least, inward.dot(p + Vector2(0.0, height) - a))
	return least


func _top() -> float:
	var top: float = -INF
	for corner: Vector2 in outline:
		top = maxf(top, corner.y)
	return top
