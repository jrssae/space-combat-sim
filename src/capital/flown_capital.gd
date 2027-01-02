class_name FlownCapital
extends Ship
## The player's seat in a capital ship: a `Ship` with no hull of its own that rides a real `CapitalShip`, so everything that holds
## the player's ship (the input, the camera, the HUD, the docking, a change of ship) works on a capital as on a fighter, and the
## capital stays the body it is under an AI: its native flight step, sections, turrets, damage and break-up.
##
## - **The capital** stands beside the seat in the World, spawned with it and freed with it. Its brain is held (`set_course`): it
##   still names targets for the weapons that aim themselves, and never steers, withdraws or jumps. Its hangar is stocked and its
##   fighters fly on the player's orders only (`CarrierWings`); a hull whose fighters ride on cradles carries none. It is never a
##   row of the low-attention tier.
## - **Flight.** `CapitalFlight` flies the capital on the pilot's command (`flight_command_now`) in place of its helm's, with the
##   seat's assist and speed reference, on the capital's own thrusters.
## - **Pose.** The seat copies the capital's pose and velocities first thing every tick. It moves the capital only through
##   `reset_to`, and through a velocity written to it, as anything that places the player's ship does.
## - **Damage** is the capital's: the `Combatant` holds the capital's own hull and marker. Disabled, it blows up at once rather
##   than leave its pilot in a drifting hulk; `reset_to` brings it back whole.
## - **Weapons:** `FlownWeapons`: what is locked ahead fires on the trigger, a mode at a time; the rest fires on its own.
## - **Plumes** are the capital's own (`CapitalPlumes`).
## - Third person only: there is no cockpit (`has_cockpit`).

const SCENE: String = "res://src/capital/flown_capital.tscn"
## Before everything that reads the player's pose in a tick.
const SEAT_PRIORITY: int = -200
## The chase camera looks this many times its own distance behind the hull ahead of it, as on a Starfury (40 m for 9 m).
const LOOK_AHEAD_PER_OFFSET: float = 40.0 / 9.0
## The auto-track leads a target up to this many times as long as a shot flies: the foremost gun and a big target's skin make up the rest.
const LEAD_PAST_REACH: float = 1.5

var capital: CapitalShip = null
var weapons: FlownWeapons = null
## The ship's own name (EAS AGAMEMNON), or its class's when it has none; the HUD calls the player's marker PLAYER.
var ship_name: String = ""
## An autopilot flies her by the capital's own helm (`CapitalShip.set_course`), not the pilot's command.
var helm_flies: bool = false

var _put_velocity: Vector3 = Vector3.ZERO
var _put_spin: Vector3 = Vector3.ZERO


## Whether `type` is a capital with its generated files.
static func is_built(type: StringName) -> bool:
	return ShipCatalog.is_capital(type) and not ShipCatalog.stays_put(type) and not MeshAssets.read_manifest(ShipCatalog.entry_text(type, "asset")).is_empty()


## The player's ship of capital `type`, not yet in the world, or null when the type is no generated capital.
static func build(type: StringName, p_world: WorldFrame, faction: StringName, display_name: String) -> Combatant:
	var label: String = ShipNames.pick(type, faction, 0)  # an Omega wears its name's letter
	var cap: CapitalShip = CapitalShip.create(type, faction, label if not label.is_empty() else display_name, Vector3.ZERO)
	if cap == null:
		return null
	var seat := (load(SCENE) as PackedScene).instantiate() as FlownCapital
	seat.capital = cap
	seat.ship_name = label if not label.is_empty() else FreeFlightShips.display_name(type)
	seat.weapons = FlownWeapons.new(cap)
	seat.console_owner = true
	seat.spec = cap.spec
	seat.world = p_world
	cap.pilot = seat
	cap.world = p_world
	cap.tier_exempt = true
	cap.targetable.display_name = display_name
	seat.running_lights_changed.connect(cap.lights.set_on)
	_order_fighters(cap, seat)
	_take_god_mode(cap)
	var c := Combatant.new()
	c.faction = faction
	c.display_name = display_name
	c.is_player = true
	c.ship = seat
	c.damageable = cap.damageable
	c.targetable = cap.targetable
	c.thrusters = CapitalPlumes.of(cap)
	if c.thrusters != null:
		c.thrusters.own_ship = true
	else:
		c.thrusters = ThrusterVisuals.new()  # a hull with no plumes: nothing is drawn, whoever holds the player's plumes finds a node
		c.thrusters.name = "ThrusterVisuals"
		seat.get_node(^"Thrusters").add_child(c.thrusters)
	c.cannon = PulseCannon.new()
	c.cannon.name = "PulseCannon"
	seat.get_node(^"Guns").add_child(c.cannon)
	var computer := seat.get_node(^"Targeting") as TargetingController
	computer.system.own_faction = faction
	computer.keeps_candidates = true
	AiPilotDriver.register_player(c)
	return c


# The hangar's fighters, those on racks outside too, wait for the pilot's orders and attack what it has selected.
static func _order_fighters(cap: CapitalShip, seat: FlownCapital) -> void:
	HangarRacks.take(cap)
	if cap.hangar != null:
		cap.hangar.wings.fly_by_order(seat.hostile_target_id)
	if WarshipRacks.of(cap) != null:
		WarshipRacks.of(cap).fly_by_order(seat.hostile_target_id)


# The console's god mode covers the hull and its rotating sections, as it does the player's fighter.
static func _take_god_mode(cap: CapitalShip) -> void:
	cap.damageable.respects_god_mode = true
	for rotor: CapitalRotor in cap.rotors:
		rotor.hull.respects_god_mode = true


func _init() -> void:
	super._init()
	batched = false


func _ready() -> void:
	process_physics_priority = SEAT_PRIORITY
	_apply_newtonian_body()
	# A seat is no body: nothing touches it and Jolt never moves it.
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = true
	collision_layer = 0
	collision_mask = 0
	_put_velocity = linear_velocity
	_put_spin = angular_velocity
	capital.linear_velocity = linear_velocity
	capital.angular_velocity = angular_velocity
	world.spawn(capital, world.to_universe(world.global_transform.affine_inverse() * global_position), global_basis)
	capital.damageable.register_console_provider()
	capital.set_course(Vector3.ZERO, linear_velocity, true)
	_build()
	targeting.setup(capital, console_owner)
	targeting.system.ident_range_m = CapitalData.ident_range_m(String(capital.type_id))
	Stealth.set_sight(capital.get_instance_id(), CapitalData.big_ident_range_m(String(capital.type_id)))
	if console_owner:
		ShipConsole.register(self)
		_register_weapons()


func _notification(what: int) -> void:
	# A seat that never entered the world takes the capital it was built for with it.
	if what == NOTIFICATION_PREDELETE and is_instance_valid(capital) and not capital.is_inside_tree() \
			and not capital.is_queued_for_deletion():
		capital.free()


func _exit_tree() -> void:
	super._exit_tree()
	if is_instance_valid(capital) and capital.is_inside_tree():
		Stealth.set_sight(capital.get_instance_id(), 0.0)
		if capital.hangar != null:
			capital.hangar.stand_down()
		capital.stow()  # out of play now: a ship that takes its place this tick meets no hull
		capital.queue_free()


func _register_weapons() -> void:
	DebugConsole.registry.register_provider(&"flown_weapons", ConsoleVars.new({
		&"mode": {"get": weapons.mode_name, "doc": "The weapon mode the trigger fires now (empty: the hull has none)"},
		&"modes": {"get": func() -> String: return ", ".join(weapons.mode_names()), "doc": "The modes the weapon button cycles on this hull"},
		&"standing": {"get": func() -> String: return "%d/%d" % [weapons.standing().x, weapons.standing().y],
				"doc": "How many of the mode's weapons still stand, of how many; a mode with none is passed by"},
		&"trigger": {"get": func() -> bool: return weapons.held, "doc": "The trigger is held, or in the beam mode: the beams are on"},
		&"shield": {"get": weapons.shield_up, "doc": "The pilot holds the green beams up, and the shield with them"},
		&"bears": {"get": weapons.bears, "doc": "A gun that aims itself has the target in its cone: 1 yes, 0 no, -1 no such gun or no target"},
		&"ready": {"get": weapons.readiness, "doc": "How ready the mode's weapons are, 0 to 1 (the beams' charge)"},
		&"tubes_loaded": {"get": func() -> int: return weapons.tubes().x, "doc": "Launch tubes loaded now (-1: the hull has none)"},
		&"tubes": {"get": func() -> int: return weapons.tubes().y, "doc": "Launch tubes that still stand (-1: the hull has none)"},
		&"rounds_left": {"get": func() -> int: return weapons.tubes().z, "doc": "Missiles or torpedoes left, those in the tubes too (-1: no tubes)"},
	}), self)


# The seat's numbers from the capital: no meshes, muzzles or flight model of its own.
func _build() -> void:
	mass = spec.mass
	_fuel = FuelTank.new(spec.fuel_capacity_kg)
	_hardpoints = Hardpoints.new()
	_layout = capital.drive.full_layout
	_model = null
	_output = _cold_output()
	if not RetroEngines.of(capital.hardpoints()).is_empty() and not capital.damage.drive_changed.is_connected(_plan_with_the_retros_left):
		capital.damage.drive_changed.connect(_plan_with_the_retros_left)


# The autopilots plan with `capability`: from now on with the braking thrust its standing retros give.
func _plan_with_the_retros_left() -> void:
	var able: ShipCapability = capability()
	able.a_retro = ShipCapability.from_spec(capital.flight_spec, capital.layout).a_retro
	able.changed.emit()


func _physics_process(_delta: float) -> void:
	if capital.is_tier_parked():
		capital.global_transform = global_transform  # away: the world shifts the seat, and the capital stays under it
		return
	if linear_velocity != _put_velocity or angular_velocity != _put_spin:
		_push_velocities()
	_copy_pose()
	var fresh: bool = _take_combat_edges()
	if fresh:
		targeting.apply(_combat)
		if _combat.weapon_next:
			weapons.cycle()
	weapons.watch()
	if _combat.hands_off:
		weapons.switch_off()
	weapons.hold_shield(_combat.fire_held and not _combat.hands_off and weapons.taps())
	var pressed: bool = _combat.fire_tapped if weapons.taps() else _combat.fire_pressed
	weapons.pull(_combat.fire, fresh and pressed and not _combat.hands_off, selected_body(), _selected_part())


## A velocity rebase: the seat's copy loses `dv` as the capital does, so it is not taken for a velocity someone wrote.
func frame_boost(dv: Vector3) -> void:
	linear_velocity -= dv
	_put_velocity = linear_velocity


# --- the capital under it --------------------------------------------------------------------------------------------


func flown_body() -> RigidBody3D:
	return capital


func own_bodies() -> Array[PhysicsBody3D]:
	var out: Array[PhysicsBody3D] = [self, capital]
	out.append_array(capital.rotors)
	return out


## Away, the capital is parked as a ship in the low-attention tier is: off Jolt, the scan and its weapons' rows, its damage kept.
func set_away(away: bool) -> void:
	super.set_away(away)
	if away == capital.is_tier_parked():
		return
	if away:
		weapons.switch_off()
		weapons.hold_shield(false)
		capital.park_for_tier()
	else:
		capital.unpark_from_tier(global_transform, linear_velocity, angular_velocity)


func bow_reach_m() -> float:
	return capital.half_extents().z


func has_cockpit() -> bool:
	return false


## Puts the capital at a World-local pose at rest, whole again and back in play if it was destroyed.
func reset_to(xform: Transform3D) -> void:
	var rest: Vector3 = world.rest_velocity()
	if capital.surfaces.core == null or capital.process_mode == Node.PROCESS_MODE_DISABLED:
		_bring_back(xform)
	weapons.switch_off()
	weapons.hold_shield(false)
	capital.fight.reset()
	if capital.poses != null:
		capital.poses.reset()
	capital.transform = xform
	for rotor: CapitalRotor in capital.rotors:
		rotor.snap()
	capital.reset_physics_interpolation()
	transform = xform
	linear_velocity = rest
	angular_velocity = Vector3.ZERO
	_push_velocities()
	_fuel.refuel()
	_output = _cold_output()
	_reset_step_assist()
	reset_physics_interpolation()


## Whether nothing solid but small craft (the station, another capital, a rock) stands where the hull is, a tenth to spare.
func has_room() -> bool:
	var own: Array[RID] = []
	for body: PhysicsBody3D in own_bodies():
		own.append(body.get_rid())
	return room_at(get_world_3d().direct_space_state, capital.global_transform, capital.half_extents(), own)


## `has_room` for a hull of half size `half` that would stand at `at`.
static func room_at(space: PhysicsDirectSpaceState3D, at: Transform3D, half: Vector3, exclude: Array[RID] = []) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = 2.2 * half
	query.shape = box
	query.transform = at
	query.collision_mask = CollisionLayers.PLAYER | CollisionLayers.CAPITAL | CollisionLayers.ROCK
	query.exclude = exclude
	return space.intersect_shape(query, 1).is_empty()


# Destroyed and out of play: off every table it was still on, whole, and into play again.
func _bring_back(xform: Transform3D) -> void:
	capital.stow()
	capital.damageable.restore()
	capital.process_mode = Node.PROCESS_MODE_INHERIT
	capital.visible = true
	capital.transform = xform
	capital.enter_play()
	if capital.hangar != null:
		capital.hangar.stock_from_loadout()
	if WarshipRacks.of(capital) != null:
		WarshipRacks.of(capital).restock()


func _copy_pose() -> void:
	global_transform = capital.global_transform
	linear_velocity = capital.linear_velocity
	angular_velocity = capital.angular_velocity
	_put_velocity = linear_velocity
	_put_spin = angular_velocity


func _push_velocities() -> void:
	capital.linear_velocity = linear_velocity
	capital.angular_velocity = angular_velocity
	capital.set_course(Vector3.ZERO, linear_velocity, true)
	_put_velocity = linear_velocity
	_put_spin = angular_velocity


# --- flight (`CapitalFlight` asks) -------------------------------------------------------------------------------------


## This tick's command for the flight step: the pilot's, the brake's facing and the auto-track's lead filled in as `Ship` does.
func flight_command_now(delta: float) -> FlightCommand:
	if _flight_fresh and _flight.toggle_assist:
		set_assist(not _assist_on)
	_flight_fresh = false
	var to_body: Basis = capital.global_basis.transposed()
	_flight.face_dir_b = to_body * targeting.selected_offset()
	_update_tracking(delta, to_body)
	return _flight


## Whether the pilot's assist flies this tick, and what the speed is read against: `[assist, own reference, velocity, accel]`.
func flight_frame() -> Array:
	return [_assist_on, _rest_set, _rest_velocity, _rest_accel]


## The body the pilot has selected, null for none.
func selected_body() -> Node3D:
	var id: int = targeting.selected_id()
	var marker: Targetable = instance_from_id(id) as Targetable if id != 0 and is_instance_id_valid(id) else null
	return marker.get_parent() as Node3D if marker != null else null


# Where the part the pilot picked lies in the selected body's frame; zero for the whole ship or none.
func _selected_part() -> Vector3:
	var body: Node3D = selected_body()
	var readout: TargetReadout = targeting.selected_readout() if body != null else null
	return body.global_transform.affine_inverse() * readout.aim_position() if readout != null and not readout.subsystem.is_empty() else Vector3.ZERO


## The `Targetable` id of the hostile the pilot has selected, 0 for none: what a wing told to attack goes for.
func hostile_target_id() -> int:
	var id: int = targeting.selected_id()
	var marker: Targetable = instance_from_id(id) as Targetable if id != 0 and is_instance_id_valid(id) else null
	return id if marker != null and Factions.is_hostile(capital.faction, marker.faction_seen_by(capital.faction)) else 0


# Where the auto-track turns the bow: the lead of the mode chosen, or the target itself for a weapon that needs none; nowhere without a
# lock on a stealthy enemy.
func _lead_offset() -> Vector3:
	var readout: TargetReadout = targeting.selected_readout()
	if readout == null or not readout.is_locked():
		return Vector3.ZERO
	var weapon: WeaponSpec = weapons.lead_spec(readout)
	if weapon == null:
		return readout.aim_position() - global_position
	var lead: Dictionary = InterceptMath.solve(weapons.muzzle_center(), linear_velocity, readout.aim_position(), readout.velocity,
			weapon.aim_speed_mps(), weapon.aim_lifetime_s() * LEAD_PAST_REACH)
	return (lead["lead_point"] as Vector3) - global_position


func set_assist(on: bool) -> void:
	var before: bool = _assist_on
	super.set_assist(on)
	if _assist_on != before:
		_reset_step_assist()


func _reset_step_assist() -> void:
	var flight: CapitalFlight = CapitalFlight.of(world)
	if flight != null:
		flight.reset_assist(capital)


func get_flight_output() -> FlightOutput:
	var flight: CapitalFlight = CapitalFlight.of(world)
	var row: int = flight.row_of(capital) if flight != null else -1
	if row >= 0:
		_fill_output(row, flight.out_vectors, flight.out_scalars)
	return _output


func model_output() -> FlightOutput:
	return get_flight_output()


func applied_force() -> Vector3:
	return capital.applied_force()


func flight_path() -> StringName:
	return &"native"


# Every level zero, sized for the hull's nozzles.
func _cold_output() -> FlightOutput:
	var out := FlightOutput.new()
	out.group_levels.resize(4)
	out.main_levels.resize(_layout.pod_count())
	out.retro_levels.resize(_layout.pod_count())
	out.assist_on = _assist_on
	return out


# --- what it looks like to the camera and the HUD ----------------------------------------------------------------------


func bounding_radius() -> float:
	return maxf(capital.damageable.bounding_radius, capital.half_extents().length())


func display_name() -> String:
	return capital.targetable.display_name


func hull_mesh() -> Mesh:
	return capital.drawn_mesh()


func get_chase_offset() -> Vector3:
	var anchor: Variant = capital.hardpoints().get("chase_anchor")
	var at: Variant = (anchor as Dictionary).get("position") if anchor is Dictionary else null
	if at is Array and (at as Array).size() == 3:
		return Vector3(float(at[0]), float(at[1]), float(at[2]))
	return DEFAULT_CHASE_OFFSET.normalized() * 2.0 * bounding_radius()


func chase_outline() -> AABB:
	return capital.outline()


func chase_look_ahead_m() -> float:
	return get_chase_offset().z * LOOK_AHEAD_PER_OFFSET


## There is no cockpit to show.
func set_cockpit_interior_visible(_shown: bool) -> void:
	_interior_visible = false
