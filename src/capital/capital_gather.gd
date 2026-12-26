class_name CapitalGather
extends RefCounted
## The beams from a Vorlon capital's prong tips to the point where they meet (`BeamFocus`), looked at twice a second (`CapitalBrains`), near
## and in the low-attention tier alike. They stand while the ship means to fire: its captain engages, or a beam of its charges or fires
## (a pilot's: is switched on), and `hold_s` (`bow_shields.json`) after the last of these. So they warn of the shot, which goes on from the point
## where they meet, and for as long as they stand the ship's shield (`BowShield`) stops shots from ahead and its hull does not heal.
## `keep(true)` holds them up without a shot (a pilot's trigger held down: `FlownWeapons.hold_shield`), `keep(false)` keeps them down
## until `free_again()`.
##
## Each beam is its prong's: a prong shot off takes its beam along, and with the last one, or without power, there is no shield.

## A drawn gather is made again before it has faded, s.
const DRAWN_S: float = 3600.0

## Readouts: whether they stand now, and how many beams.
var on: bool = false
var beams: int = 0
var shield: BowShield = null

var _ship: CapitalShip = null
var _weapon: WeaponSpec = null
var _kept: int = 0  # held up by order 1, held down -1, by its own rule 0


## The gathering beams of `ship`; null for a hull whose beam has none.
static func make(ship: CapitalShip) -> CapitalGather:
	if ship.beam_focus == null:
		return null
	for mount: Dictionary in BeamMounts.of_hardpoints(ship.hardpoints(), ship.type_id):
		var spec: WeaponSpec = mount["spec"]
		if spec.beam_gather_width_m > 0.0:
			var out := CapitalGather.new()
			out._ship = ship
			out._weapon = spec
			out.shield = BowShield.join_capital(ship)
			return out
	return null


## Looks at every one of `ships` that has such beams. `state_of(ship)` is `CapitalBrains.brain_state`.
static func step_all(ships: Array[CapitalShip], state_of: Callable) -> void:
	for ship: CapitalShip in ships:
		if ship.gather != null:
			ship.gather.look(StringName((state_of.call(ship) as Dictionary).get("state", &"")))


## Holds the beams up (true) or down (false), for a pilot, a mission or the console, until `free_again`.
func keep(up: bool) -> void:
	_kept = 1 if up else -1


## They go by the ship's own rule again.
func free_again() -> void:
	_kept = 0


## Whether they stand now, the ship's brain in `state`; draws them where the ship is in sight.
func look(state: StringName) -> void:
	var tips: PackedVector3Array = _tips()
	if _kept < 0 or tips.is_empty():
		drop()
		return
	if _kept > 0 or _means_to_fire(state):
		if shield != null:
			shield.raise()
		on = true
	elif shield == null or not shield.is_up():
		drop()
		return
	if on:
		_draw(tips)


## They go out at once (a ship back in its pool, a respawn).
func drop() -> void:
	if not on:
		return
	on = false
	beams = 0
	if shield != null:
		shield.drop()
	var draw: BeamDraw = BeamDraw.of(_ship.world)
	if draw != null:
		draw.end_gather(_ship)


func describe() -> String:
	var order: String = ["", " (held up)", " (held down)"][_kept]
	return ("%d beams%s" % [beams, "" if shield == null else ", the shield has stopped %.0f points" % shield.stopped] if on else "off") + order


func _means_to_fire(state: StringName) -> bool:
	if _ship.pilot == null and state == &"engage" or _ship.pilot != null and _ship.pilot.weapons != null and _ship.pilot.weapons.beams_on():
		return true
	var guns: CapitalBeams = CapitalBeams.of(_ship.world)
	if guns == null:
		return false
	for k: int in guns.beams_of(_ship):
		if int(guns.state(k).get("phase", 0)) in [CapitalBeams.PHASE_CHARGING, CapitalBeams.PHASE_FIRING]:
			return true
	return false


# The tips of the prongs that still stand, none on a ship without power or one that waits inside its jump point.
func _tips() -> PackedVector3Array:
	var out := PackedVector3Array()
	if _ship.damageable.hull.destroyed or not _ship.damage.has_power() or VortexCover.hides(_ship):
		return out
	for i: int in _ship.beam_focus.names.size():
		var section: CapitalSection = _ship.damage.sections.get(_ship.beam_focus.sections[i])
		if section == null or not section.lost():
			out.append(_ship.beam_focus.positions[i])
	return out


# On a far model too: the main beam reaches past where one starts, and never comes unwarned.
func _draw(tips: PackedVector3Array) -> void:
	var changed: bool = tips.size() != beams
	beams = tips.size()
	if not BeamDraw.in_sight(_ship):
		return
	var draw: BeamDraw = BeamDraw.attach(_ship.world)
	if changed or draw.gather_lines(_ship).is_empty():
		draw.add_gather(_ship, tips, _ship.beam_focus.meeting_point, _weapon, DRAWN_S)
