class_name ShipLife
extends RefCounted
## How near a ship is to being lost, as one bar shows it: the least that is left on any way to lose it. The hull's points are one; on
## a hull with sections so are its bridge, each reactor, and each magazine and fuel section. A hit on any other part moves it only by
## what the hull loses. Each is counted down to where it ends the ship, so the bar is empty as the ship is lost and not before. The one
## rule for every hull bar; pure but for `of`.

## The word beside the bar while a part and not the hull sets it.
const WORDS: Dictionary[String, String] = {CapitalSection.BRIDGE: "BRIDGE", CapitalSection.REACTOR: "REACTOR",
		CapitalSection.MAGAZINE: "MAGAZINE", CapitalSection.FUEL: "FUEL"}
## A part this little below the hull does not take the bar from it.
const SAME: float = 1e-4


## One way to lose a ship: the points left of `max_hp`, the share of them at which it is over, and the hull points each is worth.
class Way extends RefCounted:
	var kind: String = ""  # a `CapitalSection` kind, "" the hull
	var hp: float = 1.0
	var max_hp: float = 1.0
	var over_at: float = 0.0
	var hull_worth: float = 1.0

	func _init(p_kind: String, p_hp: float, p_max_hp: float, p_over_at: float = 0.0, p_worth: float = 1.0) -> void:
		kind = p_kind
		hp = p_hp
		max_hp = maxf(p_max_hp, HullHealth.MIN_MAX_HP)
		over_at = p_over_at
		hull_worth = maxf(p_worth, 1e-6)

	## The share of its points left, with `healed` hull points come back.
	func points(healed: float = 0.0) -> float:
		return clampf((hp + healed / hull_worth) / max_hp, 0.0, 1.0)

	## The share left of what it can lose before it ends the ship.
	func left(healed: float = 0.0) -> float:
		return clampf((points(healed) - over_at) / maxf(1.0 - over_at, 1e-6), 0.0, 1.0)


## What is left, 0 lost to 1 whole.
var share: float = 1.0
## The kind of section that sets the bar, "" while the hull does.
var part: String = ""
## How much more of the bar fills by itself.
var healable: float = 0.0


## `body`'s, or null for one without a hull. A ship's or a station's sections keep their points near and far.
static func of(body: Node) -> ShipLife:
	var ship := body as CapitalShip
	if ship != null and ship.damage != null:
		return least(ways_of_ship(ship.damage), ship.damage.healable()).or_lost(not ship.damage.has_power())
	var station := body as Station
	if station != null and station.damage != null:
		return least(ways_of_station(station.damage)).or_lost(not station.damage.has_power())
	var damageable: Damageable = Damageable.of(body)
	return least([Way.new("", damageable.hull.hp, damageable.hull.max_hp)], damageable.hull.healable()) if damageable != null else null


static func ways_of_ship(damage: CapitalDamage) -> Array[Way]:
	var out: Array[Way] = [Way.new("", damage.hull_hp, damage.hull_max, damage.lost_at(""))]
	var bridge: CapitalSection = _last_bridge(damage)
	for section: CapitalSection in damage.sections.values():
		if section.kind == CapitalSection.BRIDGE and section != bridge:
			continue
		if section.is_subsystem() or section.explosive():
			var worth: float = CapitalData.section_rule("subsystem_hull_share") if section.is_subsystem() else 1.0
			out.append(Way.new(section.kind, section.hp, section.max_hp, damage.lost_at(section.kind), worth))
	return out


# The bridge that would have to go last: a ship with several has control while one of them stands.
static func _last_bridge(damage: CapitalDamage) -> CapitalSection:
	var out: CapitalSection = null
	for section: CapitalSection in damage.sections.values():
		if section.kind == CapitalSection.BRIDGE and (out == null or section.fraction() > out.fraction()):
			out = section
	return out


static func ways_of_station(damage: StationDamage) -> Array[Way]:
	var out: Array[Way] = [Way.new("", damage.hull_hp, damage.hull_max, damage.lost_at(""))]
	for i: int in damage.kinds.size():
		if damage.is_subsystem(i):
			out.append(Way.new(damage.kinds[i], damage.sections.health[i], damage.sections.max_health[i], damage.lost_at(damage.kinds[i])))
	return out


## The one with the least left of `ways`, the hull first; `healable_points` of the hull's come back by themselves.
static func least(ways: Array[Way], healable_points: float = 0.0) -> ShipLife:
	var out := ShipLife.new()
	var after: float = 1.0
	for way: Way in ways:
		var left: float = way.left()
		if left < out.share - (0.0 if way.kind.is_empty() else SAME):
			out.share = left
			out.part = way.kind
		after = minf(after, way.left(healable_points))
	out.healable = maxf(after - out.share, 0.0)
	return out


## Nothing left for a ship that is `lost`, however much of it still stands (its crew scuttled it).
func or_lost(lost: bool) -> ShipLife:
	if lost:
		share = 0.0
		healable = 0.0
	return self


## What to write beside the bar for the `part` that sets it, "" for the hull.
static func word_of(p_part: String) -> String:
	return WORDS.get(p_part, "")
