class_name CapitalGunMounts
extends RefCounted
## A capital's gun turrets and missile launchers as the native gun rows take them (M10-T14, D12.9): each `turret` and
## `missile` mount of its hardpoints with its weapon's `WeaponSpec` (`assets/weapons/<id>.tres`), the cone it covers and its
## numbers packed with the hull's `damage_scale` for an anti-capital weapon (Q54). Pure.
##
## - A **turret** (traverse all round) covers a cone round its base's `up` down to its lowest elevation (the usual 200 deg: 10
##   below the base); its barrel rests on the base toward the bow.
## - A **fixed gun** (a mount whose traverse is under 90 deg: the Nova's pulse cannons, Q71) aims within
##   its gimbal round its `forward` and rests on that axis; its azimuth turns freely so only the elevation rate holds it back. It
##   holds targets in a wider cone (`FIXED_PICK_MARGIN_DEG` more) and fires when its ship's helm brings one onto its line.
## - A mount **locked ahead** (`crosses_ahead`, whatever its weapon does on other mounts) is a fixed gun with no swing whose shots
##   turn side to side to cross on the ship's middle line at the target's range, no nearer than its `nearest_crossing_m`;
##   with `crosses_at_point` they turn up and down too, onto the bow's own line. Where its hull's loadout gives the weapon a cone
##   (`aim_cones`) it aims itself inside that instead, as a turret whose base looks ahead, and its barrels' shots meet at the target.
## - A **launcher** covers a cone round its cells' `forward`: the mount's own `arc_deg`, else half its weapon's, else a
##   120 deg for a missile and a fore 45 deg for a torpedo. One that turns has an arc, as a pair of guns does.
## - A **pair that turns through an arc** (`rig`, `rig_up` and `arc`, a gun's or an interceptor's; `CapitalGunArcs`) aims in the arc's
##   own frame: round its turning axis, azimuth 0 the arc's middle. One that `folds` lies on the hull until its ship fights.
## - A launcher that **rides** on a housing (`rides`, `CapitalGunHouse`) lets its rounds go where that points them.
## - An **interceptor** battery (M10-T13, `interceptors_of`) covers the hemisphere over its base's `up` (its elevation range),
##   fires its barrels in turn at what comes at its ship or a friend, and never at a ship (role `pd`).

## Numbers `ScsCapitalGuns.add_mount` takes for a weapon.
const SPEC_LEN: int = 23
## A mount whose traverse is under this is fixed to its axis, deg.
const FIXED_TRAVERSE_DEG: float = 90.0
## A fixed gun's azimuth round its axis turns this fast (it barely moves the barrel near the axis), deg/s.
const FIXED_AZIMUTH_DEG_S: float = 360.0
## How much wider than its gimbal a fixed gun holds a target, so the helm can bring it onto the line, deg.
const FIXED_PICK_MARGIN_DEG: float = 25.0
## A missile cell covers everything above its base and 30 deg below: its rounds climb out and turn onto the target, deg.
const MISSILE_ARC_HALF_DEG: float = 120.0
const TORPEDO_ARC_HALF_DEG: float = 45.0
const ROLES: Array[StringName] = [&"af", &"dual", &"ac", &"pd"]
## An interceptor battery's barrels sit this far out from its pivot when its mount names no radius, m.
const INTERCEPTOR_BARREL_M: float = 3.0
const KINDS: Array[String] = ["turret", "missile"]


## Every gun and launcher mount of `hardpoints` (a capital's `hardpoints.json`) for hull `type_id`, in the file's order:
## dictionaries `{name, weapon, section, kind, position, axis, zero, half_deg, pick_half_deg, on_axis, barrel_m, spec, packed,
## spread, capitals_only, on_trigger}` (body frame with the rotating pieces at rest; the last three from the hull's loadout lists of the same
## names), with `crossing_m`, `apart_m` (its barrels' spacing) and `at_point` for one locked ahead, `tubes` and `rounds_a_tube` for a launcher (0: none
## given, so it never runs dry), `captain_apart_s` (a captain's wait from one round to the next), with `tube_mouths` (from its place) and `round_rig` where each tube is seen (`CapitalTubeRounds`). A mount whose weapon has no spec is left out with a warning.
static func of_hardpoints(hardpoints: Dictionary, type_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var weapons: Variant = hardpoints.get("weapons", [])
	if not (weapons is Array):
		return out
	for raw: Variant in weapons:
		var entry: Dictionary = raw if raw is Dictionary else {}
		var kind: String = str(entry.get("kind", ""))
		if not KINDS.has(kind):
			continue
		var weapon: String = str(entry.get("weapon", ""))
		var spec: WeaponSpec = CapitalData.spec_on(String(type_id), weapon)
		if spec == null or spec.beam_kind != WeaponSpec.BEAM_NONE or (kind == "missile") != (spec.warhead != WeaponSpec.WARHEAD_NONE):
			push_warning("CapitalGunMounts: %s's mount %s names %s, which has no %s spec" % [type_id, entry.get("name", ""), weapon, kind])
			continue
		var forward: Vector3 = JsonFile.vec3(entry.get("forward"), Vector3.FORWARD)
		var up: Vector3 = JsonFile.vec3(entry.get("up"), Vector3.UP)
		var m: Dictionary = {"name": str(entry.get("name", "")), "weapon": weapon, "section": str(entry.get("section", "")),
				"kind": kind, "position": JsonFile.vec3(entry.get("position"), Vector3.ZERO), "spec": spec}
		var traverse: float = spec.turret_traverse_deg_s
		if kind == "missile":
			m.merge({"axis": forward, "zero": up, "half_deg": launcher_half_deg(entry, weapon, spec), "on_axis": true,
					"barrel_m": 0.0})
			if CapitalGunArcs.has_arc(entry):
				m.merge(_turning(entry), true)
				traverse = float((entry["arc"] as Dictionary).get("turn_deg_s", traverse))
		elif crosses_ahead(entry):
			var cone: float = CapitalData.aim_cone_deg(String(type_id), weapon)
			m.merge({"axis": forward, "zero": up, "half_deg": cone, "pick_half_deg": cone if cone > 0.0 else FIXED_PICK_MARGIN_DEG, "on_axis": cone <= 0.0,
					"barrel_m": float(entry.get("barrel_m", 0.0)), "crossing_m": float(entry["nearest_crossing_m"]),
					"apart_m": float(entry.get("spread_m", 0.0)), "at_point": bool(entry.get("crosses_at_point", false))})
			traverse = FIXED_AZIMUTH_DEG_S
		elif float(entry.get("traverse_deg", 180.0)) < FIXED_TRAVERSE_DEG and not CapitalGunArcs.has_arc(entry):
			var elevations: Array = entry.get("elevation_deg", [-3.0, 3.0])
			var gimbal: float = maxf(float(entry.get("traverse_deg", 0.0)), maxf(absf(float(elevations[0])), absf(float(elevations[1]))))
			m.merge({"axis": forward, "zero": up, "half_deg": gimbal, "pick_half_deg": gimbal + FIXED_PICK_MARGIN_DEG, "on_axis": true,
					"barrel_m": float(entry.get("barrel_m", 0.0))})
			traverse = FIXED_AZIMUTH_DEG_S
		else:
			var lowest: float = float((entry.get("elevation_deg", [-10.0, 90.0]) as Array)[0])
			m.merge({"axis": up, "zero": forward, "half_deg": 90.0 - lowest, "on_axis": false,
					"barrel_m": float(entry.get("barrel_m", 0.0))})
			m.merge(_turning(entry), true)
		if not m.has("pick_half_deg"):
			m["pick_half_deg"] = m["half_deg"]
		m["packed"] = packed(spec, BeamMounts.damage_scale(type_id, spec), traverse)
		m["spread"] = CapitalData.hull_lists(String(type_id), "spread_targets", weapon)
		m["capitals_only"] = CapitalData.hull_lists(String(type_id), "capitals_only", weapon)
		m["on_trigger"] = CapitalData.hull_lists(String(type_id), "on_trigger", weapon)
		m["in_sequence"] = CapitalData.hull_lists(String(type_id), "in_sequence", weapon)
		if kind == "missile":
			var tubes: Dictionary = (CapitalData.hull_entry(String(type_id)).get("tubes", {}) as Dictionary).get(weapon, {})
			m["tubes"] = int(tubes.get("a_launcher", 0))
			m["rounds_a_tube"] = int(tubes.get("rounds_a_tube", 0))
			m["captain_apart_s"] = float(tubes.get("captain_apart_s", m["spec"].launch_apart_s))
			m["tube_mouths"] = PackedVector3Array((entry.get("tube_mouths", []) as Array).map(func(at: Variant) -> Vector3:
				return JsonFile.vec3(at, Vector3.ZERO) - (m["position"] as Vector3)))
			m["round_rig"] = str(entry.get("round_rig", ""))
		if entry.has("rides"):
			m["rides"] = str(entry["rides"])
			m["rides_rig"] = CapitalGunHouse.rig_of(hardpoints, m["rides"])
		out.append(m)
	return out


## Whether a gun's or beam's hardpoint is locked ahead with its shots crossing at the target's range: it asks for it and the
## build worked out how near they may cross.
static func crosses_ahead(entry: Dictionary) -> bool:
	return bool(entry.get("crosses_ahead", false)) and entry.has("nearest_crossing_m")


## The names of `hardpoints`' turrets that lie folded until their ship fights (`folds`), in the order the native rows hold them: the
## guns, then the interceptors.
static func folding(hardpoints: Dictionary) -> PackedStringArray:
	var guns := PackedStringArray()
	var batteries := PackedStringArray()
	for raw: Variant in hardpoints.get("weapons", []):
		var entry: Dictionary = raw if raw is Dictionary else {}
		if bool(entry.get("folds", false)) and CapitalGunArcs.has_arc(entry):
			(batteries if str(entry.get("kind", "")) == "interceptor" else guns).append(str(entry.get("name", "")))
	guns.append_array(batteries)
	return guns


## Every interceptor mount of `hardpoints` for hull `type_id`, in the file's order, as `of_hardpoints` gives the guns: its base's
## `up` is the axis, `forward` azimuth 0, the cone its elevation range above the base (the usual 0 to 90: a hemisphere).
static func interceptors_of(hardpoints: Dictionary, type_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var weapons: Variant = hardpoints.get("weapons", [])
	if not (weapons is Array):
		return out
	for raw: Variant in weapons:
		var entry: Dictionary = raw if raw is Dictionary else {}
		if str(entry.get("kind", "")) != "interceptor":
			continue
		var weapon: String = str(entry.get("weapon", ""))
		var spec: WeaponSpec = CapitalData.spec_on(String(type_id), weapon)
		if spec == null or spec.role != &"pd":
			push_warning("CapitalGunMounts: %s's mount %s names %s, which has no interceptor spec" % [type_id, entry.get("name", ""),
					weapon])
			continue
		var lowest: float = float((entry.get("elevation_deg", [0.0, 90.0]) as Array)[0])
		var m: Dictionary = {"name": str(entry.get("name", "")), "weapon": weapon, "section": str(entry.get("section", "")),
				"kind": "interceptor", "position": JsonFile.vec3(entry.get("position"), Vector3.ZERO), "spec": spec,
				"axis": JsonFile.vec3(entry.get("up"), Vector3.UP), "zero": JsonFile.vec3(entry.get("forward"), Vector3.FORWARD),
				"half_deg": 90.0 - lowest, "pick_half_deg": 90.0 - lowest, "on_axis": false,
				"barrel_m": float(entry.get("radius_m", INTERCEPTOR_BARREL_M)),
				"packed": packed(spec, 1.0, spec.turret_traverse_deg_s)}
		m.merge(_turning(entry), true)
		out.append(m)
	return out


## A launcher's arc, half angle in degrees: the mount's own `arc_deg` (a half angle), else half its weapon's (a full arc), else a
## 120 deg for a missile (`MISSILE_ARC_HALF_DEG`) and 45 deg for a torpedo.
static func launcher_half_deg(entry: Dictionary, weapon: String, spec: WeaponSpec) -> float:
	if entry.has("arc_deg"):
		return float(entry["arc_deg"])
	var row: Dictionary = CapitalData.weapon_entry(weapon)
	if row.has("arc_deg"):
		return 0.5 * float(row["arc_deg"])
	return TORPEDO_ARC_HALF_DEG if spec.warhead == WeaponSpec.WARHEAD_TORPEDO else MISSILE_ARC_HALF_DEG


## `spec`'s numbers for the native rows, damage times `scale` and the azimuth turning at `traverse_deg_s`: launcher, role,
## damage, barrels, burst shots and spacing, cycle, speed, range, lifetime, hit radius, spread, traverse, elevation rate,
## guidance gain and turn, warhead, the bolts' look, the interceptor pulses one of its shots takes (`toughness`, Q81), and for a
## round that speeds up its launch speed, how long until full speed (0: none), its turn at launch and how far it comes straight out. One let go
## `from_rack` speeds up no more.
static func packed(spec: WeaponSpec, scale: float, traverse_deg_s: float, from_rack: bool = false) -> PackedFloat64Array:
	return PackedFloat64Array([1.0 if spec.warhead != WeaponSpec.WARHEAD_NONE else 0.0, maxi(ROLES.find(spec.role), 0),
			spec.damage * scale, maxi(spec.barrels, 1), maxi(spec.burst_shots, 1), spec.burst_spacing_s, spec.shot_interval_s,
			spec.muzzle_speed_mps, spec.turret_range_m, spec.lifetime_s, spec.hit_radius_m, spec.turret_spread_deg,
			traverse_deg_s, spec.turret_elevation_deg_s, spec.missile_nav_gain, spec.missile_turn_rad_s, spec.warhead,
			BoltMesh.look_for(spec), maxi(spec.toughness, 1), spec.launch_speed_mps, 0.0 if from_rack else spec.speed_up_s, spec.launch_turn_rad_s,
			spec.launch_straight_m])


# What a pair that turns through an arc changes in its mount, and the model that turns; empty for the rest.
static func _turning(entry: Dictionary) -> Dictionary:
	var out: Dictionary = CapitalGunArcs.of_entry(entry)
	if not out.is_empty():
		out["rig"] = str(entry.get("rig", ""))
		out["folds"] = bool(entry.get("folds", false))
	return out
