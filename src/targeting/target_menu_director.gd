class_name TargetMenuDirector
extends Node
## Runs the target menu in flight (architecture §18.19, M5-T25): a thin node around the pure `TargetMenu`, its `RadialMenuView`
## and the `HudWaypoint`. A hold of the target button opens it: the candidate list is read once, then the game pauses (as
## behind the pause menu) and the pad belongs to the menu until a pick, B out of the first ring, or Start (which hands over
## to the pause menu). A picked ship becomes the target; a picked beacon or objective becomes the HUD waypoint and never the
## target. Closed, it does nothing per tick: `Main` only calls `step` while it is open. While the second ring is open the
## highlighted entry shows in the `TargetPreview` panel at the other side (§18.20, T43), read once per highlight. MORE opens the
## "more" list (`TargetList`, Q176) in the ring's place, drawn by `TargetListView`: the stick or arrows step its rows (held:
## repeating) and its groups, LB/RB or Page Up/Down page it, the mouse's travel and wheel step it, A picks, B goes back to
## the ring; the preview follows its highlight too.
##
## Console: provider `target_menu`, command `targetmenu open|pick <entry>|highlight <entry>|back|close`.

const HINT_ROOT: String = "A  OPEN      B  CLOSE"
const HINT_TARGET: String = "A  TARGET      B  BACK"
const HINT_WAYPOINT: String = "A  WAYPOINT      B  BACK"
const HINT_SUBSYSTEM: String = "A  AIM AT      B  BACK"
const HINT_LIST: String = "A  TARGET      B  BACK      LB RB  PAGE"
const HINT_LIST_WAYPOINT: String = "A  WAYPOINT      B  BACK      LB RB  PAGE"
const ACTIONS: Array[StringName] = [&"open", &"pick", &"highlight", &"back", &"close"]
## What "none" says in the preview panel.
const NONE_CLEARS_TARGET: String = "Clears the target"
const NONE_CLEARS_WAYPOINT: String = "Clears the waypoint"
## What MORE says in the preview panel.
const MORE_OPENS_LIST: String = "Every contact, by group, nearest first"

var services: GameServices = null
var menu: TargetMenu = TargetMenu.new()
var view: RadialMenuView = null
var list_view: TargetListView = null
var list_driver: ListDriver = ListDriver.new()
var preview: TargetPreview = null
var waypoint: HudWaypoint = HudWaypoint.new()
## Times it opened, and how long the last opening took (reading the candidates and building the first ring), microseconds:
## a measurement for the console, never gameplay.
var opens: int = 0
var last_open_usec: int = 0
## How many candidates the last opening read.
var last_candidates: int = 0
## What the last pick did: `target RAIDER 2`, `waypoint NAV BETA`, `clear_target`, `clear_waypoint`; "" before the first.
var last_pick: String = ""

var _paused_before: bool = false
# The ring (or the list) and entry the preview last read, so an entry is read once per highlight.
var _previewed: Vector3i = Vector3i(-2, -2, -2)
var _was_listing: bool = false


func _ready() -> void:
	name = "TargetMenu"
	process_mode = Node.PROCESS_MODE_ALWAYS
	view = RadialMenuView.new()
	view.name = "TargetMenuView"
	view.menu = menu.radial
	add_child(view)
	list_view = TargetListView.new()
	list_view.name = "TargetListView"
	list_view.list = menu.list
	add_child(list_view)
	preview = TargetPreview.new()
	preview.name = "TargetPreview"
	add_child(preview)
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if menu.is_open() and get_tree() != null:
		get_tree().paused = _paused_before


func is_open() -> bool:
	return menu.is_open()


## Why the menu cannot open now, or "" when it can.
func why_not() -> String:
	if menu.is_open():
		return "the target menu is already open"
	if services == null or services.ship == null or not services.player_alive:
		return "there is no ship to target from"
	if services.pause_menu != null and services.pause_menu.is_open():
		return "the pause menu is open"
	if services.comms != null and services.comms.is_open():
		return "the comms menu is open"
	if services.controls_locked() or services.camera_rig.is_playing_shot():
		return "the controls are held (a cinematic or the mission)"
	return ""


## Opens the menu and pauses the game. Returns "" or why it did not open.
func open() -> String:
	var why: String = why_not()
	if not why.is_empty():
		return why
	# The list is read before the pause: a paused ship's marker does not count as in play.
	var started: int = Time.get_ticks_usec()
	var candidates: Array[TargetInfo] = services.ship.targeting.candidates()
	menu.subsystems_of = _subsystems_of
	menu.class_of = TargetMenuFacts.class_text
	menu.open(candidates, services.ship.global_position, services.combatant.faction, _objectives(), launch_base_id())
	last_open_usec = Time.get_ticks_usec() - started
	last_candidates = candidates.size()
	opens += 1
	_paused_before = get_tree().paused
	get_tree().paused = true
	services.adapter.begin_radial(services.input_source)
	view.pointer = Vector2.ZERO
	_was_listing = false
	_show_page()
	view.set_showing(true)
	return ""


## The target id of the base the player launched from (the scenario's `player.home`, or the station whose bay launched it), or
## 0: a mission with no launch base pins nothing.
func launch_base_id() -> int:
	var home: StringName = services.combatant.home if services != null and services.combatant != null else &""
	if home == &"" or not is_inside_tree():
		return 0
	for node: Node in get_tree().get_nodes_in_group(TargetCategories.LAUNCH_BASES):
		var marker: Variant = node.get("targetable")
		if StringName(str(node.get("home_id"))) == home and marker is Targetable and is_instance_valid(marker):
			return (marker as Targetable).get_instance_id()
	return 0


## One tick of the open menu, from `InputAdapter.sample_radial`; `delta` times a held stick's repeats in the list.
func step(ui: UiCommand, delta: float = 1.0 / 60.0) -> void:
	if not menu.is_open():
		return
	if ui.pause:
		close(&"pause")
		services.pause_menu.on_pause_action()
		return
	if menu.is_listing():
		_step_list(ui, delta)
		return
	if not ui.radial_point.is_zero_approx():
		view.pointer = ui.radial_point
		menu.point(ui.radial_point)
	if ui.radial_back:
		back()
	elif ui.radial_select:
		select()
	elif menu.radial.has_entry(ui.radial_entry):
		# The D-pad or a numbered key: that entry, as if pointed at and selected.
		menu.radial.set_highlight(ui.radial_entry)
		select()
	if menu.is_open():
		view.refresh()
		_sync_preview()


# The list's tick: rows and groups from the stick, the mouse and the wheel, pages from LB/RB, then B or A.
func _step_list(ui: UiCommand, delta: float) -> void:
	var moves: Vector2i = list_driver.steps(ui.radial_stick, ui.radial_mouse, ui.radial_wheel, delta)
	if moves.x != 0:
		menu.list.jump_group(moves.x)
	if moves.y != 0:
		menu.list.step(moves.y)
	if ui.radial_page != 0:
		menu.list.page(ui.radial_page)
	if ui.radial_back:
		back()
	elif ui.radial_select:
		select()
	if menu.is_open():
		_show_page()


## A on the highlighted entry: opens a category, or carries out the pick and resumes.
func select() -> void:
	var picked: Dictionary = menu.select()
	if menu.is_open():
		view.pointer = Vector2.ZERO
		_show_page()
		return
	_resume()
	_carry_out(picked)


## B: back to the categories, or out of the menu.
func back() -> void:
	if menu.back():
		_show_page()
	else:
		_resume()


func close(reason: StringName = &"close") -> void:
	if not menu.is_open():
		return
	menu.close(reason)
	_resume()


## The last word on this frame's HUD waypoint (`Hud.final_input`): the pilot's pick or the script's, whichever came later.
func fill_hud_input(input: HudInput) -> void:
	waypoint.offer_script(input.waypoint_key)
	if waypoint.shows_pick():
		var at: Variant = _pick_position()
		if at == null:
			waypoint.drop_pick()
			return
		input.has_waypoint = true
		input.waypoint_position = at as Vector3
		input.waypoint_label = String(waypoint.pick["label"])
		input.waypoint_id = int(waypoint.pick["target_id"])
		input.waypoint_near = Targetable.near_point_of(input.waypoint_id, input.own_position, input.waypoint_position)
	elif not waypoint.shows_script():
		input.has_waypoint = false
		input.waypoint_id = 0


# The game resumes as it was, with nothing held over from the menu.
func _resume() -> void:
	view.set_showing(false)
	list_view.set_showing(false)
	view.ring_hidden = false
	_was_listing = false
	_sync_preview()
	get_tree().paused = _paused_before
	services.adapter.end_radial(services.input_source)


func _show_page() -> void:
	var listing: bool = menu.is_listing()
	if listing != _was_listing:
		# The list takes the ring's place; whatever leaned or moved before it starts from rest.
		_was_listing = listing
		services.adapter.recentre_radial_pointer()
		view.pointer = Vector2.ZERO
		list_driver.begin()
		list_view.selected_id = services.ship.targeting.selected_id() if listing else 0
	view.ring_hidden = listing
	list_view.set_showing(listing)
	if listing:
		var waypoint_row: bool = (menu.list.highlighted().get("payload", {}) as Dictionary).get("action") == TargetMenu.ACTION_WAYPOINT
		list_view.hint = HINT_LIST_WAYPOINT if waypoint_row else HINT_LIST
		list_view.refresh()
	elif menu.category < 0:
		view.hint = HINT_ROOT
	elif menu.subsystem_level() > 0:
		view.hint = HINT_SUBSYSTEM
	else:
		view.hint = HINT_WAYPOINT if TargetMenu.WAYPOINT_CATEGORIES.has(menu.category) else HINT_TARGET
	view.refresh()
	_sync_preview()


# The preview follows the highlight on the second ring and in the list, and hides everywhere else. An entry is read when the
# highlight lands on it, never again while it stays (the game is paused, so nothing in it changes).
func _sync_preview() -> void:
	var on_ship_ring: bool = menu.is_open() and menu.category >= 0 and menu.subsystem_level() == 0
	var listing: bool = menu.is_listing()
	var at := Vector3i(menu.category, menu.list.highlight() if listing else menu.radial.highlight(), 1 if listing else 0) \
			if on_ship_ring else Vector3i(-1, -1, -1)
	if at == _previewed:
		return
	_previewed = at
	if at.x < 0:
		preview.hide_panel()
		return
	preview.ring_right_side = view.right_side
	var slot: Dictionary = menu.list.highlighted() if listing else menu.radial.highlighted()
	var source: Variant = slot.get("source")
	var own: Vector3 = services.ship.global_position
	if source is TargetInfo:
		var info: TargetInfo = source
		var facts: Dictionary = TargetMenuFacts.facts(info.id, services.combatant.targetable)
		facts["locked"] = TargetMenuFacts.is_locked(services.ship.flown_body().get_instance_id(), info.id)
		var model: TargetPreviewModel = TargetPreviewModel.contact(info, own, services.ship.linear_velocity, services.combatant.faction, facts)
		# An unknown contact shows its outline alone (Q181).
		preview.show_model(model, TargetMenuFacts.hull_key(info.id, model.hull_id),
				TargetMenuFacts.outline_parts(info.id) if model.fading else TargetMenuFacts.parts(info.id))
	elif source is Dictionary:
		var objective: Dictionary = source
		var id: int = int(objective.get("target_id", 0))
		var model: TargetPreviewModel = TargetPreviewModel.objective(objective, own,
				String(TargetMenuFacts.facts(id, services.combatant.targetable).get("asset_id", "")))
		preview.show_model(model, TargetMenuFacts.hull_key(id, model.hull_id), TargetMenuFacts.parts(id))
	elif (slot.get("payload", {}) as Dictionary).get("action") == TargetMenu.ACTION_MORE:
		preview.show_model(TargetPreviewModel.none(str(slot.get("label", "")), MORE_OPENS_LIST))
	else:
		var clears_waypoint: bool = TargetMenu.WAYPOINT_CATEGORIES.has(menu.category)
		preview.show_model(TargetPreviewModel.none(str(slot.get("label", "")),
				NONE_CLEARS_WAYPOINT if clears_waypoint else NONE_CLEARS_TARGET))


# The subsystems the pilot may pick on target `id` (M10-T18): a capital's whose make the pilot can tell, nearest first; else none.
func _subsystems_of(id: int) -> Array[Dictionary]:
	var cap := TargetMenuFacts.owner_of(id) as CapitalShip
	if cap == null or cap.damage == null:
		return []
	var range_m: float = TargetingSystem.range_between(services.ship.global_position, cap.global_position)
	if not TargetCategories.is_identified(range_m, cap.targetable.broadcast_to(services.ship.flown_body().get_instance_id())):
		return []
	return CapitalSubsystems.list(cap.damage, cap.global_transform.affine_inverse() * services.ship.global_position)


# Makes the pick real. The game is running again by now, so the ship's targeting sees its candidates.
func _carry_out(picked: Dictionary) -> void:
	if picked.is_empty():
		return
	var action: StringName = picked["action"]
	match action:
		TargetMenu.ACTION_TARGET:
			services.ship.targeting.select_id(int(picked["id"]))
			services.ship.targeting.select_subsystem(String(picked.get("subsystem", "")))
			last_pick = "target %s" % picked["label"]
			if not String(picked.get("subsystem", "")).is_empty():
				last_pick += " (%s)" % picked["subsystem"]
		TargetMenu.ACTION_CLEAR_TARGET:
			services.ship.targeting.clear_selection()
			last_pick = String(action)
		TargetMenu.ACTION_WAYPOINT:
			waypoint.set_pick(String(picked["label"]), int(picked["id"]), picked.get("point") as UniversePos)
			last_pick = "waypoint %s" % picked["label"]
		TargetMenu.ACTION_CLEAR_WAYPOINT:
			waypoint.clear_pick()
			last_pick = String(action)


# The mission's active objectives that name an actor in play or a fixed place, in the mission's order.
func _objectives() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var runner: MissionRunner = services.mission
	if runner == null or runner.api == null or runner.stage == null:
		return out
	for objective: Dictionary in runner.api.book.active():
		var subject: Dictionary = runner.api.book.subject(objective["id"])
		var entry: Dictionary = {"text": HudLayout.objective_text(objective)}
		for actor: String in subject["actors"] as PackedStringArray:
			var at: Variant = runner.stage.local_position(actor)
			if at != null:
				var id: int = runner.stage.target_id(actor)
				entry.merge({"label": actor, "target_id": id, "point": null, "position": at,
						"near": Targetable.near_point_of(id, services.ship.global_position, at)})
				break
		if not entry.has("label") and subject["point"] != null:
			var point: UniversePos = subject["point"]
			entry.merge({"label": String(objective["id"]), "target_id": 0, "point": point, "position": services.world.universe_to_local(point)})
		if entry.has("label"):
			out.append(entry)
	return out


# Where the pilot's waypoint is this frame, World-local, or null once its contact is gone.
func _pick_position() -> Variant:
	var id: int = int(waypoint.pick["target_id"])
	if id == 0:
		var point: UniversePos = waypoint.pick["point"]
		return services.world.universe_to_local(point) if point != null else null
	var marker := instance_from_id(id) as Targetable if is_instance_id_valid(id) else null
	if marker == null or not marker.is_inside_tree():
		return null
	if marker.is_visible_in_tree():
		return marker.global_position
	# A ship in the low-attention tier is parked; its row flies on.
	var row: TargetInfo = TierTargets.info_of(get_tree(), id)
	return row.position if row != null else null


# --- console -----------------------------------------------------------------------------------------------------


func _register_console() -> void:
	DebugConsole.registry.register_provider(&"target_menu", ConsoleVars.new({
		&"open": {"get": func() -> bool: return menu.is_open(), "doc": "The target menu is showing (the game is paused behind it)"},
		&"page": {"get": func() -> String: return menu.page_name() if menu.is_open() else "none",
				"doc": "The page showing: categories, a category's name, subsystems, list (MORE's list), or none"},
		&"highlight": {"get": func() -> String: return str(_highlighted().get("label", "none")),
				"doc": "The entry the stick points at (on the ring or in the list)"},
		&"entries": {"get": _console_entries, "doc": "The ring's entries clockwise from the top, in page order; in the list, its entries in order"},
		&"list_first": {"get": func() -> int: return menu.list.first if menu.is_listing() else -1,
				"doc": "The list's first line in view (headers count), -1 while it does not show"},
		&"selection": {"get": func() -> String: return _console_selection(), "doc": "The ship's target (as the HUD names it), or none"},
		&"waypoint": {"get": func() -> String: return waypoint.describe(),
				"doc": "The HUD waypoint: the pilot's pick by name, script (a mission's or the route's), or none"},
		&"last_pick": {"get": func() -> String: return last_pick if not last_pick.is_empty() else "none",
				"doc": "What the last pick did"},
		&"closed_by": {"get": func() -> String: return String(menu.radial.closed_by), "doc": "Why it last closed: pick, back, pause or close"},
		&"focus": {"get": func() -> float: return view.focus_amount(), "doc": "The focus pull on the view behind the menu, 0 sharp to 1 full"},
		&"opens": {"get": func() -> int: return opens, "doc": "Times it has opened"},
		&"last_open_ms": {"get": func() -> float: return float(last_open_usec) / 1000.0, "unit": "ms",
				"doc": "What the last opening cost: reading the candidates and building the first ring"},
		&"last_candidates": {"get": func() -> int: return last_candidates, "doc": "Candidates the last opening read"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"targetmenu",
			"The target menu: open (pauses the game), pick <entry> (its index in page order, 0 at the top and clockwise, or its label: enemies, none, "
			+ "\"raider 2\", more; in the list, its index among the entries or its label), highlight <entry> (points at it without picking; "
			+ "the preview panel shows it), back, close",
			[ConsoleArg.enum_required(&"action", ACTIONS), ConsoleArg.string_optional(&"entry", "").with_suggestions(_console_entries)]),
			_cmd_targetmenu, self)


func _highlighted() -> Dictionary:
	return menu.list.highlighted() if menu.is_listing() else menu.radial.highlighted()


func _console_entries() -> PackedStringArray:
	var out := PackedStringArray()
	for slot: Dictionary in (menu.list.entries() if menu.is_listing() else menu.radial.slots()):
		out.append(str(slot.get("label", "-")).to_lower())
	return out


func _console_selection() -> String:
	if services == null or services.ship == null or not services.ship.targeting.system.has_selection():
		return "none"
	return services.ship.targeting.selected_name() if services.ship.targeting.selection_identified else TargetMenu.UNKNOWN_LABEL


func _cmd_targetmenu(args: Dictionary) -> ConsoleResult:
	var action := StringName(args[&"action"])
	var entry: String = String(args[&"entry"]).strip_edges()
	if not entry.is_empty() and action != &"pick" and action != &"highlight":
		return ConsoleResult.failure("targetmenu %s takes no entry (only targetmenu pick or highlight <entry>)" % action)
	if action == &"open":
		var why: String = open()
		return ConsoleResult.failure(why) if not why.is_empty() else _describe()
	if not menu.is_open():
		return ConsoleResult.failure("the target menu is not open (targetmenu open)")
	match action:
		&"pick":
			var index: int = _entry_index(entry)
			if index < 0:
				return ConsoleResult.failure("no entry '%s' on this ring (it has: %s)" % [entry, ", ".join(_console_entries())])
			_set_highlight(index)
			select()
		&"highlight":
			var index: int = _entry_index(entry)
			if index < 0:
				return ConsoleResult.failure("no entry '%s' on this ring (it has: %s)" % [entry, ", ".join(_console_entries())])
			_set_highlight(index)
			_show_page()
		&"back":
			back()
		&"close":
			close()
	return _describe()


func _set_highlight(index: int) -> void:
	if menu.is_listing():
		menu.list.set_highlight(index)
	else:
		menu.radial.set_highlight(index)


# An entry by its index in page order (in the list, among its entries) or by its label (the first match, case-insensitive);
# -1 for none.
func _entry_index(entry: String) -> int:
	var slots: Array[Dictionary] = menu.list.entries() if menu.is_listing() else menu.radial.slots()
	var index: int = entry.to_int() if entry.is_valid_int() else -1
	if index < 0:
		for i: int in slots.size():
			if str(slots[i].get("label", "")).to_lower() == entry.to_lower():
				index = i
				break
	if menu.is_listing():
		return index if index >= 0 and index < slots.size() else -1
	return index if menu.radial.has_entry(index) else -1


func _describe() -> ConsoleResult:
	if not menu.is_open():
		return ConsoleResult.line("target menu closed (%s); target %s, waypoint %s" % [menu.radial.closed_by, _console_selection(),
				waypoint.describe()])
	return ConsoleResult.line("target menu: %s: %s" % [menu.page_name(), ", ".join(_console_entries())])
