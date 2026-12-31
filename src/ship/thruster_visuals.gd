class_name ThrusterVisuals
extends MultiMeshInstance3D
## Thruster exhaust plumes (architecture §7.1): one per pod main nozzle, per pod retro nozzle and per cosmetic RCS
## nozzle. A plume sits at the nozzle's hardpoint position with its local +Y axis along the nozzle's `exhaust` direction, so
## it comes out of the nozzle and points the way the gas goes whatever the camera does. It has two parts:
##
## - the cone: open, unshaded, additive, its base at the nozzle position, extending along `exhaust`, fading to nothing at the
##   far end (vertex alpha). Its length and radius scale with the level.
## - the core: a small soft disc at the nozzle exit, perpendicular to the exhaust, the hot spot you see when looking straight
##   into the nozzle.
##
## Two ways to draw them, chosen before `setup` by `instanced`:
##
## - Nodes (the player's ship): a `Node3D` per plume with a `Cone` and a `Core` mesh instance; the plume's level is each mesh's
##   `transparency`. This node's own multimesh stays empty.
## - Instanced (AI ships, M4-T11, §17.10): this node is one multimesh with an instance per plume, cone and core baked into one
##   surface with one material; the level is the instance colour's alpha. One draw call for every plume of the ship, no node.
##
## The plumes are transparent meshes, so they draw after the opaque hulls and are hidden behind the hull by its depth (§7.2).
##
## Wiring: a child of the ship body, so node-local is ship-local; then `visuals.setup(layout, ship.get_flight_output)`, a Callable
## returning the latest FlightOutput, or null.
##
## Each frame (`frame_update`, from the `FramePasses` plumes pass, M4-T36) the levels come from the output through
## `ThrusterGlowLevels` (pod nozzles from the post-trim `main_levels` / `retro_levels`, RCS nozzles from the strongest of their
## tags), are smoothed with a first-order lag of `smoothing_s` (80 ms), and drive each plume's length and radius (proportional
## to level) and alpha.
## A plume below `hide_below` is hidden. With no output (null) every plume fades out. While the node is hidden (a parked
## ship, a far ship drawn as a dot) the instanced plumes leave the pass and their lights go dark. Once every level has reached
## its target within `SETTLE_LEVEL` the levels are set to the targets and the plumes are left alone until the output changes:
## a ship holding one command converges in about half a second and then costs one comparison a frame (M4-T36).
##
## `glow_color` (the ship's `engine_glow_color`) tints the plumes: the shared materials carry the Starfury's blue-white,
## and any other colour gets its own copies of the materials (set it before `setup`); instanced ships share one per colour.
##
## Plume sizes (M10-T108): `main_*_m` and `retro_*_m` are the Starfury's plumes, drawn from its nozzles (`REFERENCE_*_NOZZLE_M`);
## a pod nozzle with a bigger `radius` in the hardpoints draws a plume that much bigger, radius and length alike, so a big
## hull's plume clears its own bell. A smaller nozzle keeps the Starfury's plume, but a braking jet is never wider than its nozzle. An RCS
## port with no `radius` of its own grows with the hull's biggest main nozzle, so a freighter's attitude jets show at its size.
##
## A ship whose hardpoints describe its openings (`mouths[]`) draws its main plumes there, in their shape (`MouthPlumes`); its nozzles keep
## their places here, their levels and their lights.
##
## Lights: each main pod nozzle also owns a `LightEmitter` (`NozzleLights`); `own_ship` (the player's) gives them the picker's
## top priority. The shared meshes and materials are `PlumeMeshes`.
##
## Ports with more to them: an RCS port that names a `radius` draws a plume that size; one tagged `retro` draws its pod's braking thrust, and
## that pod's own retro nozzle then draws none; a vectored port (`swing` limits) turns its plume against the side thrust asked of it.
##
## The plumes ride with the interpolated hull (children of the ship, or this node's instances); only their scale, their alpha and
## whether their meshes show change per frame, so a plume is at its nozzle from its first frame. How it looks is (H).

const PLUME_MATERIAL: Material = PlumeMeshes.PLUME_MATERIAL
const CORE_MATERIAL: Material = PlumeMeshes.CORE_MATERIAL
## The colour baked into the shared plume and core materials.
const DEFAULT_GLOW_COLOR: Color = Color(0.7, 0.9, 1.8, 1.0)
const POD_PREFIX: String = "Plume_"
const RCS_PREFIX: String = "PlumeRcs_"
const CONE_NAME: String = "Cone"
const CORE_NAME: String = "Core"

## Radius at the far end of the cone as a fraction of the radius at the nozzle.
const CONE_TIP_RADIUS: float = PlumeMeshes.CONE_TIP_RADIUS
## The core disc sits this far out of the nozzle along the exhaust, so it never z-fights the nozzle's own surface.
const CORE_OFFSET_M: float = 0.05
## Diameter of the core disc as a multiple of the plume radius.
const CORE_DIAMETER_PER_RADIUS: float = PlumeMeshes.CORE_DIAMETER_PER_RADIUS
## The plume radius at level 0 as a fraction of the radius at level 1 (plumes widen a little as they brighten).
const MIN_RADIUS_FRACTION: float = 0.6
## Floats per instance in the multimesh buffer: a 3x4 transform and a colour.
const STRIDE: int = 16
const BY_MOUTHS: int = 2
## A plume this close to its target level counts as there (M4-T36): about a thousandth of a millimetre on a main plume.
const SETTLE_LEVEL: float = 1e-4
## The Starfury's nozzle radii, m (its hardpoints): the plume sizes below are drawn from these.
const REFERENCE_MAIN_NOZZLE_M: float = 0.43
const REFERENCE_RETRO_NOZZLE_M: float = 0.19
## The Starfury's main plume radius, the measure a plume's light is scaled by.
const REFERENCE_MAIN_RADIUS_M: float = 0.4

## Full-level length of the cone, m, per kind of nozzle.
@export var main_length_m: float = 2.6
@export var retro_length_m: float = 1.5
@export var rcs_length_m: float = 0.6
## Full-level radius of the cone at a Starfury-sized nozzle, m.
@export var main_radius_m: float = REFERENCE_MAIN_RADIUS_M
@export var retro_radius_m: float = 0.2
@export var rcs_radius_m: float = 0.06
## HDR colour of the plumes; differs from the default only for ships with another engine colour.
@export var glow_color: Color = DEFAULT_GLOW_COLOR
## HDR color of the braking jets where it is not `glow_color` (`ShipSpec.retro_glow_color`); no alpha: the same. Set before `setup`.
@export var retro_glow_color: Color = Color(0.0, 0.0, 0.0, 0.0)
## The player's own ship: its nozzle lights outrank every other emitter, so they stay picked while it fires.
@export var own_ship: bool = false
## Time constant of the level smoothing, s.
@export var smoothing_s: float = 0.08
## Plumes with a smoothed level under this are hidden.
@export var hide_below: float = 0.01
## Whether the main nozzles draw a plume (`ShipSpec.main_plumes`). Without one their light and the hull's own glow stay. Set before `setup`.
@export var main_plumes: bool = true
## Nothing of the drive is seen (`ShipSpec.dark_drive`): no plume at any nozzle or port, and no nozzle light. The levels still follow the
## thrust, for whoever reads them. Set before `setup`.
@export var dark: bool = false
## The light of the drive painted on the hull, with or without plumes: drawn at the main nozzles' levels. Null for a hull without one.
var drive_light: DriveLight = null
## The share of its full light that drive keeps while the ship coasts (`ShipSpec.engine_idle_glow`).
var drive_rest: float = 0.0
# The main nozzles by their plumes' places, in the order the drive's light has its engines.
var _drive_nozzles := PackedInt32Array()
## A plume's direction this close to its target counts as there, rad.
const SETTLE_SWING_RAD: float = 1e-3
## Below this much side thrust a vectored plume keeps the direction it had.
const SWING_HOLD_LEVEL: float = 0.02

## Draw every plume as an instance of this node's multimesh instead of nodes (M4-T11, AI ships). Set before `setup`.
@export var instanced: bool = false

var _layout: ThrusterLayout = null
var _output_source: Callable = Callable()
var _tints := PlumeTints.new()
var _plumes: Array[Node3D] = []
var _cones: Array[MeshInstance3D] = []
var _cores: Array[MeshInstance3D] = []
var _lengths: PackedFloat64Array = PackedFloat64Array()
var _radii: PackedFloat64Array = PackedFloat64Array()
var _levels: PackedFloat64Array = PackedFloat64Array()
# One entry per plume: 0 for a nozzle that only lights (`main_plumes` off), `BY_MOUTHS` for one whose plume `_mouths` draws.
var _drawn: PackedByteArray = PackedByteArray()
var _mouths: Array[MouthPlumes] = []
# Vectored plumes: their index, the limits and neutral exhaust of each, and where each points now.
var _swing_plumes: PackedInt32Array = PackedInt32Array()
var _swing_limits: Array[PackedFloat64Array] = []
var _swing_exhausts: PackedVector3Array = PackedVector3Array()
var _swings: PackedVector2Array = PackedVector2Array()
# Instanced: each plume's pose at the nozzle (before its scale), and the buffer the multimesh draws.
var _bases: Array[Transform3D] = []
# Instanced: each plume's color over the shared material's.
var _colors := PackedColorArray()
# The glow about braking jets of their own color, or null.
var _halos: JetHalos = null
var _buffer: PackedFloat32Array = PackedFloat32Array()
# The nozzle lights, one entry per plume.
var _nozzle_lights: NozzleLights = NozzleLights.new()
# Every level is at its target and the output has not changed since (M4-T36): the plumes need no work.
var _settled: bool = false
var _last_main := PackedFloat64Array()
var _last_retro := PackedFloat64Array()
var _last_force: Vector3 = Vector3.ZERO
var _last_torque: Vector3 = Vector3.ZERO
var _last_had_output: bool = false


## The main nozzles glow at least this much whatever the thrust, so the player's ship is lit as it coasts out of a gate; 0 = off.
var main_glow_floor: float = 0.0:
	set(value):
		main_glow_floor = value
		_settled = false


## The plumes of `ship`, or null: under the player's ship's holder, on the body of any other.
static func of(ship: Node3D) -> ThrusterVisuals:
	var found: Node = ship.get_node_or_null(^"ThrusterVisuals")
	return (found if found != null else ship.get_node_or_null(^"Thrusters/ThrusterVisuals")) as ThrusterVisuals


func _init() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## One frame of the plumes: the `FramePasses` plumes pass calls it for every ship in play.
func frame_update(delta: float) -> void:
	if instanced and not is_visible_in_tree():
		_nozzle_lights.go_dark()
		return
	advance(delta)
	_nozzle_lights.enter(self, _levels)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE:
			_join_pass()
		NOTIFICATION_EXIT_TREE:
			_nozzle_lights.leave()  # a ship that leaves play stops processing, so its lights must go from the competition here
			var passes: FramePasses = FramePasses.of(self)
			if passes != null:
				passes.remove_plumes(self)
		NOTIFICATION_DISABLED:
			_nozzle_lights.leave()
		NOTIFICATION_VISIBILITY_CHANGED:
			# A hidden instanced ship (parked, or a far dot) leaves the pass with its lights dark, and joins it again when shown.
			if instanced and is_inside_tree():
				if is_visible_in_tree():
					_join_pass()
				else:
					_nozzle_lights.go_dark()
					var passes: FramePasses = FramePasses.of(self)
					if passes != null:
						passes.remove_plumes(self)


## The colors and sizes `spec` gives its plumes. Call once, before `setup`.
func take_spec(spec: ShipSpec) -> void:
	glow_color = spec.engine_glow_color
	main_plumes = spec.main_plumes
	dark = spec.dark_drive
	main_length_m *= spec.main_plume_scale
	main_radius_m *= spec.main_plume_scale
	retro_glow_color = spec.retro_glow_color
	retro_length_m *= spec.retro_plume_length_scale
	retro_radius_m *= spec.retro_plume_width_scale


## Called by Main with the ship's thruster layout and a Callable returning the latest `FlightOutput` (or null).
## Builds the plumes, replacing any from an earlier call. An unusable layout leaves the node empty with a warning.
func setup(layout: ThrusterLayout, output_source: Callable) -> void:
	_clear()
	_output_source = output_source
	_layout = layout
	_tints = PlumeTints.new(glow_color, retro_glow_color, instanced)
	if layout == null or not layout.valid:
		push_warning("ThrusterVisuals.setup: no usable thruster layout (%s)" % ("none" if layout == null else layout.error))
		_layout = null
		return
	# A hull with neither main plumes nor a single port moves without jets: it shows none when it brakes either.
	var jets: bool = main_plumes or not layout.rcs_nozzles.is_empty()
	var rcs_size: float = 1.0
	for i: int in layout.nozzle_count():
		var is_main: bool = ThrusterLayout.is_main_group(layout.nozzle_groups[i])
		if is_main:
			rcs_size = maxf(rcs_size, plume_scale(layout.nozzle_radii[i], REFERENCE_MAIN_NOZZLE_M))
		var size: float = plume_scale(layout.nozzle_radii[i], REFERENCE_MAIN_NOZZLE_M if is_main else REFERENCE_RETRO_NOZZLE_M)
		_add_plume(POD_PREFIX + layout.nozzle_names[i], layout.nozzle_positions[i], layout.nozzle_exhausts[i],
				(main_length_m if is_main else retro_length_m) * size, main_radius_m * size if is_main else retro_radius_m * plume_scale(layout.nozzle_radii[i], REFERENCE_RETRO_NOZZLE_M, 0.0),
				is_main, main_plumes if is_main else jets and not layout.retro_drawn_by_ports(layout.nozzle_pods[i]), not is_main)
	for entry: Dictionary in layout.rcs_nozzles:
		var radius: float = entry["radius"] if float(entry["radius"]) > 0.0 else rcs_radius_m * rcs_size
		if not (entry["swing"] as PackedFloat64Array).is_empty():
			_swing_plumes.append(_levels.size())
			_swing_limits.append(entry["swing"])
			_swing_exhausts.append(entry["exhaust"])
			_swings.append(Vector2.ZERO)
		_add_plume(RCS_PREFIX + str(entry["name"]), entry["position"], entry["exhaust"], rcs_length_m * radius / rcs_radius_m, radius)
	if main_plumes and not dark and not layout.mouths.is_empty():
		_mouths = MouthPlumes.on(self, layout, main_radius_m / REFERENCE_MAIN_NOZZLE_M, main_length_m, glow_color)
		for i: int in layout.nozzle_count():
			_drawn[i] = BY_MOUTHS if layout.drawn_by_mouths(i) else _drawn[i]
	if instanced:
		_build_multimesh()
	if retro_glow_color.a > 0.0:
		_halos = JetHalos.about(self, layout, _drawn, _radii, retro_glow_color)


## Has the drive's light painted on the hull (`nodes`: its mesh and its far mesh) follow the main nozzles, keeping `rest` of it while the
## ship coasts. Call it after `setup`; a hull that paints none is left as it is.
func light_drive(nodes: Array[MeshInstance3D], rest: float) -> void:
	_drive_nozzles.clear()
	drive_light = null
	if _layout == null:
		return
	var at := PackedVector3Array()
	for i: int in _layout.nozzle_count():
		if ThrusterLayout.is_main_group(_layout.nozzle_groups[i]):
			_drive_nozzles.append(i)
			at.append(_layout.nozzle_positions[i])
	drive_light = DriveLight.on(nodes, at, rest)
	drive_rest = rest
	_shine_drive()


func _shine_drive() -> void:
	if drive_light == null:
		return
	var now := PackedFloat64Array()
	for i: int in _drive_nozzles:
		now.append(lerpf(drive_rest, 1.0, _levels[i]))
	drive_light.show_levels(now)


## Number of plumes: every pod nozzle plus every RCS nozzle.
func glow_count() -> int:
	return _levels.size()


## The plume node at `index` (pod nozzles in `ThrusterLayout` order, then RCS nozzles in hardpoint order), or null when
## instanced. Its position is the nozzle position and its local +Y axis the exhaust direction; `Cone` and `Core` are its children,
## and they show and hide, not this node.
func glow(index: int) -> Node3D:
	return null if instanced else _plumes[index]


## The cone mesh node of the plume at `index` (null when instanced).
func cone(index: int) -> MeshInstance3D:
	return null if instanced else _cones[index]


## The core disc node of the plume at `index` (null when instanced).
func core(index: int) -> MeshInstance3D:
	return null if instanced else _cores[index]


## How much bigger than the Starfury's a pod nozzle of `nozzle_radius` draws its plume, against the Starfury's nozzle of
## `reference_radius`: never under `least` (a fighter's small nozzle keeps the Starfury's plume), and 1 for a nozzle without a radius.
static func plume_scale(nozzle_radius: float, reference_radius: float, least: float = 1.0) -> float:
	return maxf(nozzle_radius / reference_radius, least) if nozzle_radius > 0.0 else 1.0


## Full-level radius of the plume at `index` where it leaves the nozzle, m.
func plume_radius(index: int) -> float:
	return _radii[index]


## Full-level length of the plume at `index`, m.
func plume_length(index: int) -> float:
	return _lengths[index]


## Whether the plume at `index` is drawn now.
func glow_shown(index: int) -> bool:
	if _drawn[index] == 0:
		return false
	return _levels[index] >= hide_below if instanced or _drawn[index] == BY_MOUTHS else _cones[index].visible


## Smoothed level 0..1 of the plume at `index`; what its length, radius and alpha are drawn from.
func glow_level(index: int) -> float:
	return _levels[index]


## The material the plumes' cones are drawn with: the tinted copy, or the shared default.
func plume_material() -> Material:
	if instanced:
		return material_override
	return _tints.cone() if _tints.cone() != null else PLUME_MATERIAL


## Instanced: the pose (scale included) the plume at `index` was last drawn with, in this node's frame.
func instance_transform(index: int) -> Transform3D:
	var b: int = index * STRIDE
	return Transform3D(Vector3(_buffer[b], _buffer[b + 4], _buffer[b + 8]), Vector3(_buffer[b + 1], _buffer[b + 5], _buffer[b + 9]),
			Vector3(_buffer[b + 2], _buffer[b + 6], _buffer[b + 10]), Vector3(_buffer[b + 3], _buffer[b + 7], _buffer[b + 11]))


## Instanced: the colour the plume at `index` was last drawn with (its alpha is the level, 0 while hidden).
func instance_color(index: int) -> Color:
	var b: int = index * STRIDE + 12
	return Color(_buffer[b], _buffer[b + 1], _buffer[b + 2], _buffer[b + 3])


## The light of the plume at `index`, or null when that nozzle gives none (only main pod nozzles do).
func nozzle_light(index: int) -> LightEmitter:
	return _nozzle_lights.light(index)


## Number of nozzle lights.
func light_count() -> int:
	return _nozzle_lights.count()


## Reads the output and moves every plume `delta` seconds along its smoothing. `frame_update` calls it each frame; public
## so tests can step it with a chosen `delta`.
func advance(delta: float) -> void:
	if _layout == null:
		return
	var output: FlightOutput = _output_source.call() as FlightOutput if _output_source.is_valid() else null
	if _settled and _same_output(output):
		return  # every plume holds its target: nothing moves
	var targets: PackedFloat64Array = ThrusterGlowLevels.targets(_layout, output)
	if main_glow_floor > 0.0:
		for i: int in _layout.nozzle_count():
			if ThrusterLayout.is_main_group(_layout.nozzle_groups[i]):
				targets[i] = maxf(targets[i], main_glow_floor)
	var settled: bool = true
	for i: int in _levels.size():
		_levels[i] = ThrusterGlowLevels.smooth(_levels[i], targets[i], delta, smoothing_s)
		settled = settled and absf(_levels[i] - targets[i]) <= SETTLE_LEVEL
	if settled:
		_levels = targets  # there: the smoothing would only creep the last ten-thousandth
	settled = _swing(output, delta) and settled
	for i: int in _levels.size():
		_apply(i)
	_nozzle_lights.shine(_levels)
	_upload()
	_settled = settled
	if settled:
		_note_output(output)


## Where the vectored plume at `index` points now, in this node's frame; its fixed exhaust for any other plume.
func plume_direction(index: int) -> Vector3:
	return _bases[index].basis.y if instanced else _plumes[index].basis.y


# Turns every vectored plume toward the side thrust asked now; true once each is there.
func _swing(output: FlightOutput, delta: float) -> bool:
	var there: bool = true
	for k: int in _swing_plumes.size():
		var force: Vector3 = output.rcs_force_level if output != null else Vector3.ZERO
		if maxf(absf(force.x), absf(force.y)) < SWING_HOLD_LEVEL:
			continue
		var target: Vector2 = ThrusterGlowLevels.swing(force, _swing_limits[k])
		var now := Vector2(ThrusterGlowLevels.smooth(_swings[k].x, target.x, delta, smoothing_s),
				ThrusterGlowLevels.smooth(_swings[k].y, target.y, delta, smoothing_s))
		if now.distance_to(target) <= SETTLE_SWING_RAD:
			now = target
		else:
			there = false
		_swings[k] = now
		var basis: Basis = PlumeMeshes.plume_basis(ThrusterGlowLevels.swing_direction(_swing_exhausts[k], now))
		var index: int = _swing_plumes[k]
		if instanced:
			_bases[index].basis = basis
		else:
			_plumes[index].basis = basis
	return there


## Whether every plume holds its target and is left alone until the output changes.
func is_settled() -> bool:
	return _settled


## Puts every plume and nozzle light out at once: a ship back in play (a new pilot, a respawn) starts cold.
func reset() -> void:
	_settled = false
	for i: int in _levels.size():
		_levels[i] = 0.0
		_apply(i)
	_nozzle_lights.put_out()
	_upload()


## The plumes of the openings its hardpoints describe; none for a ship of round nozzles.
func mouth_plumes() -> Array[MouthPlumes]:
	return _mouths


func _add_plume(plume_name: String, at: Vector3, exhaust: Vector3, length: float, radius: float, lit: bool = false,
		drawn: bool = true, retro: bool = false) -> void:
	var light_scale: float = radius / REFERENCE_MAIN_RADIUS_M if lit else 0.0
	var anchor: Node3D = self
	var offset: Vector3 = at + exhaust.normalized() * EmitterCurves.nozzle_offset(light_scale)  # out along the exhaust
	if instanced:
		_bases.append(Transform3D(PlumeMeshes.plume_basis(exhaust), at))
		_colors.append(_tints.instance(retro))
	else:
		var plume := Node3D.new()
		plume.name = plume_name
		plume.transform = Transform3D(PlumeMeshes.plume_basis(exhaust), at)
		plume.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # posed each frame, not each tick

		var cone_node := MeshInstance3D.new()
		cone_node.name = CONE_NAME
		cone_node.mesh = PlumeMeshes.cone_mesh()
		cone_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cone_node.visible = false
		cone_node.material_override = _tints.cone(retro)
		plume.add_child(cone_node)

		var core_node := MeshInstance3D.new()
		core_node.name = CORE_NAME
		core_node.mesh = PlumeMeshes.core_mesh()
		core_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		core_node.visible = false
		core_node.material_override = _tints.core(retro)
		core_node.position = Vector3(0.0, CORE_OFFSET_M, 0.0)
		core_node.rotation = Vector3(-PI / 2.0, 0.0, 0.0)  # the quad faces +Z; turn it to face along the plume's +Y
		plume.add_child(core_node)

		add_child(plume)
		_plumes.append(plume)
		_cones.append(cone_node)
		_cores.append(core_node)
		anchor = plume
		offset = Vector3(0.0, EmitterCurves.nozzle_offset(light_scale), 0.0)  # +Y is along the exhaust
	_nozzle_lights.add(plume_name, anchor, offset, light_scale, lit and not dark, own_ship, glow_color)
	_lengths.append(length)
	_radii.append(radius)
	_levels.append(0.0)
	_drawn.append(1 if drawn and not dark else 0)


func _apply(index: int) -> void:
	var level: float = _levels[index]
	# Never exactly zero: a singular transform would trip the engine's matrix checks even while hidden.
	var shown: float = maxf(level, hide_below)
	var radius: float = _radii[index] * lerpf(MIN_RADIUS_FRACTION, 1.0, shown)
	if instanced:
		var basis: Basis = _bases[index].basis * Basis.from_scale(Vector3(radius, _lengths[index] * shown, radius))
		var origin: Vector3 = _bases[index].origin
		var b: int = index * STRIDE
		_buffer[b] = basis.x.x
		_buffer[b + 1] = basis.y.x
		_buffer[b + 2] = basis.z.x
		_buffer[b + 3] = origin.x
		_buffer[b + 4] = basis.x.y
		_buffer[b + 5] = basis.y.y
		_buffer[b + 6] = basis.z.y
		_buffer[b + 7] = origin.y
		_buffer[b + 8] = basis.x.z
		_buffer[b + 9] = basis.y.z
		_buffer[b + 10] = basis.z.z
		_buffer[b + 11] = origin.z
		_buffer[b + 12] = _colors[index].r
		_buffer[b + 13] = _colors[index].g
		_buffer[b + 14] = _colors[index].b
		_buffer[b + 15] = level if level >= hide_below and _drawn[index] == 1 else 0.0
		return
	# The meshes hide, never the node they hang from: the engine leaves a hidden branch at the pose it was last drawn with, and a
	# mesh that shows between two ticks would be drawn there for a frame, wherever the ship was then.
	var lit: bool = level >= hide_below and _drawn[index] == 1
	_cones[index].visible = lit
	_cores[index].visible = lit
	_cones[index].scale = Vector3(radius, _lengths[index] * shown, radius)
	_cones[index].transparency = 1.0 - level
	_cores[index].scale = Vector3.ONE * (radius * CORE_DIAMETER_PER_RADIUS)
	_cores[index].transparency = 1.0 - level


# Instanced: one multimesh, an instance per plume, all cold.
func _build_multimesh() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = PlumeMeshes.plume_mesh()
	mm.instance_count = _levels.size()
	mm.visible_instance_count = 0 if dark else -1
	multimesh = mm
	material_override = PlumeMeshes.instanced_material(glow_color)
	_buffer.resize(_levels.size() * STRIDE)
	for i: int in _levels.size():
		_apply(i)
	_upload()


func _upload() -> void:
	_shine_drive()
	if _halos != null:
		_halos.shine(_levels)
	for shaped: MouthPlumes in _mouths:
		shaped.shine(_levels, hide_below)
	if instanced and multimesh != null and multimesh.instance_count > 0:
		MultiMeshUpload.set_buffer(multimesh, _buffer)


# Joins the plumes pass (once); an instanced ship that is hidden joins when it shows.
func _join_pass() -> void:
	if instanced and not is_visible_in_tree():
		return
	var passes: FramePasses = FramePasses.of(self)
	if passes != null:
		passes.add_plumes(self)


# Whether `output` is what the plumes last smoothed toward (the fields the levels are read from).
func _same_output(output: FlightOutput) -> bool:
	if output == null:
		return not _last_had_output
	return _last_had_output and output.main_levels == _last_main and output.retro_levels == _last_retro \
			and output.rcs_force_level == _last_force and output.rcs_torque_level == _last_torque


func _note_output(output: FlightOutput) -> void:
	_last_had_output = output != null
	if output != null:
		_last_main = output.main_levels.duplicate()
		_last_retro = output.retro_levels.duplicate()
		_last_force = output.rcs_force_level
		_last_torque = output.rcs_torque_level


func _clear() -> void:
	_nozzle_lights.clear()
	_settled = false
	for node: Node3D in _plumes:
		if is_instance_valid(node):
			remove_child(node)
			node.free()  # out of the tree already, so freeing at once is safe and leaves no orphan
	_plumes.clear()
	_cones.clear()
	_cores.clear()
	_bases.clear()
	_colors.clear()
	if _halos != null:
		_halos.free()
		_halos = null
	for shaped: MouthPlumes in _mouths:
		shaped.free()
	_mouths.clear()
	_lengths.clear()
	_radii.clear()
	_drawn.clear()
	_swing_plumes.clear()
	_swing_limits.clear()
	_swing_exhausts.clear()
	_swings.clear()
	_levels.clear()
	multimesh = null
	material_override = null
	_buffer.clear()
