class_name StationDeathFx
extends Node3D
## The fire, light, scraps, and dust of the station's death (`StationDeathPlan`): a handful of multimeshes whose instances hold a whole life
## each (place, velocity, birth, size) and shaders that draw them from one number, the time since the death. So nothing is worked out while
## it plays, whatever it shows. All of it is born on the hull as it is at that moment, or inside it: on places of its own surface
## (`StationDeathPlaces`), turned with the drum and carried along with a scrap that has torn off. `prepare` lists the work of laying
## them out and `step` does it, a little every frame. A child of the station's look.

const FIRE: Shader = preload("res://assets/shaders/death_fire.gdshader")
const GLOW: Shader = preload("res://assets/shaders/death_glow.gdshader")
const SCRAP: Shader = preload("res://assets/shaders/death_scrap.gdshader")
const SHELL: Shader = preload("res://assets/shaders/death_shell.gdshader")
const RING: Shader = preload("res://assets/shaders/death_ring.gdshader")
const NOW: StringName = &"now"
const STRIDE: int = 20
## The scraps are laid out in short steps, and drawn in a few batches, so that no step of the making is long.
const SCRAP_STEPS: int = 28
const SCRAPS_A_STEP: int = 45
const SCRAP_NAMES: Array[StringName] = [&"scrap_0", &"scrap_1", &"scrap_2", &"scrap_3"]
const DRUM_SCRAP_NAMES: Array[StringName] = [&"drum_scrap_0", &"drum_scrap_1", &"drum_scrap_2"]
## The light the camera's shot brings along: plain white, so the hull keeps its own color and still shows from the side the sun does not reach.
const SHOT_LIGHT := Color.WHITE
const SHOT_LIGHT_OFFSET := Vector3(900.0, 1300.0, 0.0)
const SHOT_LIGHT_ENERGY: float = 1.4
const BAY_RED := Color(1.0, 0.08, 0.05)
## Farther from the hull's axis than this, m, there are only the thin vanes: fire stays small there, and goes out with them.
const THIN_FROM_M: float = 1400.0
## How much of a torn scrap's velocity the fire born on it keeps.
const FIRE_KEEPS: float = 0.25
const NEVER: float = -1000.0
## Everything it throws stays inside this box, m.
const REACH_M: float = 60000.0
const SHELL_MPS: float = 640.0
const SHELL_LIGHT: float = 0.055

## The step of the work it last did (a readout).
var doing: StringName = &""
var age_s: float = NEVER
## Whether the camera's shot is on, and where it looks from (World-local): it brings a light of its own.
var shot_lit: bool = false
var shot_eye := Vector3.ZERO

var _plan: StationDeathPlan = null
var _breakup: StationBreakup = null
var _rng := RandomNumberGenerator.new()
var _to_do: Array[Callable] = []
# What is born on the drum is laid out for a drum at angle 0 as the station dies, in nodes of its own, turned as far as it stood then.
var _rows: Dictionary[StringName, PackedFloat32Array] = {
	&"fire": PackedFloat32Array(), &"glow": PackedFloat32Array(), &"drum_fire": PackedFloat32Array(), &"drum_glow": PackedFloat32Array()}
var _on_drum: Array[Node3D] = []
var _turned: bool = false
# Of every place on the hull, in the order of `StationDeathPlaces`, the scrap of its section it is on.
var _scrap_of := PackedByteArray()
# The places still there when the last blast begins.
var _left := PackedInt32Array()
# The birth last looked up (`_born_at`): its place, the way out of the hull there, and the hull's own velocity; whether it is on the drum.
var _at := Vector3.ZERO
var _out := Vector3.UP
var _with := Vector3.ZERO
var _drum: bool = false
var _materials: Array[ShaderMaterial] = []
var _nodes: Array[GeometryInstance3D] = []
var _noise: NoiseTexture3D = null
var _shell: MeshInstance3D = null
var _shell_material: ShaderMaterial = null
var _ring: MeshInstance3D = null
var _ring_material: ShaderMaterial = null
var _scrap_material: ShaderMaterial = null
var _scrap_mesh: ArrayMesh = null
var _scraps_laid: int = 0
var _lamps: Array[LightEmitter] = []


## Lists the work for `plan` round the sections of `breakup`, which must be ready.
func prepare(plan: StationDeathPlan, breakup: StationBreakup) -> void:
	name = "Fire"
	_plan = plan
	_breakup = breakup
	_rng.seed = hash(["station_death", String(plan.id)])
	StationDeathPlaces.load_all()
	_to_do.append(_make_noise)
	for k: int in breakup.sections.size():
		_to_do.append(_list_places.bind(k))
	for f: Array in plan.flashes:
		_to_do.append(_lay_flash.bind(f))
	_to_do.append(_lay_bay)
	for k: int in 16:
		_to_do.append(_lay_bay_scraps)
	for section: int in breakup.sections.size():
		_to_do.append(_lay_section_fire.bind(section))
		for k: int in SCRAP_STEPS:
			_to_do.append(_lay_section_scraps.bind(section, k))
	for k: int in 9:
		_to_do.append(_lay_last_fire.bind(k))
	_to_do.append(_lay_last_glow)
	for k: int in 72:
		_to_do.append(_lay_last_scraps.bind(SCRAPS_A_STEP))
	for kind: StringName in [&"glow", &"drum_glow"]:
		_to_do.append(_make_batch.bind(kind, GLOW))
	for kind: StringName in [&"fire", &"drum_fire"]:
		_to_do.append(_make_batch.bind(kind, FIRE))
	_to_do.append(_make_sheet)
	for kind: StringName in SCRAP_NAMES + DRUM_SCRAP_NAMES:
		_to_do.append(_make_batch.bind(kind, SCRAP))
	_to_do.append(_make_shell)
	if not plan.ring.is_empty():
		_to_do.append(_make_ring)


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


## Shows its nodes (nothing of them is seen before the death) or takes them out of the picture.
func show_all(on: bool) -> void:
	for node: GeometryInstance3D in _nodes:
		node.visible = on


## Draws it `p_age_s` after the death; `to_sun` and `sun_light` are the star's, for the scraps that have gone cold.
func advance(p_age_s: float, to_sun: Vector3 = Vector3.UP, sun_light: Color = Color.WHITE) -> void:
	age_s = p_age_s
	if not _turned:
		_turned = true
		var station: Station = _breakup.station
		for node: Node3D in _on_drum:
			node.rotation.z = station.drum_angle - _drum_rate() * age_s
	for material: ShaderMaterial in _materials:
		material.set_shader_parameter(NOW, age_s)
	_scrap_material.set_shader_parameter(&"to_sun", to_sun)
	_scrap_material.set_shader_parameter(&"sun_light", Vector3(sun_light.r, sun_light.g, sun_light.b))
	var since: float = (age_s - _plan.last_s) / _plan.slow
	_shell.visible = since > 0.0
	if since > 0.0:
		_shell.transform = Transform3D(Basis.from_scale(Vector3.ONE * (900.0 + SHELL_MPS * since)), Vector3(0.0, 0.0, -2500.0))
		_shell_material.set_shader_parameter(&"strength", SHELL_LIGHT * smoothstep(1.2, 4.2, since) * (1.0 - smoothstep(5.5, (_plan.over_s - _plan.last_s) / _plan.slow, since)))
	if _ring != null:
		var share: float = (age_s - float(_plan.ring[0])) / float(_plan.ring[3])
		_ring.visible = share > 0.0 and share < 1.0
		if _ring.visible:
			var reach: float = float(_plan.ring[2]) * (0.06 + 0.94 * (1.0 - pow(1.0 - share, 2.2)))
			_ring.transform = Transform3D(Basis.from_scale(Vector3.ONE * reach), Vector3(0.0, 0.0, float(_plan.ring[1])))
			_ring_material.set_shader_parameter(&"strength", pow(1.0 - share, 1.3) * (1.0 - smoothstep(0.6, 1.0, share)))  # out softly: added light shows to the last
	_light()


## Its lights leave the rig.
func _exit_tree() -> void:
	var rig: LightRig = LightRig.of(self)
	for lamp: LightEmitter in _lamps:
		if rig != null:
			rig.remove_emitter(lamp)
	_lamps.clear()


# --- laying it out -----------------------------------------------------------------------------------------------


# One scrap, in the batch whose turn it is; `heat`: how hot it starts.
func _add_scrap(at: Vector3, own: Vector3, birth_s: float, size_m: float, life_s: float, heat: float, drum: bool = false, with := Vector3.ZERO) -> void:
	var batch: StringName = DRUM_SCRAP_NAMES[_scraps_laid % DRUM_SCRAP_NAMES.size()] if drum else SCRAP_NAMES[_scraps_laid % SCRAP_NAMES.size()]
	_scraps_laid += 1
	if not _rows.has(batch):
		_rows[batch] = PackedFloat32Array()
	_add(batch, at, own, birth_s, size_m, life_s, _rng.randf(), heat, with)


# One instance of `kind`: its `own` velocity on top of that of the hull it is born `with`, `size_m`, `life_s`, and two numbers its shader
# reads (`c`, `d`).
func _add(kind: StringName, at: Vector3, own: Vector3, birth_s: float, size_m: float, life_s: float, c: float, d: float, with := Vector3.ZERO) -> void:
	var velocity: Vector3 = own / _plan.slow + with
	_rows[kind].append_array(PackedFloat32Array([1.0, 0.0, 0.0, at.x, 0.0, 1.0, 0.0, at.y, 0.0, 0.0, 1.0, at.z,
			size_m * 0.001, life_s * _plan.slow, c, d, velocity.x, velocity.y, velocity.z, birth_s]))


func _way() -> Vector3:
	return Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()


func _drum_rate() -> float:
	return _breakup.station.spin.rate_rad_s if _breakup.station.spinning else 0.0


# The drum's pose, or the frame's, `at_s` after the death.
func _piece_at(drum: bool, at_s: float) -> Transform3D:
	return Transform3D(Basis(Vector3.BACK, _drum_rate() * at_s), _breakup.station.drum_origin) if drum else Transform3D.IDENTITY


# When the last of section `s` is burnt away, but for what stays of it.
func _burnt_out_s(s: StationBreakup.Section) -> float:
	return s.opens_s + _plan.loose_s + _plan.burn_s


# Lists which scrap each place of section `section` is on, and whether that is still there as the last blast begins.
func _list_places(section: int) -> void:
	var s: StationBreakup.Section = _breakup.sections[section]
	var there: bool = _burnt_out_s(s) > _plan.last_s - 0.7 * _plan.slow
	for k: int in StationDeathPlaces.A_SECTION:
		var at: Vector3 = StationDeathPlaces.at(section, k)
		var nearest: int = 0
		var near: float = INF
		for j: int in s.seeds.size():
			var far: float = at.distance_squared_to(s.seeds[j])
			if far < near:
				near = far
				nearest = j
		_scrap_of.append(nearest)
		if there or s.scraps[nearest].stays:
			_left.append(section * StationDeathPlaces.A_SECTION + k)


# Looks up where place `k` of section `section` is at `at_s`: on the whole hull, or on the scrap that has flown off with it.
func _born_at(section: int, k: int, at_s: float) -> void:
	var s: StationBreakup.Section = _breakup.sections[section]
	var place: Vector3 = StationDeathPlaces.at(section, k)
	var turning: float = _drum_rate() if s.on_drum else 0.0
	_drum = s.on_drum
	var flown_s: float = at_s - s.opens_s - _plan.loose_s
	var pose: Transform3D = _piece_at(_drum, minf(at_s, at_s - flown_s))
	_with = pose.basis * Vector3(0.0, 0.0, turning).cross(place)
	if flown_s > 0.0:
		var scrap: StationBreakup.Scrap = s.scraps[_scrap_of[section * StationDeathPlaces.A_SECTION + k]]
		_with = StationBreakup.carried(scrap, pose, turning)
		var spin: Vector3 = scrap.axis * scrap.turn_rad_s
		if scrap.stays:
			pose = scrap.adrift(pose, _with, flown_s)
			_with += pose.basis * scrap.thrown * StationBreakup.WRECK_THROWN
		else:
			pose = scrap.pose(pose, _with, flown_s, clampf(at_s - _plan.last_s, 0.0, flown_s))
			_with += pose.basis * (spin.cross(place - scrap.pivot) + (scrap.thrown if at_s > _plan.last_s else Vector3.ZERO))
	_at = pose * place
	_out = pose.basis * StationDeathPlaces.way(section, k)


# The place of section `section` nearest to `to` (the section's piece).
func _nearest_place(section: int, to: Vector3) -> int:
	var best: int = 0
	var near: float = INF
	for k: int in StationDeathPlaces.A_SECTION:
		var far: float = StationDeathPlaces.at(section, k).distance_squared_to(to)
		if far < near:
			near = far
			best = k
	return best


# Looks up the place on the hull nearest to `at` (the station's frame) at `at_s`, before any of it has torn off.
func _born_near(at: Vector3, at_s: float) -> void:
	var best := Vector2i.ZERO
	var near: float = INF
	for section: int in _breakup.sections.size():
		var s: StationBreakup.Section = _breakup.sections[section]
		var own: Vector3 = _piece_at(s.on_drum, at_s).affine_inverse() * at
		var box: AABB = s.node.mesh.get_aabb()
		box.position += s.origin
		if own.distance_squared_to(own.clamp(box.position, box.end)) >= near:
			continue
		var k: int = _nearest_place(section, own)
		var far: float = StationDeathPlaces.at(section, k).distance_squared_to(own)
		if far < near:
			near = far
			best = Vector2i(section, k)
	_born_at(best.x, best.y, at_s)


# Looks up one of the places left at `at_s` in the last blast: out of `of` of them, the nearest to `z` along the hull,
# for a great fireball (`great`) none on the vanes or on the boom before the docking sphere.
func _born_last(at_s: float, z: float = 0.0, of: int = 1, great: bool = false) -> void:
	var best: int = _left[0]
	var near: float = INF
	var seen: int = 0
	for tried: int in 50 * of:
		if seen == of:
			break
		var one: int = _left[_rng.randi() % _left.size()]
		var s: StationBreakup.Section = _breakup.sections[one / StationDeathPlaces.A_SECTION]
		if at_s > _burnt_out_s(s) - 0.3 and not s.scraps[_scrap_of[one]].stays:
			continue
		var place: Vector3 = StationDeathPlaces.at(one / StationDeathPlaces.A_SECTION, one % StationDeathPlaces.A_SECTION)
		place.z += _piece_at(s.on_drum, 0.0).origin.z
		if great and (Vector2(place.x, place.y).length() > THIN_FROM_M or place.z < StationDeathPlan.FACE_Z):
			continue
		seen += 1
		var far: float = absf(place.z - z)
		if far < near:
			near = far
			best = one
	_born_at(best / StationDeathPlaces.A_SECTION, best % StationDeathPlaces.A_SECTION, at_s)


# One of the first small blasts.
func _lay_flash(f: Array) -> void:
	var size: float = float(f[4])
	var first: float = float(f[0])
	_born_near(Vector3(float(f[1]), float(f[2]), float(f[3])), first)
	for k: int in 4:
		_add(&"drum_fire" if _drum else &"fire", _at + _with * 0.05 * k, _way() * size * 0.5, first + 0.05 * k, size * _rng.randf_range(0.6, 1.1),
				_rng.randf_range(0.7, 1.4), _rng.randf(), 0.9, _with)
	_add(&"drum_glow" if _drum else &"glow", _at, Vector3.ZERO, first, size * 4.5, 0.8, 0.9, 0.5, _with)
	for k: int in 230:
		var big: bool = k % 5 == 0
		_add_scrap(_at, (_way() + Vector3(0.0, 0.0, -0.7)) * size * _rng.randf_range(0.5, 1.8 if big else 4.5), first,
				_rng.randf_range(9.0, 34.0) if big else _rng.randf_range(0.8, 4.0), _rng.randf_range(2.6, 5.0) if big else _rng.randf_range(0.8, 3.0),
				_rng.randf_range(0.8, 1.3), _drum, _with)


# The fireball out of the docking bay: from inside its mouth.
func _lay_bay() -> void:
	var first: float = _plan.front_s(StationDeathPlan.FACE_Z)
	var bay := Vector3(0.0, 0.0, StationDeathPlan.BAY_Z)
	for k: int in 26:
		var way: Vector3 = (_way() * 0.8 + Vector3.FORWARD).normalized()
		_add(&"fire", bay + _way() * 60.0, way * _rng.randf_range(15.0, 120.0), first + _rng.randf_range(0.0, 1.2) * _plan.slow,
				_rng.randf_range(70.0, 190.0), _rng.randf_range(1.6, 2.8), _rng.randf(), 1.0)
	_add(&"glow", bay, Vector3(0.0, 0.0, -60.0), first, 900.0, 3.0, 0.6, 0.7)


# The fire on section `section`, and the greater fire in the middle of it.
func _lay_section_fire(section: int) -> void:
	var s: StationBreakup.Section = _breakup.sections[section]
	var box: AABB = s.node.mesh.get_aabb()
	var girth: float = clampf(minf(box.size.x, box.size.y), 300.0, 2400.0)
	var fire: StringName = &"drum_fire" if s.on_drum else &"fire"
	for k: int in 24:
		var birth_s: float = s.opens_s + pow(_rng.randf(), 1.6) * 2.6 * _plan.slow
		_born_at(section, _rng.randi() % StationDeathPlaces.A_SECTION, birth_s)
		var size: float = girth * lerpf(0.06, 0.34, pow(_rng.randf(), 1.5))
		var left_s: float = (_burnt_out_s(s) - birth_s) / _plan.slow  # no fire where its hull is long gone
		var life_s: float = minf(_rng.randf_range(2.0, 4.0), left_s + 0.4)
		if Vector2(_at.x, _at.y).length() > THIN_FROM_M:
			size = minf(size, 260.0)
			life_s = minf(life_s, left_s)
		if birth_s > s.opens_s + _plan.loose_s:
			_with *= FIRE_KEEPS  # left behind by the scrap it was born on, so it stays with the rest of the hull
		_add(fire, _at, _out * _rng.randf_range(10.0, 50.0), birth_s, size, life_s, _rng.randf(), _rng.randf_range(0.3, 1.0), _with)
	box.position += s.origin
	# In the middle of a hull that goes round, else on it where it is nearest to its middle.
	var round_hull: bool = StationDeathPlan.goes_round(box)
	var middle: int = _nearest_place(section, box.get_center())
	for k: int in 4:
		var birth_s: float = s.opens_s + (0.35 + 0.5 * (k - 1)) * _plan.slow if k > 0 else s.opens_s
		_born_at(section, middle, birth_s)
		if round_hull:
			_at = _piece_at(s.on_drum, 0.0) * box.get_center()
			_with = Vector3.ZERO
		if k == 0:
			_add(&"drum_glow" if s.on_drum else &"glow", _at, Vector3.ZERO, birth_s, girth * 1.7, 4.5, 0.3, 0.5, _with)
			continue
		if round_hull:
			_at += _way() * minf(girth * 0.12, box.size.z * 0.5)
		_add(fire, _at, _way() * 20.0, birth_s, girth * _rng.randf_range(0.4, 0.56),
				minf(_rng.randf_range(3.0, 4.4), (_burnt_out_s(s) - birth_s) / _plan.slow + 0.9), _rng.randf(), 1.0, _with)


# What the fire in the bay throws out of the front.
func _lay_bay_scraps() -> void:
	var first: float = _plan.front_s(StationDeathPlan.FACE_Z)
	for k: int in 90:
		var big: bool = k % 8 == 0
		var way: Vector3 = (_way() * 1.1 + Vector3.FORWARD * _rng.randf()).normalized()
		var deep: Vector3 = _way() * Vector3(95.0, 95.0, 120.0)
		deep.z = absf(deep.z)
		_add_scrap(Vector3(0.0, 0.0, StationDeathPlan.BAY_Z) + deep, way * _rng.randf_range(50.0, 260.0 if big else 620.0),
				first + _rng.randf_range(-0.3, 1.2) * _plan.slow, _rng.randf_range(12.0, 30.0) if big else _rng.randf_range(2.0, 8.0),
				_rng.randf_range(3.5, 9.0), _rng.randf_range(0.7, 1.3))


# One step of what flies off section `section`: crumpled plates, and for every one of them a swarm of sparks that keeps close to the hull.
func _lay_section_scraps(section: int, step_at: int) -> void:
	var opens_s: float = _breakup.sections[section].opens_s
	for k: int in SCRAPS_A_STEP:
		var birth_s: float = opens_s + _rng.randf_range(-1.6, 2.2) * _plan.slow
		_born_at(section, _rng.randi() % StationDeathPlaces.A_SECTION, birth_s)
		var way: Vector3 = (_out + 0.7 * _way()).normalized()
		var big: bool = (k + step_at) % 12 == 0
		var speed: float = _rng.randf_range(25.0, 150.0) if big else 25.0 + 360.0 * pow(_rng.randf(), 2.0)
		_add_scrap(_at, way * speed, birth_s, _rng.randf_range(20.0, 52.0) if big else _rng.randf_range(4.0, 17.0), _rng.randf_range(4.0, 9.0),
				_rng.randf_range(0.55, 1.3), _drum, _with)


# One step of the last blast: all that is left of the hull in one fireball that dies down toward its middle.
func _lay_last_fire(step_at: int) -> void:
	for k: int in 10:
		var late: bool = step_at * 10 + k >= 64
		var birth_s: float = _plan.last_s + (_rng.randf_range(0.2, 2.2) if late else _rng.randf_range(-0.7, 0.5)) * _plan.slow
		_born_last(birth_s, _rng.randf_range(-7000.0, 1500.0) if late else clampf(_rng.randfn(-2000.0, 4200.0), -9200.0, 9000.0), 6, true)
		var fire: StringName = &"drum_fire" if _drum else &"fire"
		if late:
			_add(fire, _at, _way() * _rng.randf_range(10.0, 50.0), birth_s, _rng.randf_range(900.0, 1700.0), _rng.randf_range(5.0, 7.5), _rng.randf(),
					0.8, _with)
			continue
		var middling: float = 1.0 - clampf(absf(_at.z + 3000.0) / 12000.0, 0.0, 1.0)
		var out: Vector3 = (_way() + Vector3(_at.x, _at.y, 0.0).normalized()).normalized()
		_add(fire, _at, out * _rng.randf_range(20.0, 120.0), birth_s, _rng.randf_range(1000.0, 1750.0) * (0.7 + 0.5 * middling),
				_rng.randf_range(2.8, 4.6) + 2.0 * middling, _rng.randf(), 1.0, _with)


func _lay_last_glow() -> void:
	for glow: Array in [[-1.4, 9000.0, 9.5, 1.5, 0.7], [-3.5, 14000.0, 12.0, 0.22, 0.2]]:
		var birth_s: float = _plan.last_s + float(glow[0]) * _plan.slow
		_born_last(birth_s, -2800.0, 200, true)
		_add(&"drum_glow" if _drum else &"glow", _at, Vector3.ZERO, birth_s, float(glow[1]), float(glow[2]), float(glow[3]), float(glow[4]), _with)


func _lay_last_scraps(count: int) -> void:
	for k: int in count:
		var birth_s: float = _plan.last_s + _rng.randf_range(-0.2, 0.6) * _plan.slow
		_born_last(birth_s)
		var way: Vector3 = (_way() + (_at - Vector3(0.0, 0.0, -2800.0)) / 5200.0).normalized()
		var big: bool = _scraps_laid % 15 == 0
		var speed: float = _rng.randf_range(90.0, 380.0) if big else SHELL_MPS * (0.25 + 0.8 * sqrt(_rng.randf()))
		_add_scrap(_at, way * speed, birth_s, _rng.randf_range(60.0, 190.0) if big else _rng.randf_range(6.0, 24.0), _rng.randf_range(6.5, 10.0),
				_rng.randf_range(0.6, 1.3), _drum, _with)


# --- its nodes ---------------------------------------------------------------------------------------------------


func _make_noise() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 2
	noise.frequency = 0.075
	noise.seed = 11
	_noise = NoiseTexture3D.new()
	_noise.width = 48
	_noise.height = 48
	_noise.depth = 48
	_noise.seamless = true
	_noise.noise = noise  # the engine makes it on a thread of its own


func _material(shader: Shader) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = shader
	made.set_shader_parameter(&"noise_map", _noise)
	made.set_shader_parameter(NOW, NEVER)
	_materials.append(made)
	return made


func _place(node: GeometryInstance3D, node_name: String, material: ShaderMaterial, order: int) -> void:
	node.name = node_name
	node.material_override = material
	material.render_priority = order
	node.sorting_offset = 20.0 * _nodes.size()  # all share one middle: without it, rounding alone would pick the one on top, another every few frames
	node.custom_aabb = AABB(Vector3.ONE * -REACH_M, Vector3.ONE * 2.0 * REACH_M)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.visible = false
	add_child(node)
	_nodes.append(node)


func _make_batch(kind: StringName, shader: Shader) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.use_custom_data = true
	many.mesh = _scrap_mesh if shader == SCRAP else quad
	many.instance_count = _rows[kind].size() / STRIDE
	many.buffer = _rows[kind]
	_rows[kind] = PackedFloat32Array()
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	if shader == SCRAP and _scrap_material == null:
		_scrap_material = _material(shader)
	var material: ShaderMaterial = _scrap_material if shader == SCRAP else _material(shader)
	if String(kind).begins_with("drum_"):
		_on_drum.append(node)
	_place(node, String(kind).capitalize(), material, 1 if shader == SCRAP else 2 if shader == FIRE else 0)


# A small sheet of plating, crumpled: bent along its length and twisted.
func _make_sheet() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(0)
	for k: int in 4:
		for side: int in 2:
			for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
				var at := Vector2((k + corner.x) / 4.0, (side + corner.y) / 2.0)
				var bend: float = (at.x - 0.5) * 2.6 + 0.5 * sin(at.y * 5.0)
				var twist: float = (at.x - 0.5) * 1.5
				tool.set_uv(at)
				tool.add_vertex(Vector3(sin(bend) * 0.7, cos(bend) * 0.6 - 0.45 + 0.2 * sin(at.x * 9.0 + at.y * 4.0), 0.0) \
						+ Vector3(0.0, sin(twist), cos(twist)) * (at.y - 0.5))
	tool.generate_normals()
	_scrap_mesh = tool.commit()


func _make_shell() -> void:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 64
	ball.rings = 32
	_shell = MeshInstance3D.new()
	_shell.mesh = ball
	_shell_material = _material(SHELL)
	_place(_shell, "Shell", _shell_material, 0)
	_nodes.erase(_shell)


func _make_ring() -> void:
	var flat := QuadMesh.new()
	flat.size = Vector2.ONE * 2.0
	_ring = MeshInstance3D.new()
	_ring.mesh = flat
	_ring_material = _material(RING)
	_place(_ring, "Ring", _ring_material, 2)
	_nodes.erase(_ring)


# The fire's light on the hull: two lamps that walk with the fire, one in the bay, and the camera shot's own.
func _light() -> void:
	var rig: LightRig = LightRig.of(self)
	if rig == null:
		return
	while _lamps.size() < 4:
		var lamp := LightEmitter.new("station_death", LightEmitter.PRIORITY_EXPLOSION * 1000.0, Color(1.0, 0.62, 0.46), 0.0, 5200.0, 0.0)
		_lamps.append(lamp)
		rig.add_emitter(lamp)
	var pose: Transform3D = global_transform
	var z: float = _plan.front_z(age_s)
	var on: float = smoothstep(_plan.starts_s(), _plan.starts_s() + 0.4, age_s) * (1.0 - smoothstep(_plan.last_s, _plan.last_s + 4.0 * _plan.slow, age_s))
	var flicker: float = 0.8 + 0.2 * sin(age_s * 23.0) * sin(age_s * 13.7)
	_lamps[0].position = pose * Vector3(1500.0, 900.0, z - 500.0)
	_lamps[1].position = pose * Vector3(-1500.0, -700.0, z - 900.0)
	_lamps[0].energy = 1.5 * on * flicker
	_lamps[1].energy = 1.2 * on * flicker
	var flash: float = 0.0
	for f: Array in _plan.flashes:
		var since: float = age_s - float(f[0])
		flash = maxf(flash, smoothstep(0.0, 0.04, since) * exp(-5.0 * since) if since > 0.0 else 0.0)
	# In the bay: the red of its alarm before the fire, the blasts, then the fire itself.
	_lamps[2].position = pose * Vector3(0.0, 0.0, StationDeathPlan.FACE_Z - 260.0)
	_lamps[2].color = BAY_RED.lerp(Color(1.0, 0.62, 0.46), on)
	_lamps[2].omni_range = lerpf(520.0, 1700.0, on)
	_lamps[2].energy = maxf(0.5 + 1.2 * flash, 2.2 * on * (1.0 - smoothstep(5.0 * _plan.slow, 8.0 * _plan.slow, age_s)))
	_lamps[3].position = shot_eye + pose.basis * SHOT_LIGHT_OFFSET
	_lamps[3].color = SHOT_LIGHT
	_lamps[3].omni_range = 22000.0
	_lamps[3].energy = SHOT_LIGHT_ENERGY if shot_lit else 0.0
