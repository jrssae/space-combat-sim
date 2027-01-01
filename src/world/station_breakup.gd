class_name StationBreakup
extends Node3D
## The station's hull coming apart (`StationDeathPlan`): its own drawn sections, each whole until the fire reaches it, then burning, then
## torn into scraps that fly off on straight lines. A scrap draws its section's mesh and keeps its own part of it
## (`station_break.gdshaderinc`), so nothing new is loaded. The few scraps that stay become wreckage in the world (`CapitalWrecks`), with
## collision the pilots keep off. A child of the station's look, so a far station's death is drawn as the station was (`FarProp`).
##
## `prepare` makes everything ahead, a little every frame, with nothing shown; `advance` plays it.

const SHADER: Shader = preload("res://assets/shaders/station_hull_breaking.gdshader")
## Each scrap draws its whole section again, most of it cut away: in the fire a coarser level of detail does.
const SCRAP_LOD_BIAS: float = 0.2
const BURN_CELL_M: float = 150.0
const RIM := Color(1.0, 0.3, 0.2)
## How much of its plating the wreckage has lost.
const WRECK_BARED: float = 0.25
const WRECK_MASS_KG: float = 4.0e9
## How much of what the last blast would add a piece of wreckage gets, from the start.
const WRECK_THROWN: float = 0.5


## One section: its node on the station, when the fire gets to it, and its scraps.
class Section:
	extends RefCounted
	var name: String = ""
	var on_drum: bool = false
	var node: MeshInstance3D = null
	var origin := Vector3.ZERO  # its mesh's place in its piece
	var opens_s: float = 0.0
	var materials: Array[ShaderMaterial] = []
	var seeds := PackedVector3Array()
	var scraps: Array[Scrap] = []
	var state: int = 0  # 0 whole, 1 burning, 2 in scraps
	var shapes: Array[CollisionShape3D] = []


class Scrap:
	extends RefCounted
	var node: MeshInstance3D = null
	var pivot := Vector3.ZERO  # its middle, in its piece
	var way := Vector3.ZERO  # its own velocity, in its piece's frame, m/s
	var thrown := Vector3.ZERO  # what the last blast adds
	var axis := Vector3.UP
	var turn_rad_s: float = 0.0
	var base := Transform3D.IDENTITY  # its piece's pose as it tore off, in the station's frame
	var carried := Vector3.ZERO  # its velocity as it tore off, in the station's frame
	var hull := PackedVector3Array()  # its collision hull round its middle, for one that stays
	var stays: bool = false

	## Its piece's pose, `flown_s` after it tore off a piece at `from` with the velocity `with`, `blown_s` of that since the last blast.
	func pose(from: Transform3D, with: Vector3, flown_s: float, blown_s: float) -> Transform3D:
		var at: Vector3 = from.origin + with * flown_s + from.basis * (thrown * blown_s + pivot)
		return Transform3D(from.basis * Basis(axis, turn_rad_s * flown_s), at) * Transform3D(Basis.IDENTITY, -pivot)

	## The same for one that stays: adrift in the world from the moment it tore off.
	func adrift(from: Transform3D, with: Vector3, flown_s: float) -> Transform3D:
		var at: Vector3 = from.origin + (with + from.basis * thrown * WRECK_THROWN) * flown_s + from.basis * pivot
		return Transform3D(Basis(axis, turn_rad_s * flown_s) * from.basis, at) * Transform3D(Basis.IDENTITY, -pivot)


## A scrap became wreckage: its picture, for whoever cools it down.
signal wrecked(picture: MeshInstance3D)

var station: Station = null
var plan: StationDeathPlan = null
var sections: Array[Section] = []
## The step of the work it last did (a readout).
var doing: StringName = &""
var age_s: float = 0.0

var _to_do: Array[Callable] = []
var _fittings: Array = []  # [when it goes, node] of what else is drawn on the hull, the last first
var _begun: bool = false
var _scrap_nodes: Array[MeshInstance3D] = []


## Lists the work of making `p_plan`'s break-up of `p_station`; `step` does it.
func prepare(p_station: Station, p_plan: StationDeathPlan) -> void:
	name = "Breakup"
	station = p_station
	plan = p_plan
	for piece: RenderPiece in [station.frame_piece, station.drum_piece]:
		if piece == null or piece.sections == null:
			continue
		for entry: Dictionary in piece.sections.sections:
			_to_do.append(_make_section.bind(String(entry["name"]), piece.section_node(String(entry["name"])), piece == station.drum_piece))
	_to_do.append(_list_fittings)


## Does one piece of the work left; whether there is more.
func step() -> bool:
	if not _to_do.is_empty():
		var work: Callable = _to_do.pop_front()
		doing = work.get_method()
		work.call()
	return not _to_do.is_empty()


## How many steps of the work are left.
func left() -> int:
	return _to_do.size()


func is_ready() -> bool:
	return _to_do.is_empty()


## Lets the renderer see every scrap for as long as it takes to make their pipelines, with nothing of them left to see.
func show_unseen(on: bool) -> void:
	for node: MeshInstance3D in _scrap_nodes:
		node.visible = on


func _make_section(section_name: String, node: MeshInstance3D, on_drum: bool) -> void:
	if node == null or node.mesh == null:
		return
	var s := Section.new()
	s.name = section_name
	s.node = node
	s.on_drum = on_drum
	s.origin = node.position
	var z: float = s.origin.z + (station.drum_origin.z if on_drum else 0.0)
	s.opens_s = plan.opens_s(section_name, z)
	var seed_value: int = hash([section_name, String(plan.id)])
	var box: AABB = Transform3D(Basis.IDENTITY, s.origin) * node.mesh.get_aabb()
	s.seeds = StationDeathPlan.seeds_for(box, plan.scraps_of(section_name), seed_value)
	var round_m: float = 0.5 * box.size.x if StationDeathPlan.goes_round(box) else 0.0
	for i: int in node.mesh.get_surface_count():
		s.materials.append(_breaking(node.get_active_material(i) as ShaderMaterial, s.seeds, round_m))
	for body: Node in [station.drum_body if on_drum else station.frame_body]:
		for child: Node in body.get_children():
			if child is CollisionShape3D and String(child.name).begins_with(section_name.to_pascal_case()):
				s.shapes.append(child)
	sections.append(s)
	for k: int in s.seeds.size():
		_to_do.append(_make_scrap.bind(s, k, box, hash([seed_value, k])))


# The section's hull material as it burns, with the seeds it tears round; null for a surface of another kind.
func _breaking(worn: ShaderMaterial, seeds: PackedVector3Array, round_m: float) -> ShaderMaterial:
	if worn == null or not worn.shader in [StationHullMaterial.SHADER, StationSkinOpenings.SHADER]:
		return null
	var made: ShaderMaterial = StationHullMaterial.copy_of(worn)
	var rows := PackedVector4Array()
	for at: Vector3 in seeds:
		rows.append(Vector4(at.x, at.y, at.z, 0.0))
	rows.resize(8)
	made.shader = SHADER
	made.set_shader_parameter(&"flood_count", 0)
	made.set_shader_parameter(&"break_count", seeds.size())
	made.set_shader_parameter(&"break_seeds", rows)
	made.set_shader_parameter(&"break_round_m", round_m)
	made.set_shader_parameter(&"burn_cell_m", BURN_CELL_M)
	made.set_shader_parameter(&"burn_rim", RIM)
	return made


func _make_scrap(s: Section, k: int, box: AABB, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var scrap := Scrap.new()
	scrap.pivot = s.seeds[k]
	scrap.stays = plan.stays(s.name, k)
	var middle: Vector3 = box.get_center()
	var out: Vector3 = scrap.pivot - Vector3(0.0, 0.0, scrap.pivot.z) if s.on_drum else scrap.pivot - middle
	out = (out.normalized() + 0.45 * Vector3(rng.randfn(), rng.randfn(), rng.randfn()).limit_length(1.5)).normalized()
	scrap.way = out * rng.randf_range(45.0, 150.0) + Vector3(0.0, 0.0, rng.randf_range(-40.0, 40.0))
	scrap.thrown = out * (rng.randf_range(25.0, 60.0) if scrap.stays else rng.randf_range(150.0, 420.0))
	if scrap.stays:
		scrap.way *= 0.45
	scrap.way /= plan.slow
	scrap.thrown /= plan.slow
	scrap.axis = Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
	scrap.turn_rad_s = deg_to_rad(rng.randf_range(2.0, 6.0) if scrap.stays else rng.randf_range(6.0, 22.0)) / plan.slow
	var node := MeshInstance3D.new()
	node.name = "%s_%d" % [s.name.to_pascal_case(), k]
	node.mesh = s.node.mesh
	node.lod_bias = SCRAP_LOD_BIAS
	for i: int in s.materials.size():
		if s.materials[i] != null:
			node.set_surface_override_material(i, s.materials[i])
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.set_instance_shader_parameter(&"piece_offset", s.origin)
	node.set_instance_shader_parameter(&"break_cell", float(k))
	node.set_instance_shader_parameter(&"burn", 1.0)
	node.set_instance_shader_parameter(&"burn_lights", 0.0)
	node.visible = false
	add_child(node)
	scrap.node = node
	_scrap_nodes.append(node)
	s.scraps.append(scrap)
	if scrap.stays:
		scrap.hull = _hull_of(s, k)


static func _corners_of(shape: Shape3D) -> PackedVector3Array:
	if shape is ConvexPolygonShape3D:
		return (shape as ConvexPolygonShape3D).points
	var half := Vector3.ONE * 50.0
	if shape is BoxShape3D:
		half = (shape as BoxShape3D).size * 0.5
	elif shape is CapsuleShape3D:
		half = Vector3((shape as CapsuleShape3D).radius, (shape as CapsuleShape3D).height * 0.5, (shape as CapsuleShape3D).radius)
	var out := PackedVector3Array()
	for k: int in 8:
		out.append(half * Vector3(1.0 if k & 1 else -1.0, 1.0 if k & 2 else -1.0, 1.0 if k & 4 else -1.0))
	return out


# The outermost points of scrap `k`'s part of its section's collision shapes, round its middle: what ships run into once it is wreckage.
func _hull_of(s: Section, k: int) -> PackedVector3Array:
	var own := PackedVector3Array()
	for shape: CollisionShape3D in s.shapes:
		for corner: Vector3 in _corners_of(shape.shape):
			var at: Vector3 = shape.transform * corner
			var nearest: int = 0
			for j: int in s.seeds.size():
				if at.distance_squared_to(s.seeds[j]) < at.distance_squared_to(s.seeds[nearest]):
					nearest = j
			if nearest == k:
				own.append(at - s.seeds[k])
	var out := PackedVector3Array()
	for x: int in [-1, 0, 1]:
		for y: int in [-1, 0, 1]:
			for z: int in [-1, 0, 1]:
				var way := Vector3(x, y, z)
				if way == Vector3.ZERO or own.is_empty():
					continue
				var best: Vector3 = own[0]
				for at: Vector3 in own:
					if at.dot(way) > best.dot(way):
						best = at
				if not out.has(best):
					out.append(best)
	return out


# Lists what is drawn on the hull besides its sections (turrets, doors, lamps, pods), each to go with the hull round it.
func _list_fittings() -> void:
	var hulls: Array[Node] = []
	for piece: RenderPiece in [station.frame_piece, station.drum_piece]:
		hulls.append_array(piece.far_nodes)
		for entry: Dictionary in piece.sections.sections:
			hulls.append(piece.section_node(String(entry["name"])))
	# What hangs from the look is shrunk with it far away.
	var look: Node3D = get_parent() as Node3D
	for node: Node in station.find_children("*", "GeometryInstance3D", true, false):
		if node in hulls or is_ancestor_of(node):
			continue
		var drawn := node as GeometryInstance3D
		var home: Node3D = look if look.is_ancestor_of(drawn) else station
		var at: Vector3 = home.global_transform.affine_inverse() * drawn.global_transform * drawn.get_aabb().get_center()
		_fittings.append([plan.front_s(at.z) + plan.loose_s, drawn])
	_fittings.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))


func _begin() -> void:
	_begun = true
	for piece: RenderPiece in [station.frame_piece, station.drum_piece]:
		piece.drop_far()


## Plays it to `p_age_s` after the death. Call it every frame.
func advance(p_age_s: float) -> void:
	age_s = p_age_s
	if not _begun:
		_begin()
	while not _fittings.is_empty() and float(_fittings.back()[0]) <= age_s:
		var gone: Variant = _fittings.pop_back()[1]
		if is_instance_valid(gone):
			(gone as Node3D).visible = false
	for s: Section in sections:
		var since: float = age_s - s.opens_s
		if since < -plan.lead_of(s.opens_s):
			continue
		if s.state == 0:
			_set_alight(s)
		if s.state == 1 and since >= plan.loose_s:
			_tear(s)
		if s.state == 1:
			_dress(s.node, plan.burnt(s.opens_s, age_s, false), smoothstep(-plan.lead_of(s.opens_s), plan.loose_s, since), plan.bared(s.opens_s, age_s))
		else:
			_move(s, since - plan.loose_s)


## Whether every scrap has burnt away or become wreckage.
func finished() -> bool:
	return sections.all(func(s: Section) -> bool: return s.state == 2 and s.scraps.is_empty())


func _set_alight(s: Section) -> void:
	s.state = 1
	for i: int in s.materials.size():
		if s.materials[i] != null:
			s.node.set_surface_override_material(i, s.materials[i])
	s.node.set_instance_shader_parameter(&"burn_lights", 0.0)


# The section gives way: its own mesh is gone, with what hangs on it and what ships hit, and its scraps fly from where it was.
func _tear(s: Section) -> void:
	s.state = 2
	s.node.visible = false
	for shape: CollisionShape3D in s.shapes:
		if is_instance_valid(shape):
			shape.set_deferred(&"disabled", true)
	var pose := Transform3D(Basis(Vector3.BACK, station.drum_angle), station.drum_origin) if s.on_drum else Transform3D.IDENTITY
	var turning: float = station.spin.rate_rad_s if s.on_drum and station.spinning else 0.0
	for scrap: Scrap in s.scraps.duplicate():
		scrap.base = pose
		scrap.carried = carried(scrap, pose, turning)
		if scrap.stays:
			_leave_as_wreckage(s, scrap)
		else:
			scrap.node.visible = true


## The velocity of `scrap` as it tears off a piece at `pose` that turns at `turning` rad/s, in the station's frame.
static func carried(scrap: Scrap, pose: Transform3D, turning: float) -> Vector3:
	return pose.basis * (scrap.way + Vector3(0.0, 0.0, turning).cross(scrap.pivot))


func _move(s: Section, flown_s: float) -> void:
	var burnt: float = plan.burnt(s.opens_s, age_s, false)
	if burnt >= 1.0:
		for scrap: Scrap in s.scraps:
			scrap.node.visible = false
		s.scraps.clear()
		return
	var heat: float = lerpf(1.0, 0.55, clampf(flown_s / plan.burn_s, 0.0, 1.0))
	for scrap: Scrap in s.scraps:
		scrap.node.transform = scrap.pose(scrap.base, scrap.carried, flown_s, minf(flown_s, maxf(age_s - plan.last_s, 0.0))) * Transform3D(Basis.IDENTITY, s.origin)
		var bared: float = plan.bared(s.opens_s, age_s)
		_dress(scrap.node, burnt, heat, minf(bared, WRECK_BARED) if scrap.stays else bared)


static func _dress(node: MeshInstance3D, burnt: float, heat: float, bared: float) -> void:
	node.set_instance_shader_parameter(&"burn", burnt)
	node.set_instance_shader_parameter(&"break_heat", heat)
	node.set_instance_shader_parameter(&"break_open", bared)


# A scrap that stays: a body in the world from now on, drifting with the station's own fall and what the fire gave it.
func _leave_as_wreckage(s: Section, scrap: Scrap) -> void:
	s.scraps.erase(scrap)
	scrap.node.queue_free()
	_scrap_nodes.erase(scrap.node)
	var world: WorldFrame = WorldFrame.of(station)
	var wrecks: CapitalWrecks = CapitalWrecks.attach(world)
	if wrecks == null:
		return
	var part := CapitalWreckPart.new()
	part.mesh = s.node.mesh
	part.drawn = Transform3D(Basis.IDENTITY, s.origin - scrap.pivot)
	part.to_part = Transform3D(Basis.IDENTITY, -scrap.pivot)
	part.mass_kg = WRECK_MASS_KG
	if scrap.hull.size() >= 4:
		var shape := ConvexPolygonShape3D.new()
		shape.points = scrap.hull
		part.carried_shapes.append({"name": "scrap", "shape": shape, "transform": Transform3D.IDENTITY})
	var chunk: CapitalChunk = CapitalChunk.create(s.name, part, 0.0, CollisionLayers.layer_of(&"capital"), CollisionLayers.mask_of(&"capital"))
	chunk.ship_name = Station.DISPLAY_NAME
	var pose: Transform3D = station.global_transform * scrap.base * Transform3D(Basis.IDENTITY, scrap.pivot)
	chunk.transform = world.global_transform.affine_inverse() * pose
	for i: int in s.materials.size():
		if s.materials[i] != null:
			chunk.mesh_instance.set_surface_override_material(i, s.materials[i])
	chunk.mesh_instance.set_instance_shader_parameter(&"break_cell", float(s.seeds.find(scrap.pivot)))
	chunk.mesh_instance.set_instance_shader_parameter(&"burn_lights", 0.0)
	_dress(chunk.mesh_instance, 0.3, 1.0, WRECK_BARED)
	wrecks.take_loose(Station.DISPLAY_NAME, [chunk] as Array[CapitalChunk])
	var thrown: Vector3 = scrap.base.basis * scrap.thrown * WRECK_THROWN
	chunk.release(world.rest_velocity() + station.global_basis * (scrap.carried + thrown), station.global_basis * scrap.axis * scrap.turn_rad_s)
	wrecked.emit(chunk.mesh_instance)
