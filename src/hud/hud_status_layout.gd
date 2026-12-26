class_name HudStatusLayout
extends RefCounted
## The HUD's wing roster, a flown capital's systems in its place, acknowledgement and interaction lines, mission objectives and
## protected ships: `HudLayout.compute` places them here. The sizes and colours stay on `HudLayout`; its `roster_tag`,
## `prompt_frame`, `objective_text` and `escort_text` forward here.

## A roster row's short form of what a wingman is doing, by behaviour id.
const ROSTER_TAGS: Dictionary = {"formation": "FORM", "attack": "ATK", "evade": "EVADE", "retreat": "RETREAT",
		"follow_path": "NAV", "idle": "IDLE", "none": "-", "docking": "DOCKING", "docked": "DOCKED", "holding": "HOLD",
		"standing_by": "STAND BY"}


## The roster's short form of a wingman's activity: `FORM`, `ATK RAIDER 3` (the target when known), `EVADE`, `DOWN`...
## An unknown behaviour reads as its id in capitals.
static func roster_tag(behaviour: String, target: String = "", down: bool = false) -> String:
	if down:
		return "DOWN"
	var tag: String = ROSTER_TAGS.get(behaviour, behaviour.to_upper())
	if behaviour == "attack" and not target.is_empty():
		tag += " " + target
	return tag


static func wing(input: HudInput, f: HudFrame) -> void:
	var s: float = f.scale
	var origin: Vector2 = HudLayout.ROSTER_ORIGIN * s
	# Clear of the debug overlay's text at the top left, while it shows.
	if input.overlay_bottom_px > 0.0:
		origin.y = maxf(origin.y, input.overlay_bottom_px + 8.0 * s)
	f.roster_rows = ship_rows(input, origin, s)
	f.roster_rows.append_array(roster_rows(input, origin + Vector2(0.0, HudLayout.ROSTER_ROW_PX * s * float(f.roster_rows.size())), s))
	f.ack_line = input.ack_line if not input.ack_line.is_empty() else input.prompt_line
	f.ack_pos = Vector2(input.viewport_size.x * 0.5, (HudLayout.STATUS_Y_PX + HudLayout.ACK_BELOW_STATUS_PX) * s)
	f.status_pos = Vector2(input.viewport_size.x * 0.5, HudLayout.STATUS_Y_PX * s)
	f.tracking_pos = Vector2(input.viewport_size.x * 0.5, 64.0 * s)


## A flown capital's systems from `origin` down, one row each (`HudInput.ship_rows`).
static func ship_rows(input: HudInput, origin: Vector2, s: float) -> Array[HudLayout.RosterRow]:
	var rows: Array[HudLayout.RosterRow] = []
	for entry: Dictionary in input.ship_rows:
		var row := HudLayout.RosterRow.new()
		_place(row, origin + Vector2(0.0, HudLayout.ROSTER_ROW_PX * s * float(rows.size())), s)
		row.down = bool(entry["down"])
		row.hull = clampf(float(entry["share"]), 0.0, 1.0)
		row.color = entry["bar"]
		row.text = str(entry["label"])
		row.state = str(entry["state"])
		row.state_color = entry["state_color"]
		row.state_pos = Vector2(origin.x + HudLayout.SHIP_STATE_PX * s, row.text_pos.y)
		rows.append(row)
	return rows


# A row's bar and text from its top-left corner `at`.
static func _place(row: HudLayout.RosterRow, at: Vector2, s: float) -> void:
	row.bar_rect = Rect2(at + Vector2(0.0, 6.0 * s), HudLayout.ROSTER_BAR * s)
	row.text_pos = at + Vector2(HudLayout.ROSTER_BAR.x + 10.0, 16.0) * s


static func roster_rows(input: HudInput, origin: Vector2, s: float, pitch: float = HudLayout.ROSTER_ROW_PX) -> Array[HudLayout.RosterRow]:
	var rows: Array[HudLayout.RosterRow] = []
	for i: int in input.roster.size():
		var entry: Dictionary = input.roster[i]
		var row := HudLayout.RosterRow.new()
		_place(row, origin + Vector2(0.0, pitch * s * float(i)), s)
		row.down = bool(entry.get("down", false))
		row.hull = 0.0 if row.down else clampf(float(entry.get("hull", 0.0)), 0.0, 1.0)
		row.color = HudLayout.RED if row.down else input.roster_color
		row.text = "%s  %s" % [str(entry.get("callsign", "")),
				roster_tag(str(entry.get("behaviour", "")), str(entry.get("target", "")), row.down)]
		rows.append(row)
	return rows


# The hold's bar, centred across the top of the window in both views, while a hold runs.
static func interact(input: HudInput, f: HudFrame) -> void:
	f.interact_progress = clampf(input.interact_progress, 0.0, 1.0)
	if f.interact_progress <= 0.0:
		return
	var s: float = f.scale
	var width: float = input.viewport_size.x * HudLayout.INTERACT_BAR_WIDTH_SHARE
	f.interact_rect = Rect2(Vector2((input.viewport_size.x - width) * 0.5, HudLayout.INTERACT_BAR_TOP_PX * s),
			Vector2(width, HudLayout.INTERACT_BAR_HEIGHT_PX * s))
	f.items.append(HudSurface.INTERACT)


## A prompt and its hold's bar alone (the opening's skip, on its own layer over a cinematic's letterbox): placed as the HUD
## places an interaction's, so both read the same. `below_ack` (an autopilot's abort) puts it one line lower, so the HUD's
## status and acknowledgement lines stay readable above it.
static func prompt_frame(viewport: Vector2, prompt: String, progress: float, below_ack: bool = false) -> HudFrame:
	var input := HudInput.new()
	input.viewport_size = viewport
	input.prompt_line = prompt
	input.interact_progress = progress
	var f := HudFrame.new()
	f.viewport_size = viewport
	f.size = viewport
	f.scale = maxf(viewport.y / 1080.0, 0.25)
	wing(input, f)
	if below_ack:
		f.ack_pos.y += HudLayout.ABORT_BELOW_ACK_PX * f.scale
	f.ack_text_size = HudLayout.PROMPT_TEXT_PX
	f.items = []
	if not prompt.is_empty():
		f.items.append(HudSurface.ACK)
	interact(input, f)
	return f


## An autopilot's notice alone (`AutopilotNotice`, on its own layer, in the pilot's own views alone): larger than the lines round it, in the row the
## auto-track tag has, which never shows while an autopilot flies.
static func notice_frame(viewport: Vector2, notice: String) -> HudFrame:
	var f: HudFrame = prompt_frame(viewport, notice, 0.0)
	f.ack_pos = f.tracking_pos
	f.ack_text_size = HudLayout.NOTICE_TEXT_PX
	return f


## The objectives list's line for one objective: its text (its id when it has none) in capitals, optional ones marked.
static func objective_text(objective: Dictionary) -> String:
	var text: String = str(objective.get("text", ""))
	if text.is_empty():
		text = str(objective.get("id", ""))
	return text.to_upper() + ("" if bool(objective.get("primary", true)) else "  (OPTIONAL)")


static func objectives(input: HudInput, f: HudFrame) -> void:
	f.objective_lines = []
	if input.objectives.is_empty():
		return
	var s: float = f.scale
	var x: float = input.viewport_size.x - 48.0 * s
	f.objectives_caption_pos = Vector2(x, HudLayout.OBJECTIVES_TOP_PX * s)
	for i: int in input.objectives.size():
		var objective: Dictionary = input.objectives[i]
		f.objective_lines.append({"text": objective_text(objective),
				"pos": Vector2(x, (HudLayout.OBJECTIVES_TOP_PX + HudLayout.OBJECTIVE_ROW_PX * float(i + 1)) * s),
				"primary": bool(objective.get("primary", true))})


## A protected ship's line over its bar: its name in capitals and its hull in percent (`LOST` at none).
static func escort_text(escort: Dictionary) -> String:
	var hull: float = clampf(float(escort.get("hull", 0.0)), 0.0, 1.0)
	var state: String = "%d%%" % roundi(hull * 100.0) if hull > 0.0 else "LOST"
	return "%s  %s" % [str(escort.get("name", "")).to_upper(), state]


# The protected ships under the objectives, right-aligned: the name over a hull bar coloured by how hurt it is.
static func escorts(input: HudInput, f: HudFrame) -> void:
	f.escort_rows = []
	if input.escorts.is_empty():
		return
	var s: float = f.scale
	var right: float = input.viewport_size.x - 48.0 * s
	var top: float = HudLayout.OBJECTIVES_TOP_PX + HudLayout.OBJECTIVE_ROW_PX * float(input.objectives.size()) + HudLayout.ESCORT_GAP_PX
	f.escort_caption_pos = Vector2(right, (top + 12.0) * s)
	for i: int in input.escorts.size():
		var escort: Dictionary = input.escorts[i]
		var row := HudLayout.RosterRow.new()
		var y: float = top + 12.0 + HudLayout.ESCORT_ROW_PX * float(i)
		row.hull = clampf(float(escort.get("hull", 0.0)), 0.0, 1.0)
		row.down = row.hull <= 0.0
		row.color = HudLayout.hull_color(row.hull)
		row.text = escort_text(escort)
		row.text_pos = Vector2(right, (y + 22.0) * s)
		row.bar_rect = Rect2(Vector2(right - HudLayout.ESCORT_BAR.x * s, (y + 30.0) * s), HudLayout.ESCORT_BAR * s)
		f.escort_rows.append(row)
