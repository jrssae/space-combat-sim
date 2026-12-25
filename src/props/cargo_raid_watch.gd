class_name CargoRaidWatch
extends RefCounted
## When raiders hold up the station's cargo pods (M10-T101, Q134): only while a hostile fighter or warship has the cargo bay, a cargo pod or
## a freighter being worked within its own weapons' reach. Once none has, the pods wait `RESUME_S` and go on. The station's
## guns firing, or the grid going weapons free, hold nothing by themselves. Pure: the fleet asks it every poll.

## How long the pods wait after the last hostile is out of reach (or dead) before they resume, s.
const RESUME_S: float = 10.0

var _last_s: float = -INF


## A hostile had something of the pods' work within its reach at `now_s`.
func note(now_s: float) -> void:
	_last_s = maxf(_last_s, now_s)


## Whether the pods are held at `now_s`: a hostile in reach now, or less than `RESUME_S` ago.
func held(now_s: float) -> bool:
	return now_s - _last_s < RESUME_S


## Forgets every raider seen.
func clear() -> void:
	_last_s = -INF


## Whether a ship at `at` whose weapons reach `reach_m` has any of `points` within that reach.
static func threatens(at: Vector3, reach_m: float, points: PackedVector3Array) -> bool:
	for p: Vector3 in points:
		if at.distance_squared_to(p) <= reach_m * reach_m:
			return true
	return false


## How far a ship's weapons reach, m: its guns (a bolt's flight, a beam's length) and its turrets (their range), the farthest.
static func reach_of(guns: Array[WeaponSpec], turrets: Array[WeaponSpec]) -> float:
	var reach: float = 0.0
	for w: WeaponSpec in guns:
		if w != null:
			reach = maxf(reach, w.beam_range_m if w.beam_kind != WeaponSpec.BEAM_NONE else w.muzzle_speed_mps * w.lifetime_s)
	for w: WeaponSpec in turrets:
		if w != null:
			reach = maxf(reach, w.turret_range_m)
	return reach


## The same for a fighting ship: its main gun and its turrets.
static func reach_of_ship(c: Combatant) -> float:
	var guns: Array[WeaponSpec] = []
	if c.cannon != null and is_instance_valid(c.cannon):
		guns.append(c.cannon.weapon)
	var turrets: Array[WeaponSpec] = []
	for mount: TurretMount in c.turrets:
		if mount != null and is_instance_valid(mount):
			turrets.append(mount.weapon)
	return reach_of(guns, turrets)


## The same for a warship: its guns, launchers and beams that still work; none without power.
static func reach_of_capital(ship: CapitalShip) -> float:
	var reach: float = 0.0
	if not ship.damage.has_power():
		return reach
	for m: Dictionary in CapitalGunMounts.of_hardpoints(ship.hardpoints(), ship.type_id):
		if ship.mount_works(m["name"]):
			reach = maxf(reach, (m["packed"] as PackedFloat64Array)[8])
	for m: Dictionary in BeamMounts.of_hardpoints(ship.hardpoints(), ship.type_id):
		if ship.mount_works(m["name"]):
			reach = maxf(reach, (m["packed"] as PackedFloat64Array)[6])
	return reach
