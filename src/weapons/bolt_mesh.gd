class_name BoltMesh
extends Node3D
## Draws the core's owned bolts (M4-T35, architecture §17.13): one `MultiMeshInstance3D` per look (a weapon's capsule
## length, radius and material, `Projectile.bolt_mesh`), its buffer filled once a frame from the core (`bolt_transforms`:
## every live owned bolt of that look, drawn between its last two ticks as an interpolated node would be, enlarged by
## `Projectile.visual_scale` up to `MAX_ENLARGED_LENGTH_M`, its tail no longer than it has flown). An internal child of
## `SimCore`, so it comes and goes with the core. Positions are World
## local as the rows hold them, so a rebase moves the rows and the next frame draws them there; the node itself stays at
## the identity and is not shiftable. The frame's passes (`FramePasses`, M4-T36) call `update` once a frame. Each bolt keeps
## its instance slot for life (a freed slot is drawn empty until a new bolt takes it), so instance k follows one bolt tick to
## tick, as T38's motion vectors need.
##
## Under TAA (`set_motion_vectors`, M4-T38) every bolt material draws opaque, so a bolt writes its own motion vector instead
## of the sky's behind it (an additive bolt keeps about 3 % of its light under TAA, an opaque one most of it), and a bolt new
## to its slot is drawn collapsed for its first frame (`BoltSlotQuarantine`), so no slot's last frame belongs to another bolt.
##
## A guided round's look (`WeaponSpec.has_plume`) has a mesh of its own, a body and its rocket's plume (`MissileShape`), drawn the same way. Its body
## stays at its true size in every view: what shows it from afar is the plume.
##
## Looks are registered once per weapon spec (`look_for`), shared by the cannon kernel and the capitals' guns; a bolt a node
## draws (a beam, a missile) has `SimCore.LOOK_NONE`.

## The longest the chase view's enlargement draws a bolt (M7-T51): a heavy cannon's 40 m pulse stays true size instead of a
## 180 m bar wider than its muzzle that runs on through its target.
const MAX_ENLARGED_LENGTH_M: float = 40.0

## The looks seen so far: `[length_m, radius_m, material, plasma, spray reach, a guided round's mesh or null, its reach behind its middle]` by index.
static var _looks: Array[Array] = []
static var _look_index: Dictionary = {}
## Bolts write motion vectors (opaque materials, quarantined slots): on under TAA.
static var _motion_vectors: bool = false
## The bolt materials' own transparency and blend, kept while they are made opaque: `[transparency, blend_mode]` by material.
static var _additive_looks: Dictionary = {}
## Bolts drawn collapsed in the last frame because they were new to their slot (a readout, `aa.bolts_collapsed`).
static var collapsed_last_frame: int = 0
# Bolt materials already warned about (not a BaseMaterial3D, so not switched).
static var _warned: Dictionary = {}

## Instances drawn in the last frame, over every look (a readout).
var instances_drawn: int = 0

var _sim: SimCore = null
var _instances: Array[MultiMeshInstance3D] = []
var _capacity: PackedInt32Array = PackedInt32Array()
var _child_basis: Basis = Basis.IDENTITY
var _child_known: bool = false
var _quarantine: BoltSlotQuarantine = null
var _drawn: Dictionary[int, PackedFloat32Array] = {}


func _init(p_sim: SimCore = null) -> void:
	name = "BoltMesh"
	_sim = p_sim


## How much larger bolts of `look` are drawn for an enlargement of `enlarge`: small bolts by all of it, none past
## `MAX_ENLARGED_LENGTH_M`, and never below true size.
static func drawn_scale(look: int, enlarge: float) -> float:
	if look < 0 or look >= _looks.size():
		return enlarge
	if has_plume(look):
		return 1.0
	return minf(enlarge, maxf(1.0, MAX_ENLARGED_LENGTH_M / maxf(float(_looks[look][0]), 1e-3)))


## How far bolts of `look` reach behind their place at true size; the core draws a bolt shortened until it has flown that far
## (M7-T52), so its tail never starts behind its muzzle.
static func tail_m(look: int) -> float:
	if look < 0 or look >= _looks.size():
		return 0.0
	if has_plume(look):
		return float(_looks[look][6])
	return BoltShape.tail_length(float(_looks[look][0]), float(_looks[look][1]))


## Whether `look` is a guided round's, with a body and a rocket plume.
static func has_plume(look: int) -> bool:
	return look >= 0 and look < _looks.size() and _looks[look][5] != null


## Whether bolts of `look` are plasma (`WeaponSpec.plasma`).
static func is_plasma(look: int) -> bool:
	return look >= 0 and look < _looks.size() and bool(_looks[look][3])


## How far bolts of `look` throw their bits off a hull, m (`WeaponSpec.spray_reach_m`; 0: by their damage).
static func spray_reach_m(look: int) -> float:
	return float(_looks[look][4]) if look >= 0 and look < _looks.size() else 0.0


## The look index for bolts of `weapon` (made on first sight), what the kernel stamps on each bolt row.
static func look_for(weapon: WeaponSpec) -> int:
	var material: Material = weapon.bolt_material if weapon.bolt_material != null else Projectile.DEFAULT_MATERIAL
	var key := "%s|%s|%d|%s|%s|%s|%s|%s" % [weapon.bolt_length_m, weapon.bolt_radius_m, material.get_instance_id(), weapon.plasma, weapon.spray_reach_m,
			weapon.plume_color, weapon.plume_m, weapon.trail_m]
	var found: Variant = _look_index.get(key)
	if found != null:
		return found
	var index: int = _looks.size()
	if index >= SimCore.LOOK_NONE:
		return SimCore.LOOK_NONE  # more looks than a byte holds: drawn by nothing
	_looks.append([weapon.bolt_length_m, weapon.bolt_radius_m, material, weapon.plasma, weapon.spray_reach_m,
			MissileShape.mesh(weapon) if weapon.has_plume() else null, MissileShape.reach_m(weapon)])
	_look_index[key] = index
	if _motion_vectors:
		_make_opaque(material)
	return index


## Whether bolts write motion vectors now.
static func motion_vectors() -> bool:
	return _motion_vectors


## Bolts write their motion vectors (`on`, for TAA) or draw as they were approved, additive. Covers every bolt material:
## the default, each registered look's and the node bolts' (`Projectile.bolt_materials`).
static func set_motion_vectors(on: bool) -> void:
	_motion_vectors = on
	var materials: Array[Material] = Projectile.bolt_materials()
	for look: Array in _looks:
		if not materials.has(look[2]):
			materials.append(look[2])
	for material: Material in materials:
		if on:
			_make_opaque(material)
		else:
			_restore(material)


static func _make_opaque(material: Material) -> void:
	var base := material as BaseMaterial3D
	if base == null:
		if material != null and not _warned.has(material):
			_warned[material] = true
			push_warning("BoltMesh: bolt material %s is not a BaseMaterial3D, so it stays as it is under TAA" % material.resource_path)
		return
	if _additive_looks.has(base):
		return
	_additive_looks[base] = [base.transparency, base.blend_mode]
	base.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	base.blend_mode = BaseMaterial3D.BLEND_MODE_MIX


static func _restore(material: Material) -> void:
	var base := material as BaseMaterial3D
	if base == null or not _additive_looks.has(base):
		return
	var kept: Array = _additive_looks[base]
	base.transparency = kept[0]
	base.blend_mode = kept[1]
	_additive_looks.erase(base)


func _enter_tree() -> void:
	var passes: FramePasses = FramePasses.of(self)
	if passes != null:
		passes.add_bolt_mesh(self)
	if _sim != null and _sim.world != null and not _sim.world.rebased.is_connected(note_rebase):
		_sim.world.rebased.connect(note_rebase)


func _exit_tree() -> void:
	var passes: FramePasses = FramePasses.current()
	if passes != null:
		passes.remove_bolt_mesh(self)
	if _sim != null and is_instance_valid(_sim.world) and _sim.world.rebased.is_connected(note_rebase):
		_sim.world.rebased.disconnect(note_rebase)


## Fills the multimeshes for this frame (the frame's bolt pass, `FramePasses.update_bolts`; M4-T36's rule: no `_process`).
func update() -> void:
	var rows_on: bool = _sim != null and _sim.core != null and _sim.bolt_rows_on()
	update_from(_sim.core if rows_on else null, rows_on)


## Fills the multimeshes from `source` (the core, or a stand-in in tests: `bolt_instances` and `bolt_transforms`), drawing
## nothing while `rows_on` is false.
func update_from(source: Object, rows_on: bool) -> void:
	instances_drawn = 0
	if not _motion_vectors:
		_quarantine = null
	if source == null or not rows_on:
		_hide_all()
		_quarantine = null  # the rows come back with no last frame to pair with
		collapsed_last_frame = 0
		return
	var fraction: float = Engine.get_physics_interpolation_fraction()
	var collapsed: int = 0
	for look: int in _looks.size():
		var count: int = int(source.bolt_instances(look))
		if count == 0:
			if look < _instances.size():
				_instances[look].multimesh.visible_instance_count = 0
			if _motion_vectors:
				_quarantined().forget(look)  # drawn empty: every slot starts afresh
			continue
		var grown: bool = look >= _capacity.size() or _capacity[look] < count
		var instance: MultiMeshInstance3D = _instance(look, count)
		if grown and _motion_vectors:
			_quarantined().forget(look)  # a new buffer has no last frame to pair with
		var buffer: PackedFloat32Array = source.bolt_transforms(look, fraction, drawn_scale(look, Projectile.visual_scale), _child(),
				_capacity[look], tail_m(look))
		if _motion_vectors:
			buffer = _quarantined().filter_guided(look, buffer, source.bolt_occupants(look)) if has_plume(look) \
					else _quarantined().filter(look, buffer)
			collapsed += _quarantine.collapsed
		MultiMeshUpload.set_buffer(instance.multimesh, buffer)
		instance.multimesh.visible_instance_count = count
		_drawn[look] = buffer
		instances_drawn += count
	collapsed_last_frame = collapsed


## The buffer `look` was last drawn with (a test seam; empty before its first draw).
func drawn_buffer(look: int) -> PackedFloat32Array:
	return _drawn.get(look, PackedFloat32Array())


## The bolts' flight direction in an instance's own frame (the node's -Z under the capsule's basis).
func flight_axis() -> Vector3:
	return _child().inverse() * Vector3(0, 0, -1)


## The world shifted: the renderer's last frame of every slot is from before the shift, so every bolt starts afresh.
func note_rebase(_offset: Vector3 = Vector3.ZERO) -> void:
	if _quarantine != null:
		_quarantine.reset()


## The shader warm-up (M9-T22) finds every look's multimesh made: otherwise it is made at the look's first shot.
func prepare_warmup() -> void:
	for look: int in _looks.size():
		_instance(look, 1)
		_instances[look].multimesh.visible_instance_count = 0


# The multimesh of `look`, made on first need and grown to hold `count` instances.
func _instance(look: int, count: int) -> MultiMeshInstance3D:
	while _instances.size() <= look:
		var spec: Array = _looks[_instances.size()]
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.mesh = spec[5] if spec[5] != null else Projectile.bolt_mesh(spec[0], spec[1], spec[2])
		# Never culled by a stale bound: the bolts are everywhere the battle is.
		mesh.custom_aabb = AABB(Vector3.ONE * -1.0e6, Vector3.ONE * 2.0e6)
		var instance := MultiMeshInstance3D.new()
		instance.name = "Look%d" % _instances.size()
		instance.multimesh = mesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(instance, false, Node.INTERNAL_MODE_BACK)
		_instances.append(instance)
		_capacity.append(0)
	var instance: MultiMeshInstance3D = _instances[look]
	if _capacity[look] < count:
		var capacity: int = maxi(64, _capacity[look])
		while capacity < count:
			capacity *= 2
		instance.multimesh.instance_count = capacity
		_capacity[look] = capacity
	return instance


# The slot check for the frames bolts write motion vectors; forgotten while they do not, so a later switch starts afresh.
func _quarantined() -> BoltSlotQuarantine:
	if _quarantine == null:
		_quarantine = BoltSlotQuarantine.new(flight_axis())
	return _quarantine


func _hide_all() -> void:
	for instance: MultiMeshInstance3D in _instances:
		instance.multimesh.visible_instance_count = 0


# The bolt capsule's basis under its node in `projectile.tscn` (the capsule's axis turned down the node's -Z), read once.
func _child() -> Basis:
	if not _child_known:
		_child_known = true
		var sample := PulseCannon.PROJECTILE_SCENE.instantiate() as Node3D
		var bolt := sample.get_node_or_null(^"Bolt") as Node3D
		if bolt != null:
			_child_basis = bolt.transform.basis
		sample.free()
	return _child_basis
