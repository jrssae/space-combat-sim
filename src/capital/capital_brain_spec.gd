class_name CapitalBrainSpec
extends RefCounted
## A capital ship as its native helm and brain take it (M10-T16, D12.10): the numbers `ScsSimCore.capital_add` reads, built
## from the ship's flight spec, its mounts (guns, launchers, interceptors, beams) and its subsystems (engines, bays, reactor,
## bridge), with the class's worth and the faction's doctrine from `capitals.json` (`capital_brain`). Pure.

## Mount shapes and roles as the brain numbers them (`capital_brain.rs`).
const MOUNT_TURRET: int = 0
const MOUNT_FIXED: int = 1
const MOUNT_LAUNCHER: int = 2
const MOUNT_BEAM: int = 3
const MOUNT_PD: int = 4
const MOUNT_HINGED: int = 5
const ROLE_AF: int = 0
const ROLE_DUAL: int = 1
const ROLE_AC: int = 2
const ROLE_PD: int = 3
## How a mount stands (`works`): lost, working, or a launcher that has no round left.
const LOST: int = 0
const WORKS: int = 1
const DRY: int = 2
const POINT_ENGINE: int = 0
const POINT_BAY: int = 1
const POINT_REACTOR: int = 2
const POINT_BRIDGE: int = 3
const POINT_MAGAZINE: int = 4
const POINT_SECTION: int = 5
## `ScsSimCore.MOUNT_LEN` and `POINT_LEN`.
const MOUNT_LEN: int = 12
const POINT_LEN: int = 8
## A nozzle or a bay's mouth as a part to aim at: this far round its place when its hardpoint names no size, m.
const PART_HALF_M: float = 10.0
## Two points nearer each other than this are one, m: the core works in 64 bits and rounds its own way.
const SAME_M: float = 0.001
## `capital_set_tuning`'s keys, in order, with their defaults.
const TUNING_KEYS: Array[String] = ["think_hz", "engage_share", "approach_mps", "arrive_s", "sensor_m", "screen_min_m",
		"screen_max_m", "withdraw_hull", "withdraw_reactor", "outgunned_ratio", "keep_bonus", "attitude_margin", "launch_m",
		"clear_shot_wait_s", "clear_shot_most_m", "leave_mps", "apart_m"]
const TUNING_DEFAULTS: Array[float] = [5.0, 0.7, 40.0, 30.0, 30000.0, 800.0, 1200.0, 0.3, 0.5, 1.5, 1.25, 1.1, 15000.0, 3.0, 9000.0, 40.0, 150.0]


## The helm's numbers for a hull flying `flight_spec` with `layout`'s nozzles: gravitic, retros (0 none, 1 it brakes on them, 2
## weak: it turns about to brake), a_main, a_retro, a_rcs x and
## y, rate max (3), alpha max (3).
static func helm_numbers(flight_spec: ShipSpec, layout: ThrusterLayout) -> PackedFloat64Array:
	var cap: ShipCapability = ShipCapability.from_spec(flight_spec, layout)
	var retros: float = 1.0 if CapitalPropulsion.has_retros(flight_spec) else 2.0 if CapitalPropulsion.has_weak_retros(flight_spec) else 0.0
	return PackedFloat64Array([1.0 if CapitalPropulsion.is_gravitic(flight_spec) else 0.0, retros, cap.a_main, cap.a_retro, cap.a_rcs.x, cap.a_rcs.y,
			cap.rate_max_rad.x, cap.rate_max_rad.y, cap.rate_max_rad.z, cap.alpha_max_rad.x, cap.alpha_max_rad.y,
			cap.alpha_max_rad.z])


## The brain's numbers for `ship`: hull points, its class's worth, its faction's doctrine (threat and value weights, cripple),
## whether it carries fighters, whether its loadout has it fight bow-on (`fights_bow_on`), whether it is a civilian and how
## near it attacks any craft (`CapitalData.hunts_m`).
static func brain_numbers(ship: CapitalShip) -> PackedFloat64Array:
	var data: Dictionary = CapitalData.table("capital_brain")
	var values: Dictionary = data.get("class_value", {}) if data.get("class_value") is Dictionary else {}
	var value: float = float(values.get(String(ship.capital_class), values.get("capital", 2.0)))
	var d: Dictionary = doctrine(ship.faction)
	var carrier: bool = ship.hangar != null or not (ship.hardpoints().get("bays", []) as Array).is_empty() or WarshipRacks.of(ship) != null
	return PackedFloat64Array([ship.spec.hull_max, value, float(d["threat_w"]), float(d["value_w"]),
			1.0 if bool(d["cripple"]) else 0.0, 1.0 if carrier else 0.0,
			1.0 if bool(CapitalData.hull_entry(String(ship.type_id)).get("fights_bow_on", false)) else 0.0, 1.0 if ship.civilian else 0.0,
			CapitalData.hunts_m(ship.type_id, ship.faction)])


## `faction`'s doctrine: `{threat_w, value_w, cripple}`, the file's `default` for a faction it does not list.
static func doctrine(faction: StringName) -> Dictionary:
	var table: Variant = CapitalData.table("capital_brain").get("doctrine")
	var all: Dictionary = table if table is Dictionary else {}
	var found: Variant = all.get(String(Factions.people(faction)), all.get("default"))
	var d: Dictionary = found if found is Dictionary else {}
	return {"threat_w": float(d.get("threat_w", 1.0)), "value_w": float(d.get("value_w", 1.0)), "cripple": bool(d.get("cripple", false))}


## The fighters' runs' keys (`fighter_runs`), in the order `capital_set_tuning` takes them after `TUNING_KEYS`.
const RUN_KEYS: Array[String] = ["fire_from_m", "fire_to_m", "circle_to_m", "dart_s", "burst_s", "station_dart_s", "hauler_dart_s", "open_m", "replan_s", "regroup_m"]
const RUN_DEFAULTS: Array[float] = [1500.0, 350.0, 700.0, 3.6, 0.8, 11.0, 0.4, 3000.0, 2.0, 5000.0]


## The raiders' runs' keys (`raiders`), after the fighters': how they stop a civilian ship (`native/src/prey.rs`).
const RAIDER_KEYS: Array[String] = ["fire_from_m", "hold_m", "open_m", "replan_s", "shot_at_s", "astern_deg", "part_m"]
const RAIDER_DEFAULTS: Array[float] = [550.0, 400.0, 800.0, 2.0, 5.0, 45.0, 20.0]


## The shared numbers (`capital_set_tuning`), the file's where it has them: the brain's, the fighters' runs', the raiders'.
static func tuning() -> PackedFloat64Array:
	var data: Dictionary = CapitalData.table("capital_brain")
	var out := PackedFloat64Array()
	for i: int in TUNING_KEYS.size():
		out.append(float(data.get(TUNING_KEYS[i], TUNING_DEFAULTS[i])))
	var runs: Dictionary = data.get("fighter_runs", {}) if data.get("fighter_runs") is Dictionary else {}
	for i: int in RUN_KEYS.size():
		out.append(float(runs.get(RUN_KEYS[i], RUN_DEFAULTS[i])))
	var raiders: Dictionary = data.get("raiders", {}) if data.get("raiders") is Dictionary else {}
	for i: int in RAIDER_KEYS.size():
		out.append(float(raiders.get(RAIDER_KEYS[i], RAIDER_DEFAULTS[i])))
	return out


## `ship`'s mounts as the brain weighs them, in a fixed order: `{names, packed}` with `ScsSimCore.MOUNT_LEN` numbers each
## but the gun that takes all power, which it does not count on (place, axis, cone half angle in degrees, dps, range, shape, role, works), and `aims`, solid hull at each one's base.
static func mounts(ship: CapitalShip) -> Dictionary:
	var out: Dictionary = _weapons(ship)
	out["aims"] = CapitalAimPoints.nearest(ship, _places(out["packed"], MOUNT_LEN))
	return out


## Whether `ship` was built with weapons against capitals, or against both kinds, and has none left that works: its brain runs then, whatever else is whole
## (`retreat::disarmed`).
static func is_disarmed(ship: CapitalShip) -> bool:
	var packed: PackedFloat64Array = _weapons(ship)["packed"]
	var had: bool = false
	for k: int in range(0, packed.size(), MOUNT_LEN):
		if int(packed[k + 10]) in [ROLE_DUAL, ROLE_AC] and packed[k + 7] > 0.0:
			had = true
			if packed[k + 11] == WORKS:
				return false
	return had


# `mounts` without its points to aim at.
static func _weapons(ship: CapitalShip) -> Dictionary:
	var names := PackedStringArray()
	var packed := PackedFloat64Array()
	var hardpoints: Dictionary = ship.hardpoints()
	var dry: PackedStringArray = _dry(ship)
	var guns: Array[Dictionary] = CapitalGunMounts.of_hardpoints(hardpoints, ship.type_id)
	for m: Dictionary in guns:
		var p: PackedFloat64Array = m["packed"]
		var kind: int = MOUNT_TURRET
		if p[0] > 0.5:
			kind = MOUNT_LAUNCHER
		elif bool(m["on_axis"]):
			kind = MOUNT_HINGED if m.has("arc") or m.get("at_point", false) else MOUNT_FIXED  # these find a target's height by themselves
		var dps: float = p[2] * p[3] * p[4] / maxf(p[6], 0.01) * maxi(int(m.get("tubes", 1)), 1)
		if float(m.get("captain_apart_s", 0.0)) > (m["spec"] as WeaponSpec).launch_apart_s:  # its captain holds more tubes than that back
			var alike: int = guns.filter(func(other: Dictionary) -> bool: return other["weapon"] == m["weapon"]).size()
			dps = minf(dps, p[2] * p[3] * p[4] / (float(m["captain_apart_s"]) * alike))
		_add(names, packed, m["name"], m["position"], m.get("cone_axis", m["axis"]), m.get("cone_half_deg", m["half_deg"]), dps, p[8], kind, int(p[1]), ship, dry)
	for m: Dictionary in CapitalGunMounts.interceptors_of(hardpoints, ship.type_id):
		_add(names, packed, m["name"], m["position"], m.get("cone_axis", m["axis"]), m.get("cone_half_deg", m["half_deg"]), 0.0, 0.0, MOUNT_PD, ROLE_PD, ship)
	for m: Dictionary in BeamMounts.of_hardpoints(hardpoints, ship.type_id):
		if (m["spec"] as WeaponSpec).takes_all_power():
			continue
		var b: PackedFloat64Array = m["packed"]
		var cycle: float = maxf(b[4], 0.01)
		var dps: float = b[1] / cycle if int(b[0]) == WeaponSpec.BEAM_PULSED else b[2] * b[3] / cycle
		_add(names, packed, m["name"], m["position"], m.get("cone_axis", m["forward"]), m.get("cone_half_deg", m["arc_half_deg"]), dps, b[6], MOUNT_BEAM,
				maxi(CapitalGunMounts.ROLES.find((m["spec"] as WeaponSpec).role), ROLE_AF), ship)
	return {"names": names, "packed": packed}


## `ship`'s parts as attackers and its brain aim at them: `{keys, packed}` with `ScsSimCore.POINT_LEN` numbers each (place,
## kind, works, half extents): the engines, the bays and every section of the hull (the reactor, bridge and magazine as vital
## ones); a key is `engine:<name>`, `bay:<name>`, `section:<name>`. `aims` is the point to aim at each, inside the collision.
static func points(ship: CapitalShip) -> Dictionary:
	var keys := PackedStringArray()
	var packed := PackedFloat64Array()
	var hardpoints: Dictionary = ship.hardpoints()
	for raw: Variant in hardpoints.get("engines", []):
		var e: Dictionary = raw
		var r: float = float(e.get("radius_m", PART_HALF_M))
		_point(keys, packed, "engine:%s" % e.get("name", ""), JsonFile.vec3(e.get("position")), POINT_ENGINE,
				ship.damage.engine_works(str(e.get("name", ""))), Vector3(r, r, r))
	for raw: Variant in hardpoints.get("bays", []):
		var b: Dictionary = raw
		var mouth: Array = b.get("mouth_m", [2.0 * PART_HALF_M, 2.0 * PART_HALF_M])
		_point(keys, packed, "bay:%s" % b.get("name", ""), JsonFile.vec3(b.get("exit", b.get("position"))), POINT_BAY,
				ship.damage.bay_works(str(b.get("name", ""))), Vector3(0.5 * float(mouth[0]), 0.5 * float(mouth[1]), PART_HALF_M))
	var pivots: Dictionary = {}
	for rotor: CapitalRotor in ship.rotors:
		pivots[rotor.piece_name] = rotor.pivot
	for name: String in ship.damage.sections:
		var s: CapitalSection = ship.damage.sections[name]
		var kind: int = {CapitalSection.REACTOR: POINT_REACTOR, CapitalSection.BRIDGE: POINT_BRIDGE,
				CapitalSection.MAGAZINE: POINT_MAGAZINE}.get(s.kind, POINT_SECTION)
		var aim: AABB = largest_volume_box(ship.sections, name, s.box, pivots)
		_point(keys, packed, "section:%s" % name, aim.get_center(), kind, not s.lost(), 0.5 * aim.size)
	var aims: PackedVector3Array = CapitalAimPoints.nearest(ship, _places(packed, POINT_LEN))
	var solid: Dictionary[String, Vector3] = CapitalAimPoints.sections(ship)
	for k: int in keys.size():
		if keys[k].begins_with("section:"):
			var middle := Vector3(packed[k * POINT_LEN], packed[k * POINT_LEN + 1], packed[k * POINT_LEN + 2])
			var point: Vector3 = solid.get(keys[k].trim_prefix("section:"), aims[k])
			aims[k] = middle if point.distance_to(middle) < SAME_M else point  # solid there: that very point
	return {"keys": keys, "packed": packed, "aims": aims}


## Where to aim on section `name`: the box round its largest collision volume (maintainer, 2026-11-29). A section's own box
## can be mostly open space (an Omega's fuel section is two tanks with a gap between), so its centre may be nothing to hit.
## In the hull's frame with the rotating pieces at rest, as the section's box: a rotating piece's volumes sit in its own frame,
## moved by its pivot (`pivots`, piece name to pivot). `fallback` (the section's box) when the collision has no volumes for it.
static func largest_volume_box(sections: CapitalSections, name: String, fallback: AABB, pivots: Dictionary = {}) -> AABB:
	if sections == null:
		return fallback
	var best: AABB = fallback
	var best_volume: float = -1.0
	for entry: Dictionary in sections.pieces:
		if entry["name"] != name:
			continue
		var offset: Vector3 = pivots.get(entry["piece"], Vector3.ZERO)
		for v: HitShape in entry["hit_volumes"]:
			var box: Array = volume_box(v)
			if float(box[1]) > best_volume:
				best_volume = box[1]
				best = box[0]
				best.position += offset
	return best


## Collision volume `v`'s box in its piece's frame and how much it holds, m3: `[AABB, float]`.
static func volume_box(v: HitShape) -> Array:
	var half: Vector3 = v.half_extents
	var volume: float = 8.0 * half.x * half.y * half.z
	if v.kind != HitShape.Kind.BOX:
		half = Vector3(v.radius, v.half_segment + v.radius, v.radius)
		volume = PI * v.radius * v.radius * (2.0 * v.half_segment + 4.0 / 3.0 * v.radius)
	return [v.transform * AABB(-half, 2.0 * half), volume]


## Which of `mount_names` (`WORKS`, `LOST` or `DRY`) and `point_keys` still work on `ship`, a byte each (`capital_set_works`).
static func works(ship: CapitalShip, mount_names: PackedStringArray, point_keys: PackedStringArray) -> Array[PackedByteArray]:
	var m := PackedByteArray()
	var dry: PackedStringArray = _dry(ship)
	for name: String in mount_names:
		m.append(_stands(ship, name, dry))
	var p := PackedByteArray()
	for key: String in point_keys:
		var parts: PackedStringArray = key.split(":", true, 1)
		var ok: bool = false
		match parts[0]:
			"engine":
				ok = ship.damage.engine_works(parts[1])
			"bay":
				ok = ship.damage.bay_works(parts[1])
			_:
				var s: CapitalSection = ship.damage.sections.get(parts[1])
				ok = s != null and not s.lost()
		p.append(1 if ok else 0)
	return [m, p]


## The reactor's share (the weakest reactor section's points left; 1 with none) and the main engines live and in all.
static func status(ship: CapitalShip) -> Array:
	var reactor: float = 1.0
	for name: String in ship.damage.sections:
		var s: CapitalSection = ship.damage.sections[name]
		if s.kind == CapitalSection.REACTOR:
			reactor = minf(reactor, 0.0 if s.lost() else s.fraction())
	var total: int = (ship.hardpoints().get("engines", []) as Array).size()
	return [reactor, ship.damage.live_engines().size(), total]


# `ship`'s launchers that have no round left.
static func _dry(ship: CapitalShip) -> PackedStringArray:
	var guns: CapitalGuns = CapitalGuns.of(ship.get_parent())
	return guns.tubes.dry(ship) if guns != null else PackedStringArray()


static func _stands(ship: CapitalShip, name: String, dry: PackedStringArray) -> int:
	return LOST if not ship.mount_works(name) else DRY if dry.has(name) else WORKS


static func _add(names: PackedStringArray, packed: PackedFloat64Array, name: String, at: Vector3, axis: Vector3, half_deg: float,
		dps: float, range_m: float, kind: int, role: int, ship: CapitalShip, dry := PackedStringArray()) -> void:
	names.append(name)
	packed.append_array([at.x, at.y, at.z, axis.x, axis.y, axis.z, half_deg, dps, range_m, kind, role,
			_stands(ship, name, dry)])


static func _point(keys: PackedStringArray, packed: PackedFloat64Array, key: String, at: Vector3, kind: int, ok: bool,
		half: Vector3) -> void:
	keys.append(key)
	packed.append_array([at.x, at.y, at.z, kind, 1.0 if ok else 0.0, half.x, half.y, half.z])


# The places of the parts in `packed`, `stride` numbers each.
static func _places(packed: PackedFloat64Array, stride: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i: int in range(0, packed.size(), stride):
		out.append(Vector3(packed[i], packed[i + 1], packed[i + 2]))
	return out
