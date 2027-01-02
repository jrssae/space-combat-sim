class_name StationDeathDirector
extends Node
## Plays the station's destruction: its break-up (`StationBreakup`) and the fire round it (`StationDeathFx`) by one `StationDeathPlan`, and
## the camera shot that goes with it. What it needs is made ahead, so nothing is built in the frame it dies: behind the loading screen, or,
## for a station that comes later or a scene without that screen, a little every frame once it stands. The station itself stays until its
## fire is out, out of play from the first moment: no target, no beacon, nothing a bolt hits; its hull stops being solid as each section
## goes. Then it leaves the world, and only its wreckage is left.
##
## Console: command and provider `stationdeath` (`play <variant>` with its shot, `destroy` as a fight would, `status`, `restore`).

## The station is lost, and its destruction has begun. Not for the console's `play`, which only shows it.
signal lost(station: Station)

const NODE_NAME: StringName = &"StationDeathDirector"
const PROVIDER: StringName = &"stationdeath"
const ACTIONS: Array[StringName] = [&"status", &"play", &"destroy", &"restore"]
## How long after the station stands the making begins, and how long it may take of a frame, microseconds.
const PREPARE_AFTER_S: float = 1.0
const PREPARE_US: int = 1500
## Frames the renderer is shown everything, unseen, to make its pipelines.
const WARM_FRAMES: int = 4
## How fast the wreckage goes dark, s (to a third of its glow).
const COOLS_S: float = 4.5
const SHOT_ACTOR: String = "station"
## The actor of the far views: on the station, its -z toward the planet, so a camera on its +z side has the planet behind the fire.
const FAR_SIDE: String = "far_side"
## In the shot a blast is heard from no farther than this, m: the camera stands kilometers off, and the picture is full of fire.
const HEARD_FROM_M: float = 260.0

var services: GameServices = null
var plan: StationDeathPlan = null
var breakup: StationBreakup = null
var fx: StationDeathFx = null
var playing: bool = false
var age_s: float = 0.0
## The longest step of the making, and the first frame's cost once it plays, microseconds (readouts).
var prepare_max_us: int = 0
var prepare_longest: String = ""
var start_us: int = 0
var advance_max_us: int = 0

# How many times the destruction was shown in this session, and the variant shown last: the next one is another.
static var _times: int = 0
static var _last_shown: StringName = &""

var _station: Station = null
var _stood_s: float = 0.0
var _warm_left: int = 0
var _was_s: float = 0.0
var _wreckage: Array[MeshInstance3D] = []
var _wreck_age_s: float = 0.0
var _with_shot: bool = false
var _sounds_played: int = 0
var _fx_listed: bool = false  # the fire's work is known only once the break-up's sections are made


func _init() -> void:
	name = NODE_NAME
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _ready() -> void:
	# Built now, while the flight loads, not in the frame that first uses each.
	for shader: Shader in [StationBreakup.SHADER, StationDeathFx.GLOW, StationDeathFx.FIRE, StationDeathFx.SCRAP, StationDeathFx.SHELL, StationDeathFx.RING]:
		shader.get_rid()
	StationDeathPlaces.load_all()
	if services.director != null:
		services.director.station_destroyed.connect(_on_station_destroyed)
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _physics_process(delta: float) -> void:
	if playing:
		_was_s = age_s
		age_s += delta


func _process(delta: float) -> void:
	_cool(delta)
	if playing:
		_draw()
		return
	var now: Station = services.far_props.station if services.far_props != null else null
	if now != _station:
		_let_go()
		_station = now
		_stood_s = 0.0
	if _station == null or not is_instance_valid(_station) or _station.is_destroyed():
		return
	_stood_s += delta
	if _stood_s >= PREPARE_AFTER_S:
		_prepare_some(PREPARE_US)


## Makes the destruction the station in play would have ready now, behind the loading screen: up to a second of work that would else
## slow every frame of a flight's first half minute.
func make_at_load() -> void:
	_station = services.far_props.station if services.far_props != null else null
	if _station == null or _station.is_destroyed():
		return
	prepare_now(_drawn_variant())
	_stood_s = PREPARE_AFTER_S  # the renderer is shown it in the first frames


## Makes the break-up of `variant` ready now, whatever it costs (the console's; play has it made ahead).
func prepare_now(variant: StringName) -> bool:
	if plan == null or plan.id != variant:
		_let_go()
		_begin_making(variant)
	if plan == null:
		return false
	while not _is_made():
		_prepare_some(1000000)
	return true


## Destroys the station and plays `variant` with its shot. Empty, or why not.
func play(variant: StringName) -> String:
	_station = services.far_props.station if services.far_props != null else null
	if _station == null or playing:
		return "no station in play" if _station == null else "it is coming apart already"
	if not StationDeathPlan.names().has(String(variant)):
		return "no variant %s (%s)" % [variant, ", ".join(StationDeathPlan.names())]
	if not prepare_now(variant):
		return "the variant did not load"
	_with_shot = true
	destroy(_station)
	return ""


## Destroys `station` now, its reactor going up as a fight's last hit would have it.
static func destroy(station: Station) -> void:
	var damage: StationDamage = station.damage
	if damage != null and not station.is_destroyed():
		station.damage_section(maxi(damage.kinds.find(CapitalSection.REACTOR), 0), damage.hull_max * 4.0)


## Takes `station` out of play for good while it comes apart: no target, no beacon, no bay to steer for, nothing a shot lands on or a pilot
## is told of. Its hull stays solid until each section goes (`StationBreakup`).
static func leave_play(station: Station) -> void:
	for marker: Node3D in [station.targetable, station.docking_bay, station.cargo_bay]:
		marker.visible = false
	for beacon: Targetable in [station.targetable, station.docking_bay.targetable, station.cargo_bay.targetable]:
		beacon.broadcast_range_m = 0.0
	station.surfaces.clear(station.get_instance_id(), station.drum_body)


## The node `station`'s pictures hang from, drawn at any distance (`FarProp`); null before it is dressed for the far field.
static func far_look(station: Station) -> Node3D:
	var far: FarProp = FarProp.of(station)
	return far.look if far != null else null


func _on_station_destroyed(station: Station) -> void:
	if playing:
		return
	_station = station if _station == null else _station
	if station == _station:
		_begin(station)
	if not _with_shot:
		lost.emit(station)
	elif playing:
		film(false)
	_with_shot = false


## Films the destruction with its plan's shot, which nothing but clearing `CameraRig.last_shot` takes off the screen while `last`.
func film(last: bool = true) -> void:
	if not playing or services.camera_rig == null:
		return
	_times += 1
	_last_shown = plan.id
	services.camera_rig.play_shot(plan.shot, _actor_pose, _origin_to_local)
	services.camera_rig.last_shot = last


func _begin(station: Station) -> void:
	var began: int = Time.get_ticks_usec()  # a readout only
	if plan == null:
		_begin_making(_drawn_variant())
	while plan != null and not _is_made():
		_prepare_some(1000000)
	if plan == null:
		return
	playing = true
	age_s = 0.0
	_was_s = 0.0
	_sounds_played = 0
	advance_max_us = 0
	fx.show_all(true)
	breakup.show_unseen(false)  # it may die while they are still shown to the renderer
	leave_play(station)
	start_us = Time.get_ticks_usec() - began


func _draw() -> void:
	if not is_instance_valid(_station):
		_end()
		return
	var began: int = Time.get_ticks_usec()  # a readout only
	var now: float = lerpf(_was_s, age_s, Engine.get_physics_interpolation_fraction())
	breakup.advance(now)
	fx.shot_lit = services.camera_rig != null and services.camera_rig.is_playing_shot() and services.camera_rig.playing_shot() == plan.shot
	if fx.shot_lit:
		fx.shot_eye = services.camera_rig.active_camera().global_position
	var sun: DirectionalLight3D = services.space_environment.key_star if services.space_environment != null else null
	if sun != null:
		fx.advance(now, sun.global_basis.z, sun.light_color.srgb_to_linear() * sun.light_energy)
	else:
		fx.advance(now)
	advance_max_us = maxi(advance_max_us, Time.get_ticks_usec() - began)
	_sound()
	if age_s >= plan.over_s:
		_end()


# Plays the plan's blasts as their moments come, each from where the fire stands then.
func _sound() -> void:
	while _sounds_played < plan.sounds.size() and float((plan.sounds[_sounds_played] as Array)[0]) <= age_s:
		var row: Array = plan.sounds[_sounds_played]
		_sounds_played += 1
		if services.audio == null:
			continue
		var at: Vector3 = _station.global_transform * Vector3(0.0, 0.0, plan.front_z(age_s))
		if services.camera_rig != null and services.camera_rig.is_playing_shot():
			var ear: Vector3 = services.audio.ear.camera  # a shot is heard from its camera
			at = ear + (at - ear).limit_length(HEARD_FROM_M)
		services.audio.play(StringName(str(row[1])), at, float(row[2]), float(row[3]))


# The fire is out: the station leaves the world, its wreckage stays.
func _end() -> void:
	playing = false
	_let_go()
	if services.far_props != null and services.far_props.station == _station:
		services.far_props.lose_station()
	_station = null


# --- making it ahead ---------------------------------------------------------------------------------------------


func _drawn_variant() -> StringName:
	return StationDeathPlan.drawn(hash([services.scenario_seed, _times]), _last_shown)


func _begin_making(variant: StringName) -> void:
	plan = StationDeathPlan.load_variant(variant)
	if plan == null or far_look(_station) == null:
		plan = null
		return
	breakup = StationBreakup.new()
	breakup.prepare(_station, plan)
	breakup.wrecked.connect(func(picture: MeshInstance3D) -> void:
		_wreckage.append(picture)
		_wreck_age_s = 0.0)
	far_look(_station).add_child(breakup)
	fx = StationDeathFx.new()
	far_look(_station).add_child(fx)
	_warm_left = WARM_FRAMES + 1


func _prepare_some(budget_us: int) -> void:
	if plan == null:
		_begin_making(_drawn_variant())
		return
	var began: int = Time.get_ticks_usec()  # how much of a frame it takes, never gameplay time
	while Time.get_ticks_usec() - began < budget_us and not _is_made():
		var step_began: int = Time.get_ticks_usec()
		if not breakup.is_ready():
			if not breakup.step():
				fx.prepare(plan, breakup)
				_fx_listed = true
		else:
			fx.step()
		var took: int = Time.get_ticks_usec() - step_began
		if took > prepare_max_us:
			prepare_max_us = took
			prepare_longest = "%s, %d left" % [fx.doing if breakup.is_ready() else breakup.doing, breakup.left() + fx.left()]
	if _is_made() and _warm_left > 0 and not playing:
		_warm_left -= 1
		breakup.show_unseen(_warm_left > 0)
		fx.show_all(_warm_left > 0)


func _is_made() -> bool:
	return breakup != null and breakup.is_ready() and _fx_listed and fx.is_ready()


func _let_go() -> void:
	for node: Node in [breakup, fx]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	breakup = null
	fx = null
	plan = null
	_fx_listed = false


# The wreckage goes from glowing to dark.
func _cool(delta: float) -> void:
	if _wreckage.is_empty():
		return
	_wreck_age_s += delta
	var heat: float = 0.9 * exp(-_wreck_age_s / COOLS_S)
	for picture: Variant in _wreckage:
		if is_instance_valid(picture):
			(picture as MeshInstance3D).set_instance_shader_parameter(&"break_heat", heat)
			(picture as MeshInstance3D).set_instance_shader_parameter(&"burn", lerpf(0.42, 0.3, heat))
	if _wreck_age_s >= 8.0 * COOLS_S:
		_wreckage.clear()


func _actor_pose(actor: String) -> Variant:
	if not is_instance_valid(_station):
		return null
	var home: Transform3D = _station.get_global_transform_interpolated()
	match actor:
		SHOT_ACTOR:
			return home
		FAR_SIDE:
			return StationDeathPlan.far_side(home, _way_to_planet())
	return null


# The way from the station to the planet it orbits, in the World's frame.
func _way_to_planet() -> Vector3:
	var host: StarSystemHost = services.star_system
	var rel: PackedFloat64Array = host.system.relative_state(StarSystemHost.CENTRE, StarSystemHost.DEFAULT_ANCHOR, services.world.system_time()) \
			if host != null and host.system != null and host.system.is_valid() else PackedFloat64Array()
	if rel.size() < 3:
		return Vector3.DOWN
	var seen: PackedFloat64Array = ScaledPlacement.to_game(rel)
	return Vector3(seen[0], seen[1], seen[2]).normalized()


func _origin_to_local(offset: PackedFloat64Array) -> Vector3:
	return services.world.universe_to_local(UniversePos.new(offset[0], offset[1], offset[2], services.world.origin.system_id))


# --- console -----------------------------------------------------------------------------------------------------


func describe() -> String:
	if playing:
		return "%s, %.1f s of %.1f s" % [plan.id, age_s, plan.over_s]
	return "%s ready" % plan.id if plan != null and _is_made() else "being made" if plan != null else "nothing to play"


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"state": {"get": describe, "doc": "The station's destruction: which one is ready, or how far it has played"},
		&"playing": {"get": func() -> bool: return playing, "type": TYPE_BOOL, "doc": "The station is coming apart"},
		&"prepare_max_us": {"get": func() -> int: return prepare_max_us, "doc": "The longest single step of making it ahead, us"},
		&"prepare_longest": {"get": func() -> String: return prepare_longest, "doc": "Which step that was"},
		&"start_us": {"get": func() -> int: return start_us, "doc": "What starting it cost the frame the station died, us"},
		&"advance_max_us": {"get": func() -> int: return advance_max_us, "doc": "The costliest frame of its script since, us"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"The station's destruction: status, play <variant> (with its camera shot), destroy (as a fight would), restore (a whole station again)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status"), ConsoleArg.string_optional(&"variant")]), _cmd, self)


func _cmd(args: Dictionary) -> ConsoleResult:
	var station: Station = services.far_props.station if services.far_props != null else null
	match StringName(args[&"action"]):
		&"play":
			var variant: String = str(args[&"variant"]) if args[&"variant"] != null else String(_drawn_variant())
			var why: String = play(StringName(variant))
			return ConsoleResult.failure("stationdeath: %s" % why) if not why.is_empty() else ConsoleResult.line("playing %s" % variant)
		&"destroy":
			if station == null or station.is_destroyed():
				return ConsoleResult.failure("stationdeath: no station to destroy")
			destroy(station)
			return ConsoleResult.line("the station is destroyed")
		&"restore":
			if playing:
				_end()
			if services.far_props.station != null:
				return ConsoleResult.failure("stationdeath: the station stands")
			services.far_props.toggle_station()
			return ConsoleResult.line("the station stands again")
	return ConsoleResult.line(describe())
