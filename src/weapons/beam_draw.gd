class_name BeamDraw
extends Node3D
## Draws every capital beam (M10-T12, D12.9): one multimesh per kind (pulsed, sustained), so all beams of a kind are one draw
## call however many fire. Each beam is two tubes along its line, a coloured glow and a whiter core (`beam.gdshader`), never
## thinner on screen than `MIN_PX`. A pulse lasts one tick in the game but is drawn for `PULSE_S`, fading. A child of `World` at
## its origin, its lines in World-local metres, moved with a rebase. Visual only: `CapitalBeams` hands it the lines each tick;
## `_process` writes the buffers.
##
## A line may ride (`Line.ride`): each frame its start is put back on the ship that fires it, as that ship is drawn, and its end on
## the body it struck, so that a beam never leaves its lens while the ship flies on or turns. Every capital's beam does.
##
## A line with a `flash_m` has a white flash at its start for as long as it is shown: one more batch (`beam_flash.gdshader`).
##
## A sustained line with a `pulse_m` has bright pulses travelling along it (`BeamPulses`, `beam_pulses.gdshader`), and with a `strike_m`
## a flash with sparks where it strikes, which flares as each one arrives (`beam_strike.gdshader`): two more batches, empty without one.
## A pulse with a `strike_m` has that flash too, once, sinking as it fades; a steady line with one (a pilot's held pulse) again and again.
##
## A line with a `light_m` lights the hulls about both its ends (`BeamLights`).
##
## A fighter's lance (M10-T58, Q122) is a pulse too, in the same batch, and rides with its ship alone (`add_lance`); the hit
## resolver cuts it where it struck (`stop_lance`). A gathering one's beams from the hull's emitters to the muzzle, and the ball of
## light where they meet, stand from one shot to the next, a pilot's while its shot shows (`add_gather`).

const NODE_NAME: StringName = &"BeamDraw"
const SHADER: Shader = preload("res://assets/shaders/beam.gdshader")
const FLASH_SHADER: Shader = preload("res://assets/shaders/beam_flash.gdshader")
const PULSES_SHADER: Shader = preload("res://assets/shaders/beam_pulses.gdshader")
const STRIKE_SHADER: Shader = preload("res://assets/shaders/beam_strike.gdshader")
## The flash's halo: white with a touch of blue (its core is plain white).
const FLASH_COLOR := Color(1.0, 1.1, 1.25)
## How long a pulse stays on screen, s (fading out).
const PULSE_S: float = 0.4
## The key of a gathering lance's beams, which no shot has.
const GATHER_KEY: int = -1
## The least width a beam is drawn on screen, px.
const MIN_PX: float = 2.0
## How far a pulse's flash where it struck has sunk when the pulse is gone, of a pulsing beam's wait for its next.
const STRUCK_SHARE: float = 0.85
## How often the flash where a steady line strikes flares and throws sparks, s.
const STEADY_STRIKE_S: float = 0.5
## The core's width and brightness against the glow's.
const CORE_WIDTH: float = 0.3
const CORE_WHITE: float = 2.5
## How many rings a beam's tube has along it: each is at least as wide as the screen asks for where it is (`beam.gdshader`), so that a beam
## that comes toward the eye does not thin out behind.
const BEAM_RINGS: int = 15
## Floats per instance: a 3x4 transform, then the colour.
const STRIDE: int = 16
## And with four of its own, for the pulses and the strikes.
const CUSTOM_STRIDE: int = 20
## A pulsing beam's tube is this many of its widths across, the pulses' full width; its core as much of that as `CORE_WIDTH`.
const PULSE_WIDTHS: float = 3.0


## One beam as it is drawn: where it runs (World-local), how it looks, how long it has been and will be shown, and what it rides on.
class Line:
	var from: Vector3
	var to: Vector3
	var color: Color
	var core: Color
	var width_m: float
	## The least width it is drawn on screen, px.
	var least_px: float = MIN_PX
	## How wide the flash at its start is, m (0: none).
	var flash_m: float = 0.0
	var flash_color: Color = FLASH_COLOR
	## The pulses that travel along it: a pulse's length and from one to the next, m, their speed, m/s, and how long the beam has been on, s.
	var pulse_m: float = 0.0
	var pulse_spacing_m: float = 0.0
	var pulse_mps: float = 0.0
	var on_s: float = 0.0
	## How wide the flash where it strikes is, m (0: it strikes nothing, or has none).
	var strike_m: float = 0.0
	## How far it lights the hulls about its ends, m (0: not at all), and how strongly.
	var light_m: float = 0.0
	var light_energy: float = 0.0
	var age_s: float = 0.0
	var life_s: float = PULSE_S
	## Shown in full for its first `full_s`, then fading.
	var full_s: float = 0.0
	## The shot's id of a lance, 0 for the rest.
	var key: int = 0
	# The bodies its start and its end keep their place on, and those places in the bodies' frames; 0: none.
	var _from_body: int = 0
	var _to_body: int = 0
	var _from_local: Vector3
	var _to_local: Vector3


	## `p_core`: the core's own color; clear for the beam's color whitened.
	func _init(p_from: Vector3, p_to: Vector3, p_color: Color, p_width_m: float, p_core: Color = Color(0.0, 0.0, 0.0, 0.0)) -> void:
		from = p_from
		to = p_to
		color = p_color
		width_m = p_width_m
		core = p_core if p_core.a > 0.0 else Color(p_color.r * 0.3 + CORE_WHITE, p_color.g * 0.3 + CORE_WHITE, p_color.b * 0.3 + CORE_WHITE)


	func brightness() -> float:
		return 1.0 if age_s < full_s else 1.0 - (age_s - full_s) / (life_s - full_s)


	## Rides from now on: its start on `shooter`, its end on `struck` (null: it struck nothing, and swings with the shooter), both
	## where they are on this tick. `world` is the frame the line lies in.
	func ride(shooter: Node3D, struck: Node3D, world: Node3D) -> void:
		_from_body = shooter.get_instance_id()
		_from_local = _place(shooter).affine_inverse() * (world.global_transform * from)
		var end_on: Node3D = struck if struck != null else shooter
		_to_body = end_on.get_instance_id()
		_to_local = _place(end_on).affine_inverse() * (world.global_transform * to)


	## Puts both ends where their bodies are drawn on this frame; one whose body is gone stays where it was.
	func follow(world: Node3D) -> void:
		if _from_body == 0:
			return
		var into: Transform3D = world.global_transform.affine_inverse()
		var a: Node3D = body_of(_from_body)
		var b: Node3D = body_of(_to_body)
		if a != null:
			from = into * (_place(a, true) * _from_local)
		if b != null:
			to = into * (_place(b, true) * _to_local)


	## Cuts a line that rides on one body at the point `at` (World-local) along it; false when that body is gone.
	func stop(at: Vector3, world: Node3D) -> bool:
		var body: Node3D = body_of(_from_body)
		if body == null:
			return false
		var along: Vector3 = _to_local - _from_local
		var struck: Vector3 = _place(body).affine_inverse() * (world.global_transform * at)
		_to_local = _from_local + along.normalized() * clampf((struck - _from_local).dot(along.normalized()), 0.0, along.length())
		return true


	# Where `body` is on this tick, or as this frame draws it. One in the low-attention tier stands parked: it is where its row flies.
	static func _place(body: Node3D, drawn: bool = false) -> Transform3D:
		var row: Array = TierDirector.row_pose(body) if body.has_meta(TierDirector.TIER_META) else []
		if not row.is_empty():
			return row[0]
		return body.get_global_transform_interpolated() if drawn else body.global_transform


	static func body_of(id: int) -> Node3D:
		var body: Node3D = instance_from_id(id) as Node3D if is_instance_id_valid(id) else null
		return body if body != null and body.is_inside_tree() else null


## Instances drawn by the last frame, per kind (readouts for tests and the console).
var pulsed_shown: int = 0
var sustained_shown: int = 0
## Flashes drawn by the last frame, instances of beams with pulses (two tubes a beam) and flashes where those strike.
var flashes_shown: int = 0
var pulsing_shown: int = 0
var strikes_shown: int = 0

var _pulsed: MultiMeshInstance3D = null
var _sustained: MultiMeshInstance3D = null
var _flashes: MultiMeshInstance3D = null
var _pulsing: MultiMeshInstance3D = null
var _strikes: MultiMeshInstance3D = null
# The sustained lines of the last tick and the pulses still shown, and of those the lances by the shot's id.
var _lines: Array[Line] = []
var _pulses: Array[Line] = []
var _lances: Dictionary[int, Line] = {}
var _gathers: Dictionary[int, Array] = {}  # the gathering beams of each ship, by its id
var _lights := BeamLights.new()
var _buffer := PackedFloat32Array()
var _blank: bool = true  # the last frame had nothing to draw, so every batch shows nothing


static func of(world: Node) -> BeamDraw:
	if world == null or not is_instance_valid(world):
		return null
	return world.get_node_or_null(NodePath(NODE_NAME)) as BeamDraw


static func attach(world: Node) -> BeamDraw:
	var found: BeamDraw = of(world)
	if found != null or world == null or not is_instance_valid(world):
		return found
	var made := BeamDraw.new()
	world.add_child(made)
	return made


func _init() -> void:
	name = NODE_NAME
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var material := ShaderMaterial.new()
	material.shader = SHADER
	var flash := ShaderMaterial.new()
	flash.shader = FLASH_SHADER
	_pulsed = _batch(material, _tube(BEAM_RINGS), "Pulsed", true)
	_sustained = _batch(material, _tube(BEAM_RINGS), "Sustained", true)
	_flashes = _batch(flash, QuadMesh.new(), "Flashes")
	var pulses := ShaderMaterial.new()
	pulses.shader = PULSES_SHADER
	var strike := ShaderMaterial.new()
	strike.shader = STRIKE_SHADER
	_pulsing = _batch(pulses, _tube(), "Pulsing", true)
	_strikes = _batch(strike, QuadMesh.new(), "Strikes", true)


func _ready() -> void:
	var world := get_parent() as WorldFrame
	if world != null and not world.rebased.is_connected(_on_rebased):
		world.rebased.connect(_on_rebased)


## The sustained beams on this tick, replacing the last tick's.
func set_lines(lines: Array[Line]) -> void:
	_lines = lines


## A pulse just fired from `from` to `to`, drawn for `PULSE_S`.
func add_pulse(from: Vector3, to: Vector3, color: Color, width_m: float) -> void:
	add_line(Line.new(from, to, color, width_m))


## A pulse just fired, drawn for its `life_s`.
func add_line(line: Line) -> void:
	_pulses.append(line)


## A fighter's lance just fired (M10-T58): drawn for `life_s` from `from_local` to `to_local` in `body`'s frame, riding with
## it. `key` is the shot's id (its bolt row's or its projectile's), which `stop_lance` names.
func add_lance(key: int, body: Node3D, from_local: Vector3, to_local: Vector3, color: Color, width_m: float, life_s: float) -> void:
	var at: Transform3D = global_transform.affine_inverse() * body.global_transform
	var line := Line.new(at * from_local, at * to_local, color, width_m)
	line.life_s = maxf(life_s, 1e-3)
	line.key = key
	line.ride(body, null, self)
	line.follow(self)
	_lances[key] = line
	_pulses.append(line)


## Lance `key` struck something at `at` (World-local): it is drawn no farther. True when it is still shown.
func stop_lance(key: int, at: Vector3) -> bool:
	var lance: Line = _lances.get(key)
	if lance == null or not lance.stop(at, self):
		return false
	lance.follow(self)
	return true


## The beams of `body`'s gathering lance, `width_m` across: from each of `tips` to `at` (all in its frame), where they meet in a ball of light
## the weapon's `beam_flash_m` wide. They stand for `hold_s`, then fade over `PULSE_S`, or until the ship's next shot sends for them again.
func add_gather(body: Node3D, tips: PackedVector3Array, at: Vector3, weapon: WeaponSpec, hold_s: float) -> void:
	end_gather(body)
	var place: Transform3D = global_transform.affine_inverse() * Line._place(body)
	var made: Array[Line] = []
	for tip: Vector3 in tips:
		var line := Line.new(place * at, place * tip, weapon.bolt_color, weapon.beam_gather_width_m, weapon.beam_core_color)
		line.full_s = hold_s
		line.life_s = hold_s + PULSE_S
		line.key = GATHER_KEY
		if made.is_empty() and weapon.beam_flash_m > 0.0:
			line.flash_m = weapon.beam_flash_m
			line.flash_color = weapon.beam_flash_color if weapon.beam_flash_color.a > 0.0 else FLASH_COLOR
		line.ride(body, null, self)
		line.follow(self)
		made.append(line)
	_gathers[body.get_instance_id()] = made
	_pulses.append_array(made)


## `body`'s gathering beams are shown no longer.
func end_gather(body: Node3D) -> void:
	for line: Line in _gathers.get(body.get_instance_id(), [] as Array[Line]):
		_pulses.erase(line)
	_gathers.erase(body.get_instance_id())


## Whether `body` is in the picture: as itself, or as a far model of the low-attention tier.
static func in_sight(body: Node3D) -> bool:
	return body.is_visible_in_tree() or not (TierDirector.row_pose(body) if body.has_meta(TierDirector.TIER_META) else []).is_empty()


# A ship that is gone, or put away in its pool, takes its gathering beams along.
func _drop_lost_gathers() -> void:
	for id: int in _gathers.keys():
		var body: Node3D = Line.body_of(id)
		if body != null and in_sight(body):
			continue
		for line: Line in _gathers[id]:
			_pulses.erase(line)
		_gathers.erase(id)


## `body`'s gathering beams now (a readout for the tests).
func gather_lines(body: Node3D) -> Array[Line]:
	var out: Array[Line] = []
	out.assign(_gathers.get(body.get_instance_id(), []).filter(func(l: Line) -> bool: return l.age_s < l.life_s))
	return out


## Lances still shown (a readout for the tests).
func lance_count() -> int:
	return _lances.size()


## Lance `key`'s line now, `[from, to]` World-local; empty when it is gone.
func lance_line(key: int) -> PackedVector3Array:
	var lance: Line = _lances.get(key)
	return PackedVector3Array() if lance == null else PackedVector3Array([lance.from, lance.to])


## The capital beams drawn now, sustained ones and pulses (a readout for the tests).
func lines_shown() -> Array[Line]:
	var out: Array[Line] = _lines.duplicate()
	out.append_array(_pulses.filter(func(l: Line) -> bool: return l.key == 0))
	return out


## Instances of `kind` (`WeaponSpec.BEAM_PULSED` or `BEAM_SUSTAINED`) the last frame drew: two tubes a beam.
func shown(kind: int) -> int:
	return pulsed_shown if kind == WeaponSpec.BEAM_PULSED else sustained_shown


func _process(delta: float) -> void:
	_drop_lost_gathers()
	var nothing: bool = _lines.is_empty() and _pulses.is_empty()
	if nothing and _blank:
		return
	_blank = nothing
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var kept: Array[Line] = []
	for p: Line in _pulses:
		p.age_s += delta
		if p.age_s < p.life_s:
			kept.append(p)
		elif p.key == GATHER_KEY:
			_gathers.erase(p._from_body)
		elif p.key != 0:
			_lances.erase(p.key)
	_pulses = kept
	for line: Line in _pulses:
		line.follow(self)
	for line: Line in _lines:
		line.follow(self)
	pulsed_shown = _write(_pulsed, _pulses, camera)
	var plain: Array[Line] = _lines.filter(func(l: Line) -> bool: return l.pulse_m <= 0.0)
	sustained_shown = _write(_sustained, plain, camera)
	flashes_shown = _write_flashes()
	var later: float = Engine.get_physics_interpolation_fraction() * SimClock.tick_s()
	var pulsing: Array[Line] = _lines.filter(func(l: Line) -> bool: return l.pulse_m > 0.0)
	_write_pulsing(pulsing, camera, later)
	_write_strikes(later)
	_lights.show(_pulses + _lines, self)


# The lines `lines` into `batch`'s buffer, a glow and a core each; how many instances it drew.
func _write(batch: MultiMeshInstance3D, lines: Array[Line], camera: Camera3D) -> int:
	var count: int = lines.size() * 2
	var mm: MultiMesh = _room(batch, count)
	if mm == null:
		return 0
	var px_rad: float = _pixel_angle(camera)
	var eye: Vector3 = global_transform.affine_inverse() * camera.global_position if camera != null else Vector3.ZERO
	var k: int = 0
	for line: Line in lines:
		var fade: float = line.brightness()
		var near: float = eye.distance_to(Geometry3D.get_closest_point_to_segment(eye, line.from, line.to)) if camera != null else 0.0
		var width: float = maxf(line.width_m, near * px_rad * line.least_px)
		_put(k, line.from, line.to, width, Color(line.color, fade), CUSTOM_STRIDE)
		_put_custom(k, Color(px_rad * line.least_px, 0.0, 0.0, 0.0))
		_put(k + 1, line.from, line.to, width * CORE_WIDTH, Color(line.core, fade), CUSTOM_STRIDE)
		_put_custom(k + 1, Color(px_rad * line.least_px * CORE_WIDTH, 0.0, 0.0, 0.0))
		k += 2
	mm.buffer = _buffer
	mm.visible_instance_count = count
	return count


# The flash at the start of each line that has one, fading with its pulse; how many it drew.
func _write_flashes() -> int:
	var lit: Array[Line] = []
	for line: Line in _pulses + _lines:
		if line.flash_m > 0.0:
			lit.append(line)
	var mm: MultiMesh = _room(_flashes, lit.size())
	if mm == null:
		return 0
	for k: int in lit.size():
		var line: Line = lit[k]
		_put_axes(k, Vector3.RIGHT * line.flash_m, Vector3.UP * line.flash_m, Vector3.BACK * line.flash_m, line.from,
				Color(line.flash_color, line.brightness()))
	mm.buffer = _buffer
	mm.visible_instance_count = lit.size()
	return lit.size()


# The beams with pulses among them, a glow and a core each. Their time runs `later` seconds on, between two ticks.
func _write_pulsing(lines: Array[Line], camera: Camera3D, later: float) -> void:
	pulsing_shown = lines.size() * 2
	var mm: MultiMesh = _room(_pulsing, pulsing_shown)
	if mm == null:
		return
	var px_rad: float = _pixel_angle(camera)
	var eye: Vector3 = global_transform.affine_inverse() * camera.global_position if camera != null else Vector3.ZERO
	for k: int in lines.size():
		var line: Line = lines[k]
		var length: float = line.from.distance_to(line.to)
		var near: float = eye.distance_to(Geometry3D.get_closest_point_to_segment(eye, line.from, line.to)) if camera != null else 0.0
		var width: float = maxf(line.width_m, near * px_rad * line.least_px) * PULSE_WIDTHS
		var custom := Color(length, BeamPulses.spacing(length, line.pulse_spacing_m), line.pulse_m * BeamPulses.spacing(length, line.pulse_spacing_m)
				/ line.pulse_spacing_m, BeamPulses.sent(line.on_s + later, line.pulse_spacing_m, line.pulse_mps))
		_put(k * 2, line.from, line.to, width, line.color, CUSTOM_STRIDE)
		_put_custom(k * 2, custom)
		_put(k * 2 + 1, line.from, line.to, width * CORE_WIDTH, line.core, CUSTOM_STRIDE)
		_put_custom(k * 2 + 1, custom)
	mm.buffer = _buffer
	mm.visible_instance_count = pulsing_shown


# The flash where each beam and each pulse still shown strikes.
func _write_strikes(later: float) -> void:
	var struck: Array[Line] = (_lines + _pulses).filter(func(l: Line) -> bool: return l.strike_m > 0.0)
	var steady: int = _lines.filter(func(l: Line) -> bool: return l.strike_m > 0.0).size()  # they come first
	strikes_shown = struck.size()
	var mm: MultiMesh = _room(_strikes, strikes_shown)
	if mm == null:
		return
	var k: int = 0
	for line: Line in struck:
		var arrived: float = STRUCK_SHARE * line.age_s / line.life_s
		if line.pulse_m > 0.0:
			arrived = BeamPulses.arrived(line.from.distance_to(line.to), line.on_s + later, line.pulse_spacing_m, line.pulse_mps)
		elif k < steady:
			arrived = (line.on_s + later) / STEADY_STRIKE_S
		_put_axes(k, Vector3.RIGHT * line.strike_m, Vector3.UP * line.strike_m, Vector3.BACK * line.strike_m, line.to,
				Color(line.color, line.brightness()), CUSTOM_STRIDE)
		_put_custom(k, Color(arrived, 0.0, 0.0, 0.0))
		k += 1
	mm.buffer = _buffer
	mm.visible_instance_count = strikes_shown


# `batch`'s multimesh with room for `count` instances, and the buffer at its size; null, and nothing shown, for none.
func _room(batch: MultiMeshInstance3D, count: int) -> MultiMesh:
	var mm: MultiMesh = batch.multimesh
	if mm.instance_count < count:
		mm.instance_count = maxi(count, mm.instance_count * 2)
	if count == 0:
		mm.visible_instance_count = 0
		return null
	_buffer.resize(mm.instance_count * (CUSTOM_STRIDE if mm.use_custom_data else STRIDE))
	return mm


# Instance `k`: a unit tube along `from` to `to`, `width` across, in `color`.
func _put(k: int, from: Vector3, to: Vector3, width: float, color: Color, stride: int = STRIDE) -> void:
	var along: Vector3 = to - from
	var length: float = along.length()
	var axis: Vector3 = along / length if length > 1e-4 else Vector3.UP
	var side: Vector3 = axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var up: Vector3 = side.cross(axis)
	_put_axes(k, side * width, axis * maxf(length, 1e-3), up * width, (from + to) * 0.5, color, stride)


# Instance `k`: its axes, its origin and its color.
func _put_axes(k: int, bx: Vector3, by: Vector3, bz: Vector3, o: Vector3, color: Color, stride: int = STRIDE) -> void:
	var b: int = k * stride
	_buffer[b] = bx.x
	_buffer[b + 1] = by.x
	_buffer[b + 2] = bz.x
	_buffer[b + 3] = o.x
	_buffer[b + 4] = bx.y
	_buffer[b + 5] = by.y
	_buffer[b + 6] = bz.y
	_buffer[b + 7] = o.y
	_buffer[b + 8] = bx.z
	_buffer[b + 9] = by.z
	_buffer[b + 10] = bz.z
	_buffer[b + 11] = o.z
	_buffer[b + 12] = color.r
	_buffer[b + 13] = color.g
	_buffer[b + 14] = color.b
	_buffer[b + 15] = color.a


# Instance `k`'s four numbers for its shader.
func _put_custom(k: int, custom: Color) -> void:
	var b: int = k * CUSTOM_STRIDE + STRIDE
	_buffer[b] = custom.r
	_buffer[b + 1] = custom.g
	_buffer[b + 2] = custom.b
	_buffer[b + 3] = custom.a


# The angle one pixel subtends at the screen's centre, rad (0 with no camera).
func _pixel_angle(camera: Camera3D) -> float:
	if camera == null:
		return 0.0
	var height: float = maxf(float(get_viewport().get_visible_rect().size.y), 1.0)
	return deg_to_rad(camera.fov) / height


func _tube(rings: int = 0) -> CylinderMesh:
	var tube := CylinderMesh.new()
	tube.height = 1.0
	tube.top_radius = 0.5
	tube.bottom_radius = 0.5
	tube.radial_segments = 8
	tube.rings = rings
	tube.cap_top = false
	tube.cap_bottom = false
	return tube


func _batch(material: ShaderMaterial, mesh: Mesh, label: String, custom: bool = false) -> MultiMeshInstance3D:
	var batch := MultiMeshInstance3D.new()
	batch.name = label
	batch.material_override = material
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	batch.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	batch.custom_aabb = AABB(Vector3.ONE * -1.0e6, Vector3.ONE * 2.0e6)  # spread over the whole world: never culled as one
	batch.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.visible_instance_count = 0
	batch.multimesh = mm
	add_child(batch)
	return batch


# A rebase moved the World by `offset`: the lines held move with it.
func _on_rebased(offset: Vector3) -> void:
	for line: Line in _lines + _pulses:
		line.from -= offset
		line.to -= offset
