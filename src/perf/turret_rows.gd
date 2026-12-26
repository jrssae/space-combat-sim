class_name TurretRows
extends RefCounted
## The defensive turrets' facade on the native core (M5-T21, D61, architecture §18): binds each `TurretMount` to a mount
## row in `ScsSimCore`, keeps the relation table the turrets' pick reads in step with `Factions`, steps the mounts once a
## tick from `SimCore.step_now` (aim, fire gate and shot, all in the core; the shots become owned bolt rows the hit sweep
## lands like any other) and hands each shot back to its mount for the sound. The target pick runs in the AI job
## (`ScsBrains`, one tick behind) and the attacker memory is fed by `HitResolver` in the sweep's order. No turret runs any
## GDScript per tick: this is one call a tick and a loop over the tick's shots.

## How a turret's `WeaponSpec` packs for the core (`turret_rows.rs`, `GUN_LEN`).
const GUN_LEN: int = 9
## How one hit volume packs for the core (`turret_kernels.rs`, `VOLUME_LEN`): capsule flag, basis columns, origin, size.
const VOLUME_LEN: int = 16

var sim: SimCore = null
var shots_last_tick: int = 0
## Projectiles the station's interceptor pulses met in the latest tick (M7-T07, M7-T41).
var intercepts_last_tick: int = 0
var step_us: int = 0
## The sim time of the latest step: what the frame pass reads the turrets' charge at.
var now_s: float = 0.0

var _mounts: Dictionary[int, TurretMount] = {}
var _relations_count: int = -1
var _relations_table: FactionTable = null
var _relations_revision: int = -1
# The ships whose own hull the core holds for their turrets' line of fire (Q33), by body id, what sends each its changes, and how many
# mounts each has.
var _hulls_fed: Dictionary[int, Damageable] = {}
var _hull_senders: Dictionary[int, Callable] = {}
var _mounts_on: Dictionary[int, int] = {}
var _body_of: Dictionary[int, int] = {}  # slot -> body id, a ship's turrets only


func _init(p_sim: SimCore) -> void:
	sim = p_sim


## Mounts `mount` on body `body_id` and returns its slot (-1 when the core refused it). The ship's own hit volumes go to
## the core with its first mount and again whenever they change, so its hull blocks its turrets' fire (Q33).
func register(mount: TurretMount, body_id: int, weapon: WeaponSpec, faction: StringName) -> int:
	if sim == null or sim.core == null or weapon == null:
		return -1
	var slot: int = int(sim.core.add_turret(body_id, mount.position, mount.up, mount.arc_deg, mount.barrel_m, faction,
			gun_of(weapon), weapon.bolt_color, BoltMesh.look_for(weapon)))
	if slot < 0:
		return -1
	_mounts[slot] = mount
	_body_of[slot] = body_id
	_mounts_on[body_id] = _mounts_on.get(body_id, 0) + 1
	_feed_hull(body_id, Damageable.of(mount.get_parent()))
	return slot


## Mounts one of the station grid's guns or interceptor batteries (M7-T07, `kind` 1 to 4) on body `body_id` and returns its slot
## (-1 when refused). The station's surfaces, already in the core, block its line of fire. A rig with two heads is a split twin:
## each head is a gun of its own in the core, with its own aim, target and beat, paired so the second leaves the first's target
## to it while another is there; the mount holds the second's slot (`TurretMount.twin_slot`).
func register_grid(mount: TurretMount, body_id: int, weapon: WeaponSpec, faction: StringName, kind: int) -> int:
	if sim == null or sim.core == null or weapon == null:
		return -1
	var split: bool = mount.rig != null and mount.rig.head_count() > 1 and kind != StationGrid.Kind.INTERCEPTOR
	var slot: int = _grid_slot(mount, body_id, weapon, faction, kind, 0 if split else -1)
	if slot < 0 or not split:
		return slot
	var second: int = _grid_slot(mount, body_id, weapon, faction, kind, 1)
	if second >= 0:
		sim.core.set_turret_pair(slot, second)
		mount.bind_twin(second)
	return slot


# One grid gun's slot: the whole mount, or one head of a split twin (`head` >= 0).
func _grid_slot(mount: TurretMount, body_id: int, weapon: WeaponSpec, faction: StringName, kind: int, head: int) -> int:
	var slot: int = int(sim.core.add_grid_mount(body_id, mount.position, mount.up, mount.arc_deg, mount.barrel_m, faction,
			gun_of(weapon), weapon.bolt_color, BoltMesh.look_for(weapon), kind))
	if slot < 0:
		return -1
	if not mount.muzzles_m.is_empty():
		sim.core.set_battery_barrels(slot, mount.trunnion_m, PackedVector3Array(mount.muzzles_m), mount.barrel_recharge_s)
	elif mount.trunnion_m.y > 0.0:
		sim.core.set_turret_lift(slot, mount.trunnion_m.y)  # a gun on a raised trunnion fires from it (M7-T43)
	if weapon.burst_shots > 1:
		sim.core.set_turret_burst(slot, weapon.burst_shots, weapon.burst_spacing_s)
	if weapon.toughness > 1:
		sim.core.set_turret_toughness(slot, weapon.toughness)
	if not mount.forward.is_zero_approx():
		sim.core.set_turret_forward(slot, mount.forward)
	if mount.rest_elevation_deg > 0.0:
		sim.core.set_turret_rest(slot, mount.rest_elevation_deg)
	if mount.rig != null:
		_bind_rig(slot, mount, kind, head)
	if mount.aside:
		sim.core.set_turret_aside(slot, true)
	if mount.only_id != 0:
		sim.core.set_turret_only(slot, mount.only_id)
	_mounts[slot] = mount
	return slot


# Tells the core what a mount's rig is: its barrels (a gun's fire in volleys from each head, or from head `head` alone for one
# gun of a split twin; a battery's as its rig says), its limits, its charge and that it stows. A mount bound again starts as its
# model shows it now.
func _bind_rig(slot: int, mount: TurretMount, kind: int, head: int = -1) -> void:
	var rig: TurretRig = mount.rig
	var s: float = mount.transform.basis.get_scale().y
	var muzzles := PackedVector3Array()
	for m: Vector3 in rig.muzzles:
		muzzles.append(m * s)
	if kind == StationGrid.Kind.INTERCEPTOR:
		sim.core.set_battery_barrels(slot, mount.trunnion_m, muzzles, mount.barrel_recharge_s)
		sim.core.set_battery_volley(slot, rig.volley)
	elif not muzzles.is_empty():
		var heads := PackedVector3Array()
		for k: int in rig.heads.size():
			if head < 0 or k == head:
				heads.append(rig.heads[k] * s)
		sim.core.set_turret_barrels(slot, heads, rig.trunnion * s, muzzles, rig.volley)
		sim.core.set_turret_lift(slot, mount.trunnion_m.y)
	if rig.traverse_deg < 180.0 or rig.max_elevation_deg < 90.0:
		sim.core.set_turret_limits(slot, rig.traverse_deg, rig.max_elevation_deg)
	if mount.charge_s > 0.0:
		sim.core.set_turret_charge(slot, mount.charge_s)
	if rig.deploy_s > 0.0:
		sim.core.set_turret_deploy(slot, rig.deploy_s, rig.park_elevation_deg, rig.unpark_at, mount.starts_deployed)


func unregister(slot: int) -> void:
	_mounts.erase(slot)
	if sim != null and sim.core != null:
		sim.core.remove_turret(slot)
	if not _body_of.has(slot):
		return
	var body_id: int = _body_of[slot]
	_body_of.erase(slot)
	_mounts_on[body_id] -= 1
	if _mounts_on[body_id] <= 0:
		_mounts_on.erase(body_id)
		_drop_hull(body_id)


## Turrets mounted now.
func count() -> int:
	return _mounts.size()


## Ships whose own hull the core holds for their turrets (a readout for the tests).
func hulls_fed() -> int:
	return _hulls_fed.size()


## The mount in `slot`, or null.
func mount_at(slot: int) -> TurretMount:
	return _mounts.get(slot)


# Gives the core body `body_id`'s own hit volumes once, and again on every change of them.
func _feed_hull(body_id: int, damageable: Damageable) -> void:
	if damageable == null or _hulls_fed.get(body_id) == damageable:
		return
	_drop_hull(body_id)
	_hulls_fed[body_id] = damageable
	_hull_senders[body_id] = _send_hull.bind(body_id, damageable)
	damageable.volumes_changed.connect(_hull_senders[body_id])
	_send_hull(body_id, damageable)


# Body `body_id` has no turret left: its volumes leave the core.
func _drop_hull(body_id: int) -> void:
	if not _hulls_fed.has(body_id):
		return
	if is_instance_valid(_hulls_fed[body_id]):
		_hulls_fed[body_id].volumes_changed.disconnect(_hull_senders[body_id])
	_hulls_fed.erase(body_id)
	_hull_senders.erase(body_id)
	if sim != null and sim.core != null:
		sim.core.remove_turret_hull(body_id)


func _send_hull(body_id: int, damageable: Damageable) -> void:
	if sim == null or sim.core == null or not is_instance_valid(damageable):
		return
	sim.core.set_turret_hull(body_id, pack_volumes(damageable.shapes))


## A ship's hit volumes packed for the core: per shape the capsule flag, its basis' columns, its origin and its size (a
## box's half extents; a capsule's half segment and radius).
static func pack_volumes(shapes: Array[HitShape]) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for shape: HitShape in shapes:
		var t: Transform3D = shape.transform
		var capsule: bool = shape.kind == HitShape.Kind.CAPSULE
		out.append(1.0 if capsule else 0.0)
		for column: Vector3 in [t.basis.x, t.basis.y, t.basis.z]:
			out.append_array([column.x, column.y, column.z])
		out.append_array([t.origin.x, t.origin.y, t.origin.z])
		if capsule:
			out.append_array([shape.half_segment, shape.radius, 0.0])
		else:
			out.append_array([shape.half_extents.x, shape.half_extents.y, shape.half_extents.z])
	return out


## One tick of every turret (from `SimCore.step_now`, after the cannons and before the bolts move): the relations brought
## up to date, the core's step, each shot handed to its mount (a battery's pulse too, M7-T41), and each projectile a pulse
## brought down spent at once.
func step(p_now_s: float, delta: float) -> void:
	shots_last_tick = 0
	intercepts_last_tick = 0
	now_s = p_now_s
	if _mounts.is_empty():
		return
	var started: int = Time.get_ticks_usec()  # readout only
	refresh_relations()
	var out: Array = sim.core.step_turrets(now_s, delta)
	var slots: PackedInt32Array = out[0]
	var starts: PackedVector3Array = out[1]
	var barrels: PackedInt32Array = out[7]
	shots_last_tick = slots.size()
	for k: int in slots.size():
		var mount: TurretMount = _mounts.get(slots[k])
		if mount != null and is_instance_valid(mount):
			# A split twin's second gun fires the second head's barrels, numbered after the first's.
			var barrel: int = barrels[k]
			if barrel >= 0 and slots[k] == mount.twin_slot() and mount.rig != null:
				barrel += mount.rig.muzzles.size()
			mount.on_fired(starts[k], barrel)
	var kill_slots: PackedInt32Array = out[3]
	var kill_ids: PackedInt64Array = out[4]
	var kill_points: PackedVector3Array = out[5]
	var kill_colors: PackedColorArray = out[6]
	# A tough shot (Q81) takes several pulses: each meeting shows, only the last brings it down.
	var downed: PackedByteArray = out[8] if out.size() > 8 else PackedByteArray()
	intercepts_last_tick = 0
	for k: int in kill_slots.size():
		if k >= downed.size() or downed[k] != 0:
			_spend(kill_ids[k])
			intercepts_last_tick += 1
		var mount: TurretMount = _mounts.get(kill_slots[k])
		if mount != null and is_instance_valid(mount):
			mount.on_intercepted(kill_points[k], kill_colors[k])
	step_us = Time.get_ticks_usec() - started


# A projectile shot down: an owned bolt row in the core, or a projectile node (a missile, the player's bolt).
func _spend(id: int) -> void:
	if id < 0:
		sim.spend_bolt(id)
		return
	var shot := instance_from_id(id) as Projectile
	if shot != null:
		shot.spend()


## Builds the relation table again when the core knows a new faction, another faction table is active or the active one
## changed a relation (the console's `relation`).
func refresh_relations() -> void:
	var count_now: int = int(sim.core.faction_count())
	var table: FactionTable = Factions.table()
	if count_now == _relations_count and table == _relations_table and table.revision == _relations_revision:
		return
	_relations_count = count_now
	_relations_table = table
	_relations_revision = table.revision
	var names: Array = sim.core.factions()
	var matrix := PackedByteArray()
	matrix.resize(count_now * count_now)
	for a: int in count_now:
		for b: int in count_now:
			matrix[a * count_now + b] = Factions.relation(names[a], names[b])
	sim.core.set_turret_relations(count_now, matrix)


## A turret weapon's numbers as the core takes them.
static func gun_of(weapon: WeaponSpec) -> PackedFloat64Array:
	return PackedFloat64Array([weapon.muzzle_speed_mps, weapon.shot_interval_s, weapon.lifetime_s, weapon.damage,
			weapon.hit_radius_m, weapon.turret_range_m, weapon.turret_spread_deg, weapon.turret_traverse_deg_s,
			weapon.turret_elevation_deg_s])
