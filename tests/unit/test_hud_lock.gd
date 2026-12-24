extends GutTest
## What the HUD shows of a lock on a stealthy ship, on hand-filled inputs: `NO LOCK` with the box in dashes, no lead and no part; who
## gives the lock when that is not only the pilot; the pilot's own `HIDDEN` or `SPOTTED`; and the pale part of a hull bar that heals.

const VIEW := Vector2(1920.0, 1080.0)
const SCREENS: Dictionary = {&"octagon": Vector2(600.0, 520.0), &"left": Vector2(640.0, 400.0), &"right": Vector2(640.0, 400.0)}
const OWN_LOCK: Array[int] = [1, 1, 11, 0]
const NO_LOCK: Array[int] = [1, 0, 0, 0]


class Canvas extends Control:
	var frame: HudFrame = null
	var surface: HudSurface = null
	var painter: HudPainter = null

	func _draw() -> void:
		painter = HudPainter.new(self)
		painter.record_text = true
		painter.paint(frame, surface)


func _hud_input(lock: Array[int], cockpit: bool = false) -> HudInput:
	var input := HudInput.new()
	input.camera_transform = Transform3D.IDENTITY
	input.projection = Projection.create_perspective(75.0, VIEW.x / VIEW.y, 0.05, 100000.0)
	input.viewport_size = VIEW
	input.cockpit = cockpit
	input.screen_sizes = SCREENS if cockpit else {}
	input.weapon_speed_mps = 1000.0
	input.weapon_lifetime_s = 8.0
	var t := TargetReadout.new()
	t.id = 7
	t.display_name = "SHARLIN"
	t.faction = Factions.EARTH_ALLIANCE
	t.position = Vector3(0.0, 0.0, -7200.0)
	t.range_m = 7200.0
	t.closing_mps = 12.0
	t.hull_fraction = 0.5
	t.bounding_radius = 600.0
	t.subsystem = {"key": "bridge", "label": "BRIDGE", "part": "bridge", "state": "damaged", "fraction": 0.4, "works": true,
			"group": "bridge", "point": Vector3.ZERO, "live": 1, "total": 1}
	t.lock = PackedInt64Array(lock)
	input.target = t
	return input


# What the painter writes on `surface`.
func _texts(frame: HudFrame, surface: HudSurface) -> PackedStringArray:
	var canvas := Canvas.new()
	canvas.frame = frame
	canvas.surface = surface
	canvas.size = surface.size
	add_child_autofree(canvas)
	canvas.queue_redraw()
	await wait_process_frames(2)
	var out := PackedStringArray()
	for box: Dictionary in canvas.painter.text_boxes:
		out.append(box["text"])
	return out


func test_the_target_says_no_lock_where_its_closing_speed_was() -> void:
	for case: Array in [[Stealth.FREE, "SHARLIN  7.20 km  +12 m/s"], [OWN_LOCK, "SHARLIN  7.20 km  +12 m/s"], [NO_LOCK, "SHARLIN  7.20 km  NO LOCK"]]:
		var lock: Array[int] = []
		lock.assign(case[0])
		var frame: HudFrame = HudLayout.compute(_hud_input(lock))
		var texts: PackedStringArray = await _texts(frame, frame)
		assert_has(texts, case[1], str(lock))
		var aims: bool = lock[Stealth.Lock.LOCKED] != 0
		assert_eq([frame.lead_visible or not frame.subsystem_line.is_empty(), frame.target_locked], [aims, aims], str(lock))
		assert_eq([frame.target_present, frame.target_on_screen, frame.target_hull], [true, true, 0.5], "the ship itself stays in view")
	var inside: HudFrame = HudLayout.compute(_hud_input(NO_LOCK, true))
	assert_has(await _texts(inside, inside.screens[&"right"]), "7.20 km  NO LOCK", "the cockpit's panel")


func test_an_unknown_contact_without_a_lock_keeps_its_name_to_itself() -> void:
	var input: HudInput = _hud_input(NO_LOCK)
	input.target_unknown = true
	var frame: HudFrame = HudLayout.compute(input)
	assert_has(await _texts(frame, frame), "%s  7.20 km  NO LOCK" % TargetMenu.UNKNOWN_LABEL)


func test_who_gives_the_lock_is_beside_the_faction_and_on_the_panel() -> void:
	for note: String in ["LOCK: ALPHA 2", HudLockNote.I_GIVE_IT]:
		for cockpit: bool in [false, true]:
			var input: HudInput = _hud_input(OWN_LOCK, cockpit)
			input.target_lock_note = note
			var frame: HudFrame = HudLayout.compute(input)
			var texts: PackedStringArray = await _texts(frame, frame.screens[&"right"] if cockpit else frame)
			assert_has(texts, "7.20 km  +12 m/s  %s" % note if cockpit else "%s  %s" % [frame.target_iff, note])
	var lost: HudInput = _hud_input(NO_LOCK)
	lost.target_lock_note = "LOCK: ALPHA 2"
	assert_eq(HudLayout.compute(lost).target_lock_note, "", "no lock, no giver")


func test_the_giver_is_named_only_when_it_is_not_the_pilot_alone() -> void:
	var scout := Node3D.new()
	add_child_autofree(scout)
	var marker := Targetable.new()
	marker.display_name = "Alpha 2"
	scout.add_child(marker)
	var giver: int = scout.get_instance_id()
	for case: Array in [[[0, 1, 0, 0], ""], [[1, 0, 0, 0], ""], [[1, 1, 11, 0], ""], [[1, 1, giver, 0], "LOCK: ALPHA 2"], [[1, 1, 0, 0], ""],
			[[1, 1, 11, 1], HudLockNote.I_GIVE_IT]]:
		assert_eq(HudLockNote.giver_text(PackedInt64Array(case[0] as Array), 11), case[1], str(case[0]))


func test_a_lost_lock_stays_for_a_moment_and_only_on_the_same_target() -> void:
	var note := HudLockNote.new()
	var held := PackedInt64Array(OWN_LOCK)
	var lost := PackedInt64Array(NO_LOCK)
	assert_eq(note.shown(7, lost, 1.0), lost, "never had")
	assert_eq(note.shown(7, held, 2.0), held)
	assert_eq(note.shown(7, lost, 2.2), held, "it flickers")
	assert_eq(note.shown(8, lost, 2.2), lost, "another ship")
	assert_eq(note.shown(7, lost, 2.01 + HudLockNote.KEPT_S), lost, "gone")
	assert_eq(note.shown(7, held, 3.0), held)
	assert_eq(note.shown(7, lost, 0.5), lost, "a new battle's clock")


func test_a_stealthy_ship_reads_hidden_or_spotted_on_its_own_instruments() -> void:
	for spotted: Stealth.Spotted in HudLockNote.OWN:
		for cockpit: bool in [false, true]:
			var input: HudInput = _hud_input(OWN_LOCK, cockpit)
			input.own_spotted = spotted
			var frame: HudFrame = HudLayout.compute(input)
			var texts: PackedStringArray = await _texts(frame, frame.screens[&"left"] if cockpit else frame)
			assert_has(texts, "HULL")
			for each: String in ["HIDDEN", "SPOTTED"]:
				assert_eq(texts.has(each), HudLockNote.OWN[spotted] == each, "%s with %s" % [each, spotted])
			assert_eq(frame.own_stealth_color, HudLayout.AMBER if spotted == Stealth.Spotted.SPOTTED else HudLayout.LINE_COLOR)


func test_the_hull_bars_know_what_will_heal() -> void:
	var input: HudInput = _hud_input(OWN_LOCK)
	input.hull_healable = 0.25
	input.target_healable = 1.5
	var frame: HudFrame = HudLayout.compute(input)
	assert_eq([frame.hull_healable, frame.target_healable], [0.25, 1.0])


func test_the_menu_and_the_overlay_say_no_lock_too() -> void:
	var info := TargetInfo.new(7, "SHARLIN", Factions.RAIDERS, Vector3(0.0, 0.0, -3000.0), Vector3.ZERO)
	for locked: bool in [true, false]:
		var model: TargetPreviewModel = TargetPreviewModel.contact(info, Vector3.ZERO, Vector3.ZERO, Factions.EARTH_ALLIANCE, {"locked": locked})
		assert_eq((model.row(&"closing") as Dictionary)["value"], "+0 m/s" if locked else HudLockNote.NO_LOCK)
	assert_eq(OverlayText.target_line("SHARLIN", 7200.0, NAN, false), "TGT   SHARLIN  7200 m  NO LOCK")


func test_a_capitals_turrets_say_they_have_no_lock_on_its_target() -> void:
	for locked: bool in [true, false]:
		var row: Dictionary = CapitalStatus.rows([8, 8, 0, 3, 0, 0], TurretOrders.Order.MY_TARGET, true, MineLayers.NONE_LAID, [], {}, locked)[0]
		assert_string_ends_with(row["state"], "3 OF 8 BEARING" if locked else HudLockNote.NO_LOCK)
		assert_eq(row["state_color"], HudLayout.LINE_COLOR if locked else HudLayout.AMBER)
