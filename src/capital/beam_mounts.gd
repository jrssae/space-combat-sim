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
## gun's wider cone, `pick_half_deg`. `holds`: the hull's loadout lists its weapon in `held_beams`. A
## mount whose weapon has no beam spec is left out with a warning.
static func of_hardpoints(hardpoints: Dictionary, type_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var weapons: Variant = hardpoints.get("weapons", [])
	if not (weapons is Array):
		return out
	for raw: Variant in weapons:
		var entry: Dictionary = raw if raw is Dictionary else {}
		if str(entry.get("kind", "")) != "beam":
			continue
		var weapon: String = str(entry.get("weapon", ""))
		var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(weapon))
		if spec == null or spec.beam_kind == WeaponSpec.BEAM_NONE:
			push_warning("BeamMounts: %s's mount %s names %s, which has no beam spec" % [type_id, entry.get("name", ""), weapon])
			continue
		var locked: bool = CapitalGunMounts.crosses_ahead(entry)
		var arc: float = 0.0 if locked else arc_half_deg(entry, weapon)
		var m: Dictionary = {
			"name": str(entry.get("name", "")),
			"weapon": weapon,
			"section": str(entry.get("section", "")),
			"position": _vec3(entry.get("position"), Vector3.ZERO),
			"forward": _vec3(entry.get("forward"), Vector3.FORWARD),
			"arc_half_deg": arc,
			"pick_half_deg": CapitalGunMounts.FIXED_PICK_MARGIN_DEG if locked else arc,
			"spec": spec,
			"packed": packed(spec, damage_scale(type_id, spec)),
			"holds": CapitalData.hull_lists(String(type_id), "held_beams", weapon),
		}
		if entry.has("twin"):
			m["twin"] = _vec3(entry["twin"], m["position"]) - (m["position"] as Vector3)
		if entry.get("more_tips") is Array:
			var ways := PackedVector3Array()
			for tip: Variant in entry["more_tips"]:
				ways.append(_vec3(tip, m["position"]) - (m["position"] as Vector3))
			m["more_tips"] = ways
		if locked:
			m["crossing_m"] = float(entry["nearest_crossing_m"])
		out.append(m)
	return out


## A mount's arc, half angle in degrees: the mount's own `arc_deg` (a half angle), else half its weapon's (a full arc), else a
## hemisphere.
static func arc_half_deg(entry: Dictionary, weapon: String) -> float:
	if entry.has("arc_deg"):
		return float(entry["arc_deg"])
	var row: Dictionary = CapitalData.weapon_entry(weapon)
	return 0.5 * float(row["arc_deg"]) if row.has("arc_deg") else DEFAULT_ARC_HALF_DEG


## Whether `m` (an entry of `of_hardpoints`) swings back past its own ship (more than a hemisphere): its arc says nothing of the hull in
## its way, so the core looks for it along each line.
static func swings_past_own_hull(m: Dictionary) -> bool:
	return float(m["arc_half_deg"]) > DEFAULT_ARC_HALF_DEG


## What hull `type_id` multiplies weapon `spec`'s damage by: its own damage for that weapon (`weapon_damage`) over the weapon's,
## times its `damage_scale` for an anti-capital weapon.
static func damage_scale(type_id: StringName, spec: WeaponSpec) -> float:
	var own: float = CapitalData.weapon_damage_ratio(String(type_id), String(spec.weapon_id))
	if spec.role != &"ac":
		return own
	return own * float(CapitalData.hull_entry(String(type_id)).get("damage_scale", 1.0))


## `spec`'s numbers for the native rows, damage times `scale`: kind, a pulse's damage (every barrel), dps, time on, cycle,
## charge, range, traverse (deg/s).
static func packed(spec: WeaponSpec, scale: float) -> PackedFloat64Array:
	return PackedFloat64Array([spec.beam_kind, spec.damage * maxi(spec.burst_shots, 1) * scale, spec.beam_dps * scale,
			spec.beam_on_s, spec.shot_interval_s, spec.beam_charge_s, spec.beam_range_m, spec.turret_traverse_deg_s])


static func _vec3(raw: Variant, fallback: Vector3) -> Vector3:
	if raw is Array and (raw as Array).size() == 3:
		return Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
	return fallback
