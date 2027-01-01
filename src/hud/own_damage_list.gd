class_name OwnDamageList
extends RefCounted
## What is damaged or lost of the ship the player flies, for the lines beside its wireframe, pure: a capital's parts by kind (how many of
## them still stand, or how whole they are) and its hurt sections; a fighter's hurt zones; a small craft's drive and turrets. The worst
## first, and nothing for what is whole. A line is `{label, state, severity}`, `severity` 0 (whole) to 1 (gone).

const LOST: String = "LOST"
## Less than this is no damage worth a line.
const LEAST: float = 0.01
## What a fighter's zones are called, by layout and zone (`DamageZones`).
const ZONES: Dictionary[DamageZones.Layout, Array] = {
	DamageZones.Layout.X_FIGHTER: ["CABIN", "UPPER LEFT", "UPPER RIGHT", "LOWER LEFT", "LOWER RIGHT"],
	DamageZones.Layout.DELTA: ["CENTER", "LEFT WING", "RIGHT WING"],
}
## The same for a capital's weapon mounts that fire by themselves, by hardpoint kind; those on the trigger go by their mode's name.
const MOUNTS: Dictionary[String, String] = {"turret": "TURRETS", "interceptor": "INTERCEPTORS", "beam": "BEAM TURRETS", "missile": "LAUNCHERS",
		"mine": "MINE LAYERS"}
## How a section's side is told at the end of its name.
const SIDES: Dictionary[String, String] = {"_r": " RIGHT", "_l": " LEFT"}
## Words that have a shorter one for a place where the whole label finds no room.
const SHORT: Dictionary[String, String] = {"LAUNCH BAYS": "BAYS", "INTERCEPTORS": "INTERC.", "BEAM TURRETS": "BEAM TUR.", "MINE LAYERS": "MINES",
		"TORPEDOES": "TORPED.", "LAUNCHERS": "LAUNCH.", "COLLAPSER": "COLLAPS.", " RIGHT": " R", " LEFT": " L"}


## A capital's lines; `weapons` names the mounts on its trigger.
static func of_capital(damage: CapitalDamage, weapons: FlownWeapons = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for kind: String in [CapitalSubsystems.BRIDGE, CapitalSubsystems.REACTOR, CapitalSubsystems.ENGINES, CapitalSubsystems.BAYS]:
		var shares := PackedFloat32Array()
		for part: Dictionary in CapitalSubsystems.parts_of(damage, kind):
			shares.append(float(part["fraction"]) if bool(part["standing"]) else 0.0)
		_add(out, CapitalSubsystems.GROUP_LABELS[kind], shares)
	var mounts: Dictionary[String, PackedFloat32Array] = {}
	var guns: Dictionary[String, PackedFloat32Array] = {}  # a weapon that is one gun -> its muzzles
	for name: String in damage.mounts:
		var m: CapitalMount = damage.mounts[name]
		var s: CapitalSection = damage.sections.get(m.section)
		var label: String = weapons.label_of(name) if weapons != null else ""
		label = label if not label.is_empty() else str(MOUNTS.get(m.kind, ""))
		if label.is_empty():
			continue
		var shares: PackedFloat32Array = mounts.get(label, PackedFloat32Array())
		var share: float = clampf(m.hp / maxf(m.max_hp, 0.001), 0.0, 1.0) if m.alive and (s == null or not s.lost()) else 0.0
		if CapitalData.one_weapon(m.weapon).is_empty():
			shares.append(share)
			mounts[label] = shares
		else:
			guns.get_or_add(label, PackedFloat32Array())
			guns[label].append(share)
	for label: String in guns:
		var left: float = Array(guns[label]).reduce(func(sum: float, share: float) -> float: return sum + share, 0.0)
		_add(out, label, PackedFloat32Array([left / float(guns[label].size())]))
	for label: String in mounts:
		_add(out, label, mounts[label])
	for name: String in damage.sections:
		var s: CapitalSection = damage.sections[name]
		if not s.is_subsystem():
			_add(out, section_label(name), PackedFloat32Array([0.0 if s.lost() else s.fraction()]))
	return _worst_first(out)


## A fighter's lines from its zones' `severities`, or a small craft's from its `parts`.
static func of_craft(layout: DamageZones.Layout, severities: PackedFloat32Array, parts: CraftParts = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var names: Array = ZONES.get(layout, [])
	for zone: int in mini(names.size(), severities.size()):
		_add(out, names[zone], PackedFloat32Array([1.0 - severities[zone]]))
	if parts != null:
		_add(out, "DRIVE", PackedFloat32Array([parts.engine_hp / maxf(parts.engine_max, 0.001)]))
		_add(out, "TURRETS", PackedFloat32Array(Array(parts.gun_hp).map(func(hp: float) -> float: return hp / maxf(parts.gun_max, 0.001))))
	return _worst_first(out)


## "wing_r" as the HUD says it: "WING RIGHT".
static func section_label(name: String) -> String:
	for side: String in SIDES:
		if name.ends_with(side):
			return name.trim_suffix(side).replace("_", " ").to_upper() + SIDES[side]
	return name.replace("_", " ").to_upper()


## `label` in its shorter words.
static func short_of(label: String) -> String:
	for word: String in SHORT:
		label = label.replace(word, SHORT[word])
	return label


## The `room` lines there is place for: with more, the last one says how many are left out.
static func shown(lines: Array[Dictionary], room: int) -> Array[Dictionary]:
	if lines.size() <= room or room < 1:
		return lines if room > 0 else ([] as Array[Dictionary])
	var out: Array[Dictionary] = lines.slice(0, room - 1)
	out.append({"label": "+%d MORE" % (lines.size() - out.size()), "state": "", "severity": float(lines[room - 1]["severity"])})
	return out


# One line for the parts of one kind, `shares` how whole each is: how many stand once one is lost, else how whole they are together.
static func _add(out: Array[Dictionary], label: String, shares: PackedFloat32Array) -> void:
	if shares.is_empty():
		return
	var stand: int = 0
	var left: float = 0.0
	for share: float in shares:
		stand += 1 if share > 0.0 else 0
		left += clampf(share, 0.0, 1.0)
	var severity: float = 1.0 - left / float(shares.size())
	if severity < LEAST:
		return
	var state: String = LOST if stand == 0 else "%d/%d" % [stand, shares.size()] if stand < shares.size() else "%d%%" % clampi(roundi(100.0 - 100.0 * severity), 1, 99)
	out.append({"label": label, "state": state, "severity": severity})


# Parts of one severity keep their order.
static func _worst_first(lines: Array[Dictionary]) -> Array[Dictionary]:
	var order: Array = range(lines.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var by: float = float(lines[a]["severity"]) - float(lines[b]["severity"])
		return by > 0.0 if not is_zero_approx(by) else a < b)
	var out: Array[Dictionary] = []
	out.assign(order.map(func(i: int) -> Dictionary: return lines[i]))
	return out
