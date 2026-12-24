class_name ShipWireView
extends Control
## A ship type's hull as the target menu draws it (M10-T98, Q116): `WirePreview`'s turning green wireframe, here in a menu
## page's right panel (the Free flight page and the ship list). It renders only while it shows; a hull's edges are found once
## and kept, as in the target menu.

## The view's shape: as wide as the panel gives it, this share of that high, within these bounds.
const HEIGHT_SHARE: float = 0.45
const MIN_SIZE: Vector2 = Vector2(220.0, 140.0)
const MAX_HEIGHT: float = 220.0

var wire: WirePreview = null
## The ship type showing, &"" for none.
var type: StringName = &""

var _stale: bool = false


func _init() -> void:
	custom_minimum_size = MIN_SIZE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS  # it turns behind the pause menu too
	wire = WirePreview.new()
	wire.name = "Wire"
	add_child(wire)


func _ready() -> void:
	_apply()


## Shows `ship_type`'s hull; a type with no mesh shows nothing. Out of the tree (a page hidden under another), it shows it
## when it is back.
func show_type(ship_type: StringName) -> void:
	type = ship_type
	_stale = true
	if is_inside_tree() and is_node_ready():
		_apply()


## A menu page's right panel for `type`: its name, `view` showing it (this or a `ShipLiveryView`), with `described` what the ship
## is and how it flies (`ShipDescriptions`), then `text` a paragraph a line (`ObjectivesModel.briefing`'s shape, with a `view` line
## the panel shows as the control itself).
static func panel_content(view: Control, type: StringName, text: String, described: bool = false) -> Dictionary:
	var content: Dictionary = ObjectivesModel.briefing(FreeFlightShips.display_name(type), text)
	var top: Array[Dictionary] = [{"text": "", "view": view}]
	if described and not ShipDescriptions.about(type).is_empty():
		top.append({"text": ShipDescriptions.about(type)})
	if described and not ShipDescriptions.handling(type).is_empty():
		top.append({"text": ShipDescriptions.handling(type), "italic": true})
	var lines: Array = content["lines"]
	content["lines"] = lines.slice(0, 1) + top + lines.slice(1)
	return content


## Frees a page's view as the page goes: at once when no panel holds it, else at the frame's end.
static func release(view: Control) -> void:
	if view.get_parent() == null:
		view.free()
	else:
		view.queue_free()


## The hull key the wireframe shows (its asset id), "" for none.
func hull_key() -> String:
	return wire.hull_key


func _apply() -> void:
	if not is_inside_tree():
		return
	_stale = false
	var parts: Array[Dictionary] = HudWires.parts_of_type(type) if not type.is_empty() else ([] as Array[Dictionary])
	if parts.is_empty():
		wire.clear()
	else:
		_fit()
		wire.show_hull(ShipCatalog.hull_spec(type).asset_id, parts)
	_sync_live()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_VISIBILITY_CHANGED:
			_sync_live()
		NOTIFICATION_ENTER_TREE:
			if _stale and is_node_ready():
				_apply.call_deferred()  # the wireframe joins the tree after this notification
			_sync_live()
		NOTIFICATION_EXIT_TREE:
			wire.set_live(false)
		NOTIFICATION_RESIZED:
			custom_minimum_size.y = clampf(size.x * HEIGHT_SHARE, MIN_SIZE.y, MAX_HEIGHT)
			_fit()


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if wire.has_hull():
		draw_texture_rect(wire.get_texture(), Rect2(Vector2.ZERO, size), false)


# Nothing renders or turns while the view is hidden or out of the tree.
func _sync_live() -> void:
	if not wire.is_node_ready():
		return
	var on: bool = is_inside_tree() and is_visible_in_tree() and wire.has_hull()
	wire.set_live(on)
	set_process(on)


# The viewport renders at the size it is drawn at.
func _fit() -> void:
	var wanted := Vector2i(maxi(roundi(size.x), 2), maxi(roundi(size.y), 2))
	if size.x <= 0.0:
		wanted = Vector2i(roundi(MIN_SIZE.x), roundi(MIN_SIZE.y))
	if wire.size != wanted:
		wire.size = wanted
