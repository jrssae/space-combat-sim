class_name TargetMenuDirector
extends RadialMenuDirector
## Runs the target menu in flight (architecture §18.19, M5-T25): a thin node around the pure `TargetMenu`, its `RadialMenuView`
## and the `HudWaypoint`. A hold of the target button opens it: the candidate list is read once, then the game pauses (as
## behind the pause menu) and the pad belongs to the menu until a pick, B out of the first ring, or Start (which hands over
## to the pause menu). A picked ship becomes the target; a picked beacon becomes the HUD waypoint and never the target; a picked
## objective becomes the waypoint, and the target too when it leads to a ship, the station, a bay or the gate; it is then marked as the objective
## it is (`marks_objective`) until the same thing is picked under what it is. Closed, it does nothing per tick: `Main` only calls `step` while it is open. While the second ring is open the
## highlighted entry shows in the `TargetPreview` panel at the other side (§18.20, T43), read once per highlight. MORE opens the
## "more" list (`TargetList`, Q176) in the ring's place, drawn by `TargetListView`: the stick or arrows step its rows (held:
## repeating) and its groups, LB/RB or Page Up/Down page it, the mouse's travel and wheel step it, A picks, B goes back to
## the ring; the preview follows its highlight too.
##
## Console: provider `target_menu`, command `targetmenu open|pick <entry>|highlight <entry>|back|close`.

## What "none" says in the preview panel.
const NONE_CLEARS_TARGET: String = "Clears the target"
const NONE_CLEARS_WAYPOINT: String = "Clears the waypoint"
## What MORE says in the preview panel.
const MORE_OPENS_LIST: String = "Every contact, by group, nearest first"

var menu: TargetMenu = TargetMenu.new()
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

# The target picked last and the section it was picked in, -1 for none.
var _picked_id: int = 0
var _picked_section: int = -1
# The ring (or the list) and entry the preview last read, so an entry is read once per highlight.
var _previewed: Vector3i = Vector3i(-2, -2, -2)
var _was_listing: bool = false


func _ready() -> void:
	_start("target menu", "to target from", menu)
	list_view = TargetListView.new()
	list_view.name = "TargetListView"
	list_view.list = menu.list
	add_child(list_view)
	preview = TargetPreview.new()
	preview.name = "TargetPreview"
	add_child(preview)
	_register_console(_own_vars(), "enemies, none, \"raider 2\", more; in the list, its index among the entries or its label")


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
	menu.ident_range_m = services.ship.targeting.system.ident_range_m
	menu.open(candidates, services.ship.global_position, services.combatant.faction, services.objectives.targets(), launch_base_id())
	last_open_usec = Time.get_ticks_usec() - started
	last_candidates = candidates.size()
	opens += 1
	_was_listing = false
	_take_over()
	return ""


## The names of the entries on the way to the thing called `wanted` (`TargetMenu.path_to`), as the menu would open now.
func path_to(wanted: String, among_objectives: bool = false) -> PackedStringArray:
	var look := TargetMenu.new()
	look.ident_range_m = services.ship.targeting.system.ident_range_m
	look.read(services.ship.targeting.candidates(), services.ship.global_position, services.combatant.faction,
			services.objectives.targets(), launch_base_id())
	return look.path_to(wanted, among_objectives)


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


# The list's tick: rows and groups from the stick, the mouse and the wheel, pages from LB/RB, then B or A.
func _step_page(ui: UiCommand, delta: float) -> void:
	if not menu.is_listing():
		super(ui, delta)
		return
	var moves: Vector2i = list_driver.steps(ui.radial_stick, ui.radial_mouse, delta)
	if moves.x != 0:
		menu.list.jump_group(moves.x)
	if moves.y != 0:
		menu.list.step(moves.y)
	menu.list.roll(ui.radial_wheel)
	if ui.radial_page != 0:
		menu.list.page(ui.radial_page)
	if ui.radial_back:
		back()
	elif ui.radial_select:
		select()
	if menu.is_open():
		_show_page()


## The last word on this frame's HUD waypoint (`Hud.final_input`): the pilot's pick or the script's, whichever came later.
func fill_hud_input(input: HudInput) -> void:
	waypoint.offer_script(input.waypoint_key)
	input.target_objective = marks_objective(input.selected_id)
	if waypoint.shows_pick():
		var at: Variant = _pick_position()
		if at == null:
			waypoint.drop_pick()
			return
		input.has_waypoint = true
		input.waypoint_position = at as Vector3
		input.waypoint_label = String(waypoint.pick["label"])
		input.waypoint_id = int(waypoint.pick["target_id"])
		input.waypoint_objective = bool(waypoint.pick["objective"]) and (input.waypoint_id == 0 or _leads_to(input.waypoint_id))
		input.waypoint_near = Targetable.near_point_of(input.waypoint_id, input.own_position, input.waypoint_position)
	elif not waypoint.shows_script():
		input.has_waypoint = false
		input.waypoint_id = 0


## Whether target `id` shows as an objective: picked among them, and still one.
func marks_objective(id: int) -> bool:
	return waypoint.is_objective(id) and _leads_to(id)


func _leads_to(id: int) -> bool:
	return services.objectives.targets().any(func(row: Dictionary) -> bool: return int(row["target_id"]) == id)


## The section the selected target was picked in ("ALLIES"), or "" when it was selected some other way.
func selected_section() -> String:
	if _picked_id == 0 or _picked_id != services.ship.targeting.selected_id():
		return ""
	return TargetCategories.section_name(_picked_section)


func _resume() -> void:
	super()
	list_view.set_showing(false)
	view.ring_hidden = false
	_was_listing = false
	_sync_preview()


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
		list_view.hint = _hint()
		list_view.refresh()
	super()
	_sync_preview()


func _hint() -> String:
	if menu.is_listing():
		return _hint_line("WAYPOINT" if _is_waypoint_only(menu.list.highlighted()) else "TARGET", "BACK", true)
	if menu.subsystem_level() > 0:
		return _hint_line("AIM AT", "BACK")
	if menu.category < 0:
		return _hint_line("OPEN", "CLOSE")
	return _hint_line("WAYPOINT" if _is_waypoint_only(menu.radial.highlighted()) else "TARGET", "BACK")


# Whether picking `entry` sets the waypoint and leaves the target as it is; for no entry, whether the open ring's picks do.
func _is_waypoint_only(entry: Dictionary) -> bool:
	var payload: Dictionary = entry.get("payload", {}) if entry.get("payload") is Dictionary else {}
	if payload.is_empty():
		return TargetMenu.WAYPOINT_CATEGORIES.has(menu.category)
	return [TargetMenu.ACTION_WAYPOINT, TargetMenu.ACTION_CLEAR_WAYPOINT].has(payload.get("action")) and not bool(payload.get("targets", false))


# The highlight says what the hint, the list and the preview show.
func _refresh() -> void:
	_show_page()


# The preview follows the highlight on the second ring and in the list, and hides everywhere else. An entry is read when the
# highlight lands on it, never again while it stays (the game is paused, so nothing in it changes).
func _sync_preview() -> void:
	var listing: bool = menu.is_listing()
	var on_ship_ring: bool = listing or (menu.is_open() and menu.category >= 0 and menu.subsystem_level() == 0)
	var at := Vector3i(menu.category, menu.list.highlight() if listing else menu.radial.highlight(), 1 if listing else 0) \
			if on_ship_ring else Vector3i(-1, -1, -1)
	if at == _previewed:
		return
	_previewed = at
	if not on_ship_ring:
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
		var model: TargetPreviewModel = TargetPreviewModel.contact(info, own, services.ship.linear_velocity, services.combatant.faction, facts,
				services.ship.targeting.system.ident_range_m)
		# An unknown contact shows its outline alone (Q181).
		preview.show_model(model, TargetMenuFacts.hull_key(info.id, model.hull_id),
				TargetMenuFacts.outline_parts(info.id) if model.fading else TargetMenuFacts.parts(info.id))
	elif source is Dictionary:
		var objective: Dictionary = source
		var id: int = int(objective.get("target_id", 0))
		var model: TargetPreviewModel = TargetPreviewModel.objective(objective, own,
				TargetPreviewModel.drawn(TargetMenuFacts.facts(id, services.combatant.targetable)))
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
	if not TargetCategories.is_identified(range_m, cap.targetable.broadcast_to(services.ship.flown_body().get_instance_id()),
			services.ship.targeting.system.ident_range_m):
		return []
	return CapitalSubsystems.list(cap.damage, cap.global_transform.affine_inverse() * services.ship.global_position)


# Makes the pick real. The game is running again by now, so the ship's targeting sees its candidates.
func _carry_out(picked: Dictionary) -> void:
	var action: StringName = picked["action"]
	match action:
		TargetMenu.ACTION_TARGET:
			_select(picked)
			if waypoint.is_objective(_picked_id):
				waypoint.drop_pick()  # picked as what it is now
			services.ship.targeting.select_subsystem(String(picked.get("subsystem", "")))
			last_pick = "target %s" % picked["label"]
			if not String(picked.get("subsystem", "")).is_empty():
				last_pick += " (%s)" % picked["subsystem"]
		TargetMenu.ACTION_CLEAR_TARGET:
			services.ship.targeting.clear_selection()
			last_pick = String(action)
		TargetMenu.ACTION_WAYPOINT:
			waypoint.set_pick(String(picked["label"]), int(picked["id"]), picked.get("point") as UniversePos,
					int(picked["section"]) == TargetCategories.Category.OBJECTIVES)
			if bool(picked.get("targets", false)):
				_select(picked)
			last_pick = "waypoint %s" % picked["label"]
		TargetMenu.ACTION_CLEAR_WAYPOINT:
			waypoint.clear_pick()
			last_pick = String(action)


func _select(picked: Dictionary) -> void:
	_picked_id = int(picked["id"])
	_picked_section = int(picked["section"])
	services.ship.targeting.select_id(_picked_id)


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


func _own_vars() -> Dictionary:
	return {
		&"page": {"get": func() -> String: return menu.page_name() if menu.is_open() else "none",
				"doc": "The page showing: categories, a category's name, subsystems, list (MORE's list), or none"},
		&"highlight": {"get": func() -> String: return str(_highlighted().get("label", "none")),
				"doc": "The entry the stick points at (on the ring or in the list)"},
		&"list_first": {"get": func() -> int: return menu.list.first if menu.is_listing() else -1,
				"doc": "The list's first line in view (headers count), -1 while it does not show"},
		&"selection": {"get": _console_selection, "doc": "The ship's target (as the HUD names it), or none"},
		&"waypoint": {"get": waypoint.describe,
				"doc": "The HUD waypoint: the pilot's pick by name, script (a mission's or the route's), or none"},
		&"last_pick": {"get": func() -> String: return last_pick if not last_pick.is_empty() else "none",
				"doc": "What the last pick did: `target RAIDER 2`, `waypoint NAV BETA`, `clear_target`, `clear_waypoint`"},
		&"opens": {"get": func() -> int: return opens, "doc": "Times it has opened"},
		&"last_open_ms": {"get": func() -> float: return float(last_open_usec) / 1000.0, "unit": "ms",
				"doc": "What the last opening cost: reading the candidates and building the first ring"},
		&"last_candidates": {"get": func() -> int: return last_candidates, "doc": "Candidates the last opening read"},
	}


func _highlighted() -> Dictionary:
	return menu.list.highlighted() if menu.is_listing() else menu.radial.highlighted()


func _slots() -> Array[Dictionary]:
	return menu.list.entries() if menu.is_listing() else super()


func _set_highlight(index: int) -> void:
	if menu.is_listing():
		menu.list.set_highlight(index)
	else:
		super(index)


func _console_selection() -> String:
	if services == null or services.ship == null or not services.ship.targeting.system.has_selection():
		return "none"
	return services.ship.targeting.selected_name() if services.ship.targeting.selection_identified else TargetMenu.UNKNOWN_LABEL


func _describe() -> ConsoleResult:
	if not menu.is_open():
		return ConsoleResult.line("target menu closed (%s); target %s, waypoint %s" % [menu.radial.closed_by, _console_selection(),
				waypoint.describe()])
	return ConsoleResult.line("target menu: %s: %s" % [menu.page_name(), ", ".join(_console_entries())])
