class_name CapitalGunArcs
extends RefCounted
## A capital's guns that turn: pairs standing on a base or a hinge that swing through an arc to one side of the ship and tilt away
## from their base, some below level too, and turrets that turn all the way round (-180 to 180), as the hardpoints give them (`rig`
## the model that moves, `rig_up` its turning axis, `arc`). This reads the arc into the frame the native rows aim it in
## (`capital_gun_arcs.rs`): the axis up, azimuth 0 the arc's middle. Pure but for `join`.
##
## `arc`: `from_deg` to `to_deg` round the axis, measured from dead ahead (from `forward` for a gun on a face that looks dead ahead
## or astern) toward the side away from the ship; `rest_deg` where it
## rests; `tilt_deg` the least and most it lifts from the plane it turns in; `floor_deg`, for a gun its own hull lets dip less at some
## bearings, `[bearing, lowest tilt]` points with straight lines between them; and `neighbor`, the pair beside it (`name`): of the two
## only one at a time turns past abeam toward the other, which keeps `keep_off_deg` off its own way back, and within `near_deg` of
## that way a pair is raised `near_tilt_deg` or more. `rest_tilt_deg` is how high the barrels lie at rest (level without it).
##
## An arc with no width (`from_deg` = `to_deg` = 0) is a **hinge**: the gun only tilts, and its ship's helm turns it onto a target. It
## counts as a fixed gun (`on_axis`), locked ahead for the brain and the pilot, and fires once its barrels' line meets the target.
##
## A mount whose barrels stand far apart round the hull itself (a ring of guns) says `meet_m`: its bolts meet at the target, no nearer
## than that, and nothing of its own ship is in their way.
##
## A launcher that turns (a pod of tubes) says `launch_deg`: how far off its tubes a target may lie for a round to leave. It turns first, as
## near as it can, at the arc's `turn_deg_s`, and each round starts at the mouth of the tube whose turn it is (`pitch_muzzles`).
##
## Two guns in one housing are two mounts at one place with the same `rig` and `arc`; the one that says `housing_of`, the other's name, has no
## model of its own. The housing is laid on the other's target first (`housemates.rs`). `barrels_meet`: the shots of barrels that stand side
## by side meet at the target.
##
## A model whose barrels are of two kinds says which are whose: `interceptor_barrels`, and `beam_barrels` for a beam of its own
## (`BeamMounts`, `turret`). A turret that folds away (`folds`) rises in its model's `deploy_s`.

## A cone for what weighs a mount by a cone alone (the capital's brain): round the arc's middle, never wider than this, deg; for a
## gun that turns all the way round, everything over its lowest tilt.
const CONE_HALF_MAX_DEG: float = 80.0
const CONE_HALF_LEVEL_DEG: float = 45.0
## The key of a mount that stands in another's housing: that mount's name.
const HOUSING_OF: String = "housing_of"


## Whether hardpoint `entry` is a gun that turns through an arc.
static func has_arc(entry: Dictionary) -> bool:
	return entry.get("arc") is Dictionary and entry.has("rig_up")


## What the arc of `entry` changes in its mount (`CapitalGunMounts`): `axis`, `zero`, `half_deg` and `pick_half_deg` in the arc's
## own frame, `cone_axis` and `cone_half_deg`, and `arc`: `{half_deg, max_elevation_deg, rest_deg, rest_tilt_deg, floor_deg, neighbor}` with the
## floor's points as azimuths in that frame and the neighbor's entry as the file gives it. Empty without one.
static func of_entry(entry: Dictionary) -> Dictionary:
	if not has_arc(entry):
		return {}
	var arc: Dictionary = entry["arc"]
	var up: Vector3 = JsonFile.vec3(entry["rig_up"], Vector3.UP).normalized()
	var ahead: Vector3 = Vector3.FORWARD.slide(up)
	if ahead.length() < 1e-3:  # it stands on a face that looks dead ahead or astern: its bearings count from where its barrels rest
		ahead = JsonFile.vec3(entry.get("forward"), Vector3.UP).slide(up)
	ahead = ahead.normalized()
	var launch: float = float(arc.get("launch_deg", 0.0))
	var at: Vector3 = JsonFile.vec3(entry.get("position"), Vector3.ZERO).slide(up).slide(ahead)
	var out: Vector3 = at.normalized() if at.length() > 1e-3 else ahead.cross(up)
	var from: float = deg_to_rad(float(arc.get("from_deg", 0.0)))
	var to: float = deg_to_rad(float(arc.get("to_deg", 180.0)))
	var tilt: Array = arc.get("tilt_deg", [0.0, 0.0])
	var middle: Vector3 = _round(ahead, out, 0.5 * (from + to))
	var rest: Vector3 = _round(ahead, out, deg_to_rad(float(arc.get("rest_deg", 0.0))))
	var full: bool = absf(to - from) >= TAU - 1e-6
	var hinge: bool = is_equal_approx(from, to)
	var low := PackedFloat64Array()
	for point: Array in arc.get("floor_deg", []):
		low.append_array([rad_to_deg(azimuth(up, middle, _round(ahead, out, deg_to_rad(float(point[0]))))), float(point[1])])
	var mid_tilt: float = deg_to_rad(0.5 * (float(tilt[0]) + float(tilt[1])))
	return {
		"axis": up,
		"zero": middle,
		"half_deg": 90.0 - float(tilt[0]),
		"pick_half_deg": 90.0 - float(tilt[0]),
		"on_axis": hinge,
		"cone_axis": middle if hinge or launch > 0.0 else up if full else (middle * cos(mid_tilt) + up * sin(mid_tilt)).normalized(),
		"cone_half_deg": 0.0 if hinge else launch if launch > 0.0 else 90.0 - float(tilt[0]) if full \
				else minf(CONE_HALF_LEVEL_DEG + float(tilt[1]) - float(tilt[0]), CONE_HALF_MAX_DEG),
		"arc": {
			"half_deg": rad_to_deg(0.5 * absf(to - from)),
			"max_elevation_deg": float(tilt[1]),
			"rest_deg": rad_to_deg(azimuth(up, middle, rest)),
			"rest": rest,
			"rest_tilt_deg": float(arc.get("rest_tilt_deg", 0.0)),
			"floor_deg": low,
			"neighbor": arc.get("neighbor", {}),
			"meet_m": float(entry.get("meet_m", 0.0)),
			"launch_deg": launch,
			"barrels_meet": bool(arc.get("barrels_meet", false)),
			"housing_of": str(entry.get(HOUSING_OF, "")),
		},
	}


## Gives the arcs of a ship's `mounts` to the native `rows`: `indices` is each mount's index there by its name, and
## `pairs` the bodies that move with them, which never stand in their own fire. Returns the names of the mounts that turn, in order.
static func join(rows: Object, mounts: Array[Dictionary], indices: Dictionary[String, int], pairs: Array[CapitalGunPair]) -> PackedStringArray:
	var turning := PackedStringArray()
	var places: Dictionary[String, Vector3] = {}
	for m: Dictionary in mounts:
		places[str(m["name"])] = m["position"]
	for m: Dictionary in mounts:
		if not m.has("arc") or not indices.has(str(m["name"])):
			continue
		var index: int = indices[str(m["name"])]
		var arc: Dictionary = m["arc"]
		var beside: Dictionary = arc["neighbor"]
		var other: String = str(beside.get("name", ""))
		var toward: float = 0.0
		if places.has(other):
			toward = rad_to_deg(azimuth(m["axis"], m["zero"], places[other] - (m["position"] as Vector3)))
		rows.set_mount_arc(index, arc["half_deg"], arc["max_elevation_deg"], arc["rest_deg"], indices.get(other, -1), toward,
				float(beside.get("keep_off_deg", 0.0)), float(beside.get("near_deg", 0.0)), float(beside.get("near_tilt_deg", 0.0)))
		if float(arc["rest_tilt_deg"]) != 0.0:
			rows.set_mount_rest_tilt(index, arc["rest_tilt_deg"])
		if float(arc["launch_deg"]) > 0.0:
			rows.set_mount_launch(index, arc["launch_deg"])
		if not (arc["floor_deg"] as PackedFloat64Array).is_empty():
			rows.set_mount_floor(index, arc["floor_deg"])
		var rig: Dictionary = TurretRig.entry_of(str(m.get("rig", "")))
		if not rig.is_empty():
			var muzzles := PackedVector3Array()
			for raw: Variant in rig.get("pitch_muzzles", []):
				muzzles.append(JsonFile.vec3(raw, Vector3.ZERO))
			rows.set_mount_barrels(index, JsonFile.vec3(rig.get("trunnion"), Vector3.ZERO), _barrels(rig, "%s_barrels" % m["kind"], muzzles))
			if bool(m.get("folds", false)):
				rows.set_mount_fold(index, float(rig.get("deploy_s", 1.0)), _barrels(rig, "beam_barrels", muzzles)[0])
		for pair: CapitalGunPair in pairs:
			if pair.mount == (str(m["name"]) if str(arc["housing_of"]).is_empty() else str(arc["housing_of"])) and not pair.turns_only and not pair is CapitalGunCrest:
				rows.set_mount_body(index, pair.get_instance_id(), pair.housing.get_instance_id() if pair.housing != null else 0)
		if m["arc"]["meet_m"] > 0.0:
			rows.set_mount_meeting(index, m["arc"]["meet_m"])
		elif bool(arc["barrels_meet"]):
			rows.set_mount_barrels_meet(index)
		turning.append(str(m["name"]))
	for m: Dictionary in mounts:
		if m.has("arc") and indices.has(str(m["name"])) and indices.has(str(m["arc"]["housing_of"])):
			rows.set_mount_housing(indices[str(m["name"])], indices[str(m["arc"]["housing_of"])])
	return turning


## The line through a ship (its own frame) that its launchers turn about, from its `mounts`; zero without one.
static func launchers_turn_about(mounts: Array[Dictionary]) -> Vector3:
	for m: Dictionary in mounts:
		if m.has("arc") and str(m["kind"]) == "missile":
			return m["axis"]
	return Vector3.ZERO


# The muzzles of `rig` its list `whose` names; all of them when it has no such list.
static func _barrels(rig: Dictionary, whose: String, muzzles: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for k: Variant in rig.get(whose, []):
		out.append(muzzles[int(k)])
	return out if not out.is_empty() else muzzles


## The azimuth (rad) of direction `toward` in the frame of a mount turning round `up` from `zero`, as the core measures it.
static func azimuth(up: Vector3, zero: Vector3, toward: Vector3) -> float:
	return atan2(toward.dot(up.cross(zero)), toward.dot(zero))


## The pose of a mount turned to `p_azimuth` round `up` from `zero`, in the ship's frame: -z along the barrels laid level.
static func turned(up: Vector3, zero: Vector3, p_azimuth: float) -> Basis:
	return Basis.looking_at(zero * cos(p_azimuth) + up.cross(zero) * sin(p_azimuth), up)


static func _round(ahead: Vector3, out: Vector3, angle: float) -> Vector3:
	return (ahead * cos(angle) + out * sin(angle)).normalized()
