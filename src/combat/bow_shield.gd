class_name BowShield
extends RefCounted
## The shield a Vorlon ship has ahead of it while its beams are on: it stops a share of the damage of every bolt and beam that comes from
## within an angle of the nose (`data/ships/bow_shields.json`), and the hull does not heal meanwhile. A shot raises it for a little longer
## than the gun's cycle, so it stands for as long as the ship keeps firing; a pilot's own goes with the beams the trigger switches on and
## off, or holds up without a shot (`PulseCannon.holds_gather`). Rams, blasts and everything else get through, and so does a shot from the side or astern.
##
## A capital's (`join_capital`) covers its turning parts too, and stands with the beams of its prongs (`CapitalGather`).
##
## The ship's `Damageable` holds it and asks it at each hit (`take`). While it stands the native batches leave the hull's hits to GDScript
## (the landing's flag, `Damageable.push_landing`).

const DATA_PATH: String = "res://data/ships/bow_shields.json"
## What it stops: guns.
const STOPPED: Array[StringName] = [HitInfo.CAUSE_BOLT, HitInfo.CAUSE_BEAM]

static var _data: Dictionary = {}
static var _loaded: bool = false

## The share of a shot's damage it stops, 0..1.
var share: float = 0.0
var half_angle_deg: float = 0.0
## s it stands after a shot.
var hold_s: float = 0.0
## Points it has stopped so far (a readout).
var stopped: float = 0.0

var _hull: Damageable = null
var _cannon: PulseCannon = null
var _capital: CapitalShip = null
var _until_s: float = -INF
var _told: bool = false  # the batches know that it stands


## The shield of craft `asset` (`{share, half_angle_deg, hold_s}`), empty for one that has none.
static func of_asset(asset: String) -> Dictionary:
	if not _loaded:
		_loaded = true
		var text: String = FileAccess.get_file_as_string(DATA_PATH)
		var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
		_data = parsed if parsed is Dictionary else {}
	var found: Variant = _data.get(asset)
	return (found as Dictionary).duplicate() if found is Dictionary else {}


## Gives `hull` its craft's shield, raised by `cannon`'s shots; null for a craft with none.
static func join(asset: String, hull: Damageable, cannon: PulseCannon) -> BowShield:
	var rule: Dictionary = of_asset(asset)
	if rule.is_empty():
		return null
	var out := BowShield.new()
	out.share = clampf(float(rule["share"]), 0.0, 1.0)
	out.half_angle_deg = float(rule["half_angle_deg"])
	out.hold_s = float(rule["hold_s"])
	out._hull = hull
	out._cannon = cannon
	hull.bow_shield = out
	cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: out.raise())
	cannon.gather_held.connect(out.raise)
	return out


## Gives capital `ship` its hull's shield, on its body and its turning parts alike; null for a hull with none.
static func join_capital(ship: CapitalShip) -> BowShield:
	var rule: Dictionary = of_asset(String(ship.type_id))
	if rule.is_empty():
		return null
	var out := BowShield.new()
	out.share = clampf(float(rule["share"]), 0.0, 1.0)
	out.half_angle_deg = float(rule["half_angle_deg"])
	out.hold_s = float(rule["hold_s"])
	out._hull = ship.damageable
	out._capital = ship
	ship.damageable.bow_shield = out
	for rotor: CapitalRotor in ship.rotors:
		if rotor.hull != null:
			rotor.hull.bow_shield = out
	return out


## A shot was fired: it stands from now on for `hold_s`.
func raise() -> void:
	_until_s = SimClock.now() + hold_s
	if DamageStore.store != null and _capital == null and _hull.hull != null:
		DamageStore.store.hull_pause_healing(_hull.hull.id, hold_s)
	_tell(true)


## It falls at once (a ship back in its pool, a respawn).
func drop() -> void:
	_until_s = -INF
	_tell(false)


func is_up() -> bool:
	if _cannon != null and is_instance_valid(_cannon) and _cannon.switches_beams():
		return _cannon.beams_on() or _cannon.holds_gather()
	return SimClock.now() < _until_s


## Whether the batches leave this hull's hits to GDScript.
func is_told() -> bool:
	return _told


## Takes its share off `info`, a shot at the ship that carries it, when it stands and the shot comes from ahead.
func take(info: HitInfo) -> void:
	if not is_up():
		_tell(false)
		return
	if not STOPPED.has(info.cause) or not _is_ahead(info):
		return
	info.shielded = info.damage * share
	info.damage -= info.shielded
	stopped += info.shielded


# Whether the shot came from within the shield's angle of the nose: back along its way, or, for a hit of the low-attention tier, which has
# none, from where its shooter flies.
func _is_ahead(info: HitInfo) -> bool:
	var body: Node3D = _hull.body()
	if body == null:
		return false
	var pose: Array = TierDirector.row_pose(body)
	var at: Transform3D = pose[0] if not pose.is_empty() else body.global_transform
	var toward: Vector3 = info.normal
	if toward.is_zero_approx():
		var shooter := instance_from_id(info.shooter_id) as Node3D if is_instance_id_valid(info.shooter_id) else null
		if shooter == null or not shooter.is_inside_tree():
			return false
		toward = TierDirector.flying_position(shooter) - at.origin
	return rad_to_deg((-at.basis.z).angle_to(toward)) <= half_angle_deg


func _tell(up: bool) -> void:
	if _told != up:
		_told = up
		_hull.push_landing()
		if _capital == null:
			return
		for rotor: CapitalRotor in _capital.rotors:
			if rotor.hull != null:
				rotor.hull.push_landing()
		if DamageStore.store != null and _capital.damage != null:
			DamageStore.store.capital_pause_healing(_capital.damage.ledger, up)
