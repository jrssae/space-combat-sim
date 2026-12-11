class_name DriverSenses
extends RefCounted
## What an `AiPilotDriver` sees and selects for its ship (architecture §15.3, §16.3, §17.4): the `Perception` a think reads,
## the avoidance filter on the brain's wish, and the targeting rule for a brain that leaves the choice to the driver. Owned by
## the driver; every input comes in per call, and the driver writes the hits and the tie-break into the perception after.
##
## Avoidance: when the filter changes the wish, thrust is sought again toward the filtered velocity (with
## `URGENT_SEEK_HORIZON_S` when urgent), allocated as the brain allocated its own (`desired_all_axes`). Turn and combat
## commands are left alone. A held brake is never filtered. The tie-break seed is `hash(display_name)`, so a ship dodges the
## same way every run.
##
## Nearest-k: with `ai_nearest_k` above 0 the perception's contacts are the nearest k (`ContactScan.nearest_for`), and when
## that leaves any out, what the driver's keeper names (the nearest hostile ship, what the brain keeps, the selected target and
## a recent attacker). The brain scores, avoids and checks its fire lane against them alone.
##
## Statics: the perception's `statics` are the nearest `ai_nearest_static_k` rocks and mines (`ContactScan.statics_for`),
## never among the contacts; avoidance steers round them with the contacts.
##
## Native kernels (§17.13): on a core scan the perception also carries the scan's pilot kernels, the core rows its contacts and
## statics were picked from and the ship's relation row, so avoidance and the fire lane each run in one native call over the
## core's rows (`AvoidanceMath.filter_seen`, `FireLane.clear_seen`); off them the kernels read the perception's own lists
## (`PilotRows`). `AiContext.refresh` stays a GDScript loop.

## Seconds between looking for a nearer hostile (a selection that is gone is replaced at once).
const RETARGET_S: float = 0.5
## The urgent dodge's seek horizon, s: the RCS reaches full strafe for a quarter of the velocity error it would at 1 s.
const URGENT_SEEK_HORIZON_S: float = 0.25

## Seconds until the next look for a nearer hostile.
var retarget_in_s: float = 0.0
## A target the brain wanted that could not be selected: not retried until it wants another (0: none).
var unselectable_id: int = 0

var _capability: ShipCapability = null
## The mean of the ship's muzzles, ship-local (muzzles never move on the hull, so computed once).
var _muzzle_local: Vector3 = Vector3.ZERO
var _muzzle_known: bool = false
# The perception a native think reads, reused tick after tick (the native think consumes it at once; nothing keeps it).
var _lite: Perception = null


## A `Perception` of this tick for `combatant`'s ship flown by `brain`, its lists the nearest `k.x` contacts (all with 0)
## and `k.y` statics, `keeper` naming what stays beyond the cut. The hits are the driver's to write.
func perceive(tree: SceneTree, combatant: Combatant, world: WorldFrame, brain: PilotBrain, k: Vector2i,
		keeper: Callable) -> Perception:
	var ship: Ship = combatant.ship
	var p := Perception.new()
	p.now_s = SimClock.now()
	p.position = ship.global_position
	p.basis = ship.global_basis
	p.velocity = ship.linear_velocity
	p.angular_velocity = ship.angular_velocity
	p.self_id = combatant.targetable.get_instance_id() if combatant.targetable != null else 0
	p.hull_fraction = combatant.damageable.hull.fraction() if combatant.damageable != null else 1.0
	p.faction = combatant.faction
	if _capability == null:
		_capability = ShipCapability.from_spec(ship.spec, ship.get_layout())
	p.capability = _capability
	_ensure_muzzle(ship)
	p.muzzle_offset = ship.global_basis * _muzzle_local
	var weapon: WeaponSpec = combatant.cannon.weapon
	p.muzzle_speed_mps = weapon.aim_speed_mps()
	p.weapon_lifetime_s = weapon.aim_lifetime_s()
	p.weapon_reach_m = weapon.fire_reach_m()
	if world != null:
		p.frame_origin = world.origin  # a rebase assigns a new origin, so keep this tick's
	var targeting: TargetingController = ship.targeting
	if (brain == null or brain.reads_target()) and targeting.system.has_selection() \
			and is_instance_id_valid(targeting.selected_id()):
		var targetable := instance_from_id(targeting.selected_id()) as Targetable
		if targetable != null and targetable.is_active():
			p.target = targetable.to_target_info()
			p.target_hostile = Factions.is_hostile(combatant.faction, targetable.faction_seen_by(combatant.faction))
	var timed: bool = ContactScan.timing
	var scan_started_us: int = Time.get_ticks_usec() if timed else 0  # profiling readout only
	var scan: ContactScan = ContactScan.shared(tree)
	var own_id: int = ship.get_instance_id()
	if k.x > 0:
		p.contacts = scan.nearest_for(own_id, p.position, p.faction, k.x, keeper)
	else:
		p.contacts = scan.contacts_for(own_id, p.position, p.faction)
	var contact_rows: PackedInt32Array = scan.picked_rows
	p.statics = scan.statics_for(own_id, p.position, p.faction, k.y)
	var kernels: Object = scan.pilot_kernels()
	if kernels != null:
		p.kernels = kernels
		p.contact_rows = contact_rows
		p.static_rows = scan.picked_rows
		p.relation_row = scan.relation_row(p.faction)
	p.incoming_fire = scan.incoming_fire(own_id, p.position, p.velocity, p.faction)
	p.broadcasts = ContactScan.shared_broadcasts().broadcasts_for(own_id, p.position, p.faction)
	if timed:
		ContactScan.add_time(Time.get_ticks_usec() - scan_started_us)
	return p


## The perception of a native think: the ship's own state and what the host cannot read from the rows, with no contact
## lists (the host picks them from the rows as `perceive` would). The tie-break, the hits and friendly fire are the driver's.
func perceive_lite(combatant: Combatant, world: WorldFrame, scan: ContactScan, host: Object) -> Perception:
	var ship: Ship = combatant.ship
	if _lite == null:
		_lite = Perception.new()
	var p: Perception = _lite
	p.now_s = SimClock.now()  # the pose and motion come from the ship's row, so they are not read here
	p.self_id = combatant.targetable.get_instance_id() if combatant.targetable != null else 0
	p.hull_fraction = combatant.damageable.hull.fraction() if combatant.damageable != null else 1.0
	p.faction = combatant.faction
	if _capability == null:
		_capability = ShipCapability.from_spec(ship.spec, ship.get_layout())
	p.capability = _capability
	_ensure_muzzle(ship)
	p.muzzle_local = _muzzle_local
	var weapon: WeaponSpec = combatant.cannon.weapon
	p.muzzle_speed_mps = weapon.aim_speed_mps()
	p.weapon_lifetime_s = weapon.aim_lifetime_s()
	p.weapon_reach_m = weapon.fire_reach_m()
	if world != null:
		p.frame_origin = world.origin
	p.brains = host
	p.own_body_id = ship.get_instance_id()
	p.selected_id = ship.targeting.selected_id()
	p.bounding_radius = combatant.damageable.bounding_radius if combatant.damageable != null else 0.0
	p.relation_row = scan.relation_row(p.faction)
	return p


# The mean of the ship's muzzles in its frame, found once.
func _ensure_muzzle(ship: Ship) -> void:
	if _muzzle_known:
		return
	_muzzle_known = true
	var mean := Vector3.ZERO
	var muzzles: Array[Transform3D] = ship.get_muzzle_transforms()
	var xf: Transform3D = ship.global_transform
	for muzzle: Transform3D in muzzles:
		mean += ship.to_local(xf * muzzle.origin)  # the marker's global position round-tripped, as before (no marker now)
	_muzzle_local = mean / float(muzzles.size()) if not muzzles.is_empty() else Vector3.ZERO


## Applies the avoidance filter to `brain`'s wish for `flight`. Returns 0 when it left the wish alone, 1 when the ship
## dodges, 2 when the dodge is urgent.
func avoid(p: Perception, flight: FlightCommand, brain: PilotBrain, combatant: Combatant) -> int:
	if flight.brake or (p.contacts.is_empty() and p.statics.is_empty()):
		return 0
	var wish: Vector3 = brain.desired_velocity if brain.has_desired_velocity else p.velocity
	var radius: float = combatant.damageable.bounding_radius if combatant.damageable != null else 0.0
	# A committed rammer flies into its target, everything else is still avoided; rocks and mines too. A wingman forming up
	# keeps off its friends whatever the dodges ask.
	var forming: bool = brain is AiPilot and (brain as AiPilot).current is BehaviourFormation
	var result: Dictionary = AvoidanceMath.filter_seen(p, radius, wish, brain.avoid_exempt_id, hash(combatant.display_name),
			forming)
	var filtered: Vector3 = result["v_des"]
	if filtered == wish:
		return 0
	var urgent: bool = bool(result["urgent"])
	var horizon: float = URGENT_SEEK_HORIZON_S if urgent else PilotSteering.HORIZON_S
	var all_axes: bool = brain.has_desired_velocity and brain.desired_all_axes
	PilotSteering.apply_seek(flight, PilotSteering.seek(p.velocity, filtered, p.basis, p.capability, horizon, all_axes))
	return 2 if urgent else 1


## The nearest-hostile rule for a brain that leaves the choice to the driver (`wanted` is the brain's wanted target).
func retarget(ship: Ship, delta: float, wanted: int) -> void:
	if wanted != PilotBrain.TARGET_NEAREST_HOSTILE:
		return  # the brain chooses (`follow`)
	var targeting: TargetingController = ship.targeting
	retarget_in_s -= delta
	if retarget_in_s <= 0.0 or not _selection_is_live(targeting):
		retarget_in_s = RETARGET_S
		ContactScan.note_selection(ship)
		targeting.select_nearest_hostile()


## Keeps the selection on what the brain wants (`wanted`). A target it cannot select is not retried until it wants another.
func follow(ship: Ship, wanted: int) -> void:
	if wanted == PilotBrain.TARGET_NEAREST_HOSTILE:
		return
	var targeting: TargetingController = ship.targeting
	if wanted == PilotBrain.TARGET_NONE:
		if targeting.system.has_selection():
			ContactScan.note_selection(ship)
			targeting.clear_selection()
		return
	if wanted == unselectable_id or targeting.selected_id() == wanted:
		return
	ContactScan.note_selection(ship)
	unselectable_id = 0 if targeting.select_id(wanted) else wanted


# Whether the selection can still be targeted (a destroyed or parked ship is replaced at once).
func _selection_is_live(targeting: TargetingController) -> bool:
	if not targeting.system.has_selection() or not is_instance_id_valid(targeting.selected_id()):
		return false
	var targetable := instance_from_id(targeting.selected_id()) as Targetable
	return targetable != null and targetable.is_active()
