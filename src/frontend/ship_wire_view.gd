class_name ShipWireView
extends Control
## A ship type's hull as the target menu draws it (M10-T98, Q116): `WirePreview`'s turning green wireframe, here in a menu
## page's right panel. It renders only while it shows; a hull's edges are found once and kept, as in the target menu.

## The view's shape: as wide as the panel gives it, this share of that high, within these bounds.
const HEIGHT_SHARE: float = 0.45
const MIN_SIZE: Vector2 = Vector2(220.0, 140.0)
const MAX_HEIGHT: float = 220.0

var wire: WirePreview = null
## The ship type showing, &"" for none.
var type: StringName = &""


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


## Shows `ship_type`'s hull; a type with no mesh shows nothing.
func show_type(ship_type: StringName) -> void:
	type = ship_type
	if is_node_ready():
		_apply()


## The hull key the wireframe shows (its asset id), "" for none.
func hull_key() -> String:
	return wire.hull_key


func _apply() -> void:
	var spec: ShipSpec = ShipCatalog.spec_for(type) if not type.is_empty() else null
	var mesh: Mesh = MeshAssets.for_asset(spec.asset_id) if spec != null else null
	if mesh == null:
		wire.clear()
	else:
		_fit()
		wire.show_hull(spec.asset_id, [{"mesh": mesh, "transform": Transform3D.IDENTITY}] as Array[Dictionary])
	_sync_live()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_VISIBILITY_CHANGED, NOTIFICATION_ENTER_TREE:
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
