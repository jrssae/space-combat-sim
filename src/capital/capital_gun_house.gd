class_name CapitalGunHouse
extends RefCounted
## A housing that turns and tilts on its ship with several weapons on it (`gun_houses` of a hull's hardpoints; the core's `gun_house.rs`):
## beams that leave its barrels, and launchers whose rounds lie in it. It joins the gun rows as one more mount, without a weapon. A weapon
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
				"rig": str(entry.get("rig", "")), "turn_dps": float(entry["turn_dps"]), "lift_dps": float(entry["lift_dps"]),
				"packed": CapitalGunMounts.packed(spec, 1.0, 0.0)}
		m.merge(CapitalGunArcs.of_entry(entry))
		out.append(m)
	return out


## The beams of `hardpoints` that ride on a housing, in the order the core names their lines: a housing's in its barrels' order.
static func beams_of(hardpoints: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for house: Dictionary in hardpoints.get("gun_houses", []):
		for entry: Dictionary in hardpoints.get("weapons", []):
			if str(entry.get("kind", "")) == "beam" and str(entry.get("rides", "")) == str(house["name"]):
				out.append(str(entry["name"]))
	return out


## Tells the native `rows` of the housings among a ship's `mounts` and of the launchers that ride on them; `indices` is each mount's index
## there. Whether there are any.
static func join(rows: Object, mounts: Array[Dictionary], indices: Dictionary[String, int]) -> bool:
	var any: bool = false
	for m: Dictionary in mounts:
		if str(m["kind"]) != KIND or not indices.has(m["name"]):
			continue
		any = true
		var rig: Dictionary = TurretRig.entry_of(m["rig"])
		rows.set_mount_house(indices[m["name"]], JsonFile.vec3(rig.get("trunnion"), Vector3.ZERO), _points(rig.get("pitch_muzzles", [])),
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
