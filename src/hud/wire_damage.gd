class_name WireDamage
extends RefCounted
## How the HUD's damage wireframes split a hull's lines and colour them, pure. A zone is what one colour stands
## for: a fighter's main components (`DamageZones`, the zone a hit at that point is booked to), a capital's sections (each line
## in the section nearest its middle, as `CapitalDamage` books a hit there) and then its weapon kinds (the targeting kinds: turrets, beams and
## missiles, drawn as small crosses at the mounts), Babylon 5's sections (the nearest section box), or the whole hull for a ship
## with no zones. `severities` turn the live damage into 0 (untouched) to 1 (gone) a zone; `colors` into the HUD's damage
## colours (`HudLayout.damage_color`).

## A mark's half size, as a share of the hull's bounding radius.
const MARK_SHARE: float = 0.025
## The weapon kinds a capital's marks stand for, after its sections.
const MOUNT_KINDS: Array[String] = [CapitalSubsystems.TURRETS, CapitalSubsystems.BEAMS, CapitalSubsystems.MISSILES]
## A section that heals swings from its damage color to an unhurt one's and back in this time, s, in this many steps: the drawing is
## made again at each.
const PULSE_S: float = 1.5
const PULSE_STEPS: int = 8

## Zones it colours (lines and marks).
var zone_count: int = 1
## Marks drawn as small crosses: `{zone, point}`, the point in the hull's frame.
var marks: Array[Dictionary] = []

var _zone_of: Callable = Callable()


## One zone, the whole hull.
static func whole() -> WireDamage:
	return WireDamage.new()


## A fighter's zones (`DamageZones.zone_for`); a layout with none is the whole hull.
static func for_layout(layout: DamageZones.Layout) -> WireDamage:
	var out := WireDamage.new()
	if DamageZones.zone_count(layout) > 0:
		out.zone_count = DamageZones.zone_count(layout)
		out._zone_of = func(p: Vector3) -> int: return maxi(DamageZones.zone_for(layout, p), 0)
	return out


## A capital's sections, in its manifest order, then its weapon kinds (`MOUNT_KINDS`) as marks at the mounts, one in the middle of
## the mounts of a weapon that is one gun.
static func for_capital(damage: CapitalDamage) -> WireDamage:
	var out := WireDamage.new()
	var index: Dictionary = {}
	for section_name: String in damage.sections:
		index[section_name] = index.size()
	out.zone_count = index.size() + MOUNT_KINDS.size()
	out._zone_of = func(p: Vector3) -> int:
		var s: CapitalSection = damage.nearest(p)
		return int(index.get(s.name, 0)) if s != null else 0
	var guns: Dictionary = {}  # a weapon that is one gun -> [its zone, its muzzles' places]
	for mount_name: String in damage.mounts:
		var m: CapitalMount = damage.mounts[mount_name]
		var kind: int = MOUNT_KINDS.find(String(CapitalSubsystems.MOUNT_GROUPS.get(m.kind, "")))
		if kind < 0:
			continue
		if CapitalData.one_weapon(m.weapon).is_empty():
			out.marks.append({"zone": index.size() + kind, "point": m.position})
		else:
			(guns.get_or_add(m.weapon, [index.size() + kind, []])[1] as Array).append(m.position)
	for gun: Array in guns.values():
		var sum: Vector3 = (gun[1] as Array).reduce(func(a: Vector3, p: Vector3) -> Vector3: return a + p, Vector3.ZERO)
		out.marks.append({"zone": gun[0], "point": sum / float((gun[1] as Array).size())})
	return out


## Section boxes (`{zone, aabb}`, the hull's frame): a point is in the zone of the box nearest it (Babylon 5).
static func for_sections(boxes: Array[Dictionary]) -> WireDamage:
	var out := WireDamage.new()
	if boxes.is_empty():
		return out
	var count: int = 0
	for entry: Dictionary in boxes:
		count = maxi(count, int(entry["zone"]) + 1)
	out.zone_count = count
	out._zone_of = func(p: Vector3) -> int:
		var best: int = 0
		var best_d: float = INF
		for entry: Dictionary in boxes:
			var box: AABB = entry["aabb"]
			var d: float = p.distance_squared_to(p.clamp(box.position, box.end))
			if d < best_d:
				best_d = d
				best = int(entry["zone"])
		return best
	return out


## A capital's severities in `for_capital`'s zone order: a section by its points lost (lost: 1), a weapon kind by its mounts'
## mean (a mount lost counts 1).
static func capital_severities(damage: CapitalDamage) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for section_name: String in damage.sections:
		var s: CapitalSection = damage.sections[section_name]
		out.append(1.0 if s.lost() else clampf(1.0 - s.fraction(), 0.0, 1.0))
	for kind: String in MOUNT_KINDS:
		var parts: Array[Dictionary] = CapitalSubsystems.parts_of(damage, kind)
		var hurt: float = 0.0
		for part: Dictionary in parts:
			hurt += 1.0 - (float(part["fraction"]) if bool(part["standing"]) else 0.0)
		out.append(hurt / float(parts.size()) if not parts.is_empty() else 0.0)
	return out


## The zones of `for_capital` that heal at sim time `now_s`: its sections whose wounds are closing.
static func capital_healing(damage: CapitalDamage, now_s: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var zone: int = 0
	for section_name: String in damage.sections:
		var s: CapitalSection = damage.sections[section_name]
		if s.healing_until > now_s and not s.lost():
			out.append(zone)
		zone += 1
	return out


## `zone_colors` with those of the `healing` zones as far on their swing as they are at `now_s`.
static func pulsed(zone_colors: PackedColorArray, healing: PackedInt32Array, now_s: float) -> PackedColorArray:
	var out: PackedColorArray = zone_colors.duplicate()
	var step: int = floori(fposmod(now_s, PULSE_S) / PULSE_S * float(PULSE_STEPS))
	var share: float = 0.5 - 0.5 * cos(TAU * float(step) / float(PULSE_STEPS))
	for zone: int in healing:
		out[zone] = out[zone].lerp(Factions.HUD_LINE_COLOR, share)
	return out


## The HUD's damage colour of each severity.
static func colors(severities: PackedFloat32Array) -> PackedColorArray:
	var out := PackedColorArray()
	for severity: float in severities:
		out.append(HudLayout.damage_color(severity))
	return out


## The zone a point of the hull (its frame) lies in.
func zone_of(point: Vector3) -> int:
	return int(_zone_of.call(point)) if _zone_of.is_valid() else 0


## `lines` (pairs, the part's frame) split by the zone of each line's middle once moved by `at` into the hull's frame: zone
## -> a line mesh in the part's frame.
func split(lines: PackedVector3Array, at: Transform3D = Transform3D.IDENTITY) -> Dictionary:
	var buckets: Dictionary = {}
	for i: int in range(0, lines.size() - 1, 2):
		var zone: int = zone_of(at * ((lines[i] + lines[i + 1]) * 0.5))
		# Packed arrays are values: append to a local and store it back.
		var bucket: PackedVector3Array = buckets.get(zone, PackedVector3Array())
		bucket.append(lines[i])
		bucket.append(lines[i + 1])
		buckets[zone] = bucket
	var out: Dictionary = {}
	for zone: int in buckets:
		out[zone] = FeatureEdges.line_mesh(buckets[zone])
	return out


## The zones that have marks.
func mark_zones() -> PackedInt32Array:
	var out := PackedInt32Array()
	for mark: Dictionary in marks:
		if not out.has(int(mark["zone"])):
			out.append(int(mark["zone"]))
	return out


## The crosses of zone `zone`'s marks, three lines of `half` either side each, as line pairs.
func mark_lines(zone: int, half: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for mark: Dictionary in marks:
		if int(mark["zone"]) != zone:
			continue
		var p: Vector3 = mark["point"]
		for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
			out.append(p - axis * half)
			out.append(p + axis * half)
	return out
