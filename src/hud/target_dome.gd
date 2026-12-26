class_name TargetDome
extends Node3D
## The dome of light on a dash (the raider fighter's): the target as a small shape, turned as the target is turned relative to the ship.
## It draws the meshes the target box draws (a capital's far meshes) as a glowing white model, brighter at its rims (`target_dome.gdshader`),
## and on it the longest of the lines the target box has found (`WirePreview.lines_of`): the shape is a few dozen pixels wide, where all of a
## capital's lines would run together. An unknown contact is its outline solid in one dim tone, with no lines.
## The cabin's mesh holds the dome's own threads. `CockpitScreens` makes it where the hardpoints say and hands it the target every frame.

## White, to stand out from the dome's own cyan threads.
const WHITE: Color = Color(0.95, 0.97, 1.0)
const BODY_SHADER: Shader = preload("res://assets/shaders/target_dome.gdshader")
## An unknown's outline: this share of the white.
const UNKNOWN_SHARE: float = 0.30
## A part's lines drawn: at most this many, the longest, and none shorter than this share of the shape's radius.
const MOST_LINES: int = 60
const LEAST_LINE_SHARE: float = 0.25
## How far a line comes forward of the face it lies on, as a share of the shape's radius.
const PULL_SHARE: float = 0.03

## The hull showing, "" for none.
var hull_key: String = ""

var _radius_m: float = 0.0
var _turn: Node3D = null
var _solids: Array[MeshInstance3D] = []
var _lines: Array[MeshInstance3D] = []
var _waiting: Array[Dictionary] = []  # the parts whose lines are not found yet
var _shown: String = ""  # which body's hull, and whether its outline only
var _solid_material: ShaderMaterial = null
var _lines_material: ShaderMaterial = null


func _init() -> void:
	_solid_material = ShaderMaterial.new()
	_solid_material.shader = BODY_SHADER
	_solid_material.set_shader_parameter(&"glow", WHITE)
	_lines_material = ShaderMaterial.new()
	_lines_material.shader = WirePreview.LINES_SHADER
	_lines_material.set_shader_parameter(&"line_color", WHITE)
	_turn = Node3D.new()
	_turn.name = "Turn"
	# It is posed every drawn frame, from the poses the ships are drawn at.
	_turn.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_turn)


## Where the dome holds the shape: a ball round `center`, in the ship's frame.
func place(center: Vector3, radius_m: float) -> void:
	position = center
	_radius_m = radius_m
	_lines_material.set_shader_parameter(&"pull_m", PULL_SHARE * radius_m)
	clear()


## Shows `body` as `wire`, the target box, has it now (`alpha`: how far an unknown's outline has faded in); null or no hull: nothing.
func show_target(body: Node3D, wire: WirePreview, alpha: float = 1.0) -> void:
	if not visible or body == null or wire == null or not wire.has_hull():
		clear()
		return
	var key: String = "%d|%s|%s" % [body.get_instance_id(), wire.hull_key, wire.outline_only]
	if key != _shown:
		_build(wire)
		_shown = key
	if not _waiting.is_empty():
		_take_lines()
	_solid_material.set_shader_parameter(&"flat_share", maxf(UNKNOWN_SHARE * alpha, 0.001) if wire.outline_only else 0.0)
	var ship: Basis = (get_parent_node_3d().get_global_transform_interpolated()).basis.orthonormalized()
	_turn.basis = ship.inverse() * body.get_global_transform_interpolated().basis.orthonormalized()


func clear() -> void:
	for node: MeshInstance3D in _solids + _lines:
		node.queue_free()
	_solids.clear()
	_lines.clear()
	_waiting.clear()
	hull_key = ""
	_shown = ""


func has_hull() -> bool:
	return not _solids.is_empty()


## The nodes that draw the target's hull, and those that draw its lines, now.
func body_nodes() -> Array[MeshInstance3D]:
	return _solids


func line_nodes() -> Array[MeshInstance3D]:
	return _lines


## The node that carries the target's turn.
func turn_node() -> Node3D:
	return _turn


# The hull's parts about their common middle, shrunk so that they fit the dome at every turn.
func _build(wire: WirePreview) -> void:
	clear()
	hull_key = wire.hull_key
	var bounds: AABB = wire.shown_bounds()
	var shrink: float = _radius_m / WireFraming.radius(bounds)
	var fit := Transform3D(Basis.from_scale(Vector3.ONE * shrink), -bounds.get_center() * shrink)
	for part: Dictionary in wire.shown_parts():
		var at: Transform3D = fit * (part["transform"] as Transform3D)
		_solids.append(_drawn(part["mesh"], at, _solid_material))
		if not wire.outline_only:
			_waiting.append({"mesh": part["mesh"], "transform": at})


func _take_lines() -> void:
	for part: Dictionary in _waiting.duplicate():
		if not WirePreview.has_lines_of(part["mesh"]):
			continue
		_waiting.erase(part)
		var at: Transform3D = part["transform"]
		var least_m: float = LEAST_LINE_SHARE * _radius_m / at.basis.get_scale().x
		var lines: PackedVector3Array = longest(WirePreview.lines_of(part["mesh"]), MOST_LINES, least_m)
		if not lines.is_empty():
			_lines.append(_drawn(FeatureEdges.line_mesh(lines), at, _lines_material))


## The longest `most` of the lines (pairs of points) that are at least `least_m` long, in their own order.
static func longest(lines: PackedVector3Array, most: int, least_m: float) -> PackedVector3Array:
	var lengths := PackedFloat32Array()
	for i: int in range(0, lines.size() - 1, 2):
		var length: float = lines[i].distance_to(lines[i + 1])
		if length >= least_m:
			lengths.append(length)
	var cut: float = least_m
	if lengths.size() > most:
		lengths.sort()
		cut = maxf(cut, lengths[lengths.size() - most])
	var out := PackedVector3Array()
	for i: int in range(0, lines.size() - 1, 2):
		if lines[i].distance_to(lines[i + 1]) >= cut and out.size() < 2 * most:
			out.append(lines[i])
			out.append(lines[i + 1])
	return out


func _drawn(mesh: Mesh, at: Transform3D, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.transform = at
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_turn.add_child(node)
	return node
