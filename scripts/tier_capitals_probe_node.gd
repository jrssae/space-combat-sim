extends Node
## Capitals at the low-attention tier's edge in the running game: what the handover shows and what a far fleet costs. The game's
## main scene with the player alone and its scenery hidden, real `CapitalShip`s spawned round the player, and the tier's
## own director handing them over (`tier_radius_m` moves the edge). Run it on the real renderer: scripts/tier_capitals_probe.sh.
##
## Arguments after `--`: out=<dir> settle=<frames> hulk=<0|1> phases=<phase,...>. A phase is
## `<type>@<km>@<fov>[@<yaw degrees>]`: one ship photographed as its body, one frame after it went into the tier, half a second
## later in the tier, and one frame after it came back, each with its difference from the body's picture; or
## `fleet<n>[:<type+...>]@<near km>-<far km>`: n ships of those types (else `fleet_types`) in the tier at those ranges, timed, in a view
## of 70 degrees or of `@<fov>`;
## `rows<n>` in the same way, but only one ship of each type is real and the rest are tier rows that look like it (for hundreds);
## `arrive<n>` in the same way: they stand there as bodies and all go into the tier in one tick, every frame timed; or `empty`.

enum Step { SETTLE, SKY, INTO, INSIDE, BACK }

const EDGE_OUT_M: float = 60000.0
const EDGE_IN_M: float = 9500.0
const WARM_S: float = 2.5
const SAMPLE_S: float = 3.0
## Frames timed before and after a fleet goes into the tier.
const ARRIVAL_FRAMES: int = 120
## Where the ship stands from the camera: down the light, so its lit side shows, over dark sky.
const SEEN_ALONG: Vector3 = Vector3(0.35, -0.35, 0.87)

var main: Main
var options: Dictionary = {"out": "", "settle": "90", "phases": "", "hulk": "0",
		"fleet_types": "ea_omega+ea_nova+centauri_primus+ea_asimov"}
var _phases: PackedStringArray = []
var _ships: Array[CapitalShip] = []
var _camera: Camera3D
var _index: int = -1
var _frame: int = 0
var _step: Step = Step.SETTLE
var _body_picture: Image = null
var _sky_picture: Image = null
var _series: Dictionary = {}
var _since: float = 0.0
var _class: int = -1
var _class_frame: int = 0
var _weighed: MultiMeshInstance3D = null
var _extra: int = 0
var _clones: Array[Array] = []
var _cloned: int = 0
var _frame_us: int = 0
var _arrived_at: int = -1


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	_phases = String(options["phases"]).split(",", false)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.input_source = FakeInputSource.new()
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred(&"current_scene", main)
	main.ready.connect(_start.call_deferred, CONNECT_ONE_SHOT)


func _start() -> void:
	for line: String in ["god on", "wave stop", "despawn all", "flare off", "fps off", "scaled hide"]:
		DebugConsole.registry.execute(line)
	Settings.set_value(&"motion_blur", false)
	for path: NodePath in [^"Hud"]:
		var hud: Node = main.get_node_or_null(path)
		if hud is CanvasLayer:
			(hud as CanvasLayer).visible = false
	if main.overlay != null:
		main.overlay.visible = false
	for child: Node in main.world.get_children():
		if child is Node3D and child != main.ship and not child is Light3D and child.find_children("*", "Light3D", true, false).is_empty():
			(child as Node3D).visible = false
	# The camera stands where the player's ship does. Hidden, the ship would count as no live player and stop the tier.
	for drawn: Node in main.ship.find_children("*", "GeometryInstance3D", true, false):
		(drawn as GeometryInstance3D).layers = 0
	for sun: Node in main.find_children("*", "DirectionalLight3D", true, false):
		print("[tier] sun %s shines along %s, visible %s" % [sun.name, -(sun as Node3D).global_basis.z, (sun as Node3D).is_visible_in_tree()])
	_camera = Camera3D.new()
	_camera.far = 50000.0
	_camera.near = 1.0
	add_child(_camera)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	get_tree().process_frame.connect(_on_frame)
	_next()


func _spawn(type: String, at: Vector3, turned: Basis, label: String) -> void:
	var ship: CapitalShip = CapitalShip.create(StringName(type), ShipCatalog.data().faction(StringName(type)), label, main.ship.linear_velocity)
	if ship == null:
		push_error("probe: %s is not generated" % type)
		return
	main.world.spawn(ship, main.world.to_universe(at), turned)
	ship.set_course(-turned.z, main.ship.linear_velocity)
	if int(options["hulk"]) == 1:
		ship.damage.scuttle()
		ship.settle_as_hulk()
	_ships.append(ship)


func _next() -> void:
	_index += 1
	_frame = 0
	_step = Step.SETTLE
	_series = {"draws": [], "tris": [], "gpu": [], "cpu": [], "proxy": []}
	for ship: CapitalShip in _ships:
		if is_instance_valid(ship):
			ship.leave_play()
			ship.queue_free()
	_ships.clear()
	for k: int in _cloned:
		SimCore.for_tree(get_tree()).core.tier_remove(-1 - k)
	_cloned = 0
	if _index >= _phases.size():
		print("[tier] renderer %s, gpu %s, %s" % [DebugConsole.registry.read("render.renderer")["value"],
				DebugConsole.registry.read("render.gpu")["value"], get_viewport().get_visible_rect().size])
		get_tree().quit()
		return
	var fields: PackedStringArray = _phases[_index].split("@")
	_camera.fov = 70.0
	_camera.global_transform = Transform3D(Basis.looking_at(SEEN_ALONG), main.ship.global_position)
	_camera.make_current()
	Settings.set_value(&"tier_radius_m", EDGE_OUT_M)
	if fields[0] == "empty":
		return
	if _is_fleet() or _is_arrival():
		var n: int = int(fields[0].trim_prefix("fleet").trim_prefix("rows").trim_prefix("arrive").get_slice(":", 0))
		var types: PackedStringArray = (fields[0].get_slice(":", 1) if fields[0].contains(":") else String(options["fleet_types"])).split("+")
		var km: PackedStringArray = fields[1].split("-")
		var spread: float = 1.0
		if fields.size() > 2:
			_camera.fov = float(fields[2])
			spread = _camera.fov / 90.0
		var rng := RandomNumberGenerator.new()
		rng.seed = 133
		_clones.clear()
		for k: int in n:
			var d: float = rng.randf_range(float(km[0]), float(km[1])) * 1000.0
			var ray: Vector3 = Basis.looking_at(SEEN_ALONG) * Vector3(spread * rng.randf_range(-1.0, 1.0), spread * rng.randf_range(-0.5, 0.5), -1.0).normalized()
			var turned: Basis = Basis.from_euler(Vector3(0.25, rng.randf_range(-PI, PI), 0.0))
			if k >= types.size() and fields[0].begins_with("rows"):
				_clones.append([k % types.size(), ray * d, turned])
			else:
				_spawn(types[k % types.size()], _camera.global_position + ray * d, turned, "P%d" % k)
		_arrived_at = -1
		if not _is_arrival():
			Settings.set_value(&"tier_radius_m", EDGE_IN_M)
		return
	_camera.fov = float(fields[2])
	var yaw: float = deg_to_rad(float(fields[3])) if fields.size() > 3 else 2.2
	var ray: Vector3 = SEEN_ALONG.normalized()
	_camera.global_basis = Basis.looking_at(ray)
	_spawn(fields[0], _camera.global_position + ray * 1000.0 * float(fields[1]), _camera.global_basis * Basis.from_euler(Vector3(0.35, yaw, 0.0)), "EAS Agamemnon")
	_ships[0].visible = false


func _on_frame() -> void:
	if _index < 0 or _index >= _phases.size():
		return
	_frame += 1
	_camera.global_position = main.ship.global_position
	if _is_arrival():
		_time_arrival()
	elif _is_fleet() or _phases[_index] == "empty":
		_time_fleet()
	else:
		_photograph()


func _is_fleet() -> bool:
	return _phases[_index].begins_with("fleet") or _phases[_index].begins_with("rows")


# Adds the rows that stand for more ships, once the real ones are in the tier.
func _add_clones() -> void:
	var core: Object = SimCore.for_tree(get_tree()).core
	var hulls: FarHulls = FarHulls.of(main.world)
	for k: int in _clones.size():
		var like: CapitalShip = _ships[_clones[k][0]]
		var body_id: int = -1 - k
		core.tier_add(SimCore.KIND_CAPITAL, body_id, 0, 0, main.world.to_local(_camera.global_position + _clones[k][1]), like.linear_velocity,
				_clones[k][2], Vector3.ZERO)
		core.tier_set_attrs(body_id, 0, like.faction, "", like.damageable.bounding_radius, 0.0, 1.0)
		core.tier_set_control(body_id, like.linear_velocity, PackedFloat64Array(), 0.0, false)
		if hulls.has_method(&"dress_row"):
			hulls.call(&"dress_row", core, body_id, like, false)
		else:
			core.tier_set_proxy(body_id, hulls.class_of(like.drawn_mesh()), FarDots.DEFAULT_PAINT)
	_cloned = _clones.size()
	_clones.clear()


func _is_arrival() -> bool:
	return _phases[_index].begins_with("arrive")


# The frames before and after the whole fleet goes into the tier in one tick, by the wall clock: the worst is the hitch.
func _time_arrival() -> void:
	var now: int = Time.get_ticks_usec()
	var took: float = (now - _frame_us) / 1000.0
	_frame_us = now
	var warm: int = 2 * int(options["settle"])
	if _frame <= warm:
		return
	var director: TierDirector = TierDirector.current()
	if _arrived_at < 0:
		_series["gpu"].append(took)
		if _frame >= warm + ARRIVAL_FRAMES:
			_arrived_at = _frame
			director.handovers_per_tick = maxi(_ships.size(), TierDirector.HANDOVERS_PER_TICK)
			Settings.set_value(&"tier_radius_m", EDGE_IN_M)
		return
	_series["cpu"].append(took)
	_series["proxy"].append(float(director.proxy_us()))
	_series["draws"].append(float(_ships.filter(func(s: CapitalShip) -> bool: return s.is_tier_parked()).size()))
	if _frame < _arrived_at + ARRIVAL_FRAMES:
		return
	director.handovers_per_tick = TierDirector.HANDOVERS_PER_TICK
	var worst: int = (_series["cpu"] as Array).find((_series["cpu"] as Array).max())
	print("[tier] %s: as bodies %.2f ms a frame, worst %.2f; going in, worst frame %.2f ms (frame %d, %d in the tier), far hulls and dots at worst %.0f us; then %.2f ms a frame" % [
			_phases[_index], _median("gpu"), (_series["gpu"] as Array).max(), _series["cpu"][worst], worst, _series["draws"][worst],
			(_series["proxy"] as Array).max(), _median("cpu")])
	print("[tier] first frames, ms: %s" % [(_series["cpu"] as Array).slice(0, 14).map(func(v: float) -> String: return "%.1f" % v)])
	_next()


# The body, the frame after it went in, half a second later, the frame after it came back. A tick is waited for each time: the
# director hands over in the physics step.
func _photograph() -> void:
	var ship: CapitalShip = _ships[0]
	if _frame > 900:
		print("[tier] %s: stuck in step %d: tier %.0f m, parked %s, held %s, exempt %s, visible %s, processes %s, driver frame %s, ship at %s" % [
				_phases[_index], _step, TierDirector.radius_m(), ship.is_tier_parked(), ship.tier_held, ship.tier_exempt, ship.visible, ship.can_process(),
				AiPilotDriver.driver_frame(), ship.global_position])
		_next()
		return
	match _step:
		Step.SETTLE:
			if _frame >= int(options["settle"]) / 2:
				_sky_picture = _picture()
				ship.visible = true
				_go(Step.SKY, EDGE_OUT_M)
		Step.SKY:
			if _frame >= int(options["settle"]) / 2:
				_shoot("1_body")
				_go(Step.INTO, EDGE_IN_M)
		Step.INTO:
			if ship.is_tier_parked() and _frame >= 2:
				_shoot("2_into_the_tier")
				_go(Step.INSIDE, EDGE_IN_M)
		Step.INSIDE:
			if _frame >= 30:
				_shoot("3_in_the_tier")
				_go(Step.BACK, EDGE_OUT_M)
		Step.BACK:
			if not ship.is_tier_parked() and _frame >= 2:
				_shoot("4_back")
				_next()


func _go(step: Step, edge_m: float) -> void:
	_step = step
	_frame = 0
	Settings.set_value(&"tier_radius_m", edge_m)


func _picture() -> Image:
	var picture: Image = get_viewport().get_texture().get_image()
	picture.convert(Image.FORMAT_RGB8)
	return picture


func _shoot(label: String) -> void:
	var picture: Image = _picture()
	var ship: CapitalShip = _ships[0]
	var fields: PackedStringArray = _phases[_index].split("@")
	picture.save_png("%s/%s_%skm_fov%s_%s.png" % [options["out"], fields[0], fields[1], fields[2], label])
	if label.begins_with("1"):
		_body_picture = picture
	var turn: float = ship.rotors[0].angle if not ship.rotors.is_empty() else 0.0
	var seen: Dictionary = _compare(picture, ship)
	print("[tier] %s %s: ship %d px (body %d), mean light %.4f (body %.4f), %d px changed, rotor %.3f rad, draws %d, triangles %d" % [_phases[_index],
			label, seen["px"], seen["was_px"], seen["light"], seen["was_light"], seen["changed"], turn,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))])


# In the square round the ship: the pixels that are not the sky's, their mean light, the same in the body's picture, and the pixels
# that differ between the two.
func _compare(now: Image, ship: CapitalShip) -> Dictionary:
	var size: Vector2i = now.get_size()
	var half: int = mini(size.y / 2, int(size.y * 0.6 * ship.widest_m() / (2.0 * tan(deg_to_rad(_camera.fov) * 0.5) * _camera.global_position.distance_to(ship.global_position))) + 4)
	var from: Vector2i = size / 2 - Vector2i.ONE * half
	var a: PackedByteArray = _body_picture.get_data()
	var b: PackedByteArray = now.get_data()
	var sky: PackedByteArray = _sky_picture.get_data()
	var out: Dictionary = {"px": 0, "was_px": 0, "light": 0.0, "was_light": 0.0, "changed": 0}
	for y: int in range(from.y, from.y + 2 * half):
		for x: int in range(from.x, from.x + 2 * half):
			var o: int = (y * size.x + x) * 3
			var was: int = absi(a[o] - sky[o]) + absi(a[o + 1] - sky[o + 1]) + absi(a[o + 2] - sky[o + 2])
			var is_now: int = absi(b[o] - sky[o]) + absi(b[o + 1] - sky[o + 1]) + absi(b[o + 2] - sky[o + 2])
			if was > 24:
				out["was_px"] += 1
				out["was_light"] += (a[o] + a[o + 1] + a[o + 2]) / 765.0
			if is_now > 24:
				out["px"] += 1
				out["light"] += (b[o] + b[o + 1] + b[o + 2]) / 765.0
			if absi(a[o] - b[o]) + absi(a[o + 1] - b[o + 1]) + absi(a[o + 2] - b[o + 2]) > 48:
				out["changed"] += 1
	out["light"] /= maxf(1.0, out["px"])
	out["was_light"] /= maxf(1.0, out["was_px"])
	return out


# Waits `WARM_S`, samples for `SAMPLE_S`, then hides each far batch for a few frames: the renderer's triangle count has a
# MultiMesh's triangles once, whatever its instances, when its mesh has levels of detail, so what that batch adds is multiplied here.
func _time_fleet() -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	if _frame == 1:
		_since = now
	if _class >= 0:
		_weigh_classes()
		return
	if not _clones.is_empty() and _ships.all(func(s: CapitalShip) -> bool: return s.is_tier_parked()):
		_add_clones()
	if now - _since < WARM_S:
		return
	var rid: RID = get_viewport().get_viewport_rid()
	_series["gpu"].append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
	_series["cpu"].append(RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu())
	_series["draws"].append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_series["tris"].append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	_series["proxy"].append(float(TierDirector.current().proxy_us()))
	if now - _since < WARM_S + SAMPLE_S:
		return
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [options["out"], _phases[_index].replace("@", "_").replace(":", "_")])
	_class = 0
	_class_frame = 0
	_extra = 0


func _weigh_classes() -> void:
	var hulls: FarHulls = FarHulls.of(main.world)
	var drawn: Array[Node] = []
	if hulls != null:
		drawn = hulls.get_children().filter(func(n: Node) -> bool: return n is MultiMeshInstance3D and _instances_of(n) > 0)
	if _class < drawn.size():
		var one := drawn[_class] as MultiMeshInstance3D
		_class_frame += 1
		_weighed = one
		one.visible = _class_frame > 4
		if _class_frame == 4:
			var weight: int = int(_median("tris")) - int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
			_extra += weight * (_instances_of(one) - 1) if _has_levels(one.multimesh.mesh) else 0
		if _class_frame == 8:
			_class += 1
			_class_frame = 0
		return
	_class = -1
	var parked: int = _ships.filter(func(s: CapitalShip) -> bool: return s.is_tier_parked()).size() + _cloned
	print("[tier] %s: %d in the tier, draws %.0f, triangles %d, gpu %.3f ms, render cpu %.3f ms, far hulls and dots %.0f us (a tenth of the frames under %.0f), %d frames" % [
			_phases[_index], parked, _median("draws"), int(_median("tris")) + _extra, _median("gpu"), _median("cpu"), _median("proxy"),
			_at_share("proxy", 0.1), (_series["gpu"] as Array).size()])
	_next()


# How many instances `node` draws now, by the renderer's count: a buffer may have room for more.
func _instances_of(node: MultiMeshInstance3D) -> int:
	if not node.visible and node != _weighed:
		return 0
	var shown: int = RenderingServer.multimesh_get_visible_instances(node.multimesh.get_rid())
	return shown if shown >= 0 else RenderingServer.multimesh_get_instance_count(node.multimesh.get_rid())


func _has_levels(mesh: Mesh) -> bool:
	return not (RenderingServer.mesh_get_surface(mesh.get_rid(), 0).get("lods", []) as Array).is_empty()


func _median(name_of: String) -> float:
	return _at_share(name_of, 0.5)


# The value a `share` of the samples lie under: on a machine with other work the low end tells more than the middle.
func _at_share(name_of: String, share: float) -> float:
	var sorted: Array = (_series[name_of] as Array).duplicate()
	sorted.sort()
	return sorted[int(sorted.size() * share)] if not sorted.is_empty() else 0.0
