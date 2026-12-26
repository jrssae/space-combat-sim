class_name FarHulls
extends Node3D
## Ships and capitals in the low-attention tier, drawn (M4-T23, architecture §17.14). A far capital is not a dot: a 1 200 m carrier
## at 10 km is about 130 px tall at 1 080 lines, and a 190 m Saturn 8 is still 13 px (M7-T26). A tier row has no node to draw (its
## body is parked), so it is drawn as instances of what it looks like (`FarHullLook`): a stand-in's box, a freighter's mesh, or a
## capital's picture part by part. Every mesh in one material is one batch (`FarHullBatch`), one draw call for all the ships that wear
## it, and no ship has a node of its own, however near the tier's edge it is. A capital's look is built soon after the first ship of
## its type is spawned (`expect`), one type a frame, so a fleet that goes into the tier finds it there; a demotion only names it
## (`class_of`, `take_capital`). Each frame the core writes every batch's instances from the rows (`tier_draw`), leaving out the rows only
## a few pixels across, which `FarDots` draws instead (`FarDots.view_rows`).
##
## A MultiMesh has one level of detail and one opacity for all its instances. So a far mesh that takes over from its full one fades in
## through `FADE_STEPS` batches, each a step more opaque, over the full hull, which goes once the far mesh is whole, as on a body. Each
## batch's bounds follow its instances, so a mesh's own levels thin it out by its nearest instance's distance.
##
## A child of `World` at its origin: the rows are World-local, so the instances need no offset. A rebase moves the rows, and every batch
## is drawn again from them at once (no frame at the old place). A promotion takes the row in the tick its body shows, so a capital is drawn by its body or its row, never both and
## never neither. Visual only.

const NODE_NAME: String = "FarHulls"
## Floats per instance (`tier_draw::STRIDE`): a 3x4 transform and what its shader reads as custom data.
const STRIDE: int = 16
## The batches a far mesh fades in through (`tier_draw::FADE_STEPS`), right after its own.
const FADE_STEPS: int = 6
const MARK_SHADER: Shader = preload("res://assets/shaders/far_mark.gdshader")

## The last frame's ships drawn as hulls, and its time, us (a readout, wall clock).
var shown: int = 0
var last_refresh_us: int = 0

var _looks: Array[FarHullLook] = []
# Each look's class, by its mesh's id or its capital type and how much of its light shows.
var _by_look: Dictionary[Array, int] = {}
# Capitals whose look is still to be built, one of a type, and the types that were ever here.
var _expected: Array[CapitalShip] = []
var _known: Dictionary[StringName, bool] = {}
var _batches: Array[FarHullBatch] = []
var _by_key: Dictionary[Array, int] = {}
# Each mark material's batch and, for a letter, its cell of the atlas, by the material and how much of its light shows.
var _marks: Dictionary[Array, Array] = {}
var _mark_quad: QuadMesh = null
# The batches that drew in the last refresh.
var _drawn: PackedInt32Array = []
# How the far meshes are used, where ships go into the tier, m, and the core, as the looks were last handed over.
var _mode: FarMeshRange.Mode = FarMeshRange.Mode.AUTO
var _level: int = FarMeshRange.LAST_LEVEL
var _edge_m: float = 0.0
var _core: Object = null


## The world's far hulls, or null before any capital went into the tier.
static func of(world: Node) -> FarHulls:
	if world == null or not is_instance_valid(world):
		return null
	return world.get_node_or_null(NodePath(NODE_NAME)) as FarHulls


## The world's far hulls, made on first use.
static func attach(world: Node) -> FarHulls:
	var found: FarHulls = of(world)
	if found != null or world == null or not is_instance_valid(world):
		return found
	var made := FarHulls.new()
	world.add_child(made)
	return made


func _init() -> void:
	name = NODE_NAME
	process_priority = ScaledSpace.LATE_PRIORITY  # after whatever moves the camera, and `FarSwaps`


func _ready() -> void:
	var world := get_parent() as WorldFrame
	if world != null and not world.rebased.is_connected(_on_rebased):
		world.rebased.connect(_on_rebased)


func _process(_delta: float) -> void:
	if not _expected.is_empty():
		_prepare(_expected.pop_back())
	refresh()


## Has what ships of `ship`'s type look like far away built in a frame to come.
func expect(ship: CapitalShip) -> void:
	if not _known.has(ship.type_id):
		_known[ship.type_id] = true
		_expected.append(ship)


## Builds every look that is still to be built.
func prepare_all() -> void:
	while not _expected.is_empty():
		_prepare(_expected.pop_back())


# Builds `ship`'s look and the nodes that will draw it, hidden: the engine then compiles what they need ahead of their first ship.
func _prepare(ship: Variant) -> void:
	if not is_instance_valid(ship):
		return
	var cap := ship as CapitalShip
	var index: int = class_of_capital(cap, false)
	if index < 0:
		_known.erase(cap.type_id)  # its hull is not made yet: the next one of its type
		return
	for batch: int in _looks[index].batches:
		_node_of(batch)
	for mark: HullMarkNode in cap.marks():
		_node_of(_mark_batch(mark.paint, _looks[index].glow)[0])


## The class drawing `mesh` alone, made on first ask; -1 for no mesh. `dark_with`: the ship's thrusters when its lights are off.
func class_of(mesh: Mesh, dark_with: ThrusterLayout = null) -> int:
	if mesh == null:
		return -1
	var key: Array = [mesh.get_instance_id(), dark_with != null]
	return _by_look[key] if _by_look.has(key) else _add_look(key, FarHullLook.of_mesh(mesh, self, dark_with))


## The class drawing `ship` as its body looks far away: its hull, and the far mesh that takes over from it, if it has one, its
## outside lights off when its switch is; -1 before its hull is generated.
func class_of_ship(ship: Ship) -> int:
	var hull: Mesh = ship.hull_mesh()
	var lod: Dictionary = ship.far_lod()
	var dark_with: ThrusterLayout = null if ship.running_lights else ship.get_layout()
	if hull == null or lod.is_empty():
		return class_of(hull, dark_with)
	var key: Array = [hull.get_instance_id(), ship.tier_mesh().get_instance_id(), dark_with != null]
	return _by_look[key] if _by_look.has(key) else _add_look(key, FarHullLook.of_ship(hull, ship.tier_mesh(), lod, self, dark_with))


## The class drawing capital `cap` as its body looks far away: its every light out when `dark` (a hulk), its outside ones when its
## switch is off; -1 for one with no mesh.
func class_of_capital(cap: CapitalBody, dark: bool) -> int:
	var ship := cap as CapitalShip
	if ship == null:
		return class_of(cap.drawn_mesh())
	var glow: FarHullBatch.Glow = FarHullBatch.Glow.DEAD if dark else FarHullBatch.Glow.LIT if ship.lights.on else FarHullBatch.Glow.LIGHTS_OUT
	var key: Array = [ship.type_id, glow]
	if _by_look.has(key):
		return _by_look[key]
	var look: FarHullLook = FarHullLook.of_capital(ship, glow, self)
	return _add_look(key, look) if look != null else -1


## Has `core`'s row of capital `cap` drawn as its body looks far away, its lights out when `dark`: at its demotion, and whenever that
## changes out there.
func take_capital(core: Object, cap: CapitalBody, dark: bool) -> void:
	dress_row(core, cap.get_instance_id(), cap, dark)


## Has `core`'s row of body `body_id` drawn as `cap` looks.
func dress_row(core: Object, body_id: int, cap: CapitalBody, dark: bool) -> void:
	var index: int = class_of_capital(cap, dark)
	core.tier_set_proxy(body_id, index, FarDots.DEFAULT_PAINT)
	var ship := cap as CapitalShip
	if ship == null or index < 0:
		return
	var held: Array[Transform3D] = []
	for k: int in _looks[index].guns:
		held.append_array(ship.gun_pairs[k].picture_poses())
	var marks := PackedInt32Array()
	var poses: Array[Transform3D] = []
	var customs := PackedColorArray()
	for mark: HullMarkNode in ship.marks():
		if not mark.visible:
			continue
		var batch: Array = _mark_batch(mark.paint, _looks[index].glow)
		var size: Vector2 = (mark.mesh as QuadMesh).size
		var pose: Transform3D = mark.transform * Transform3D(Basis.from_scale(Vector3(size.x, size.y, 1.0)), Vector3.ZERO)
		var on := mark.get_parent() as Node3D
		while on != ship and on != null:
			pose = on.transform * pose
			on = on.get_parent() as Node3D
		marks.append(batch[0])
		marks.append(_looks[index].hull_swap)
		poses.append(pose)
		customs.append(batch[1])
	core.tier_set_own(body_id, ship.skin_variant, held, marks, poses, customs)


## The batch `like` is, made on first ask, and with `fades` the batches its mesh fades in through right after it.
func batch_of(like: FarHullBatch, fades: bool = false) -> int:
	var key: Array = like.key() + [fades]
	if _by_key.has(key):
		return _by_key[key]
	_by_key[key] = _batches.size()
	_batches.append(like)
	if fades:
		for step: int in FADE_STEPS:
			_batches.append(like.faded((step + 0.5) / FADE_STEPS))
	return _by_key[key]


# The batch of the unit quads painted with `material`, and what their instances hold: the letters of one atlas and color share a batch,
# each naming its own cell; those in a lamp's light share one with the letters in the same light.
func _mark_batch(material: Material, glow: FarHullBatch.Glow) -> Array:
	if _marks.has([material, glow]):
		return _marks[[material, glow]]
	if _mark_quad == null:
		_mark_quad = QuadMesh.new()
	var paint: Material = material
	var cell := Color(0.0, 0.0, 0.0, 0.0)
	var letter := material as StandardMaterial3D
	if letter != null and letter.albedo_texture != null and letter.uv1_scale != Vector3.ONE and not letter.emission_enabled:
		cell = Color(letter.uv1_offset.x, letter.uv1_offset.y, letter.uv1_scale.x, letter.uv1_scale.y)
		var alphabet: Array = [letter.albedo_texture, letter.albedo_color]
		if not _marks.has(alphabet):
			var shared := ShaderMaterial.new()
			shared.shader = MARK_SHADER
			shared.set_shader_parameter(&"atlas", letter.albedo_texture)
			shared.set_shader_parameter(&"paint", letter.albedo_color)
			_marks[alphabet] = [shared]
		paint = _marks[alphabet][0]
	var lit := material as ShaderMaterial
	if lit != null and lit.shader == HullMarkNode.LETTER_SHADER:
		var at: Vector4 = lit.get_shader_parameter(&"cell")
		cell = Color(at.x, at.y, at.z, at.w)
		var alphabet: Array = _alphabet(lit)
		if not _marks.has(alphabet):
			var shared := lit.duplicate() as ShaderMaterial
			shared.set_shader_parameter(&"cell", Vector4.ZERO)
			_marks[alphabet] = [shared]
		paint = _marks[alphabet][0]
	_marks[[material, glow]] = [batch_of(FarHullBatch.of_material(_mark_quad, paint, glow)), cell]
	return _marks[[material, glow]]


# What the letters of one mark in a lamp's light share: everything but each one's cell.
static func _alphabet(letter: ShaderMaterial) -> Array:
	var out: Array = [letter.render_priority]
	for uniform: Dictionary in letter.shader.get_shader_uniform_list():
		if uniform["name"] != "cell":
			out.append(letter.get_shader_parameter(uniform["name"]))
	return out


func _add_look(key: Array, look: FarHullLook) -> int:
	_looks.append(look)
	_by_look[key] = _looks.size() - 1
	if _core != null:
		look.hand_to(_core, _looks.size() - 1, _edge_m)
	return _looks.size() - 1


## Classes made so far.
func class_count() -> int:
	return _looks.size()


## The mesh class `index` draws, for a class of one mesh.
func class_mesh(index: int) -> Mesh:
	return _batches[_looks[index].first_batch].mesh


## The node drawing class `index`, for a class of one mesh; null while it never drew any.
func class_node(index: int) -> MultiMeshInstance3D:
	return _batches[_looks[index].first_batch].node


## Instances class `index` drew in the last refresh, for a class of one mesh.
func instance_count(index: int) -> int:
	return instances_in(_looks[index].first_batch).size()


## Instance `k` of class `index` as drawn, in this node's frame, for a class of one mesh.
func instance_transform(index: int, k: int) -> Transform3D:
	return instances_in(_looks[index].first_batch)[k]


## The batches drawing `mesh` now, of any material and opacity.
func batches_of(mesh: Mesh) -> PackedInt32Array:
	var out: PackedInt32Array = []
	for index: int in _drawn:
		if _batches[index].mesh == mesh:
			out.append(index)
	return out


## Every batch that drew something in the last refresh: a draw call each.
func batches_drawn() -> PackedInt32Array:
	return _drawn


func batch(index: int) -> FarHullBatch:
	return _batches[index]


## Batch `index`'s instances as last drawn, `STRIDE` floats each.
func buffer_of(index: int) -> PackedFloat32Array:
	return _core.tier_batch(index) if _drawn.has(index) else PackedFloat32Array()


## Where batch `index`'s instances are drawn, in this node's frame.
func instances_in(index: int) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var buffer: PackedFloat32Array = buffer_of(index)
	for k: int in buffer.size() / STRIDE:
		out.append(_pose_in(buffer, k))
	return out


## The box batch `index` is culled by, round all its instances.
func box_of(index: int) -> AABB:
	return _core.tier_batch_box(index)


## Where every instance of `mesh` is drawn, in this node's frame.
func poses_of(mesh: Mesh) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for index: int in batches_of(mesh):
		out.append_array(instances_in(index))
	return out


static func _pose_in(b: PackedFloat32Array, k: int) -> Transform3D:
	var o: int = k * STRIDE
	return Transform3D(Vector3(b[o], b[o + 4], b[o + 8]), Vector3(b[o + 1], b[o + 5], b[o + 9]), Vector3(b[o + 2], b[o + 6], b[o + 10]),
			Vector3(b[o + 3], b[o + 7], b[o + 11]))


## Draws every batch from the tier rows. `_process` calls it each frame; public for the tests.
func refresh() -> void:
	var started: int = Time.get_ticks_usec()  # a readout, never gameplay time
	var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
	var core: Object = sim.core if sim != null else null
	shown = 0
	var filled: PackedInt32Array = []
	if core != null:
		_hand_over(core)
		if int(core.tier_count()) > 0:
			FarDots.view_rows(self, core)
			filled = core.tier_draw(-position, _zoom(), FarSwaps.scale)
			shown = filled[0]
			filled.remove_at(0)
	if filled != _drawn:
		_show(filled)
	if not filled.is_empty():
		core.tier_upload()
	last_refresh_us = Time.get_ticks_usec() - started


# Shows the batches `filled`, making the node of one that never drew, and hides the others.
func _show(filled: PackedInt32Array) -> void:
	for index: int in _drawn:
		if not filled.has(index):
			_batches[index].node.visible = false
	for index: int in filled:
		_node_of(index).visible = true
	_drawn = filled


# The node that draws batch `index`, made hidden on first ask.
func _node_of(index: int) -> MultiMeshInstance3D:
	var batch: FarHullBatch = _batches[index]
	if batch.node == null:
		add_child(batch.make_node())
		if _core != null:
			_core.tier_set_batch(index, batch.node.multimesh.get_rid())
	return batch.node


# The looks and nodes again when what they hang on changed: the console's far mesh mode, the tier's edge, or the core itself.
func _hand_over(core: Object) -> void:
	if core == _core and _mode == FarMeshRange.mode and _level == FarMeshRange.level and _edge_m == TierDirector.edge_m():
		return
	if core != _core:
		_core = core
		for index: int in _batches.size():
			if _batches[index].node != null:
				core.tier_set_batch(index, _batches[index].node.multimesh.get_rid())
	_mode = FarMeshRange.mode
	_level = FarMeshRange.level
	_edge_m = TierDirector.edge_m()
	for index: int in _looks.size():
		_looks[index].hand_to(core, index, _edge_m)


# How much the camera enlarges: its projection's height scale.
func _zoom() -> float:
	var camera: Camera3D = get_viewport().get_camera_3d()
	return camera.get_camera_projection().y.y if camera != null else 1.0


# The rebase moved the rows: drawn from where they are now, at once.
func _on_rebased(_offset: Vector3) -> void:
	refresh()
