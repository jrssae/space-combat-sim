class_name MissileRacks
extends RefCounted
## The fighters' missile racks on the native rows (`capital_gun_kernels/racks.rs`, stepped by `ScsCapitalGuns` with the capitals'
## launchers): a fighter's round is the same guided missile as a capital's, so the hit sweep lands it, its warhead blasts and
## interceptors shoot at it. `CapitalGuns` owns this; each ship's `MissileRack` joins it.

## Rounds launched since `CapitalGuns.reset_stats` (a readout).
var launched: int = 0

var _guns: CapitalGuns = null
var _racks: Dictionary[int, MissileRack] = {}  # ship body id -> its rack


func _init(guns: CapitalGuns) -> void:
	_guns = guns


func is_empty() -> bool:
	return _racks.is_empty()


func count() -> int:
	return _racks.size()


## Takes `rack`'s ship into the rows; false without the native core. `by_itself`: its brain launches now and then.
func join(rack: MissileRack, by_itself: bool) -> bool:
	var rows: Object = _guns.native()
	if rows == null:
		return false
	var spec: WeaponSpec = rack.weapon
	var id: int = rack.ship.get_instance_id()
	if not rows.add_rack(id, rack.stations, CapitalGunMounts.packed(spec, 1.0, 0.0, true), spec.bolt_color, by_itself):
		return false
	_racks[id] = rack
	return true


func leave(ship_id: int) -> void:
	if _racks.erase(ship_id):
		_guns.native().remove_rack(ship_id)


func refill(ship_id: int) -> void:
	if _racks.has(ship_id):
		_guns.native().refill_rack(ship_id)


## The pilot's trigger: one round at `target` (null: straight ahead), if one is ready.
func pull(ship_id: int, target: Node3D) -> void:
	if _racks.has(ship_id):
		_guns.native().pull_rack(ship_id, target.get_instance_id() if target != null else 0)


## The sim time the next round of `ship_id` may leave.
func ready_at(ship_id: int) -> float:
	var state: PackedFloat64Array = _guns.native().rack_state(ship_id) if _racks.has(ship_id) else PackedFloat64Array()
	return state[1] if state.size() == 2 else -INF


## The step's launches (`ScsCapitalGuns.step`'s last five entries): each rack shows one round less, and a disguised ship that fired on
## its transponder's side is found out.
func take(out: Array) -> void:
	var ships: PackedInt64Array = out[17]
	var starts: PackedVector3Array = out[18]
	var targets: PackedInt64Array = out[19]
	var left: PackedInt32Array = out[20]
	var rounds: PackedInt64Array = out[21]
	launched += ships.size()
	for k: int in ships.size():
		var rack: MissileRack = _racks.get(ships[k])
		if rack == null or not is_instance_valid(rack):
			continue
		if SimCore.is_disguised(ships[k]):
			Transponder.note_shot_at(ships[k], targets[k])
		rack.latest_round = rounds[k]
		rack.on_launched(starts[k], left[k])
