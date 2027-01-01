class_name SoundRanks
extends RefCounted
## Whose sounds matter most when there are more than voices: the ship the player flies, then her target and those who hit her lately, then
## the nearest.

## A ship that hit the player counts as an attacker for this long, s.
const ATTACKER_S: float = 8.0

var _ear: SoundEar = null
var _own_ids: PackedInt64Array = []  # the flown ship and its body
var _target_id: int = 0  # the body the player has selected
var _attackers: Dictionary[int, float] = {}  # body id -> when it last hit the player, sim time


func _init(ear: SoundEar) -> void:
	_ear = ear


## The player flies `player` from now on (null: nobody).
func follow(player: Combatant) -> void:
	_own_ids = PackedInt64Array()
	_attackers.clear()
	if player != null:
		_own_ids = [player.ship.get_instance_id(), player.ship.flown_body().get_instance_id()]


## How much a sound at `at` made by the body `source_id` matters, lower first.
func rank_of(at: Vector3, source_id: int) -> float:
	if is_own_id(source_id):
		return ShotVoices.OWN_RANK
	return _ear.distance_to(at) - (ShotVoices.FOE_NEARER_M if is_foe(source_id) else 0.0)


## Whether the body `id` is the ship the player flies.
func is_own_id(id: int) -> bool:
	return id != 0 and _own_ids.has(id)


## Whether `vortex` is the player's own: her ship opened it, or comes out of it or goes in.
func flies_through(vortex: JumpVortex) -> bool:
	for id: int in vortex.spared_ids():
		if is_own_id(id):
			return true
	return false


## Whether the body `id` is the player's target or hit the player lately.
func is_foe(id: int) -> bool:
	return id != 0 and (id == _target_id or _attackers.has(id))


## The bodies the player fights now: the target, then the attackers.
func foes() -> PackedInt64Array:
	var out := PackedInt64Array(_attackers.keys())
	if _target_id != 0 and not out.has(_target_id):
		out.insert(0, _target_id)
	return out


## Notes who shot if `info` hit the player's ship. Returns the body that was hit.
func note_hit(info: HitInfo, player: Combatant) -> int:
	var body: int = info.target_id
	if player != null and is_instance_valid(player.damageable) and body == player.damageable.get_instance_id():
		body = _own_ids[0]
	if is_own_id(body) and info.shooter_id != 0:
		_attackers[info.shooter_id] = SimClock.now()
	return body


## Each frame: whom `player` has selected, and who is no attacker any more.
func note_foes(player: Combatant) -> void:
	_target_id = 0
	if player == null or not is_instance_valid(player.ship) or player.ship.targeting == null:
		return
	var id: int = player.ship.targeting.selected_id()
	var marker: Targetable = instance_from_id(id) as Targetable if id != 0 and is_instance_id_valid(id) else null
	if marker != null and marker.get_parent() != null:
		_target_id = marker.get_parent().get_instance_id()
	for attacker: int in _attackers.keys():
		if SimClock.now() - _attackers[attacker] > ATTACKER_S:
			_attackers.erase(attacker)
