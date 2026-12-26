class_name CapitalPlumes
extends ThrusterVisuals
## A big ship's engines burning: the light that fills each main nozzle and the tail of thrust behind it, one instance an engine
## (`capital_plume.gdshader`), so one draw call a ship and none while it coasts. Nothing of it is painted on the hull, so a coasting
## ship's nozzles are dark near, on its far mesh and flown. A child of the `CapitalShip`; hulls whose spec has `main_plumes` get one.
##
## - **Seats** are the hardpoints' `engines[]`: `position`, `exhaust`, `radius_m` (the size of the tail) and `throat`, the bell seen
##   from astern (upright, or leaning with `mouth_up`): `half_m` (its mouth's half width and half height), `floor` (its floor's size as a share of the mouth's), `depth_m`
##   and `square` (the mouth is a rectangle, not an oval).
## - **An engine's level** is what the flight step gives the sides it pushes for, at the power the drive was last fitted with. A
##   dead engine's is 0. The seats are matched to the sides again whenever the drive is refitted, never per frame.
## - **Coasting**, a hull with an `engine_idle_glow` (a gravity drive) keeps that much light in its nozzles, and no tail.
## - **Coming out of a gate** it stays dark, as it coasts: `main_glow_floor` is the small craft's alone.
## - **A drive with no plume** (`main_plumes` false) whose hull has a `drive` surface gets one too: nothing is drawn here, and the
##   levels go to that surface and the lights beside it instead (`DriveLight`, `CapitalTipLights`).
## - The smoothing, the nozzles' lights and the frame's pass are `ThrusterVisuals`'.

const NODE_NAME: StringName = &"ThrusterVisuals"
## A tail's length for its nozzle's radius: six tenths of a Starfury's.
const LENGTH_PER_RADIUS: float = 3.63
## The bell of an engine with no `throat`: its floor against its mouth, and its depth in mouth radii.
const DEFAULT_FLOOR: float = 0.85
const DEFAULT_DEPTH: float = 0.75
## The plumes fade out from this much before to this much past this distance (9 to 10 km): before the low-attention tier takes the ship.
const SEEN_TO_M: float = 9500.0
const FADE_M: float = 500.0

var ship: CapitalShip = null

var _names := PackedStringArray()
# Per engine: the flight output's main groups that push for it (0 right, 1 left), empty when it is dead.
var _sides: Array[PackedInt32Array] = []
var _targets := PackedFloat64Array()
var _power: float = 1.0
# What the seats were last matched to, and the levels of the two sides last read.
var _fitted: ShipSpec = null
var _flight: CapitalFlight = null
var _lit: float = 1.0  # the share of its glow a ship short of power has (`dim`)
var _right: float = 0.0
var _left: float = 0.0


## Gives `p_ship` its plumes, or its drive's light, when it has either and its hardpoints an engine.
static func add_to(p_ship: CapitalShip) -> void:
	if p_ship.spec.dark_drive:
		return
	var engines: Array = engines_of(p_ship)
	if engines.is_empty():
		return
	var light: DriveLight = _drive_light(p_ship, engines) if not p_ship.spec.main_plumes else null
	if not p_ship.spec.main_plumes and light == null:
		return
	var made := CapitalPlumes.new()
	made.name = NODE_NAME
	made.ship = p_ship
	made.instanced = true
	made.glow_color = p_ship.spec.engine_glow_color
	made.main_plumes = p_ship.spec.main_plumes
	made.drive_light = light
	p_ship.add_child(made)


## The engines whose light `p_ship` shows: its hardpoints', or, for a hull that is its own drive, the one drive in its middle.
static func engines_of(p_ship: CapitalShip) -> Array:
	var points: Dictionary = p_ship.hardpoints()
	if CapitalPropulsion.is_own_drive(points, p_ship.spec):
		return [{"name": CapitalPropulsion.HULL_DRIVE, "position": points.get("center_of_mass", [0.0, 0.0, 0.0])}]
	return points["engines"] if points.get("engines") is Array else []


static func _drive_light(p_ship: CapitalShip, engines: Array) -> DriveLight:
	var at := PackedVector3Array()
	for engine: Dictionary in engines:
		var p: Array = engine["position"]
		at.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	if p_ship.tip_lights != null and p_ship.tip_lights.has_drive():
		p_ship.tip_lights.rest = p_ship.spec.engine_idle_glow
		p_ship.tip_lights.set_engine_levels(PackedFloat64Array())
	var out: DriveLight = DriveLight.on(p_ship.hull_piece.outside_nodes(), at, p_ship.spec.engine_idle_glow)
	for rotor: CapitalRotor in p_ship.rotors:  # a drive ring turns: its engines stand on its axis, so its light is the same all round
		if rotor.picture == null:  # a gun pair draws itself
			continue
		var in_piece := PackedVector3Array()
		for p: Vector3 in at:
			in_piece.append(p - rotor.pivot)
		out = DriveLight.on(rotor.picture.outside_nodes(), in_piece, p_ship.spec.engine_idle_glow, out)
	return out


## The plumes of `p_ship`, or null.
static func of(p_ship: Node3D) -> CapitalPlumes:
	return p_ship.get_node_or_null(NodePath(NODE_NAME)) as CapitalPlumes


## A hidden node that draws with the plumes' mesh and shader, for the shader warm-up to find before any big ship has come.
static func stand_in() -> MultiMeshInstance3D:
	var out := MultiMeshInstance3D.new()
	out.name = "CapitalPlumeWarmup"
	out.multimesh = _empty_multimesh(1)
	out.multimesh.visible_instance_count = 0
	out.material_override = PlumeMeshes.capital_material(DEFAULT_GLOW_COLOR)
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.visible = false
	return out


func _init() -> void:
	super._init()
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	visibility_range_end = SEEN_TO_M
	visibility_range_end_margin = FADE_M
	visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


func _ready() -> void:
	var spec: ShipSpec = ship.spec
	for engine: Dictionary in engines_of(ship):
		_add_engine(engine, spec)
	_targets.resize(_names.size())
	if not main_plumes:
		_levels.fill(spec.engine_idle_glow)  # it comes into play as it coasts: the surface rests at the same level until then
		return
	multimesh = _empty_multimesh(_names.size())
	material_override = PlumeMeshes.capital_material(glow_color, ship.spec.engine_heart_white)
	_upload()


# The engine's instance: its mouth as the unit circle, its tail's length along +Y, the bell's shape and idle glow in the color.
func _add_engine(engine: Dictionary, spec: ShipSpec) -> void:
	var at: Array = engine["position"]
	var out: Array = engine.get("exhaust", [0.0, 0.0, 1.0])
	var y: Vector3 = Vector3(float(out[0]), float(out[1]), float(out[2])).normalized()
	var up: Array = engine.get("mouth_up", [0.0, 1.0, 0.0])
	var basis: Basis = seat_basis(y, Vector3(float(up[0]), float(up[1]), float(up[2])))
	var radius: float = float(engine.get("radius_m", REFERENCE_MAIN_NOZZLE_M))
	var length: float = radius * LENGTH_PER_RADIUS * spec.main_plume_scale
	var throat: Dictionary = engine.get("throat", {})
	var half: Array = throat.get("half_m", [radius, radius])
	var depth: float = float(throat.get("depth_m", DEFAULT_DEPTH * radius))
	_add_plume(POD_PREFIX + str(engine["name"]), Vector3(float(at[0]), float(at[1]), float(at[2])), y, length, radius * spec.main_plume_scale, main_plumes, main_plumes)
	_names.append(str(engine["name"]))
	_sides.append(PackedInt32Array())
	basis = basis * Basis.from_scale(Vector3(float(half[0]), length, float(half[1])))
	_bases[-1].basis = basis
	var origin: Vector3 = _bases[-1].origin
	_buffer.append_array(PackedFloat32Array([basis.x.x, basis.y.x, basis.z.x, origin.x, basis.x.y, basis.y.y, basis.z.y, origin.y,
			basis.x.z, basis.y.z, basis.z.z, origin.z, bell_floor(throat), depth / length, spec.engine_idle_glow, 0.0]))


## The size of a bell's floor as the shader takes it: a rectangular mouth's comes with 2 added.
static func bell_floor(throat: Dictionary) -> float:
	return float(throat.get("floor", DEFAULT_FLOOR)) + (2.0 if bool(throat.get("square", false)) else 0.0)


## An engine's axes for its (unit) `exhaust`: X across the ship, Y the exhaust, Z along its mouth's height, so an oval mouth stands
## upright however the engine is tilted. Straight up or down there is no upright. `up` leans the mouth over (a hardpoint's `mouth_up`).
static func seat_basis(exhaust: Vector3, up: Vector3 = Vector3.UP) -> Basis:
	var across: Vector3 = up.cross(exhaust)
	if across.length_squared() < 1e-6:
		return PlumeMeshes.plume_basis(exhaust)
	across = across.normalized()
	return Basis(across, exhaust, across.cross(exhaust))


## A hull's plumes are its engines': there is no thruster layout to give them.
func setup(_p_layout: ThrusterLayout, _p_source: Callable) -> void:
	push_warning("CapitalPlumes.setup: a big ship's plumes read its own engines")


## Moves every engine's light `delta` seconds toward the thrust the ship's flight step gives now.
func advance(delta: float) -> void:
	if _fitted != ship.flight_spec or _flight == null:
		_match_engines()
	var row: int = _flight.row_of(ship) if _flight != null else -1
	var at: int = row * FlightBatch.OUT_SCALARS
	var right: float = clampf(_flight.out_scalars[at], 0.0, 1.0) if row >= 0 else 0.0
	var left: float = clampf(_flight.out_scalars[at + 1], 0.0, 1.0) if row >= 0 else 0.0
	if _settled and right == _right and left == _left:
		return
	_right = right
	_left = left
	_settled = true
	for i: int in _levels.size():
		var target: float = _target(i, right, left)
		_levels[i] = ThrusterGlowLevels.smooth(_levels[i], target, delta, smoothing_s)
		if absf(_levels[i] - target) <= SETTLE_LEVEL:
			_levels[i] = target
		else:
			_settled = false
		_apply(i)
	_nozzle_lights.shine(_levels)
	_upload()


## The engines' glow at `level` of what they would show: a ship without power is dark, coasting or not.
func dim(level: float) -> void:
	_lit = level
	_settled = false


## How many engines burn now, of how many, and at what level the brightest does: the console's readout.
func describe() -> String:
	var lit: int = 0
	var top: float = 0.0
	for i: int in _levels.size():
		lit += 1 if _levels[i] >= hide_below else 0
		top = maxf(top, _levels[i])
	return "%d of %d lit, level %.2f" % [lit, _levels.size(), top]


# The level engine `index` goes to: its sides' thrust at the drive's power, over the glow it keeps when it coasts.
func _target(index: int, right: float, left: float) -> float:
	var sides: PackedInt32Array = _sides[index]
	if sides.is_empty():
		return 0.0
	var asked: float = 0.5 * (right + left) if sides.size() > 1 else (right if sides[0] == 0 else left)
	var idle: float = ship.spec.engine_idle_glow
	return _lit * _power * (idle + (1.0 - idle) * asked)


# Which sides push for each engine, as the drive was last fitted: an engine left alone on its side pushes for both.
func _match_engines() -> void:
	_fitted = ship.flight_spec
	_flight = CapitalFlight.of(ship.world)
	_power = ship.drive.fitted_power
	_settled = false
	var own: bool = CapitalPropulsion.is_own_drive(ship.hardpoints(), ship.spec)  # no hit takes a part of it; it dies with the power
	for i: int in _names.size():
		var sides := PackedInt32Array()
		if own or ship.damage.engine_works(_names[i]):
			if ship.layout.pod_names.has(_names[i] + "_right"):
				sides.append(0)
			if ship.layout.pod_names.has(_names[i] + "_left"):
				sides.append(1)
		_sides[i] = sides


# Only an engine's level changes: the shader sizes the tail by it.
func _apply(index: int) -> void:
	_buffer[index * STRIDE + STRIDE - 1] = _levels[index] if _levels[index] >= hide_below else 0.0


func _upload() -> void:
	if drive_light != null:
		drive_light.show_levels(_levels)
		if ship.tip_lights != null and ship.tip_lights.has_drive():
			ship.tip_lights.set_engine_levels(_levels)
	if multimesh == null:
		return
	var burning: bool = false
	for i: int in _levels.size():
		burning = burning or _levels[i] >= hide_below
	if burning:
		MultiMeshUpload.set_buffer(multimesh, _buffer)
	var shown: int = -1 if burning else 0
	if multimesh.visible_instance_count != shown:
		multimesh.visible_instance_count = shown


static func _empty_multimesh(count: int) -> MultiMesh:
	var out := MultiMesh.new()
	out.transform_format = MultiMesh.TRANSFORM_3D
	out.use_colors = true
	out.mesh = PlumeMeshes.capital_mesh()
	out.instance_count = count
	return out
