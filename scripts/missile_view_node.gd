extends Node
## Films one guided round in the real game from the player's own camera, from the launch to its end: the player's ship fires it at a still
## target, or a friend beside the player does. It pictures the round at given distances from the ship it left, each twice in the same frozen
## frame, with and without the shots, and writes what became of it.
##
## Arguments after `--`: out=<dir> ship=<type> view=<cockpit|nearer|normal|farther> target=<type> range=<m> at=<distances from the ship it left, m>
## watch=<side: a camera abeam that follows the round, in daylight and with no HUD; quarter: the same from behind and nearer, for a fighter's> light=<deg the star stands off straight behind the camera>
## hud=<0: none> friend=<type of a ship beside the player that fires instead> clip=<save every Nth frame, 0: none> size=<width>x<height> long=<s at most>
## interceptors=<1: the target's shoot> side=<m the target stands abeam, not ahead> up=<m it stands above the nose>
## Run it with `--fixed-fps 60`, so that every frame is a tick.

const SETTLE_TICKS: int = 90

var options: Dictionary = {"out": "", "ship": "ea_thunderbolt", "view": "normal", "target": "ea_omega", "range": "4000", "at": "200,500,1000,2000,3000",
		"friend": "", "clip": "0", "size": "2560x1440", "long": "30", "interceptors": "0", "side": "0", "up": "0", "watch": "", "light": "0", "hud": "1"}
var main: Main
var source := FakeInputSource.new()
var guns: CapitalGuns
var notes: Array[Dictionary] = []
var watcher: Camera3D = null
var watched: Vector3 = Vector3.INF


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.encounters = false
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.player_ship = StringName(options["ship"])
	main.input_source = source
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred(&"current_scene", main)
	main.ready.connect(_start.call_deferred, CONNECT_ONE_SHOT)


func _start() -> void:
	var size: PackedStringArray = String(options["size"]).split("x")
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	get_tree().root.content_scale_size = Vector2i(int(size[0]), int(size[1]))
	Settings.set_value(&"adaptive_resolution", false)
	Settings.set_value(&"show_hud", options["hud"] != "0" and String(options["watch"]).is_empty())
	var view: String = options["view"]
	var lines: Array[String] = ["god on", "wave stop", "fps off", "camera %s" % ("cockpit" if view == "cockpit" else "chase")]
	if view != "cockpit":
		lines.append("chase_distance %s" % view)
	for line: String in lines:
		DebugConsole.registry.execute(line)
	await _ticks(10)  # until then the star stands where the scene file has it
	main.ship.reset_to(Transform3D(_away_from_light(), main.ship.global_position + Vector3(0.0, 60000.0, 0.0)))
	guns = CapitalGuns.attach(main.world)
	_shooter = main.ship
	await _ticks(10)
	var mark: CapitalShip = _bring(StringName(options["target"]), Factions.RAIDERS, Vector3(float(options["side"]), float(options["up"]), -float(options["range"])))
	CapitalBeams.of(main.world).hold(mark, true)
	guns.hold(mark, true)
	guns.hold_interceptors(mark, options["interceptors"] != "1")
	mark.damageable.invulnerable = true
	mark.section_hit.connect(func(section: String, info: HitInfo) -> void:
		print("[missile] strike on %s at tick %d, %s" % [section, _tick, info.cause]))
	await _ticks(SETTLE_TICKS)
	for node: Node in mark.find_children("*", "Targetable", true, false):
		if main.ship.targeting.select_id(node.get_instance_id()):
			break
	if String(options["friend"]).is_empty():
		await _choose_missiles()
	else:
		var friend: CapitalShip = _bring(StringName(options["friend"]), Factions.EARTH_ALLIANCE, Vector3(250.0, -60.0, -300.0))
		friend.damageable.invulnerable = true
		_shooter = friend
		CapitalBeams.of(main.world).hold(friend, true)
	await _film()
	FileAccess.open("%s/missile.json" % options["out"], FileAccess.WRITE).store_string(JSON.stringify({"options": options, "pictures": notes}, "\t"))
	get_tree().quit()


var _tick: int = 0
var _shooter: Node3D = null


func _away_from_light() -> Basis:
	var way: Vector3 = -main.space_environment.key_star.global_basis.z.normalized()
	var out: Basis = Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.95 else Vector3.RIGHT)
	return out.rotated(out.y, deg_to_rad(float(options["light"])))


func _ticks(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


# A ship of `type` at `place` in the player's frame, broadside on and still.
func _bring(type: StringName, faction: StringName, place: Vector3) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var out: CapitalShip = CapitalShip.create(type, faction, "Mark", rest)
	var nose: Basis = main.ship.global_basis
	var basis: Basis = nose.rotated(nose.y, 0.5 * PI)
	main.world.spawn(out, main.world.to_universe(main.ship.global_position + nose * place), basis)
	out.set_course(-basis.z, rest)
	return out


func _press(action: StringName) -> void:
	source.hold(action)
	await _ticks(2)
	source.hold(action, 0.0)
	await _ticks(2)


func _choose_missiles() -> void:
	for k: int in 8:
		if _chosen():
			break
		await _press(&"weapon_next")
	print("[missile] missiles chosen: %s" % _chosen())
	await _ticks(20)
	await _press(&"fire")


func _chosen() -> bool:
	if main.combatant.missiles != null:
		return main.combatant.missiles.selected
	return main.ship is FlownCapital and (main.ship as FlownCapital).weapons.mode == FlownWeapons.Mode.MISSILES


# Where the first round in flight is drawn, INF when there is none.
func _round() -> Vector3:
	var core: Object = SimCore.current().core
	for weapon: StringName in [&"ea_missile", &"ea_torpedo", &"drazi_missile", &"narn_tactical_missile", &"narn_rocket"]:
		var look: int = BoltMesh.look_for(WeaponSpec.of_weapon(weapon))
		var rows: PackedFloat32Array = core.bolt_transforms(look, 1.0, 1.0, Basis.IDENTITY, 0, 0.0)
		for k: int in rows.size() / 12:
			if rows[12 * k] != 0.0 or rows[12 * k + 1] != 0.0 or rows[12 * k + 2] != 0.0:
				return Vector3(rows[12 * k + 3], rows[12 * k + 7], rows[12 * k + 11])
	return Vector3.INF


# The camera abeam, on the star's side: on the round, with the ship it left in the picture as it comes out, then close by.
func _watch(at: Vector3) -> void:
	if at != Vector3.INF:
		watched = at
	if String(options["watch"]).is_empty() or watched == Vector3.INF:
		return
	var nose: Basis = main.ship.global_basis
	if watcher == null:
		watcher = Camera3D.new()
		watcher.far = 200000.0
		watcher.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		main.world.add_child(watcher)
	watcher.current = true
	var side: float = signf(nose.x.dot(main.space_environment.key_star.global_basis.z))
	var out_m: float = absf((watched - _shooter.global_position).dot(nose.z))
	var middle: Vector3 = watched.lerp(_shooter.global_position, 0.4 * (1.0 - smoothstep(100.0, 500.0, out_m)))
	var quarter: bool = options["watch"] == "quarter"
	var off: Vector3 = Vector3(side * 900.0, 500.0, 1100.0) if quarter else Vector3(side * 1500.0, 350.0, 250.0)
	watcher.global_position = middle + nose * off
	watcher.look_at(middle, nose.y)
	var across_m: float = lerpf(50.0, 150.0, smoothstep(100.0, 900.0, out_m)) if quarter else lerpf(620.0, 300.0, smoothstep(200.0, 700.0, out_m))
	watcher.fov = rad_to_deg(2.0 * atan(0.5 * across_m / off.length()))


func _film() -> void:
	var wanted: Array = Array(String(options["at"]).split(",", false)).map(func(m: String) -> float: return float(m))
	var every: int = int(options["clip"])
	var seen: bool = false
	var last_m: float = 0.0
	var after: int = 0
	for t: int in roundi(float(options["long"]) * 60.0):
		_tick = t
		_watch(_round())
		await RenderingServer.frame_post_draw
		if every > 0 and t % every == 0:
			var frame: Image = get_tree().root.get_texture().get_image()
			frame.convert(Image.FORMAT_RGB8)
			frame.save_jpg("%s/clip_%04d.jpg" % [options["out"], t / every], 0.92)
		var at: Vector3 = _round()
		if at == Vector3.INF:
			if seen:
				after += 1
				if after == 1:
					print("[missile] gone at tick %d, %.0f m from its ship" % [t, last_m])
				if after > 150:
					break
			continue
		var camera: Camera3D = get_tree().root.get_camera_3d()
		if not seen:
			print("[missile] first seen at tick %d" % t)
		seen = true
		last_m = at.distance_to(_shooter.global_position)
		if not wanted.is_empty() and last_m >= float(wanted[0]):
			await _picture_pair(camera, float(wanted.pop_front()))


# The frozen frame with the shots and without them.
func _picture_pair(camera: Camera3D, distance_m: float) -> void:
	get_tree().paused = true
	var spot: Vector2 = camera.unproject_position(_round())
	var with_shot: Image = await _picture()
	_show_shots(false)
	var without: Image = await _picture()
	_show_shots(true)
	get_tree().paused = false
	var stem: String = "at_%04.0f" % distance_m
	for pair: Array in [[with_shot, "on"], [without, "off"]]:
		(pair[0] as Image).convert(Image.FORMAT_RGB8)
		(pair[0] as Image).save_png("%s/%s_%s.png" % [options["out"], stem, pair[1]])
	notes.append({"file": stem, "distance_m": distance_m, "x": spot.x, "y": spot.y})


func _picture() -> Image:
	for i: int in 3:
		await RenderingServer.frame_post_draw
	return get_tree().root.get_texture().get_image()


func _show_shots(on: bool) -> void:
	for child: Node in SimCore.current().get_children(true):
		if child is BoltMesh:
			(child as BoltMesh).visible = on
