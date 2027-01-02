class_name PlayerControls
extends RefCounted
## The pilot's input to the player's ship, once per physics tick: one `PilotCommand` from the adapter becomes flight and combat
## commands, the autopilots' and the console's holds go on top, and the UI actions (pause, camera, respawn, wing orders) run.
## Also the mouse capture and the input settings. Main calls it from its own callbacks, so its tick order stays Main's.

## Takes the ship out of the pilot's hands while a cinematic or an autopilot holds it.
var control_lock: ControlLock = ControlLock.new()
## The player's trigger over the turrets of a turreted hull.
var turret_focus: TurretFocus = TurretFocus.new()
## The view of a mining ship's hold while it moves.
var hold_view: HoldView = HoldView.new()

var _services: GameServices
var _respawn: Callable
# The console held the trigger on the last tick: its first tick is a press.
var _debug_fire_was: bool = false
var _debug_fire_hold: TapHold = TapHold.new()


func _init(services: GameServices, respawn: Callable) -> void:
	_services = services
	_respawn = respawn


## The pilot's source and the adapter's settings; a headless run with no source given reads idle.
func setup_input() -> void:
	var services: GameServices = _services
	if services.input_source == null and DisplayServer.get_name() == "headless":
		# No window, no pilot: a pad or key touched during a headless run must never steer a recorded or console-driven
		# fight. The base source reads idle; tests and tools still give their own.
		services.input_source = InputSource.new()
	if services.input_source == null:
		var source := GodotInputSource.new()
		source.load_calibration(Settings.get_pad_calibration())
		source.trigger_rest_changed.connect(Settings.set_trigger_rest)
		services.input_source = source
	_apply_input_settings()
	Settings.changed.connect(_on_setting_changed)
	DebugConsole.set_input_source(services.input_source, services.adapter)


func _apply_input_settings() -> void:
	var adapter: InputAdapter = _services.adapter
	adapter.stick_deadzone = float(Settings.get_value(&"stick_deadzone"))
	adapter.invert_y = bool(Settings.get_value(&"invert_y"))
	adapter.invert_look_y = bool(Settings.get_value(&"invert_look_y"))
	adapter.target_hold_s = float(Settings.get_value(&"target_hold_s"))
	adapter.interact_hold_s = float(Settings.get_value(&"interact_hold_s"))
	adapter.mouse_full_rate_px_s = MouseFeel.full_rate_px_s(float(Settings.get_value(&"mouse_sensitivity")))
	Engine.physics_jitter_fix = float(Settings.get_value(&"physics_jitter_fix"))
	Engine.max_physics_steps_per_frame = int(Settings.get_value(&"physics_max_steps_per_frame"))
	var godot_source := _services.input_source as GodotInputSource
	if godot_source != null:
		godot_source.trigger_deadzone = float(Settings.get_value(&"trigger_deadzone"))


func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key in [&"stick_deadzone", &"invert_y", &"invert_look_y", &"target_hold_s", &"interact_hold_s", &"trigger_deadzone", &"mouse_sensitivity",
			&"physics_jitter_fix", &"physics_max_steps_per_frame"]:
		_apply_input_settings()


## One physics tick of the pilot's input: the open menu's, or the flight's with the autopilots and debug holds on top.
func step(delta: float) -> void:
	var services: GameServices = _services
	var adapter: InputAdapter = services.adapter
	var input_source: InputSource = services.input_source
	var tree: SceneTree = services.scene_root.get_tree()
	var mission: MissionRunner = services.mission
	var camera_rig: CameraRig = services.camera_rig
	if services.pause_menu != null and services.pause_menu.is_open():
		# Behind the pause menu the pad belongs to the menu: only Start (and Esc) is read.
		handle_ui(adapter.sample_menu(input_source, delta))
		return
	if services.target_menu.is_open():
		# The target menu has the pad and the game is paused: only its stick, select, back and Start are read.
		services.target_menu.step(adapter.sample_radial(input_source, delta), delta)
		return
	if services.comms.is_open():
		services.comms.step(adapter.sample_radial(input_source, delta))
		hold_view.step(camera_rig, services.own_ship.flown() if services.player_alive else null, PilotCommand.new())  # the menu's stick steers nothing
		return
	# On a target that offers an interaction (a gate within reach, a station bay) a long hold of X runs it.
	# A mission's opening is skipped the same way, with a hold of X.
	var opening: bool = mission != null and mission.opening_skip_offered()
	# An autopilot flying the ship is left with its own hold of X; a tap of X does nothing while the controls are held.
	var abortable: StringName = services.autopilot_abort.offered()
	adapter.interaction_offered = opening or abortable != &"" or services.interactions.offer() != null
	adapter.hold.hold_s = AutopilotAbort.hold_s() if abortable != &"" else services.interactions.hold_s()
	adapter.taps_blocked = services.controls_locked() or services.welder.grapple.has_ship() or services.repairs.autopilot.flies()
	# While an autopilot flies the ship the right stick and the mouse look around, and L3 or R3 put the view back.
	var look_point: Variant = services.autopilot_look_point() if not tree.paused else null
	adapter.autopilot_look = look_point != null
	# A long press of X steps a capital's subsystems unless X already means an interaction, an abort or the opening's skip.
	adapter.subsystems_offered = not adapter.interaction_offered and services.ship != null \
			and not services.ship.targeting.subsystem_entries().is_empty()
	var pc: PilotCommand = adapter.sample(input_source, delta)
	var aborted: bool = services.autopilot_abort.take(pc.ui, abortable)
	if opening:
		mission.take_opening_hold(pc.ui)
	var filming: bool = camera_rig.is_playing_shot()
	# With no shot on screen, A skips the autopilot's leg as it would skip a shot; Start still pauses.
	var leg_skip: Callable = _leg_skip() if look_point != null and not filming and services.controls_locked() else Callable()
	if control_lock.apply(pc, services.controls_locked(), filming, leg_skip.is_valid()):
		if services.station_loss.skip():
			pass  # the last shot runs on while the picture goes black
		elif filming:
			camera_rig.stop_shot()
			services.launches.skip()  # a launch's shot skipped jumps the player to the hand-off
			services.docking.skip()  # a docking's shot skipped jumps to the bay, then to the end of the repair
			services.gates.skip()  # a gate run's shot skipped goes through the gate, as A on the line-up does
			services.own_ship.jump.skip()  # and the own jump point's, the wait for its fighters too
		else:
			leg_skip.call()
	if pc.ui.interact and not opening and abortable == &"" and not aborted:  # a hold spent on the opening or an abort runs nothing else
		services.interactions.run_offered()
	var autopilot: FlightCommand = services.gates.step_player(delta) if not tree.paused else null
	if autopilot == null and not tree.paused:
		autopilot = services.own_ship.step_player(delta)  # or a capital into its own jump point, or as it fades
	if autopilot == null and not tree.paused:
		autopilot = services.docking.step_player(delta)  # the docking autopilot flies the ship into the bay
	if autopilot == null and not tree.paused:
		autopilot = services.ship_docks.step_player(delta)  # or onto a ship's docking collar
	if autopilot == null and not tree.paused:
		autopilot = services.cargo_bay.step_player(delta)  # or backs a cargo vessel in at the cargo bay
	if autopilot == null and not tree.paused:
		autopilot = services.launches.step_player(delta)  # a launched fighter's engines light as it clears the arm
	if autopilot == null and not tree.paused:
		autopilot = services.welder.grapple.step_player(delta, pc.flight)  # or the tender to a hull, and rests on it
	if autopilot == null and not tree.paused:
		autopilot = services.repairs.autopilot.step_player()  # or a capital to her repair berth, and holds her there
	if not tree.paused:
		hold_view.step(camera_rig, services.own_ship.flown() if services.player_alive else null, pc)
	if autopilot != null:
		pc.flight = autopilot
	_apply_debug_holds(pc, delta)
	if pc.flight.autotrack and not _target_for_autotrack():
		adapter.autotrack_on = false
		pc.flight.autotrack = false
	if not tree.paused and services.player_alive:
		services.combatant.apply_commands(pc.flight, pc.combat)
	if not tree.paused:
		turret_focus.standing_id = services.own_ship.standing_target() if services.own_ship != null else 0
		turret_focus.step(services.combatant, pc.combat.fire and services.player_alive, SimCore.for_tree(tree))
		services.welder.pull(pc.combat.fire)
		if pc.combat.fire_pressed and services.player_alive:
			services.own_ship.fire_hold()
	if look_point != null:
		camera_rig.set_autopilot_look(delta, look_point, pc.ui.look_stick, pc.ui.look_mouse_px, pc.ui.look_reset)
	elif not tree.paused:
		camera_rig.set_look(delta, pc.ui.look_active, pc.ui.look_stick, pc.ui.look_mouse_px)
	handle_ui(pc.ui)
	if pc.ui.comms_open:
		services.comms.open()  # says nothing when it cannot (the player is down, a cinematic): the press is simply lost
	if pc.ui.target_menu_open:
		services.target_menu.open()  # it says nothing when it cannot (the player is down, a cinematic): the hold is simply lost


# The console's throttle, stick and trigger holds, on top of the pilot's input for captures and tests.
func _apply_debug_holds(pc: PilotCommand, delta: float) -> void:
	var services: GameServices = _services
	if services.debug_throttle > 0.0:
		pc.flight.main_left = maxf(pc.flight.main_left, services.debug_throttle)
		pc.flight.main_right = maxf(pc.flight.main_right, services.debug_throttle)
	elif services.debug_throttle < 0.0:
		pc.flight.retro_left = maxf(pc.flight.retro_left, -services.debug_throttle)
		pc.flight.retro_right = maxf(pc.flight.retro_right, -services.debug_throttle)
	if services.debug_rot != Vector3.ZERO or services.debug_strafe != Vector2.ZERO:
		pc.flight.rot = services.debug_rot
		pc.flight.strafe = services.debug_strafe
	pc.combat.fire = pc.combat.fire or services.debug_fire
	pc.combat.fire_pressed = pc.combat.fire_pressed or (services.debug_fire and not _debug_fire_was)
	_debug_fire_was = services.debug_fire
	_debug_fire_hold.step(services.debug_fire, delta, services.adapter.target_hold_s)
	pc.combat.fire_tapped = pc.combat.fire_tapped or _debug_fire_hold.tapped
	pc.combat.fire_held = pc.combat.fire_held or _debug_fire_hold.held


# The skip of the autopilot leg flying the player with no shot on screen, or an empty Callable when the leg has none: the
# gate's or the own jump point's way in (through it), the docking bay's way in or out (into the bay, to the hand-over), the cargo visit's way to
# the hold point. Docking at a ship and a launch's burn have no skip.
func _leg_skip() -> Callable:
	var services: GameServices = _services
	if services.gates != null and services.gates.skip_offered():
		return services.gates.skip
	if services.own_ship != null and services.own_ship.jump.skip_offered():
		return services.own_ship.jump.skip
	if services.docking != null and services.docking.skip_offered():
		return services.docking.skip
	if services.cargo_bay != null and services.cargo_bay.skip_offered():
		return services.cargo_bay.skip
	return Callable()


# Auto-track needs a target: with none selected the nearest hostile is taken; with none in range it switches itself off.
func _target_for_autotrack() -> bool:
	var ship: Ship = _services.ship
	if ship == null or not _services.player_alive:
		return false
	return ship.targeting.system.has_selection() or ship.targeting.select_nearest_hostile()


## The mouse flies the ship (architecture §6.1): its motion, and the wheel that moves the camera, go to the input source,
## which hands them to the adapter once per physics tick.
func input(event: InputEvent) -> void:
	var source := _services.input_source as GodotInputSource
	if source == null:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		source.add_mouse_motion((event as InputEventMouseMotion).relative)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var button: int = (event as InputEventMouseButton).button_index
		if button == MOUSE_BUTTON_WHEEL_DOWN:
			source.add_wheel(1)
		elif button == MOUSE_BUTTON_WHEEL_UP:
			source.add_wheel(-1)


## The UI actions of one tick: pause, camera, respawn, overlay, lights, screenshot and the wing's orders.
func handle_ui(ui: UiCommand) -> void:
	var services: GameServices = _services
	if ui.pause:
		services.pause_menu.on_pause_action()
	if ui.toggle_camera:
		services.camera_rig.toggle()
	if ui.camera_steps != 0:
		CameraPlaces.step(services.camera_rig, ui.camera_steps)
	if ui.reset and services.mission == null:  # no respawn in a mission
		_respawn.call()
	if ui.toggle_overlay:
		Settings.set_value(&"show_overlay", not bool(Settings.get_value(&"show_overlay")))
	if ui.toggle_running_lights and services.player_alive:
		services.ship.running_lights = not services.ship.running_lights
	if ui.screenshot:
		var result: ConsoleResult = DebugConsole.registry.execute_tokens(PackedStringArray(["screenshot"]))
		print("[screenshot] ", result.lines[0] if result.ok and not result.lines.is_empty() else result.error)
	_give_wing_orders(ui)


# Keys 1-4 (UiCommand edges, never `Input`): orders for the player's wing (architecture §16.3), or a flown capital's own wings.
func _give_wing_orders(ui: UiCommand) -> void:
	if _services.own_ship != null and _services.own_ship.wing_keys(ui):
		return
	var wings: WingDirector = _services.wings
	if ui.wing_attack:
		wings.give_order(AiContext.Order.ATTACK_MY_TARGET)
	if ui.wing_form:
		wings.give_order(AiContext.Order.FORM_ON_ME)
	if ui.wing_engage:
		wings.give_order(AiContext.Order.ENGAGE_AT_WILL)
	if ui.wing_cover:
		wings.give_order(AiContext.Order.COVER_ME)
	if ui.wing_form_hold:
		wings.give_order(AiContext.Order.FORM_HOLD_FIRE)
	if ui.wing_hold:
		wings.give_order(AiContext.Order.HOLD_POSITION)
	if ui.wing_dock and _services.docking.order_available():  # with no home dock in range the key does nothing
		_services.docking.order_wing()


## Captures the mouse while flying. Alt (window managers use Alt+drag to move a window), the console, the pause and a window
## without focus give it back, and the source then reads it as idle.
func update_mouse_capture() -> void:
	var godot_source := _services.input_source as GodotInputSource
	if godot_source == null or DisplayServer.get_name() == "headless":
		return
	var root: Node3D = _services.scene_root
	var target_menu: TargetMenuDirector = _services.target_menu
	var comms: CommsMenuDirector = _services.comms
	# A radial menu keeps the mouse too: its direction points at a slice.
	var in_play: bool = not root.get_tree().paused or (target_menu != null and target_menu.is_open()) or (comms != null and comms.is_open())
	var flying: bool = in_play and not DebugConsole.is_open() and root.get_window().has_focus() \
			and not Input.is_physical_key_pressed(KEY_ALT)
	var wanted: Input.MouseMode = Input.MOUSE_MODE_CAPTURED if flying else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != wanted:
		Input.mouse_mode = wanted
	godot_source.mouse_free = not flying
