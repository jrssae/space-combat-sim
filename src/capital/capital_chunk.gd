class_name CapitalChunk
extends RigidBody3D
## One section of a destroyed capital, or a fragment of one, come apart (M10-T11, D12.8): its break-up chunk's mesh (cut from its
## piece's along the section's boundaries, `core/chunks.py`, on the piece's maps and the ship's skin variant) and its section's collision shapes
## (D12.5: one collision piece a section), as a rigid body of its section's share of the ship's mass. Held first, frozen and
## placed by its wreck each tick (`hold`), then loose on its own motion (`release`): zero damping, no gravity of Godot's, the
## frame's pull read once a second (`HeldPull`). It stays as wreckage that ships collide with (Jolt only: no hit volumes, no
## ram damage, no rows in the core; the pilots keep off its boxes, `solids`), until `CapitalWrecks` frees it.
##
## Frames: the node's origin is the chunk's centroid (`hardpoints.json` `chunks[].offset`); its shapes are moved from their
## piece's frame into the chunk's, and its mesh is told where its piece's origin lies (`piece_offset`), so what its shaders lay
## out in the piece's frame (the turning band's bars, the detail tile) lands where it does on the whole hull.

## The hull shaders' offset from a mesh's frame back to its piece's.
const PIECE_OFFSET: StringName = &"piece_offset"

## The section it was, and the ship's name (readouts).
var section: String = ""
var ship_name: String = ""
var mesh_instance: MeshInstance3D = null
## Its box (the section's, in the chunk's frame): where its fires burn.
var box := AABB()

var _pictures: Array[MeshInstance3D] = []  # its own mesh and the pieces of the hull that ride in it
var _powered: bool = false
var _held: bool = true
var _loose_on := Vector2i.ZERO  # its collision layer and mask once it is let go
# Seconds until it is gone (INF: it stays as wreckage).
var _gone_in: float = INF
var _pull := HeldPull.new()


## A held chunk of section `p_section`, as `part` has it, drawn with the ship's skin variant and on its collision layers once loose. A `powered`
## one keeps its lights until its fire puts them out (`burn`).
static func create(p_section: String, part: CapitalWreckPart, skin_variant: float, layer: int, mask: int, powered: bool = false) -> CapitalChunk:
	var chunk := CapitalChunk.new()
	chunk._powered = powered
	chunk.name = "Chunk_%s" % p_section.to_pascal_case().validate_node_name()
	chunk.section = p_section
	chunk.mass = maxf(part.mass_kg, 1000.0)
	chunk.box = part.box
	chunk._loose_on = Vector2i(layer, mask)
	chunk.collision_layer = CollisionLayers.layer_of(&"held_wreck")
	chunk.collision_mask = CollisionLayers.mask_of(&"held_wreck")
	for shape: Dictionary in part.shapes:
		chunk._add_shape(shape, part.to_part)
	for shape: Dictionary in part.carried_shapes:
		chunk._add_shape(shape, Transform3D.IDENTITY)
	if part.mesh != null:
		chunk.mesh_instance = chunk._add_picture(part.mesh, part.drawn)
		chunk.mesh_instance.name = "Mesh"
		chunk._draw_as_hull(chunk.mesh_instance, skin_variant, part.to_part.affine_inverse().origin)
	for picture: Dictionary in part.pictures:
		var drawn: MeshInstance3D = chunk._add_picture(picture["mesh"], picture["transform"])
		if picture.has("piece_offset"):
			chunk._draw_as_hull(drawn, skin_variant, picture["piece_offset"])
	return chunk


func _add_shape(shape: Dictionary, move: Transform3D) -> void:
	var node := CollisionShape3D.new()
	node.name = str(shape["name"]).to_pascal_case().validate_node_name()
	node.shape = shape["shape"]
	node.transform = move * (shape["transform"] as Transform3D)
	add_child(node, true)


func _add_picture(mesh: Mesh, at: Transform3D) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.transform = at
	add_child(node)
	_pictures.append(node)
	if not _powered:
		LightsOut.kill(node)  # nothing powers its windows, lamps, or drive any more
	return node


# Tells the hull's shaders the ship's skin and where the mesh's piece has its origin.
func _draw_as_hull(node: MeshInstance3D, skin_variant: float, piece_offset: Vector3) -> void:
	HullSheenMaterial.set_variant(node, skin_variant)
	node.set_instance_shader_parameter(PIECE_OFFSET, piece_offset)


func _init() -> void:
	gravity_scale = 0.0
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.0
	can_sleep = false
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	add_to_group(WorldFrame.SHIFTABLE_GROUP)


func _physics_process(delta: float) -> void:
	_gone_in -= delta
	if _gone_in <= 0.0:
		queue_free()
	elif not _held:
		linear_velocity = _pull.kick(self, linear_velocity, delta)


## `fire` as it burns in it `age_s` into the death: its holes and its failing lights (`HullBurn`). Loose, or with the lights gone, nothing
## powers anything in it any more.
func burn(fire: BreakupFire, age_s: float) -> void:
	for node: MeshInstance3D in _pictures:
		HullBurn.burn(node, fire.eaten(section, age_s), fire.lights_level(age_s), fire.rim, fire.spreads(section))
		if _powered and (not _held or fire.lights_level(age_s) <= 0.0):
			LightsOut.kill(node)
	_powered = _powered and _held and fire.lights_level(age_s) > 0.0


## The boxes round its collision shapes, in its own frame: what the pilots keep off.
func solids() -> Array[HitShape]:
	var out: Array[HitShape] = []
	for node: Node in get_children():
		var shape: Shape3D = (node as CollisionShape3D).shape if node is CollisionShape3D else null
		if shape is ConvexPolygonShape3D:
			var points: PackedVector3Array = (shape as ConvexPolygonShape3D).points
			var bounds := AABB(points[0], Vector3.ZERO) if not points.is_empty() else AABB()
			for p: Vector3 in points:
				bounds = bounds.expand(p)
			out.append(HitShape.make_box((node as CollisionShape3D).transform.translated_local(bounds.get_center()), bounds.size, node.name))
		elif shape != null:
			var volume: HitShape = HitShape.from_collision({"name": node.name, "shape": shape, "transform": (node as CollisionShape3D).transform})
			if volume != null:
				out.append(volume)
	return out


## Whether its wreck still holds it.
func is_held() -> bool:
	return _held


## Placed by its wreck at `xform` (World-local) for this tick.
func hold(xform: Transform3D) -> void:
	global_transform = xform


## Let go at `velocity` and `spin` (World frame): from now on it flies on its own motion.
func release(velocity: Vector3, spin: Vector3) -> void:
	_held = false
	freeze = false
	collision_layer = _loose_on.x
	collision_mask = _loose_on.y
	linear_velocity = velocity
	angular_velocity = spin
	_pull.reset()


## Gone in `seconds`: a chunk of a hull that is blown to nothing goes inside its own fireball.
func vanish_in(seconds: float) -> void:
	_gone_in = maxf(seconds, 0.0)


## A velocity rebase: a loose chunk keeps its universe velocity (a held one follows its wreck).
func frame_boost(dv: Vector3) -> void:
	if not _held:
		linear_velocity -= dv
		_pull.reset()
