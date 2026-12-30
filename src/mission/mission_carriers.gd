class_name MissionCarriers
extends RefCounted
## A raid's named carrier across a checkpoint (`MissionCheckpoint`). It outlives its raiders for a while (it stands off, then runs
## until its drive has recharged), and destroying it may be an objective, so one still in play is kept: its place, its damage and
## what its drive still needs. A restart puts it back at rest and fleeing, which is all a carrier does once its raid is over. The
## raiders back on its cradles are out of the fight and are not kept.

## What each entry holds; `problem` checks a saved one.
const NUMBERS: Array[String] = ["drive_left_s", "hull"]


## The carriers of `stage` in play now: `[{name, class, faction, at: [x, y, z, nose x, y, z], drive_left_s, hull, parts, options}]`,
## places in meters from `origin`; `parts` is the points left of each damaged section, engine and bay.
static func keep(stage: MissionStage, origin: UniversePos) -> Array:
	var out: Array = []
	for run: CarrierRun in CarrierJumps.attach(stage.world).runs():
		var cap := run.carrier as CapitalShip
		var name: String = str(run.options.get("name", ""))
		if cap == null or name.is_empty() or stage.pose_of(name) == null:
			continue
		var at: Vector3 = origin.offset_to(stage.world.to_universe(cap.global_position))
		var nose: Vector3 = -cap.global_basis.z.normalized()
		# One already flying into its point had its drive full: it opens another.
		var left_s: float = 0.0 if run.state == CarrierRun.State.LEAVING else JumpCapability.recharge_left_s(cap, SimClock.now())
		out.append({"name": name, "class": String(cap.carrier_class()), "faction": String(run.faction),
				"at": [at.x, at.y, at.z, nose.x, nose.y, nose.z], "drive_left_s": left_s, "hull": cap.damage.hull_hp,
				"parts": _damaged(cap.damage), "options": run.options.duplicate(true)})
	return out


## Puts the carriers of `kept` back into `stage`.
static func put_back(stage: MissionStage, kept: Array, origin: UniversePos) -> void:
	var jumps: CarrierJumps = CarrierJumps.attach(stage.world)
	var now: float = SimClock.now()
	for entry: Dictionary in kept:
		var cap := jumps.fleet.take(StringName(str(entry["class"]))) as CapitalShip
		if cap == null:
			push_warning("Mission: no free carrier for %s" % entry["name"])
			continue
		var run := CarrierRun.new()
		run.carrier = cap
		run.pool = stage.jumps
		run.faction = StringName(str(entry["faction"]))
		run.options = CarrierTactics.options(entry["options"])
		var at: Array = entry["at"]
		var nose := Vector3(float(at[3]), float(at[4]), float(at[5]))
		var place: Vector3 = stage.world.universe_to_local(origin.plus_local(Vector3(float(at[0]), float(at[1]), float(at[2]))))
		var up: Vector3 = Vector3.UP if absf(nose.dot(Vector3.UP)) < 0.99 else Vector3.BACK
		jumps.fleet.unpark(cap, run.faction, Transform3D(Basis.looking_at(nose, up), place), stage.world.rest_velocity())
		cap.targetable.display_name = str(entry["name"])
		cap.jump_drive.spend(now, float(entry["drive_left_s"]))
		_hurt(cap, float(entry["hull"]), entry["parts"])
		run.raid_ended = true
		run.flee_reason = CarrierTactics.FLEE_RAID_OVER
		run.state = CarrierRun.State.FLEEING
		run.started_s = now
		run.state_at_s = now
		run.weave_seed = hash(str(entry["name"]))
		jumps.runs().append(run)
		jumps.set_physics_process(true)
		stage.register_carrier(run)


## Why `kept`, read from a file, is not what `keep` writes, or "".
static func problem(kept: Variant) -> String:
	if not (kept is Array):
		return "carriers must be a list"
	for raw: Variant in kept as Array:
		if not (raw is Dictionary):
			return "a carrier must be an object"
		var entry: Dictionary = raw
		if str(entry.get("name", "")).is_empty() or not CarrierPool.HULLS.has(StringName(str(entry.get("class", "")))) \
				or not Factions.is_known(StringName(str(entry.get("faction", "")))) or not MissionCheckpoint.is_pose(entry.get("at")) \
				or NUMBERS.any(func(key: String) -> bool: return not MissionCheckpoint.is_number(entry.get(key))):
			return "carrier '%s' is not whole" % entry.get("name", "")
		if not MissionCheckpoint.is_table(entry.get("parts"), MissionCheckpoint.is_number) or not MissionCheckpoint.is_table(
				entry.get("options"), func(v: Variant) -> bool: return MissionCheckpoint.is_number(v) or v is String or v is StringName or v is bool):
			return "carrier '%s' has no whole damage or options" % entry["name"]
	return ""


# The points left of each section (by name), engine and bay (`engine:<name>`, `bay:<name>`) that is not whole; 0 for a lost one.
static func _damaged(damage: CapitalDamage) -> Dictionary:
	var out: Dictionary = {}
	for name: String in damage.sections:
		var section: CapitalSection = damage.sections[name]
		if section.hp < section.max_hp or section.lost():
			out[name] = 0.0 if section.lost() else section.hp
	for list: Dictionary in [damage.engines, damage.bays]:
		for name: String in list:
			var part: CapitalPart = list[name]
			if part.hp < part.max_hp or not part.alive:
				out["%s:%s" % [part.kind, name]] = part.hp if part.alive else 0.0
	return out


# Takes `cap`, whole from its pool, down to the points left that `_damaged` noted, with no hit and no explosion.
static func _hurt(cap: CapitalShip, hull_hp: float, parts: Dictionary) -> void:
	var damage: CapitalDamage = cap.damage
	damage.hull_hp = clampf(hull_hp, 1.0, damage.hull_max)
	cap.damageable.hull.hp = damage.hull_hp
	for key: String in parts:
		var hp: float = float(parts[key])
		var section: CapitalSection = damage.sections.get(key)
		if section != null:
			section.hp = clampf(hp, 0.0, section.max_hp)
			section.state = CapitalSection.State.DAMAGED if hp > 0.0 else CapitalSection.State.DISABLED
			damage.section_changed.emit(key, section.state)
			continue
		var part := damage.part_of(key) as CapitalPart
		if part != null:
			part.hp = clampf(hp, 0.0, part.max_hp)
			part.alive = hp > 0.0
	damage.drive_changed.emit()
