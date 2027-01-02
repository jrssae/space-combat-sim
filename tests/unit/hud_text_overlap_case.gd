extends "res://tests/unit/hud_text_case.gd"
## Nothing on the HUD is drawn over anything else, at one text size: every text the painter draws, as it draws it, against every other text
## and every gauge on the same surface; the chase view's window and the cockpit's three screens, at every shape of window and the smallest
## one, with the longest things each place shows. `test_hud_text_overlap*.gd` run it, one file for each size.


## The `menu_text_size` the file is for.
func text_size() -> int:
	return 24


func before_all() -> void:
	Settings.set_value(MenuText.SETTING, text_size())


func after_all() -> void:
	Settings.reset(MenuText.SETTING)


func test_the_chase_views_window_draws_nothing_over_anything() -> void:
	for view: Vector2 in VIEWS:
		var frame: HudFrame = HudLayout.compute(_hud_input(view, false))
		var boxes: Array[Dictionary] = await _painted(frame, frame)
		assert_gt(boxes.size(), 20, "the whole HUD was drawn at %s" % view)
		assert_eq(_clashes(boxes, _gauges(frame), frame), PackedStringArray(), "chase view at %s" % view)


# A target anywhere, on screen or off, near or far: its label is whole inside the view and over no gauge, no line and not the waypoint's label.
func test_a_targets_label_is_clear_wherever_its_mark_is() -> void:
	for view: Vector2 in VIEWS:
		for cockpit: bool in [false, true]:
			for k: int in 16:
				var a: float = TAU * float(k) / 16.0
				for depth: float in [-4000.0, 1500.0]:
					var input: HudInput = _hud_input(view, cockpit)
					input.show_velocity_marker = false  # it follows the flight, over whatever is there
					input.target = _target()
					input.selected_id = 7
					input.target.position = Vector3(cos(a) * 3800.0, sin(a) * 2300.0, depth)
					input.target.bounding_radius = 60.0 if k % 2 == 0 else 5000.0
					input.has_waypoint = true
					input.waypoint_label = "NAV 2"
					input.waypoint_position = input.target.position * 1.01
					var frame: HudFrame = HudLayout.compute(input)
					var boxes: Array[Dictionary] = await _painted(frame, frame)
					var what: String = "%.0f degrees, %.0f m ahead, %s, cockpit %s" % [rad_to_deg(a), -depth, view, cockpit]
					assert_eq(boxes.any(func(b: Dictionary) -> bool: return str(b["text"]).begins_with("RAIDER STRIKE CARRIER 12  12.35 km")), not cockpit,
							"drawn beside the mark, in the cockpit on the console: " + what)
					assert_eq(_clashes(boxes, {} if cockpit else _gauges(frame), frame), PackedStringArray(), what)
					if cockpit:
						for box: Dictionary in boxes:
							if str(box["text"]).begins_with("NAV 2"):
								assert_lt((box["rect"] as Rect2).end.y, 700.0 * frame.scale, "above the console: " + what)


# Babylon 5 fills the view: the station's box, its label and the docking bay's approach cue.
func test_a_large_targets_label_is_whole_inside_the_view() -> void:
	for view: Vector2 in VIEWS:
		for cockpit: bool in [false, true]:
			var input: HudInput = _hud_input(view, cockpit)
			input.show_velocity_marker = false
			input.target = _target()
			input.target.display_name = "BABYLON 5"
			input.target.role = Targetable.Role.BEACON
			input.target.position = Vector3(1500.0, -300.0, -4400.0)
			input.target.bounding_radius = 4200.0
			input.selected_id = 7
			input.approach_cue = ApproachCue.read(Vector3(0.0, 0.0, -5000.0), Vector3(0.0, 0.0, -900.0), 1000.0, 30.0)
			var frame: HudFrame = HudLayout.compute(input)
			var boxes: Array[Dictionary] = await _painted(frame, frame)
			assert_true(frame.view_area.has_point(frame.target_box.get_center()), "the box at %s, cockpit %s" % [view, cockpit])
			assert_lte(frame.target_box.size.x, 320.0 * frame.scale + 0.5)
			assert_true(boxes.any(func(b: Dictionary) -> bool: return str(b["text"]) == input.approach_cue.readout_text()) or cockpit, "the cue is drawn")
			assert_eq(_clashes(boxes, {} if cockpit else _gauges(frame), frame), PackedStringArray(), "at %s, cockpit %s" % [view, cockpit])


# A flown capital's launch tubes at their longest, in place of the charge.
func test_a_capitals_launch_tubes_draw_over_nothing() -> void:
	for view: Vector2 in VIEWS:
		var input: HudInput = _hud_input(view, false)
		input.fire_mode = "torpedoes"
		input.tubes = Vector3i(12, 12, 60)
		var frame: HudFrame = HudLayout.compute(input)
		var boxes: Array[Dictionary] = await _painted(frame, frame)
		assert_true(boxes.any(func(box: Dictionary) -> bool: return str(box["text"]) == "TORPEDOES  12/12  60 LEFT"), "drawn at %s" % view)
		assert_eq(_clashes(boxes, _gauges(frame), frame), PackedStringArray(), "at %s" % view)


func test_the_cockpits_screens_draw_nothing_over_anything() -> void:
	for view: Vector2 in VIEWS:
		for with_target: bool in [false, true]:
			var input: HudInput = _hud_input(view, true)
			if with_target:
				input.target = _target()
				input.selected_id = 7
			var frame: HudFrame = HudLayout.compute(input)
			for id: StringName in [&"left", &"right", &"octagon"]:
				var surface: HudSurface = frame.screens[id]
				var boxes: Array[Dictionary] = await _painted(frame, surface)
				assert_gt(boxes.size(), 1, "%s was drawn" % id)
				assert_eq(_clashes(boxes, _gauges(surface), surface), PackedStringArray(),
						"the %s screen at %s%s" % [id, view, ", with a target" if with_target else ""])


# The longest a stealthy ship adds: the pilot's own state beside `HULL`, and who gives the lock on the target, or that there is none.
func test_a_place_without_a_wireframe_has_the_cockpits_whole_row_for_its_name() -> void:
	var input: HudInput = _hud_input(VIEWS[0], true)
	input.target = _target()
	input.target.display_name = "BABYLON 5 DOCKING BAY"
	input.target.role = Targetable.Role.BEACON
	input.target.hull_fraction = -1.0
	input.target.subsystem = {}
	var frame: HudFrame = HudLayout.compute(input)
	var texts: Array = (await _painted(frame, frame.screens[&"right"])).map(func(box: Dictionary) -> String: return box["text"])
	assert_has(texts, "BABYLON 5 DOCKING BAY", "not cut")


func test_what_the_hud_says_of_a_lock_draws_over_nothing() -> void:
	for view: Vector2 in VIEWS:
		for cockpit: bool in [false, true]:
			for note: String in ["", "LOCK: SOVEREIGN OF THE SEAS", HudLockNote.I_GIVE_IT]:
				var input: HudInput = _hud_input(view, cockpit)
				input.show_velocity_marker = false  # it follows the flight, over whatever is there
				input.own_spotted = Stealth.Spotted.SPOTTED
				input.target = _target()
				input.selected_id = 7
				input.target.lock = PackedInt64Array([1, 0 if note.is_empty() else 1, 0, 0])
				input.target_lock_note = note
				var frame: HudFrame = HudLayout.compute(input)
				var drawn := PackedStringArray()
				for surface: HudSurface in ([frame.screens[&"left"], frame.screens[&"right"]] if cockpit else [frame]) as Array[HudSurface]:
					var boxes: Array[Dictionary] = await _painted(frame, surface)
					for box: Dictionary in boxes:
						drawn.append(box["text"])
					assert_eq(_clashes(boxes, _gauges(surface), surface), PackedStringArray(), "%s at %s, cockpit %s" % [note, view, cockpit])
				assert_has(drawn, "SPOTTED")
				var wanted: String = note if not note.is_empty() else HudLockNote.NO_LOCK
				assert_true(Array(drawn).any(func(text: String) -> bool: return text.ends_with(wanted)), "%s is drawn" % wanted)


func test_the_cockpits_window_keeps_its_lines_apart() -> void:
	for view: Vector2 in VIEWS:
		var frame: HudFrame = HudLayout.compute(_hud_input(view, true))
		var boxes: Array[Dictionary] = await _painted(frame, frame)
		assert_eq(_clashes(boxes, {}, frame), PackedStringArray(), "the window in the cockpit at %s" % view)


# The radio line in the cockpit view: over no line and no mark's label on the window, the autopilot's prompt among them, and off the console.
func test_the_cockpits_radio_plate_draws_over_nothing() -> void:
	for view: Vector2 in VIEWS:
		var layout: CommsLayout = CommsLayout.compute(view, true)
		var plate: Rect2 = layout.plate(3.0 * 1.2 * float(layout.text_px))
		for k: int in 16:
			var a: float = TAU * float(k) / 16.0
			var input: HudInput = _hud_input(view, true)
			input.show_velocity_marker = false
			input.covered = [plate]
			input.prompt_line = AutopilotAbort.prompt_text("X")
			input.has_waypoint = true
			input.waypoint_label = "NAV 2"
			input.waypoint_position = Vector3(cos(a) * 3800.0, sin(a) * 2300.0, -4000.0 if k % 2 == 0 else 1500.0)
			var frame: HudFrame = HudLayout.compute(input)
			var boxes: Array[Dictionary] = await _painted(frame, frame)
			for box: Dictionary in boxes:
				assert_false(plate.intersects(box["rect"]), "%s at %s, %.0f degrees" % [box["text"], view, rad_to_deg(a)])
			assert_lt(plate.end.y, frame.view_area.end.y, "over every console screen")


func test_a_capitals_rows_draw_over_nothing_and_leave_room_for_the_later_ones() -> void:
	for view: Vector2 in VIEWS:
		for order: TurretOrders.Order in TurretOrders.NAMES:
			var input: HudInput = _in_a_capital(view)
			input.ship_rows[0] = CapitalStatus.rows([20, 20, 20, 20, 8, 8], order, order != TurretOrders.Order.MY_TARGET)[0]
			var frame: HudFrame = HudLayout.compute(input)
			var boxes: Array[Dictionary] = await _painted(frame, frame)
			assert_eq(boxes.filter(func(b: Dictionary) -> bool: return (b["rect"] as Rect2).position.y < view.y * 0.5 and b["text"] in [input.ship_rows[0]["state"], "INTERCEPTORS"]).size(), 2,
					"its rows are drawn at %s" % view)
			assert_eq(_clashes(boxes, _gauges(frame), frame), PackedStringArray(), "a capital at %s, turrets %s" % [view, TurretOrders.NAMES[order]])
			_check_rows_clear(frame, boxes, view)


func _check_rows_clear(frame: HudFrame, boxes: Array[Dictionary], view: Vector2) -> void:
	var plate: Rect2 = CommsLayout.compute(view).plate(view.y * 0.25)
	var round_things: Array[Rect2] = [plate,
			Rect2(frame.radar_centre, Vector2.ZERO).grow(frame.radar_radius_px), Rect2(frame.drift_centre, Vector2.ZERO).grow(frame.drift_radius_px)]
	for row: HudLayout.RosterRow in frame.roster_rows:
		for box: Dictionary in boxes:
			if box["text"] == row.state or box["text"] == row.text:
				for other: Rect2 in round_things:
					assert_false(other.intersects(box["rect"]), "%s clear of the subtitles, the radar and the drift sphere" % box["text"])


# The most wings a hull has: eight, with its pods' row and the jump point.
func test_eight_wings_draw_over_nothing() -> void:
	for view: Vector2 in VIEWS:
		var input: HudInput = _in_a_capital(view)
		var wings: Array[Dictionary] = []
		for k: int in 8:
			wings.append({"callsign": HangarRules.callsign(&"drakh", k), "order": &"attack", "target": "Sovereign of the Seas", "waiting": false,
					"left": 5, "out": 5, "launching": 0, "lost": 0, "full": 5})
		input.ship_rows = CapitalStatus.rows([6, 6, 6, 6, 0, 0], TurretOrders.Order.MY_TARGET, false, MineLayers.NONE_LAID, wings,
				{"open_s": 30.0, "drive": 0.4, "going": false, "crew": Vector2i(40, 40), "docking": false, "near_edge": false})
		var frame: HudFrame = HudLayout.compute(input)
		var boxes: Array[Dictionary] = await _painted(frame, frame)
		for k: int in 8:
			assert_true(boxes.any(func(b: Dictionary) -> bool: return b["text"] == input.ship_rows[1 + k]["label"]), "wing %d at %s" % [k, view])
		assert_eq(_clashes(boxes, _gauges(frame), frame), PackedStringArray(), "eight wings at %s" % view)
		_check_rows_clear(frame, boxes, view)


func test_the_fade_and_hold_rows_draw_over_nothing() -> void:
	var fade: Dictionary = CapitalStatus.fade_row({"stage": OwnFade.Stage.LEAVING, "crew": Vector2i(48, 48), "phase": 0.0})
	var hold: Dictionary = CapitalStatus.hold_row({"open": 0.0, "opens": true, "waits": CapitalPoses.MOVING})
	for view: Vector2 in VIEWS:
		var input: HudInput = _in_a_capital(view)
		input.ship_rows.resize(input.ship_rows.size() - 2)
		input.ship_rows.append_array([fade, hold])
		var frame: HudFrame = HudLayout.compute(input)
		var boxes: Array[Dictionary] = await _painted(frame, frame)
		assert_eq(boxes.filter(func(b: Dictionary) -> bool: return b["text"] in [fade["state"], hold["state"]]).size(), 2, "both are drawn at %s" % view)
		assert_eq(_clashes(boxes, _gauges(frame), frame), PackedStringArray(), "a ship that fades, with a hold, at %s" % view)


func test_a_long_roster_tag_stops_short_of_the_charge_bar() -> void:
	var frame: HudFrame = HudLayout.compute(_hud_input(VIEWS[0], true))
	var surface: HudSurface = frame.screens[&"right"]
	var boxes: Array[Dictionary] = await _painted(frame, surface)
	var rows: int = 0
	for box: Dictionary in boxes:
		if String(box["text"]).begins_with("ALPHA"):
			rows += 1
			assert_lte((box["rect"] as Rect2).end.x, surface.charge_rect.position.x, "%s ends before the bar" % box["text"])
	assert_eq(rows, ROSTER_TAGS.size())


## An unarmed hull has nothing for the trigger to charge (M10-T100): no charge bar on the chase view or the cockpit's right screen.
func test_an_unarmed_hull_shows_no_charge_bar() -> void:
	for armed: bool in [true, false]:
		for cockpit: bool in [false, true]:
			var input: HudInput = _hud_input(VIEWS[0], cockpit)
			input.armed = armed
			var frame: HudFrame = HudLayout.compute(input)
			var surface: HudSurface = frame.screens[&"right"] if cockpit else frame
			var captions: int = 0
			for box: Dictionary in await _painted(frame, surface):
				if String(box["text"]).begins_with("CHARGE"):
					captions += 1
			assert_eq(captions, 1 if armed else 0, "%s, %s: the charge bar %s" % ["cockpit" if cockpit else "chase view",
					"armed" if armed else "unarmed", "shows" if armed else "is hidden"])


func test_an_autopilots_lines_read_above_its_abort_prompt_never_under_it() -> void:
	# M10-T100: docking's notice sat under the abort prompt. The status line (a cargo visit's stage) and the
	# acknowledgement line (docking's word, the gate's) are drawn on the HUD, the abort prompt on its own layer over it.
	for view: Vector2 in VIEWS:
		var input: HudInput = _hud_input(view, false)
		input.status_line = "REPAIR BERTH: 1.9 KM, AUTOPILOT FROM 2 KM"
		input.ack_line = "BABYLON 5 DOCKING BAY: CLEARED TO DOCK"
		var hud: HudFrame = HudLayout.compute(input)
		var lines: Array[Dictionary] = []
		for box: Dictionary in await _painted(hud, hud):
			if box["text"] == input.status_line or box["text"] == input.ack_line:
				lines.append(box)
		assert_eq(lines.size(), 2, "both of the autopilot's lines drawn at %s" % view)
		var prompt: HudFrame = HudStatusLayout.prompt_frame(view, AutopilotAbort.prompt_text("X / TAB / MOUSE 4", AutopilotAbort.BERTH), 0.5, true)
		var drawn: Array[Dictionary] = await _painted(prompt, prompt)
		assert_eq(drawn.size(), 1, "the abort prompt drawn at %s" % view)
		if lines.size() != 2 or drawn.size() != 1:
			continue
		var abort_rect: Rect2 = drawn[0]["rect"]
		assert_true(Rect2(Vector2.ZERO, view).encloses(abort_rect), "on the screen at %s" % view)
		assert_false(abort_rect.intersects(hud.interact_rect), "clear of the hold's bar at %s" % view)
		for line: Dictionary in lines:
			var rect: Rect2 = line["rect"]
			assert_false(rect.grow(1.5).intersects(abort_rect.grow(1.5)), "%s clear of the abort prompt at %s" % [line["text"], view])
			assert_lt(rect.end.y, abort_rect.position.y, "%s above the abort prompt at %s" % [line["text"], view])
		# The notice that an autopilot flies has a row of its own between them, whatever it says.
		for text: String in [AutopilotNotice.engaged_text(119.2), AutopilotNotice.ENGAGED, AutopilotNotice.RELEASED]:
			var notice: HudFrame = HudStatusLayout.notice_frame(view, text)
			var row: Array[Dictionary] = await _painted(notice, notice)
			assert_eq(row.size(), 1, "the notice drawn at %s" % view)
			var notice_rect: Rect2 = row[0]["rect"]
			assert_true(Rect2(Vector2.ZERO, view).encloses(notice_rect), "%s on the screen at %s" % [text, view])
			for other: Rect2 in [lines[0]["rect"], lines[1]["rect"], abort_rect, hud.interact_rect]:
				assert_false(notice_rect.grow(1.5).intersects(other.grow(1.5)), "%s clear of the other lines at %s" % [text, view])
		# The opening's skip keeps the interaction prompt's place: only an autopilot's abort moves down.
		assert_eq(HudStatusLayout.prompt_frame(view, "HOLD X: SKIP", 0.0).ack_pos, hud.ack_pos)


func test_the_wings_called_home_are_counted_over_a_full_roster() -> void:
	await _check_called_rows({})


func test_the_launches_a_jump_stopped_stand_over_a_full_roster() -> void:
	await _check_called_rows({JumpLaunchStop.KEY: true})


func test_wings_in_support_stand_over_a_full_roster() -> void:
	await _check_called_rows({FighterSupport.KEY: "COVERING YOU", "recalled": Vector2i.ZERO, "launching": 0})


func _check_called_rows(more: Dictionary) -> void:
	var states: Array[Dictionary] = []
	for wing: String in LaunchDirector.WINGS:
		states.append({"callsign": wing, "order": &"", "target": "", "left": 12, "full": 12, "out": 11, "launching": 1, "recalled": Vector2i(10, 12)})
		states[-1].merge(more, true)
	for view: Vector2 in VIEWS:
		for own: bool in [false, true]:
			var input: HudInput = _in_a_capital(view) if own else _hud_input(view, false)
			if own:
				input.ship_rows.resize(6)  # its guns and its own four wings
			else:
				input.roster = []
				for i: int in 11:
					input.roster.append({"callsign": "ALPHA %d" % (i + 2), "behaviour": "docking", "hull": 1.0})
			var rows: Array[Dictionary] = CapitalStatus.called_rows({Station.DISPLAY_NAME: states}, own)
			input.ship_rows.append_array(rows)
			var frame: HudFrame = HudLayout.compute(input)
			var boxes: Array[Dictionary] = await _painted(frame, frame)
			assert_eq(boxes.filter(func(b: Dictionary) -> bool: return b["text"] == rows[0]["state"]).size(), 4, "all are drawn at %s" % view)
			assert_eq(_clashes(boxes, _gauges(frame), frame), PackedStringArray(), "%s at %s" % ["a capital" if own else "a fighter", view])


# A cabin that has no screens: the gauges stand along the bottom of the window.
func test_a_cabin_without_screens_keeps_its_gauges_apart() -> void:
	for view: Vector2 in VIEWS:
		var input: HudInput = _hud_input(view, true)
		input.screen_sizes = {}
		input.show_velocity_marker = false
		input.target = _target()
		var frame: HudFrame = HudLayout.compute(input)
		assert_eq(_clashes(await _painted(frame, frame), _gauges(frame), frame), PackedStringArray(), "without screens at %s" % view)


# A training wave's whole count on the wing's screen, and an invulnerable ship's tag beside its hull: both in full and over nothing.
func test_the_longest_status_line_fits_its_screen() -> void:
	for view: Vector2 in VIEWS:
		var input: HudInput = _hud_input(view, true)
		input.status_line = "WAVE 1  TARGET PRACTICE  RAIDERS 5  KILLS 1  YOURS 0  ASSISTS 0"
		input.god = true
		input.altitude_m = NAN
		input.altitude_body = ""
		input.reference_name = "BABYLON 5"
		input.reference_position = Vector3(0.0, 0.0, -4720.0)
		input.own_velocity = Vector3(0.0, 0.0, -134.0)
		var frame: HudFrame = HudLayout.compute(input)
		for id: StringName in SCREENS:
			var screen: HudSurface = frame.screens[id]
			var boxes: Array[Dictionary] = await _painted(frame, screen)
			assert_eq(_clashes(boxes, _gauges(screen), screen), PackedStringArray(), "%s at %s" % [id, view])
			if id == &"right":
				assert_true(boxes.any(func(box: Dictionary) -> bool: return String(box["text"]).contains("ASSISTS 0")), "the count's end is drawn")
