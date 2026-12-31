extends Node
## Photographs one shot of every weapon in the game (`scripts/shot_roster.gd`) from the chase camera of one ship, in the real game with its
## own bloom, exposure and settings, for `scripts/shot_probe.sh`. Each shot is drawn the way the game draws it (a bolt row of the core, a line
## of `BeamDraw` with the tubes its mount has) half way from its attacker to the ship, and pictured twice in the same frozen frame, with and
## without it: `tools/refview/shots.py` measures the difference.
##
## Arguments after `--`: out=<dir> ship=<type, or largest or smallest> distance=<nearer|normal|farther> views=<sky,planet,hull,close>
## weapons=<ids, all without> places=<how many places a shot is pictured at, a part of a pixel apart> like=<shots.json of an earlier run: each
## shot where it was there, so that two looks are seen before the same background>

const Roster := preload("res://scripts/shot_roster.gd")
const SETTLE_S: float = 5.0
## What is kept of a picture round a shot, px, and how near the screen's edge a shot may be.
const WINDOW := Vector2i(480, 320)
const EDGE_PX: float = 250.0
## The ticks a bolt flies before its picture, and how many of its lengths it covers in them, so that its tail is out: it is slowed down for
## it, since a picture does not show how fast it flies.
const FLIGHT_TICKS: int = 12
const FLIGHT_LENGTHS: float = 1.5
## Shares of the way from the ship to the attacker a shot is looked for at; and in the `close` view, how far off the ship it is, m.
const SHARES: Array[float] = [0.5, 0.25, 0.1, 0.03, 0.01, 0.003]
const CLOSE_M: float = 25.0
## Every ship nearer than this is a real body, m.
const ALL_NEAR_M: float = 200000.0
## Where on a pixel each picture of a shot has it, so that a thin one is not judged by luck.
const ON_PIXEL: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(0.5, 0.25), Vector2(0.25, 0.6), Vector2(0.75, 0.8)]
const PLANET: StringName = &"epsilon_iii"
const PAST_PLANET_DEG: float = 75.0

var options: Dictionary = {"out": "", "ship": "largest", "distance": "farther", "views": "sky,planet,hull", "weapons": "", "places": "4", "like": ""}
var main: Main
var notes: Array[Dictionary] = []
var _attacker: CapitalShip = null
var _places: Dictionary = {}  # by view and reach
var _earlier: Dictionary = {}  # the same, of an earlier run


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	if options["ship"] == "largest":
		options["ship"] = String(Roster.largest_flown())
	elif options["ship"] == "smallest":
		options["ship"] = String(Roster.smallest_flown())
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.encounters = false
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.player_ship = StringName(options["ship"])
	main.input_source = FakeInputSource.new()
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred(&"current_scene", main)
	main.ready.connect(_start.call_deferred, CONNECT_ONE_SHOT)


func _start() -> void:
	for line: String in ["god on", "wave stop", "camera chase", "chase_distance %s" % options["distance"], "fps off"]:
		DebugConsole.registry.execute(line)
	Settings.change(&"chase_distance", StringName(options["distance"]))
	Settings.set_value(&"tier_radius_m", ALL_NEAR_M)  # an attacker that comes back from the low-attention tier shows itself again
	for layer: Node in main.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + Vector3(0.0, 60000.0, 0.0)))
	CapitalGuns.attach(main.world)
	CapitalBeams.attach(main.world)
	BeamDraw.attach(main.world).process_mode = Node.PROCESS_MODE_ALWAYS
	if main.ship is FlownCapital:
		CapitalGuns.of(main.world).hold((main.ship as FlownCapital).capital, true)
		CapitalBeams.of(main.world).hold((main.ship as FlownCapital).capital, true)
	await get_tree().create_timer(SETTLE_S).timeout
	Engine.physics_ticks_per_second = 480  # eight times as fast, tick for tick the same
	Engine.time_scale = 8.0
	Engine.max_physics_steps_per_frame = 32
	if not String(options["like"]).is_empty():
		for shot: Dictionary in JsonFile.object_if_any(options["like"])["shots"]:
			_earlier["%s %.0f" % [shot["view"], shot["reach_m"]]] = shot
	var carriers: Dictionary = Roster.carriers()
	var wanted: PackedStringArray = String(options["weapons"]).split(",", false)
	for view: String in String(options["views"]).split(",", false):
		await _face(view == "planet")
		for weapon: String in carriers:
			if wanted.is_empty() or wanted.has(weapon):
				await _shoot(weapon, String(carriers[weapon][0]), view)
	var root: Viewport = get_tree().root
	var camera: Camera3D = root.get_camera_3d()
	FileAccess.open("%s/shots.json" % options["out"], FileAccess.WRITE).store_string(JSON.stringify({"ship": options["ship"],
			"size_m": Roster.size_m(StringName(options["ship"])), "camera_m": camera.global_position.distance_to(main.ship.global_position),
			"fov": camera.fov, "screen": [root.size.x, root.size.y], "carriers": carriers, "missing": Roster.missing(), "shots": notes}, "\t"))
	print("[shots] %d pictures from %s, camera %.0f m off, %s" % [notes.size(), options["ship"],
			camera.global_position.distance_to(main.ship.global_position), RenderingServer.get_video_adapter_name()])
	get_tree().quit()


# Turns the ship so that its camera looks at the planet, or else away from the sun, which lights the hull, and past the planet.
func _face(at_planet: bool) -> void:
	var placed: ScaledPlacement = main.services.space_environment.scaled_space.placement_of(PLANET)
	var planet: Vector3 = placed.direction.normalized() if placed != null else Vector3.FORWARD
	var way: Vector3 = planet
	if not at_planet:
		way = -main.space_environment.key_star.global_basis.z.normalized()
		if way.angle_to(planet) < deg_to_rad(PAST_PLANET_DEG):
			var aside: Vector3 = planet.cross(way).normalized() if planet.cross(way).length() > 0.01 else planet.cross(Vector3.UP).normalized()
			way = planet.rotated(aside, deg_to_rad(PAST_PLANET_DEG))
	main.ship.reset_to(Transform3D(Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.95 else Vector3.RIGHT), main.ship.global_position))
	await _ticks(240)


func _ticks(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _shoot(weapon: String, hull: String, view: String) -> void:
	var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(weapon))
	var reach: float = Roster.range_m(spec, StringName(hull))
	var place: Dictionary = await _place_for(view, reach)
	place["reach_m"] = reach
	if not place.has("way"):
		print("[shots] %s, %s: no place for it in the picture" % [view, weapon])
		return
	var camera: Camera3D = get_tree().root.get_camera_3d()
	var aim: Vector3 = main.ship.global_position
	var way: Vector3 = place["way"]
	var beam: bool = spec.beam_kind != WeaponSpec.BEAM_NONE
	if beam and not spec.is_lance():
		await _bring(StringName(hull), aim + way * (reach + main.ship.bounding_radius()), -way)
	for k: int in 1 if view == "close" else clampi(int(options["places"]), 1, ON_PIXEL.size()):
		var depth: float = (place["at"] as Vector3).distance_to(camera.global_position)
		var pixel: float = 2.0 * depth * tan(deg_to_rad(camera.fov) * 0.5) / get_tree().root.size.y
		var at: Vector3 = place["at"] + (camera.global_basis.x * ON_PIXEL[k].x + camera.global_basis.y * ON_PIXEL[k].y) * pixel
		if beam:
			await _ticks(1)
			get_tree().paused = true
			if _attacker != null:
				_attacker.visible = view != "hull"  # it stands between the camera and its own shot there
			_redraw_bolts()
			_draw_beam(spec, weapon, at + way * reach * 0.5, at - way * reach * 0.5)
		else:
			var look: int = BoltMesh.look_for(spec)
			var length: float = BoltMesh.tail_m(look) * BoltMesh.drawn_scale(look, Projectile.visual_scale)
			var velocity: Vector3 = -way * length * FLIGHT_LENGTHS * 60.0 / FLIGHT_TICKS
			var sim: SimCore = SimCore.current()
			var id: int = sim.add_bolt(at - velocity * FLIGHT_TICKS / 60.0, velocity, Factions.NEUTRAL, 0, spec, SimClock.now())
			await _ticks(FLIGHT_TICKS)
			get_tree().paused = true
			_redraw_bolts()
			at = _bolt_at(look, at)
			await _picture_pair(weapon, hull, view, k, at, place, depth)
			get_tree().paused = false
			sim.spend_bolt(id)
			await _ticks(2)
			continue
		await _picture_pair(weapon, hull, view, k, at, place, depth)
		BeamDraw.of(main.world).set_lines([] as Array[BeamDraw.Line])
		get_tree().paused = false
	if _attacker != null:
		_attacker.queue_free()
		_attacker = null
		await _ticks(4)


# Where the one bolt of `look` nearest `about` is drawn.
func _bolt_at(look: int, about: Vector3) -> Vector3:
	var core: Object = SimCore.current().core
	var count: int = int(core.bolt_instances(look))
	if count == 0:
		return about
	var buffer: PackedFloat32Array = core.bolt_transforms(look, 1.0, 1.0, Basis.IDENTITY, count, 0.0)
	var best: Vector3 = Vector3.INF
	for i: int in count:
		var at := Vector3(buffer[i * 12 + 3], buffer[i * 12 + 7], buffer[i * 12 + 11])
		if at.distance_squared_to(about) < best.distance_squared_to(about):
			best = at
	return best


# The hull that carries a beam, held still at its place: its mount says how many tubes the beam has.
func _bring(hull: StringName, at: Vector3, nose: Vector3) -> void:
	_attacker = CapitalShip.create(hull, Factions.NEUTRAL, "SHOT CHECK", Vector3.ZERO)
	if _attacker == null:
		return
	var up: Vector3 = Vector3.UP if absf(nose.y) < 0.95 else Vector3.RIGHT
	main.world.spawn(_attacker, main.world.to_universe(at), Basis.looking_at(nose, up))
	CapitalGuns.of(main.world).hold(_attacker, true)
	CapitalBeams.of(main.world).hold(_attacker, true)
	await _ticks(4)


func _draw_beam(spec: WeaponSpec, weapon: String, from: Vector3, to: Vector3) -> void:
	var lines: Array[BeamDraw.Line] = []
	if _attacker == null:
		lines.append(BeamDraw.Line.new(from, to, spec.bolt_color, spec.beam_width_m))
	else:
		var beams: CapitalBeams = CapitalBeams.of(main.world)
		for index: int in beams.beams_of(_attacker):
			if String(beams._mounts[index]["weapon"]) == weapon:
				lines = beams._tubes(index, from, to)
				break
	for line: BeamDraw.Line in lines:
		line.on_s = 1.0
	BeamDraw.of(main.world).set_lines(lines)


# A place for a shot in `view`: on its way in, inside the picture, before what the view asks for. `{}` when there is none.
func _place_for(view: String, reach: float) -> Dictionary:
	var key: String = "%s %.0f" % [view, reach]
	if _places.has(key):
		return _places[key]
	if _earlier.has(key):
		var camera_now: Camera3D = get_tree().root.get_camera_3d()
		var found: Dictionary = _earlier[key]
		var toward: Vector3 = (camera_now.global_basis * (str_to_var(found["seen_from"]) as Vector3)).normalized()
		var off_m: float = main.ship.bounding_radius() + (CLOSE_M if view == "close" else reach * float(found["share"]))
		_places[key] = {"way": toward, "at": main.ship.global_position + toward * off_m, "share": found["share"], "behind": found["behind"],
				"seen_from": found["seen_from"]}
		return _places[key]
	get_tree().paused = true
	var picture: Image = await _picture()
	get_tree().paused = false
	picture.convert(Image.FORMAT_RGB8)
	var camera: Camera3D = get_tree().root.get_camera_3d()
	var ship: Vector3 = main.ship.global_position
	var radius: float = main.ship.bounding_radius()
	var screen := Rect2(Vector2.ZERO, Vector2(get_tree().root.size)).grow(-EDGE_PX)
	var best: Dictionary = {}
	var best_score: float = -INF
	for share: float in ([0.0] if view == "close" else SHARES):
		for turn: int in 24:
			for lift: int in range(1, 12):
				var cone: float = deg_to_rad(lift * 8.0) * (1.0 if view != "hull" else 0.5)
				var axis: Vector3 = Vector3.BACK if view == "hull" else Vector3.FORWARD
				var way: Vector3 = camera.global_basis * (axis.rotated(Vector3.RIGHT, cone).rotated(Vector3.BACK, TAU * turn / 24.0))
				var at: Vector3 = ship + way * (radius + (CLOSE_M if view == "close" else reach * share))
				if camera.is_position_behind(at):
					continue
				var spot: Vector2 = camera.unproject_position(at)
				if not screen.has_point(spot):
					continue
				if view == "hull" and not _is_hull_behind(camera, at):
					continue
				var light: Vector2 = _light_round(picture, Vector2i(spot))
				var score: float = -light.y if view == "sky" or view == "close" else light.x - light.y * 0.5
				if score > best_score:
					best_score = score
					best = {"way": way, "at": at, "share": share, "behind": light.x}
		if not best.is_empty():
			break
	if not best.is_empty():
		best["seen_from"] = var_to_str(camera.global_basis.inverse() * (best["way"] as Vector3))
	_places[key] = best
	return best


# Whether the ship's own hull lies behind `at`, seen from the camera.
func _is_hull_behind(camera: Camera3D, at: Vector3) -> bool:
	var eye: Vector3 = camera.global_position
	var query := PhysicsRayQueryParameters3D.create(at, eye + (at - eye).normalized() * camera.far)
	var struck: Dictionary = camera.get_world_3d().direct_space_state.intersect_ray(query)
	return not struck.is_empty() and main.ship.own_bodies().has(struck["collider"])


# The mean brightness round `spot` in the picture, and the brightest there, 0 to 1.
func _light_round(picture: Image, spot: Vector2i) -> Vector2:
	var sum: float = 0.0
	var most: float = 0.0
	for y: int in range(-32, 33, 8):
		for x: int in range(-32, 33, 8):
			var light: float = picture.get_pixelv(spot + Vector2i(x, y)).get_luminance()
			sum += light
			most = maxf(most, light)
	return Vector2(sum / 81.0, most)


# The screen, once what was changed is drawn.
func _picture() -> Image:
	for i: int in 3:
		await RenderingServer.frame_post_draw
	return get_tree().root.get_texture().get_image()


# The frozen frame with the shot and without it.
func _picture_pair(weapon: String, hull: String, view: String, k: int, at: Vector3, place: Dictionary, depth: float) -> void:
	var with_shot: Image = await _picture()
	_show_shots(false)
	var without: Image = await _picture()
	_show_shots(true)
	var spot: Vector2 = get_tree().root.get_camera_3d().unproject_position(at)
	var stem: String = "%s_%s_%d" % [view, weapon, k]
	var window := Rect2i(Vector2i(spot) - WINDOW / 2, WINDOW).intersection(Rect2i(Vector2i.ZERO, with_shot.get_size()))
	var whole: bool = view == "close"
	for pair: Array in [[with_shot, "on"], [without, "off"]]:
		var kept: Image = pair[0] if whole else (pair[0] as Image).get_region(window)
		kept.convert(Image.FORMAT_RGB8)
		kept.save_png("%s/%s_%s.png" % [options["out"], stem, pair[1]])
	var origin: Vector2 = Vector2.ZERO if whole else Vector2(window.position)
	notes.append({"weapon": weapon, "hull": hull, "view": view, "place": k, "file": stem, "x": spot.x - origin.x, "y": spot.y - origin.y,
			"camera_m": depth, "share": place["share"], "seen_from": place["seen_from"], "reach_m": place["reach_m"], "behind": place["behind"], "beam": WeaponSpec.of_weapon(StringName(weapon)).beam_kind})


func _show_shots(on: bool) -> void:
	BeamDraw.of(main.world).visible = on
	for child: BoltMesh in _bolt_meshes():
		child.visible = on


# Draws the bolts there are now: this clock runs several ticks a frame, so the last frame before the pause may have missed one.
func _redraw_bolts() -> void:
	for child: BoltMesh in _bolt_meshes():
		child.update()


func _bolt_meshes() -> Array[BoltMesh]:
	var out: Array[BoltMesh] = []
	out.assign(SimCore.current().get_children(true).filter(func(child: Node) -> bool: return child is BoltMesh))
	return out
