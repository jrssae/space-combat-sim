class_name FleetShare
extends RefCounted
## One jump point's part of a fleet that comes in: the warship that opens it, those and the wings that come out with it, the lane each
## has across the mouth, and how long after the first row each comes out. Pure. `FleetLanes.shares` makes them.
##
## The point is its opener's own (`VortexFit.for_ship`), whatever comes out of it. Those with no room abreast come out in a row behind.

## A row is reckoned to come out at this speed, m/s.
const ROW_MPS: float = 40.0

## The opener's index in the fleet's `capitals`.
var lead: int = 0
var fit: VortexFit = null
## The mouth's middle in the fleet's frame.
var mouth: Vector3 = Vector3.ZERO
## How long its opener's drive holds it, s.
var hold_s: float = 0.0
## Indices of the fleet's capitals (the opener first) and wings, each with its lane (x right, y up, m) and the row it comes in.
var capitals := PackedInt32Array()
var capital_lanes := PackedVector2Array()
var capital_rows := PackedInt32Array()
var wings := PackedInt32Array()
var wing_lanes := PackedVector2Array()
var wing_rows := PackedInt32Array()

var _lengths := PackedFloat32Array()  # of the capitals, m
var _rows: Array[Dictionary] = []  # each {halves, lanes, long_m}


static func opened_by(index: int, type: StringName, place: Vector3) -> FleetShare:
	var out := FleetShare.new()
	var size: Vector3 = FleetData.size_of(type)
	out.lead = index
	out.fit = VortexFit.for_ship(maxf(size.x, size.y), size.z)
	out.mouth = place
	out.hold_s = CapitalData.jump_hold_s(type, StringName(ShipCatalog.entry_text(type, "capital_class")))
	out._rows.append({"halves": PackedVector2Array(), "lanes": PackedVector2Array(), "long_m": size.z})
	out.add_capital(index, size, Vector2.ZERO)
	return out


## Takes a warship of `size` (span, height, length) that has its place to the `side` of the opener; false with no room or time for it.
func add_capital(index: int, size: Vector3, side: Vector2) -> bool:
	var row: int = _add(size, side)
	if row >= 0:
		capitals.append(index)
		capital_lanes.append((_rows[row]["lanes"] as PackedVector2Array)[-1])
		capital_rows.append(row)
		_lengths.append(size.z)
	return row >= 0


## The same for a wing: `size` is all of it, abreast in the mouth.
func add_wing(index: int, size: Vector3, side: Vector2) -> bool:
	var row: int = _add(size, side)
	if row >= 0:
		wings.append(index)
		wing_lanes.append((_rows[row]["lanes"] as PackedVector2Array)[-1])
		wing_rows.append(row)
	return row >= 0


## How far past the mouth warship `index` is before it flies by itself, m: every ship out of one point keeps its speed until the longest is
## clear of the mouth (`JumpVortex.run_out_m`), then slows down.
func out_m(index: int) -> float:
	var longest_m: float = 0.0
	for length_m: float in _lengths:
		longest_m = maxf(longest_m, length_m)
	return 0.5 * longest_m + JumpPassageRules.brake_m() if index in capitals else 0.0


## How much later than the first row `row` comes out, s, when the ships fly out at `mps`: clear of the one before.
func after_s(row: int, mps: float = ROW_MPS) -> float:
	return behind_m(row) / maxf(mps, 1.0)


## How far behind the first row `row` flies out, m.
func behind_m(row: int) -> float:
	var way_m: float = 0.0
	for r: int in range(1, row + 1):
		way_m += 0.5 * (float(_rows[r - 1]["long_m"]) + float(_rows[r]["long_m"])) + FleetLanes.GAP_M
	return way_m


# The row that has room and time for it, or -1.
func _add(size: Vector3, side: Vector2) -> int:
	var half := 0.5 * Vector2(size.x, size.y)
	for r: int in _rows.size() + 1:
		if r == _rows.size():
			_rows.append({"halves": PackedVector2Array(), "lanes": PackedVector2Array(), "long_m": size.z})
		var row: Dictionary = _rows[r]
		var lane: Vector2 = FleetLanes.lane_for(side, half, row["lanes"], row["halves"], fit.mouth_radius_m)
		var was_m: float = row["long_m"]
		row["long_m"] = maxf(was_m, size.z)
		if lane == Vector2.INF or not (r == 0 or _is_out_in_time()):
			row["long_m"] = was_m
			if (row["lanes"] as PackedVector2Array).is_empty():
				_rows.remove_at(r)
				return -1
			continue
		row["lanes"] = (row["lanes"] as PackedVector2Array) + PackedVector2Array([lane])
		row["halves"] = (row["halves"] as PackedVector2Array) + PackedVector2Array([half])
		return r
	return -1


# Whether the last row's sterns are out of the mouth before the drive gives out.
func _is_out_in_time() -> bool:
	var out_s: float = VortexTransit.emerge_age_s(VortexTiming.POINT_LEAD_S) + after_s(_rows.size() - 1) + VortexTransit.MAX_TRANSIT_S \
			+ 0.5 * float(_rows[-1]["long_m"]) / ROW_MPS
	return out_s <= VortexTiming.point_forming_s() + hold_s
