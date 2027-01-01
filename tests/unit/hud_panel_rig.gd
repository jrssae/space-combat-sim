extends RefCounted
## Puts the panels that draw their own text (the radio line, the radial menus, the contact list, the target preview, the control check's
## hint) into a window of any size and returns every text they drew (`GameFonts.recorded`).

const LONG_LINE: String = "Alpha One, Control. You are damaged. The docking bay is clear for you. Hold {action:target_cycle,target_next} for the target menu, choose BABYLON 5 DOCKING BAY, fly in, and hold {action:autotrack}. We repair you and launch you again."
const LINE: String = "Alpha One, Control. Alpha wing is launching, all flights. Alpha Two and Alpha Three are your wingmen. Hold the raiders off the gate run until they reach you."
## The fullest wheel: eight entries with the longest names and second lines the menus have.
const WHEEL: Array[Array] = [["TURRETS AND BEAMS", "attack my target"], ["INTERCEPTORS", "ready"], ["ALL LAUNCHED WINGS", "4 of 8 out"], ["MINES", "12 left, 12 arming"],
		["JUMP POINT", "opening, 30 s"], ["VORTEX COLLAPSER", "hold fire"], ["BABYLON 5 CARGO BAY", "12.34 km"], ["HOLD POSITION", "hold fire"]]
const DETAIL: String = "Every battery fires at the ship you have targeted"


static func hint_line() -> String:
	return "%s: SELECT      %s: BACK" % [ControlSymbols.mark("pad:a"), ControlSymbols.mark("pad:b")]


## Every text `node` draws in a window of `size`; `check` gets the node and the texts before it goes.
static func drawn(test: GutTest, node: Node, size: Vector2, ready: Callable = Callable(), check: Callable = Callable()) -> Array[Dictionary]:
	var port := SubViewport.new()
	port.size = Vector2i(size)
	port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	test.add_child(port)
	port.add_child(node)
	if ready.is_valid():
		ready.call()
	GameFonts.recorded = []
	GameFonts.recording = true
	await test.wait_process_frames(2)
	GameFonts.recording = false
	var seen: Dictionary = {}  # drawn again each frame
	var out: Array[Dictionary] = []
	for text: Dictionary in GameFonts.recorded:
		if not seen.has([text["text"], text["rect"]]):
			seen[[text["text"], text["rect"]]] = true
			out.append(text)
	if check.is_valid():
		check.call(node, out)
	port.free()
	return out


static func radio(line: String, cockpit: bool) -> CommsPanel:
	var panel := CommsPanel.new()
	var queue := DialogQueue.new()
	var said := DialogBook.Line.new(&"a", &"b", line)
	said.by = DialogBook.Speaker.new(&"b", "Control", "BABYLON CONTROL", Factions.EARTH_ALLIANCE)
	panel.cockpit_source = func() -> bool: return cockpit
	panel.bind(queue, DialogBook.new(), null)
	queue.say(said)
	return panel


static func wheel(entries: Array[Array], with_detail: bool = true) -> RadialMenuView:
	var view := RadialMenuView.new()
	view.menu = RadialMenu.new()
	var slots: Array[Dictionary] = []
	for entry: Array in entries:
		slots.append({"label": entry[0], "sub": entry[1], "detail": DETAIL if with_detail else ""})
	view.menu.open("TACTICAL PAUSE · ORDERS", slots, CommsMenu.COLOR)
	view.hint = hint_line()
	return view


static func contacts() -> TargetListView:
	var view := TargetListView.new()
	view.list = TargetList.new()
	view.hint = hint_line()
	var entries: Array[Dictionary] = []
	for i: int in 40:
		entries.append({"label": "RAIDER STRIKE CARRIER %d" % (i + 1), "class": "SATURN 8 TRANSPORT", "sub": "88.8 km"})
	view.list.build([{"category": 0, "label": "ENEMIES", "color": Factions.HOSTILE_COLOR, "count": 40, "entries": entries}])
	return view


static func ship_model() -> TargetPreviewModel:
	var model := TargetPreviewModel.new()
	model.kind = TargetPreviewModel.Kind.SHIP
	model.title = "RAIDER STRIKE CARRIER 12"
	model.subtitle = "Heavy strike carrier · Minbari Federation"
	model.placeholder = TargetPreviewModel.NO_ID
	model.flag = TargetPreviewModel.FLAG_ATTACKING
	model.rows = [{"label": "HULL", "value": "100 %", "bar": 1.0}, {"label": "RANGE", "value": "412.34 km"}, {"label": "CLOSING", "value": "-1234 m/s"},
			{"label": "CARGO", "value": "12 / 12"}]
	return model


static func objective_model() -> TargetPreviewModel:
	var model := TargetPreviewModel.new()
	model.kind = TargetPreviewModel.Kind.OBJECTIVE
	model.title = "RAIDER STRIKE CARRIER"
	model.subtitle = TargetPreviewModel.OBJECTIVE_SUBTITLE
	model.rows = [{"label": "", "value": "Destroy the raider carrier before its jump drive recharges"}, {"label": "RANGE", "value": "412.34 km"}]
	return model


static func check_hint() -> ControlHint:
	var hint := ControlHint.new()
	hint.label = "ORDER THE ATTACK: %s, ATTACK" % "COMMS MENU > WING ORDERS"
	hint.controls = "%s + %s" % [ControlSymbols.mark("pad:lt"), ControlSymbols.mark("pad:rt")]
	hint.progress = 0.5
	return hint
