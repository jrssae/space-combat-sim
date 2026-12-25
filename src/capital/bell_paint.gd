class_name BellPaint
extends RefCounted
## The paint a faction puts on its big ships' engine bells (`FactionTable.bell_paint`, the renegades' red): the outside of each bell
## whose hardpoint names its `housing`, on the ship's own hull. It goes by the ship's true faction, so it gives a disguised ship away to
## a pilot who looks. Every ship of a hull in one paint shares a material (`bell_paint.gdshader`), drawn over the sections of the
## hull that hold a bell; a ship with no such paint has nothing. The far mesh goes without, as it does without the hull's other marks.

const SHADER: Shader = preload("res://assets/shaders/bell_paint.gdshader")

# [catalogue type, paint] -> its material.
static var _materials: Dictionary[Array, ShaderMaterial] = {}


## Paints `ship`'s bells as its faction has them, or takes the paint off.
static func wear(ship: CapitalShip) -> void:
	if ship.hull_piece == null:
		return
	var paint: Color = Factions.table().bell_paint(ship.faction)
	var material: ShaderMaterial = _material(ship, paint) if paint.a > 0.0 else null
	for node: MeshInstance3D in _stern(ship):
		node.material_overlay = material


# The hull's meshes a bell is on.
static func _stern(ship: CapitalShip) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for engine: Dictionary in _housed(ship):
		var node: MeshInstance3D = ship.hull_piece.mesh_node_at(float(engine["position"][2]) - 1.0)
		if node != null and not out.has(node):
			out.append(node)
	return out


static func _housed(ship: CapitalShip) -> Array:
	return (ship.hardpoints().get("engines", []) as Array).filter(func(e: Dictionary) -> bool: return e.has("housing"))


static func _material(ship: CapitalShip, paint: Color) -> ShaderMaterial:
	var key: Array = [ship.type_id, paint]
	if _materials.has(key):
		return _materials[key]
	var bells := PackedVector4Array()
	var exhausts := PackedVector3Array()
	var lengths := PackedFloat32Array()
	for engine: Dictionary in _housed(ship):
		var at: Array = engine["position"]
		var out: Array = engine["exhaust"]
		bells.append(Vector4(float(at[0]), float(at[1]), float(at[2]), float(engine["housing"]["radius_m"])))
		exhausts.append(Vector3(float(out[0]), float(out[1]), float(out[2])).normalized())
		lengths.append(float(engine["housing"]["length_m"]))
	var made := ShaderMaterial.new()
	made.shader = SHADER
	made.set_shader_parameter(&"paint", paint)
	made.set_shader_parameter(&"bells", bells)
	made.set_shader_parameter(&"exhausts", exhausts)
	made.set_shader_parameter(&"lengths", lengths)
	made.set_shader_parameter(&"bell_count", bells.size())
	_materials[key] = made
	return made
