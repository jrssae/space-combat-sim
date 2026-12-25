class_name CameraConsole
extends RefCounted
## The camera's console: provider `camera` and commands `camera [cockpit|chase]`, `chase_distance [nearer|normal|farther]` and
## `look <yaw> [pitch]|off`, registered by the `CameraRig`, whose `_exit_tree` takes them out again.


static func register(rig: CameraRig) -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	registry.register_provider(&"camera", ConsoleVars.new({
		&"mode": {"get": func() -> StringName: return CameraRig.mode_name(rig.mode),
				"set": func(value: Variant) -> void: rig.set_mode(CameraRig.mode_from_name(StringName(str(value)))),
				"type": TYPE_STRING_NAME, "choices": CameraRig.MODE_CHOICES,
				"doc": "Active camera: cockpit, chase or cinematic (a shot playing; set it to cockpit or chase for after the shot)"},
		&"fov": {"get": func() -> float: return rig.active_camera().fov, "unit": "deg",
				"doc": "Field of view of the active camera"},
		&"shot": {"get": func() -> String: return String(rig.playing_shot().id) if rig.is_playing_shot() else "none",
				"doc": "The cinematic shot playing, or none"},
		&"backdrop": {"get": rig.is_backdrop_running, "type": TYPE_BOOL, "doc": "The pause menu's camera move is running"},
		&"backdrop_phase": {"get": func() -> float: return rig.backdrop_phase(),
				"doc": "Where the pause menu's camera move is in its loop, 0 to 1"},
		&"shot_time_s": {"get": func() -> float: return rig.shot_time_s() if rig.is_playing_shot() else 0.0, "unit": "s",
				"doc": "Sim time into the shot playing"},
		&"cut_log": {"get": func() -> bool: return rig.cuts.printing, "set": func(value: Variant) -> void: rig.cuts.printing = bool(value),
				"type": TYPE_BOOL, "doc": "Print every camera cut with how far it turns and moves the view (M10-T100)"},
		&"last_cut": {"get": func() -> String: return String(rig.cuts.entries.back()["text"]) if not rig.cuts.entries.is_empty() else "none",
				"doc": "The last camera cut: from, to, how far it turned and moved the view"},
		&"cut_frames": {"get": func() -> String: return rig.cut_frames, "set": func(value: Variant) -> void: rig.cut_frames = str(value),
				"type": TYPE_STRING, "doc": "Save the frames either side of each cut in this folder (\"\" for none), for review sheets"},
		&"autopilot_look": {"get": func() -> String: return rig.autopilot_look.state_name(),
				"doc": "Free look under an autopilot (M10-T110): off, default (the view on the autopilot's destination) or free (where the pilot turned it)"},
	}), rig)
	registry.register_command(ConsoleCommand.new(&"camera",
			"Switch to the cockpit or chase camera; with no argument, toggle",
			[ConsoleArg.enum_optional(&"mode", CameraRig.MODE_CHOICES)]),
			func(args: Dictionary) -> ConsoleResult: return _cmd_camera(rig, args), rig)
	registry.register_command(ConsoleCommand.new(&"chase_distance",
			"How far behind the ship the chase camera sits (the setting of that name); with no argument, tell",
			[ConsoleArg.enum_optional(&"distance", CameraRig.CHASE_DISTANCES.keys())]),
			func(args: Dictionary) -> ConsoleResult: return _cmd_chase_distance(rig, args), rig)
	registry.register_command(ConsoleCommand.new(&"look",
			"Hold the view at yaw and pitch degrees off the nose, for captures; L3 and the mouse do nothing until `look off`",
			[ConsoleArg.string_required(&"yaw"), ConsoleArg.float_optional(&"pitch", 0.0, -90.0, 90.0)]),
			func(args: Dictionary) -> ConsoleResult: return _cmd_look(rig, args), rig)


static func _cmd_camera(rig: CameraRig, args: Dictionary) -> ConsoleResult:
	var requested: Variant = args[&"mode"]
	if requested == null:
		rig.toggle()
	else:
		rig.set_mode(CameraRig.mode_from_name(StringName(str(requested))))
	return ConsoleResult.line(ConsoleFormat.key_value("camera.mode", CameraRig.mode_name(rig.mode)))


static func _cmd_chase_distance(rig: CameraRig, args: Dictionary) -> ConsoleResult:
	if args[&"distance"] != null:
		Settings.set_value(&"chase_distance", StringName(str(args[&"distance"])))
	return ConsoleResult.line("%s, %.0f m from the ship" % [ConsoleFormat.key_value("settings.chase_distance",
			Settings.get_value(&"chase_distance")), rig.chase_config.offset_local.length()])


static func _cmd_look(rig: CameraRig, args: Dictionary) -> ConsoleResult:
	var yaw_text: String = String(args[&"yaw"])
	if yaw_text == "off":
		rig.free_look()
		return ConsoleResult.line("the view is free again")
	if not yaw_text.is_valid_float():
		return ConsoleResult.failure("look takes yaw and pitch in degrees, or off, not '%s'" % yaw_text)
	rig.hold_look(yaw_text.to_float(), float(args[&"pitch"]))
	return ConsoleResult.line("the view held at yaw %.0f, pitch %.0f" % [rig.look_goal().x, rig.look_goal().y])
