class_name CapitalGunHouse
extends RefCounted
## A housing that turns and tilts on its ship with several weapons on it (`gun_houses` of a hull's hardpoints; the core's `gun_house.rs`):
## beams that leave its barrels (one from each, or one that all of them fire together), and launchers whose rounds lie in it. It joins the gun rows as one more mount, without a weapon. A weapon
## rides on one when its hardpoint names it in `rides`; the housing's model (`rig`) says where its barrels end and where each round lies.

const KIND: String = "gun_house"


## Every housing of `hardpoints`, as `CapitalGunMounts.of_hardpoints` gives the guns.
static func mounts_of(hardpoints: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw: Variant in hardpoints.get("gun_houses", []):
		var entry: Dictionary = raw
		var spec := WeaponSpec.new()
		spec.turret_range_m = 0.0
		var m: Dictionary = {"name": str(entry["name"]), "weapon": "", "section": str(entry.get("section", "")), "kind": KIND,
				"position": JsonFile.vec3(entry.get("position"), Vector3.ZERO), "barrel_m": 0.0, "spec": spec,
				"rig": str(entry.get("rig", "")), "beams": _riders(hardpoints, str(entry["name"])).size(), "turn_dps": float(entry["turn_dps"]), "lift_dps": float(entry["lift_dps"]),
				"packed": CapitalGunMounts.packed(spec, 1.0, 0.0)}
		m.merge(CapitalGunArcs.of_entry(entry))
		out.append(m)
	return out


## The beams of `hardpoints` that ride on a housing, in the order the core names their lines: a housing's in its barrels' order.
static func beams_of(hardpoints: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for house: Dictionary in hardpoints.get("gun_houses", []):
		out.append_array(_riders(hardpoints, str(house["name"])))
	return out


static func _riders(hardpoints: Dictionary, house: String) -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in hardpoints.get("weapons", []):
		if str(entry.get("kind", "")) == "beam" and str(entry.get("rides", "")) == house:
			out.append(str(entry["name"]))
	return out


## The housing that beam `entry` of `hardpoints` rides on, as the core asks whether it reaches a target: `at`, `axis`, `zero`, `half_deg`,
## `tilt_deg` (lowest and highest), `far_m` from its seat to its barrels' ends; and with `tips` the places of its barrels' ends round their
## middle, in the frame that tilts, where several fire as one. Empty for a beam on none.
static func pod_of(hardpoints: Dictionary, entry: Dictionary) -> Dictionary:
	for house: Dictionary in hardpoints.get("gun_houses", []):
		if not entry.has("rides") or str(house["name"]) != str(entry["rides"]):
			continue
		var turns: Dictionary = CapitalGunArcs.of_entry(house)
		var rig: Dictionary = TurretRig.entry_of(str(house.get("rig", "")))
		var muzzles: PackedVector3Array = _points(rig.get("pitch_muzzles", []))
		var middle: Vector3 = _middle(muzzles)
		var out: Dictionary = {"at": JsonFile.vec3(house.get("position"), Vector3.ZERO), "axis": turns["axis"], "zero": turns["zero"],
				"cone_axis": turns["cone_axis"], "cone_half_deg": turns["cone_half_deg"],
				"half_deg": turns["arc"]["half_deg"], "tilt_deg": Vector2(90.0 - float(turns["half_deg"]), turns["arc"]["max_elevation_deg"]),
				"far_m": (JsonFile.vec3(rig.get("trunnion"), Vector3.ZERO) + middle).length()}
		if _riders(hardpoints, str(house["name"])).size() == 1 and muzzles.size() > 1:
			out["tips"] = PackedVector3Array(Array(muzzles).map(func(at: Vector3) -> Vector3: return at - middle))
		return out
	return {}


static func _middle(points: PackedVector3Array) -> Vector3:
	var sum := Vector3.ZERO
	for p: Vector3 in points:
		sum += p
	return sum / maxi(points.size(), 1)


## Tells the native `rows` of the housings among a ship's `mounts` and of the launchers that ride on them; `indices` is each mount's index
## there. Whether there are any.
static func join(rows: Object, mounts: Array[Dictionary], indices: Dictionary[String, int]) -> bool:
	var any: bool = false
	for m: Dictionary in mounts:
		if str(m["kind"]) != KIND or not indices.has(m["name"]):
			continue
		any = true
		var rig: Dictionary = TurretRig.entry_of(m["rig"])
		var muzzles: PackedVector3Array = _points(rig.get("pitch_muzzles", []))
		if int(m["beams"]) == 1:  # all its barrels fire one beam, from the middle between them
			muzzles = PackedVector3Array([_middle(muzzles)])
		rows.set_mount_house(indices[m["name"]], JsonFile.vec3(rig.get("trunnion"), Vector3.ZERO), muzzles,
				m["turn_dps"], m["lift_dps"])
	for m: Dictionary in mounts:
		var on: String = str(m.get("rides", ""))
		if on.is_empty() or not indices.has(on) or not indices.has(m["name"]):
			continue
		for lying: Dictionary in TurretRig.entry_of(str(m["rides_rig"])).get("rounds", []):
			if str(lying["weapon"]) == str(m["weapon"]):
				rows.set_mount_perch(indices[m["name"]], indices[on], _points(lying["places"]), JsonFile.vec3(lying["way"], Vector3.FORWARD))
	return any


## The model of the housing `on` that a weapon of `hardpoints` rides on.
static func rig_of(hardpoints: Dictionary, on: String) -> String:
	for house: Dictionary in hardpoints.get("gun_houses", []):
		if str(house["name"]) == on:
			return str(house.get("rig", ""))
	return ""


static func _points(raw: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p: Variant in raw:
		out.append(JsonFile.vec3(p, Vector3.ZERO))
	return out
