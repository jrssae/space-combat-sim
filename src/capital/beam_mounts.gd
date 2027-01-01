class_name BeamMounts
extends RefCounted
## A capital's beam emitters as the native beam rows take them (M10-T12, D12.9): each `beam` mount of its hardpoints with its
## weapon's `WeaponSpec` (`assets/weapons/<id>.tres`), its arc from the mount (else half its weapon's `arc_deg` in the
## loadouts, else a hemisphere), and its numbers packed with the hull's `damage_scale` for an anti-capital weapon (Q54). Pure.

## A mount that names no arc and whose weapon names none covers a hemisphere (half angle, degrees).
const DEFAULT_ARC_HALF_DEG: float = 90.0
## Numbers `ScsBeamRows.add_beam` takes for a weapon.
const SPEC_LEN: int = 8


## Every beam mount of `hardpoints` (a capital's `hardpoints.json`) for hull `type_id`, in the file's order: dictionaries
## `{name, weapon, section, position, forward, arc_half_deg, pick_half_deg, spec, packed}` (body frame with the rotating pieces at
## rest), with `twin` for a pair that fires as one (the way from its position to the second tip its beam is drawn from too), and
## with `more_tips` for a mount of three barrels or more that fire as one (the ways to each of the others), and
## with `crossing_m` for one locked ahead (`CapitalGunMounts.crosses_ahead`): its arc is nothing and it holds targets in a fixed
## gun's wider cone, `pick_half_deg`; `in_cone`: its hull's loadout gives it a cone to turn in instead (`aim_cones`). `holds`: the hull's loadout lists its weapon in `held_beams`; `swings`: in `swinging_beams`. Beams of one ship that fire in turn carry `turns`,
## their group, and `gap_s`, the least time between two of them; the barrel of a turret that folds away carries `turret`, its place among
## those (`CapitalGunMounts.folding`), and a beam that rides on a housing (`CapitalGunHouse`) its own after them, with `housed` and `pod`
## (`CapitalGunHouse.pod_of`). A mount whose weapon has no beam spec is left out with a warning.
static func of_hardpoints(hardpoints: Dictionary, type_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var weapons: Variant = hardpoints.get("weapons", [])
	if not (weapons is Array):
		return out
	var folding: PackedStringArray = CapitalGunMounts.folding(hardpoints)
	var housed: PackedStringArray = CapitalGunHouse.beams_of(hardpoints)
	for raw: Variant in weapons:
		var entry: Dictionary = raw if raw is Dictionary else {}
		if str(entry.get("kind", "")) != "beam":
			continue
		var weapon: String = str(entry.get("weapon", ""))
		var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(weapon))
		if spec == null or spec.beam_kind == WeaponSpec.BEAM_NONE:
			push_warning("BeamMounts: %s's mount %s names %s, which has no beam spec" % [type_id, entry.get("name", ""), weapon])
			continue
		var cone: float = CapitalData.aim_cone_deg(String(type_id), weapon) if CapitalGunMounts.crosses_ahead(entry) else 0.0
		var locked: bool = CapitalGunMounts.crosses_ahead(entry) and cone <= 0.0
		var arc: float = 0.0 if locked else cone if cone > 0.0 else arc_half_deg(entry, weapon)
		var m: Dictionary = {
			"name": str(entry.get("name", "")),
			"weapon": weapon,
			"section": str(entry.get("section", "")),
			"position": JsonFile.vec3(entry.get("position"), Vector3.ZERO),
			"forward": JsonFile.vec3(entry.get("forward"), Vector3.FORWARD),
			"arc_half_deg": arc,
			"pick_half_deg": CapitalGunMounts.FIXED_PICK_MARGIN_DEG if locked else arc,
			"spec": spec,
			"packed": packed(spec, damage_scale(type_id, spec)),
			"in_cone": cone > 0.0,
			"holds": CapitalData.hull_lists(String(type_id), "held_beams", weapon),
			"swings": CapitalData.hull_lists(String(type_id), "swinging_beams", weapon),
		}
		if entry.has("twin"):
			m["twin"] = JsonFile.vec3(entry["twin"], m["position"]) - (m["position"] as Vector3)
		if entry.get("more_tips") is Array:
			var ways := PackedVector3Array()
			for tip: Variant in entry["more_tips"]:
				ways.append(JsonFile.vec3(tip, m["position"]) - (m["position"] as Vector3))
			m["more_tips"] = ways
		if locked:
			m["crossing_m"] = float(entry["nearest_crossing_m"])
		if entry.has("turns"):
			m["turns"] = str(entry["turns"])
		if folding.has(str(entry.get("turret", ""))):
			m["turret"] = folding.find(str(entry["turret"]))
		if housed.has(m["name"]):
			m["turret"] = folding.size() + housed.find(m["name"])
			m["housed"] = true
			m["pod"] = CapitalGunHouse.pod_of(hardpoints, entry)
			m["past_own_hull"] = bool(entry.get("past_own_hull", false))
			if m["past_own_hull"]:
				m["cone_axis"] = m["pod"]["cone_axis"]
				m["cone_half_deg"] = m["pod"]["cone_half_deg"]
		out.append(m)
	_share_cycles(out)
	return out


# Beams that fire in turn light up evenly spread over their weapon's cycle.
static func _share_cycles(mounts: Array[Dictionary]) -> void:
	var groups: Dictionary[String, int] = {}
	for m: Dictionary in mounts:
		if m.has("turns"):
			groups[m["turns"]] = groups.get(m["turns"], 0) + 1
	for m: Dictionary in mounts:
		if m.has("turns"):
			m["gap_s"] = (m["spec"] as WeaponSpec).shot_interval_s / groups[m["turns"]]


## A mount's arc, half angle in degrees: the mount's own `arc_deg` (a half angle), else half its weapon's (a full arc), else a
## hemisphere.
static func arc_half_deg(entry: Dictionary, weapon: String) -> float:
	if entry.has("arc_deg"):
		return float(entry["arc_deg"])
	var row: Dictionary = CapitalData.weapon_entry(weapon)
	return 0.5 * float(row["arc_deg"]) if row.has("arc_deg") else DEFAULT_ARC_HALF_DEG


## Whether `m` (an entry of `of_hardpoints`) can swing onto its own ship (more than a hemisphere, or a cone its loadout gives a beam
## that stands deep in the hull): its arc says nothing of the hull in its way, so the core looks for it along each line. A housing's beams never point at
## their own hull where it cannot tilt that low; a mount whose housing can says `past_own_hull`.
static func swings_past_own_hull(m: Dictionary) -> bool:
	if m.get("housed", false):
		return m["past_own_hull"]
	return (bool(m.get("in_cone", false)) or float(m["arc_half_deg"]) > DEFAULT_ARC_HALF_DEG)


## What hull `type_id` multiplies weapon `spec`'s damage by: its own damage for that weapon (`weapon_damage`) over the weapon's,
## times its `damage_scale` for an anti-capital weapon. A gun that takes all of its ship's power is the same on every hull.
static func damage_scale(type_id: StringName, spec: WeaponSpec) -> float:
	var own: float = CapitalData.weapon_damage_ratio(String(type_id), String(spec.weapon_id))
	if spec.role != &"ac" or spec.takes_all_power():
		return own
	return own * float(CapitalData.hull_entry(String(type_id)).get("damage_scale", 1.0))


## `spec`'s numbers for the native rows, damage times `scale`: kind, a pulse's damage (every barrel), dps, time on, cycle,
## charge, range, traverse (deg/s).
static func packed(spec: WeaponSpec, scale: float) -> PackedFloat64Array:
	return PackedFloat64Array([spec.beam_kind, spec.damage * maxi(spec.burst_shots, 1) * scale, spec.beam_dps * scale,
			spec.beam_on_s, spec.shot_interval_s, spec.beam_charge_s, spec.beam_range_m, spec.turret_traverse_deg_s])
