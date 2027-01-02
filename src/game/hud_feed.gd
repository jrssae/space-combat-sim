class_name HudFeed
extends RefCounted
## What the flight HUD and the debug overlay show, read from the live nodes each frame (the HUD never caches anything): the
## HUD's input, the overlay's snapshot and its target bracket, the status line, and the HUD stepping aside for a cinematic or
## the pause menu's backdrop.

## The debug overlay's text is rebuilt this often while it shows: a readout, not an animation.
const OVERLAY_INTERVAL_S: float = 0.1

## One line for the HUD's top center (wave, raiders left, kills); the wave director sets it.
var status_line: String = ""
## Times the overlay's text was rebuilt (tests).
var overlay_refreshes: int = 0
## The scene's overlay and render status, set when Main binds its nodes.
var overlay: DebugOverlay = null
var render_status: RenderStatus = null

var _services: GameServices
var _cast: ScenarioCast
var _overlay_in_s: float = 0.0
var _lock_note := HudLockNote.new()
var _hits := HitCue.new()
var _own_damage := OwnDamage.new()


func _init(services: GameServices, cast: ScenarioCast) -> void:
	_services = services
	_cast = cast


## Rebuilds the overlay's text when it is due, `OVERLAY_INTERVAL_S` apart while it shows (at once when it appears).
func update_overlay(delta: float) -> void:
	_overlay_in_s -= delta
	if not overlay.visible or _overlay_in_s > 0.0:
		return
	_overlay_in_s = OVERLAY_INTERVAL_S
	overlay_refreshes += 1
	overlay.show_snapshot(snapshot())


## Everything the overlay shows, gathered from the subsystems' typed getters.
func snapshot() -> Dictionary:
	var services: GameServices = _services
	var ship: Ship = services.ship
	var camera_rig: CameraRig = services.camera_rig
	var flight_reference: FlightReference = services.flight_reference
	var s: Dictionary = {}
	if ship != null:
		s["speed_mps"] = flight_reference.speed_mps() if flight_reference != null else ship.speed_against_rest()
		s["body_velocity"] = ship.body_velocity()
		s["angular_rate_dps"] = ship.body_angular_velocity() * FlightModel.AXIS_SIGN * (180.0 / PI)
		s["assist_on"] = ship.assist_on
		var out: FlightOutput = ship.get_flight_output()
		if out != null:
			s["pod_yaw_dps"] = out.pod_yaw_cmd * ship.spec.rate_max.y
			s["pod_trim"] = out.trim
		var u: UniversePos = services.world.to_universe(ship.position)
		s["universe_position"] = PackedFloat64Array([u.x, u.y, u.z])
		s["system_id"] = String(u.system_id)
		var readout: TargetReadout = ship.targeting.selected_readout()
		if readout != null:
			s["target_name"] = readout.display_name
			s["target_range_m"] = readout.range_m
			s["target_closing_mps"] = readout.closing_mps if readout.is_locked() else NAN
			var cam: Camera3D = camera_rig.active_camera()
			s["target_behind"] = cam != null and cam.is_position_behind(readout.position)
		else:
			s["target_name"] = ""
	s["camera_mode"] = String(CameraRig.mode_name(camera_rig.mode))
	if services.cannon != null:
		s["weapon_mode"] = services.cannon.mode_name() if not ship is FlownCapital \
				else (ship as FlownCapital).weapons.mode_name()
		if services.combatant.missiles != null and services.combatant.missiles.selected:
			s["weapon_mode"] = MissileRack.MODE_NAME
	s["timescale"] = Engine.time_scale
	s["renderer"] = String(RenderStatus.renderer())
	s["fps"] = Engine.get_frames_per_second()
	s["gpu"] = RenderingServer.get_video_adapter_name()
	s["vram"] = render_status.vram()
	s["pads"] = services.input_source.pad_info()
	return s


## The HUD's reference point (its `REF` range and closing speed): the player's reference, or the launch point when there is
## none. Universe coordinates.
func reference_point() -> UniversePos:
	var flight_reference: FlightReference = _services.flight_reference
	if flight_reference != null and flight_reference.frame.is_set():
		return flight_reference.universe_position
	return _services.spawn_position


## Whether the hull the player flies has a gun of its own. The HUD leaves out the charge bar, the guns lamp and the lead otherwise:
## turrets have none of these, also while the trigger directs them.
func player_armed() -> bool:
	var combatant: Combatant = _services.combatant
	var ship: Ship = _services.ship
	if ship is FlownCapital:
		return not (ship as FlownCapital).weapons.modes.is_empty()
	return combatant != null and ship != null and not ship.get_muzzles().is_empty()


# A flown capital's weapon mode in place of a fighter's cannon: its name, how ready it is, and where its lead is worked out from
# (no lead for a beam, a guided round or a mine).
func _feed_flown_weapons(input: HudInput, weapons: FlownWeapons) -> void:
	var ready: float = weapons.readiness()
	var weapon: WeaponSpec = weapons.lead_spec(input.target)
	input.fire_mode = weapons.mode_name()
	input.charge_fraction = ready
	input.weapon_standing = weapons.standing()
	input.weapon_powered = weapons.has_power()
	input.guns_ready = ready >= 1.0
	if weapons.mode == FlownWeapons.Mode.GUNS:
		input.guns_ready = weapons.has_a_shot()
	if weapons.mode == FlownWeapons.Mode.BEAMS:
		input.guns_ready = ready > 0.0  # beams burn on any charge
		input.beams = "on" if weapons.beams_on() else "off"
	if weapons.mode == FlownWeapons.Mode.MISSILES:
		input.tubes = weapons.tubes()
	if weapons.mode == FlownWeapons.Mode.DRIVER:
		var driver: MassDriver = weapons.driver_state()
		input.guns_ready = driver != null and driver.waits == MassDriver.Wait.NONE
	input.shield_up = weapons.shield_up()
	input.gun_bears = weapons.bears()
	input.muzzle_position = weapons.muzzle_center()
	input.weapon_speed_mps = weapon.aim_speed_mps() if weapon != null else 0.0
	input.weapon_lifetime_s = weapon.aim_lifetime_s() if weapon != null else 0.0
	input.has_sight_point = weapons.has_sight()
	input.sight_point = weapons.sight_point()


## A cinematic hides the HUD and brings the letterbox in; the comms panel keeps its subtitles.
func on_camera_mode_changed(new_mode: CameraRig.Mode) -> void:
	var cinematic: bool = new_mode == CameraRig.Mode.CINEMATIC
	_services.hud.cinematic = cinematic
	_services.letterbox.shown = cinematic


## The slow camera move behind the pause menu; the flight HUD steps aside while it runs.
func start_pause_backdrop() -> void:
	if not bool(Settings.get_value(&"pause_backdrop")) or _services.ship == null:
		return
	if _services.camera_rig.start_backdrop(float(Settings.get_value(&"pause_backdrop_loop_s")), _services.ship.bounding_radius()):
		_services.hud.cinematic = true


func stop_pause_backdrop() -> void:
	var camera_rig: CameraRig = _services.camera_rig
	if camera_rig.is_backdrop_running():
		camera_rig.stop_backdrop()
		_services.hud.cinematic = camera_rig.is_playing_shot()


## The overlay's target bracket: the HUD has its own box, and a cinematic shows neither.
func update_bracket() -> void:
	var hud: Hud = _services.hud
	var ship: Ship = _services.ship
	if hud.visible or hud.cinematic or ship == null:
		overlay.hide_bracket()
		return
	var readout: TargetReadout = ship.targeting.selected_readout()
	var cam: Camera3D = _services.camera_rig.active_camera()
	if readout == null or cam == null or cam.is_position_behind(readout.position):
		overlay.hide_bracket()
		return
	overlay.show_bracket(cam.unproject_position(readout.position))


## This frame's `HudInput`, read from the live nodes.
func build_hud_input() -> HudInput:
	var services: GameServices = _services
	var ship: Ship = services.ship
	var cannon: PulseCannon = services.cannon
	var combatant: Combatant = services.combatant
	var camera_rig: CameraRig = services.camera_rig
	var flight_reference: FlightReference = services.flight_reference
	var world: WorldFrame = services.world
	var tree: SceneTree = services.scene_root.get_tree()
	var camera: Camera3D = camera_rig.active_camera()
	var input := HudInput.new()
	if camera == null or ship == null:
		return input
	input.camera_transform = camera.global_transform
	input.projection = camera.get_camera_projection()
	input.viewport_size = services.scene_root.get_viewport().get_visible_rect().size
	input.cockpit = camera_rig.mode == CameraRig.Mode.COCKPIT
	input.now_s = SimClock.now()
	input.show_grid = bool(Settings.get_value(&"hud_targeting_grid"))
	input.own_position = ship.global_position
	input.own_basis = ship.global_basis
	input.own_velocity = ship.linear_velocity
	input.show_velocity_marker = bool(Settings.get_value(&"hud_velocity_marker"))
	input.has_reference = true
	input.reference_position = world.universe_to_local(reference_point())  # with this frame's origin: it follows every rebase
	if flight_reference != null and flight_reference.frame.is_set():
		var station: Station = services.far_props.station if services.far_props != null else null
		if station != null and is_instance_valid(station) and flight_reference.frame.id == station.home_id:
			input.reference_position = station.nearest_hull(input.own_position)  # how far off its skin is, not its middle
		input.reference_velocity = flight_reference.frame.rest_velocity
		input.reference_name = flight_reference.frame.label
	else:
		input.reference_velocity = ship.rest_velocity()
	if flight_reference != null:
		input.altitude_m = flight_reference.frame.altitude_m
		input.altitude_body = flight_reference.frame.altitude_body
	input.tracking = ship.get_flight_output().tracking
	input.running_lights = ship.running_lights
	input.assist = ship.assist_on
	input.guns_ready = cannon.gate.capacitor == null or cannon.gate.capacitor.can_afford(1, SimClock.now())
	input.covered = services.text_on_picture()
	var radio: Rect2 = services.radio_plate()
	if radio.has_area():
		input.covered.append(radio)
	input.screen_sizes = services.hud.screens.sizes() if services.hud.screens != null else {}
	input.target_screen_seen = input.screen_sizes.is_empty() or not input.cockpit or services.hud.screens.in_view(&"right", camera)
	input.overlay_bottom_px = overlay.text_bottom_px() if overlay.visible else 0.0
	var muzzles: Array[Node3D] = ship.get_muzzles()
	var mean := Vector3.ZERO
	for muzzle: Node3D in muzzles:
		mean += muzzle.global_position
	input.muzzle_position = mean / float(muzzles.size()) if not muzzles.is_empty() else ship.global_position
	input.weapon_speed_mps = cannon.weapon.aim_speed_mps()
	input.weapon_lifetime_s = cannon.weapon.aim_lifetime_s()
	input.faction = combatant.faction
	var life: ShipLife = ShipLife.of(ship.flown_body())
	if life != null:
		input.hull_fraction = life.share
		input.hull_part = life.part
		input.hull_healable = life.healable
	input.own_spotted = Stealth.spotted(ship.flown_body().get_instance_id())
	input.damage_layout = combatant.damageable.zones.layout
	input.damage_zones = combatant.damageable.zone_severities()
	input.own_damage = _own_damage.of(ship, combatant)
	_hits.watch(combatant.damageable)
	input.hit_flash = _hits.flash(input.now_s)
	input.hit_sides = _hits.sides(input.now_s)
	input.god = DebugConsole.flags.invulnerable
	var tank: FuelTank = ship.get_fuel_tank()
	input.fuel_fraction = tank.fraction()
	input.fuel_unlimited = tank.unlimited
	input.charge_fraction = cannon.charge_fraction()
	input.armed = player_armed()
	input.fire_mode = cannon.mode_name()
	input.shield_up = combatant.damageable.bow_shield != null and combatant.damageable.bow_shield.is_up()
	input.has_sight_point = cannon.swings()
	input.sight_point = cannon.sight_point()
	var missiles: MissileRack = combatant.missiles
	if missiles != null:
		input.missiles_left = missiles.left
		if missiles.selected:
			input.missiles_chosen = true
			input.fire_mode = MissileRack.MODE_NAME
			input.charge_fraction = missiles.readiness()
			input.guns_ready = input.charge_fraction >= 1.0
			input.weapon_speed_mps = 0.0  # a guided round needs no lead
	input.target = ship.targeting.selected_readout()
	var mark_reach_m: float = missiles.weapon.turret_range_m if input.missiles_chosen else cannon.weapon.beam_range_m if cannon.weapon.is_lance() else 0.0
	if ship is FlownCapital:
		_feed_flown_weapons(input, (ship as FlownCapital).weapons)
		mark_reach_m = (ship as FlownCapital).weapons.mark_reach_m()
	input.target_unknown = input.target != null and not ship.targeting.selection_identified
	_feed_target(input, ship)
	_feed_reach(input, mark_reach_m)
	# The radar's contacts straight from the targetables: the candidate list is built only when something cycles it.
	input.radar_contacts = RadarContacts.gather(tree, ship.flown_body(), ship.targeting.system.sensor_range_m)
	input.ident_range_m = ship.targeting.system.ident_range_m
	input.selected_id = ship.targeting.selected_id()
	var capital_rules: CapitalMarkerRules = services.capital_rules
	input.capital_rules = capital_rules
	if capital_rules != null and capital_rules.enabled:
		input.capitals = CapitalContacts.gather(tree, ship.flown_body(), capital_rules.max_range_m,
				ship.targeting.system.sensor_range_m, input.ident_range_m)
	input.minefields = MineMarks.gather(ship.global_position, combatant.faction)
	_feed_tools(input)
	input.status_line = status_line
	if status_line.is_empty() and services.standing != null:
		input.status_line = services.standing.hud_line()
	var cargo_bay: CargoBayHost = services.cargo_bay
	if not cargo_bay.visit_line().is_empty():
		input.status_line = cargo_bay.visit_line()  # a cargo visit's stage and the pods' time left, above the abort's prompt
	if services.repairs != null and services.repairs.is_on():
		input.status_line = services.repairs.hud_line()
	input.objectives = services.objectives.active()
	input.roster = services.wings.hud_roster()
	input.roster_color = Factions.FRIENDLY_COLOR
	input.ship_rows = services.own_ship.hud_rows()
	input.ack_line = _loudest_line(input.radar_contacts)
	input.prompt_line = services.interactions.prompt_marked()
	if input.prompt_line.is_empty():
		input.prompt_line = services.welder.prompt() if services.welder.is_carried() else services.own_ship.hold_prompt()
	input.approach_cue = services.interactions.cue()
	input.interact_progress = services.adapter.last.ui.interact_progress
	if _cast.route_active():
		var path: BehaviourFollowPath = _cast.instructor_path
		input.status_line = path.status_line(_cast.instructor.display_name)
		var waypoint: UniversePos = path.waypoint_position()
		if waypoint != null:
			input.has_waypoint = true
			input.waypoint_position = world.universe_to_local(waypoint)  # this frame's World frame (rebase-proof)
			input.waypoint_label = path.waypoint_label()
			input.waypoint_key = "route:" + input.waypoint_label
	return input


# The one line under the status line: of everything that has something to say, the first of this list, loudest first.
func _loudest_line(contacts: RadarContacts) -> String:
	var services: GameServices = _services
	var ship: Ship = services.ship
	return first_said([
		VortexHazard.warning(ship.flown_body(), ship.get_tree()),  # sitting where a jump point is about to form
		MineMarks.warning(contacts, services.combatant.faction, ship.global_position),
		services.own_ship.power_text(),  # the ship's one big gun: what it costs, and how long that lasts
		(ship as FlownCapital).weapons.note_text() if ship is FlownCapital else "",  # a weapon knocked out, and what is chosen for it
		services.own_ship.notice_text(),  # an order to the capital's own turrets, or nothing to order
		services.cargo_bay.notice_text(),  # how a cargo visit ended
		services.docking.notice_text(),  # Control's offer, a wingman's call
		services.wings.ack_text(),
	])


## The first of `lines` that says anything, "" when none does.
static func first_said(lines: PackedStringArray) -> String:
	for line: String in lines:
		if not line.is_empty():
			return line
	return ""


# A tender's welder in a gun's place, and the ships that want it.
func _feed_tools(input: HudInput) -> void:
	var welder: TenderWelder = _services.welder
	if not welder.is_carried():
		return
	var now: Dictionary = welder.readout()
	input.tool_text = now["text"]
	input.charge_fraction = now["share"]
	input.repairs = RepairMarks.gather(welder.needs)
	input.at_hand = welder.at_hand()


# The target's lock and what of its hull will heal, and the damage wireframes: the flown hull's, and the target's (an unidentified
# one's outline only, Q181).
func _feed_target(input: HudInput, ship: Ship) -> void:
	var marker := instance_from_id(input.target.id) as Targetable if input.target != null \
			and is_instance_id_valid(input.target.id) else null
	var body: Node = marker.get_parent() if marker != null else null
	if marker != null:
		input.target_hull_near = marker.nearest_hull
	if input.target != null:
		input.target.lock = _lock_note.shown(input.target.id, input.target.lock, SimClock.now())
		input.target_lock_note = HudLockNote.giver_text(input.target.lock, ship.flown_body().get_instance_id())
		var life: ShipLife = ShipLife.of(body) if not input.target_unknown else null
		input.target_healable = life.healable if life != null else 0.0
	var wires: HudWires = _services.hud.wires if _services.hud != null else null
	if wires == null:
		return
	wires.follow(ship.flown_body(), body, input.target_unknown)
	if _services.hud.screens != null:
		_services.hud.screens.show_target(body as Node3D, wires.target, wires.target_alpha())
	input.own_wire = wires.own_texture()
	input.target_wire = wires.target_texture()
	input.target_wire_alpha = wires.target_alpha()


# Whether the weapon chosen reaches the target: a beam or a guided round by its reach (`mark_reach_m`, 0 for a gun), a gun by the flight of its
# shots. Measured on a big ship from the mount that reaches it best, and to the target's skin, which may lie far before its middle.
func _feed_reach(input: HudInput, mark_reach_m: float) -> void:
	input.marks_target = mark_reach_m > 0.0
	if input.target == null or not (input.marks_target or input.weapon_speed_mps > 0.0):
		return
	var at: Vector3 = input.target.aim_position()
	var shift := Vector3.ZERO  # how far the target moves, as the shooter sees it, while a shot flies to it
	var flight_s: float = 0.0
	var reach_m: float = mark_reach_m
	if not input.marks_target:
		var lead: Dictionary = InterceptMath.solve(input.muzzle_position, input.own_velocity, at, input.target.velocity, input.weapon_speed_mps, INF)
		if not bool(lead["ok"]):
			return
		shift = (lead["lead_point"] as Vector3) - at
		flight_s = lead["t"]
		reach_m = input.weapon_speed_mps * input.weapon_lifetime_s
	var from: Vector3 = input.muzzle_position
	if _services.ship is FlownCapital:
		var weapons: FlownWeapons = (_services.ship as FlownCapital).weapons
		var mount: Dictionary = weapons.nearest_mount(at + shift, weapons.lead_spec(input.target))
		from = mount["at"]
		reach_m = mount["reach_m"]
	var aimed := instance_from_id(input.target.id) as Targetable if is_instance_id_valid(input.target.id) else null
	input.target_in_reach = BeamReach.strikes(from, at + shift, reach_m, aimed.get_parent() as Node3D if aimed != null else null,
			input.target.position + shift)
	if not input.marks_target:
		input.weapon_lifetime_s = flight_s * 1.001 if input.target_in_reach else 0.0
