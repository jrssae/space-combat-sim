extends Node
## Photographs a generated model that the game does not know yet (M10-T50: a hull with no `ShipSpec` or catalogue entry), for
## its option and look sheets: the game's main scene and light, the model's textured mesh with the game's own materials parked
## ahead of the chase camera for each shot, held a few frames and saved. `scripts/model_sheet.sh` lays the shots out.
##
## Arguments after `--`: out=<dir> settle=<frames> shots=<shot>,<shot>,... where a shot is
## `name|asset[:option]|distance_m|view|low or high|lit or dark|aim|livery|guns`: `view` one of VIEWS, or `turn:<yaw>:<pitch>` (degrees
## from nose-on, to match a show still's angle); `aim` the model point
## (`x;y;z`, its own frame) held `distance_m` ahead of the camera (empty: its centre); `livery` a `wing:number` (empty: plain).
## `lit+bays` or `dark+bays` also lights every bay's red lamp, as an open door does in the game (M10-T22); `lit+noglow` turns the
## model's glow off (its engines dark, M10-T68); `lit+glow:<share>` scales it (a hull drive at rest or at full thrust);
## `lit+brake` and `lit+burn` light a small craft's braking jets or main engines; `lit+far` draws its far mesh, as the game does past the
## swap distance; `+shut` stands a hull's posed parts in their closed pose (named before the others); `+beam` fires its beam mounts straight ahead (`beam=<r>;<g>;<b>;<width m>` tries a colour and width other than its weapon's). A `livery` of
## `name:<ship name>` paints the hull's name marks for that name (M10-T67) and its per-ship paint (a liner's livery, M10-T53). A
## hull with painted marks shot without a name says on the picture that they are left out. Its tip lights are always drawn.
## `guns` (`turn;tilt`, degrees) turns the turning guns a capital's mounts name (`rig`) outboard from their rest and tilts them up (below
## 0: down, as far as the mount's `arc` lets it).
## Instead of `lit`, `sun:<right>:<up>` stands the sun that many degrees round from behind the camera, seen from the model: to match a
## still's light. The additions above still follow it.
## An option is read from `<asset>_options/<option>/<asset>/`, as the hull sheets'. An asset of `-` is a shot of the empty
## scene, whose video memory is the baseline for the model's.

const VIEWS: PackedStringArray = ["three_quarter", "rear_quarter", "top", "bottom", "side", "starboard", "front"]
const YAW_DEG: float = 38.0
const PITCH_DEG: float = 16.0
const FIELDS: int = 9
const BARE_NOTE: String = "bare model: its painted name, letter and emblem are left out"
## A beam on a sheet: how long it is drawn, and its colour when its weapon has no spec yet (then it is as wide as its mouth).
const BEAM_SHOWN_M: float = 8000.0
const BEAM_COLOR: Color = Color(0.25, 1.0, 0.85)

var main: Main
var options: Dictionary = {"out": "", "settle": "50", "shots": "", "beam": ""}
var shots: Array[PackedStringArray] = []
var _key_star: DirectionalLight3D = null
var _model: MeshInstance3D = null
var _bay_lamps: Array[LightEmitter] = []
var _note: Label = null  # what the picture leaves out
var _index: int = -1
var _frame: int = 0


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	for shot: String in String(options["shots"]).split(",", false):
		var fields: PackedStringArray = shot.split("|")
		if fields.size() >= 5:
			fields.resize(FIELDS)
			shots.append(fields)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.input_source = FakeInputSource.new()
	var tree: SceneTree = get_tree()
	tree.root.add_child.call_deferred(main)
	tree.set_deferred(&"current_scene", main)
	main.ready.connect(_start.call_deferred, CONNECT_ONE_SHOT)


func _start() -> void:
	for line: String in ["god on", "wave stop", "despawn all", "camera chase", "flare off", "fps off", "scaled hide"]:
		for result: ConsoleResult in DebugConsole.registry.execute(line):
			if not result.ok:
				print("[model sheet] console error on %s: %s" % [line, "; ".join(result.lines)])
	var hud: Node = main.get_node_or_null(^"Hud")
	if hud is CanvasLayer:
		(hud as CanvasLayer).visible = false  # the pictures are of the model, not the HUD
	if main.overlay != null:
		main.overlay.visible = false
	for child: Node in main.world.get_children():
		if child is Node3D:
			(child as Node3D).visible = false  # the scenario's own ships and props stay out of the picture
	if main.space_environment != null:
		main.space_environment.hold_key_star(true)  # the sheet turns the light itself
		_key_star = main.space_environment.key_star
	get_tree().process_frame.connect(_on_frame)
	_next()


func _next() -> void:
	_index += 1
	_frame = 0
	var rig: LightRig = LightRig.of(main)
	for lamp: LightEmitter in _bay_lamps:
		if rig != null:
			rig.remove_emitter(lamp)
	_bay_lamps.clear()
	if _model != null:
		_model.queue_free()
		_model = null
	if BeamDraw.of(main.world) != null:
		BeamDraw.of(main.world).set_lines([])
	if _index >= shots.size():
		print("[model sheet] renderer %s, gpu %s" % [DebugConsole.registry.read("render.renderer")["value"],
				DebugConsole.registry.read("render.gpu")["value"]])
		get_tree().quit()
		return
	var shot: PackedStringArray = shots[_index]
	Settings.set_value(&"texture_detail", StringName(shot[4]))
	if shot[1] == "-":
		return
	var error: String = _park(shot)
	if not error.is_empty():
		print("[model sheet] %s: %s" % [shot[0], error])
		_next()


# Puts the shot's model ahead of the camera, turned as its view asks, and sets the light.
func _park(shot: PackedStringArray) -> String:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return "no current camera"
	var asset_id: String = shot[1].get_slice(":", 0)
	var root: String = ShipSpec.ASSET_ROOT
	if shot[1].contains(":"):
		root = root.path_join("%s_options" % asset_id).path_join(shot[1].get_slice(":", 1))
	var mesh: Mesh = MeshAssets.for_asset(asset_id, root)
	if shot[5].ends_with("+far"):
		var lod: Dictionary = MeshAssets.far_lod_of(asset_id, root)
		mesh = MeshAssets.load_textured(root.path_join(asset_id), lod) if not lod.is_empty() else null
	if mesh == null:
		return "%s is not generated or not imported under %s" % [asset_id, root]
	_model = MeshInstance3D.new()
	_model.mesh = mesh
	main.world.add_child(_model)
	var interior: MeshInstance3D = MeshAssets.interior_for_asset(asset_id, mesh, root)
	if interior != null:
		_model.add_child(interior)  # its bays' halls, as the game draws them (M10-T72)
	_add_rotors(asset_id, root, shot[5].contains("+shut"))
	_add_guns(asset_id, root, shot[8].split(";", false))
	var section: Dictionary = MeshAssets.livery_section(asset_id, root)
	if not section.is_empty():
		var wing: PackedStringArray = shot[7].split(":")
		Livery.for_wing(wing[0], int(wing[1]) if wing.size() > 1 else 0, section).apply(_model)
	var basis: Basis = _basis(camera, shot[3])
	var aim := Vector3.ZERO
	var parts: PackedStringArray = shot[6].split(";")
	if parts.size() == 3:
		aim = Vector3(float(parts[0]), float(parts[1]), float(parts[2]))
	var at: Vector3 = camera.global_position - camera.global_basis.z * float(shot[2])
	_model.global_transform = Transform3D(basis, at - basis * aim)
	_light(camera, shot[5].begins_with("dark"))
	if shot[5].begins_with("sun:") and _key_star != null:
		_aim_sun(camera, float(shot[5].get_slice(":", 1)), float(shot[5].get_slice(":", 2)))
	if shot[5].ends_with("+noglow"):
		for part: MeshInstance3D in _parts():
			_no_glow(part)
	if shot[5].contains("+glow:"):
		for part: MeshInstance3D in _parts():
			_scale_glow(part, float(shot[5].get_slice("+glow:", 1)))
	if shot[5].ends_with("+brake") or shot[5].ends_with("+burn"):
		_burn(asset_id, root, shot[5].ends_with("+brake"))
	if shot[5].ends_with("+bays"):
		_add_bay_lamps(asset_id, root)
	var hardpoints: Dictionary = _hardpoints(asset_id, root)
	if shot[5].contains("+beam"):
		_fire_beams(hardpoints)
	var tips: CapitalTipLights = CapitalTipLights.make(hardpoints)
	if tips != null:
		_model.add_child(tips)
	var named: bool = shot[7].begins_with("name:")
	_say_bare(not named and not HullMarks.marks_of(hardpoints).is_empty())
	if named:
		_add_marks(asset_id, root, shot[7].trim_prefix("name:"))
		_paint_for(asset_id, root, shot[7].trim_prefix("name:"))
	return ""


# The model's mesh and its pieces'.
func _parts() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = [_model]
	for child: Node in _model.get_children():
		if child is MeshInstance3D:
			out.append(child as MeshInstance3D)
	return out


# A small craft's jets burning, as the game draws them: the braking ones, or the main engines.
func _burn(asset_id: String, root: String, braking: bool) -> void:
	var spec := load("res://assets/ships/%s.tres" % asset_id) as ShipSpec
	var output := FlightOutput.new()
	output.main_levels = PackedFloat64Array([0.0, 0.0, 0.0, 0.0] if braking else [1.0, 1.0, 1.0, 1.0])
	output.retro_levels = PackedFloat64Array([1.0, 1.0, 1.0, 1.0] if braking else [0.0, 0.0, 0.0, 0.0])
	var jets := ThrusterVisuals.new()
	jets.take_spec(spec)
	_model.add_child(jets)
	jets.setup(ThrusterLayout.load_file(root.path_join(asset_id).path_join("hardpoints.json")), func() -> FlightOutput: return output)
	jets.advance(10.0)


# The model's hardpoints, or an empty dictionary when it has none.
# Every beam mount's beam straight ahead, drawn as the game draws a sustained beam, in its weapon's own colour and width
# unless the sheet tries another.
func _fire_beams(hardpoints: Dictionary) -> void:
	var to_world: Transform3D = main.world.global_transform.affine_inverse() * _model.global_transform
	var lines: Array[BeamDraw.Line] = []
	for entry: Variant in hardpoints.get("weapons", []):
		var point: Dictionary = entry
		if String(point.get("kind", "")) != "beam":
			continue
		var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(String(point.get("weapon", ""))))
		var at: Array = point["position"]
		var way: Array = point["forward"]
		var from: Vector3 = to_world * Vector3(at[0], at[1], at[2])
		var to: Vector3 = from + to_world.basis * Vector3(way[0], way[1], way[2]) * BEAM_SHOWN_M
		var color: Color = spec.bolt_color if spec != null else BEAM_COLOR
		var width: float = spec.beam_width_m if spec != null else float(point.get("aperture_m", 3.0))
		var tried: PackedStringArray = String(options["beam"]).split(";", false)
		if tried.size() == 4:
			color = Color(float(tried[0]), float(tried[1]), float(tried[2]))
			width = float(tried[3])
		lines.append(BeamDraw.Line.new(from, to, color, width))
	BeamDraw.attach(main.world).set_lines(lines)


func _hardpoints(asset_id: String, root: String) -> Dictionary:
	var read: Variant = JSON.parse_string(FileAccess.get_file_as_string(root.path_join(asset_id).path_join("hardpoints.json")))
	return read if read is Dictionary else {}


# Writes on the picture that the hull's painted marks are left out, or clears the note.
func _say_bare(bare: bool) -> void:
	if _note == null:
		var layer := CanvasLayer.new()
		layer.layer = 100
		_note = Label.new()
		_note.text = BARE_NOTE
		_note.position = Vector2(12.0, 8.0)
		layer.add_child(_note)
		add_child(layer)
	_note.visible = bare


# The per-ship paint a ship of that name wears (a liner's band livery, M10-T53), on the model and its rotating pieces.
func _paint_for(asset_id: String, root: String, display_name: String) -> void:
	var mesh_entry: Dictionary = MeshAssets.read_manifest(asset_id, root).get("mesh", {})
	var painted: bool = false
	for surface: Dictionary in mesh_entry.get("surfaces", []):
		painted = painted or HullSheenMaterial.wants(surface) or BandTintMaterial.wants(surface)
	if not painted:
		return
	var variant: float = HullSheenMaterial.variant_of_mesh(mesh_entry, display_name)
	HullSheenMaterial.set_variant(_model, variant)
	for child: Node in _model.get_children():
		if child is MeshInstance3D:
			HullSheenMaterial.set_variant(child as MeshInstance3D, variant)


# The hull's painted name marks for a ship of that name (a capital's name letter, M10-T67), as the game paints them; the
# faction-only marks stay off.
func _add_marks(asset_id: String, root: String, display_name: String) -> void:
	var dir: String = root.path_join(asset_id)
	var hp: Dictionary = _hardpoints(asset_id, root)
	if not hp.get("mark_atlas") is Dictionary:
		return
	for node: HullMarkNode in HullMarkNode.build_all(HullMarks.marks_of(hp), hp["mark_atlas"], dir, display_name):
		node.visible = node.only_faction == &""
		_model.add_child(node)


# Every bay's red lamp at full strength, so its open hall reads as the game lights it.
func _add_bay_lamps(asset_id: String, root: String) -> void:
	var rig: LightRig = LightRig.of(main)
	if rig == null:
		return
	for light: Variant in _hardpoints(asset_id, root).get("lights", []):
		if light is Dictionary and str((light as Dictionary).get("role", "")) == "bay":
			var c: Array = light.get("colour", [1.0, 0.0, 0.0]) as Array
			var lamp := LightEmitter.new(str(light["name"]), LightEmitter.PRIORITY_CABIN, Color(float(c[0]), float(c[1]), float(c[2])),
					BayDoors.LIGHT_ENERGY, float(light.get("range_m", 50.0)), BayDoors.LIGHT_ATTENUATION)
			lamp.anchor = _model
			var at: Array = light["position"]
			lamp.offset = Vector3(float(at[0]), float(at[1]), float(at[2]))
			rig.add_emitter(lamp)
			_bay_lamps.append(lamp)


# Takes every lamp but the bays' out of the light's slots: the hidden player's ship would light the plates nearest the camera.
func _only_our_lights() -> void:
	var rig: LightRig = LightRig.of(main)
	if rig == null:
		return
	for emitter: LightEmitter in rig.picked():
		if emitter != null and not _bay_lamps.has(emitter):
			rig.remove_emitter(emitter)


# A capital's rotating pieces (M10-T21: the Omega's drum) drawn at rest on their pivots, so the model is whole.
func _add_rotors(asset_id: String, root: String, shut: bool) -> void:
	var pieces: Variant = MeshAssets.read_manifest(asset_id, root).get("pieces", {})
	if not pieces is Dictionary:
		return
	for piece_name: String in (pieces as Dictionary):
		var entry: Dictionary = pieces[piece_name]
		if not entry.has("pivot") or not entry.has("mesh"):
			continue
		var rotor := MeshInstance3D.new()
		rotor.mesh = MeshAssets.load_textured(root.path_join(asset_id), entry["mesh"])
		var pivot: Array = entry["pivot"]
		rotor.position = Vector3(float(pivot[0]), float(pivot[1]), float(pivot[2]))
		var swing: Dictionary = entry.get("swing", {})
		if shut and swing.has("closed_deg"):
			var axis: Array = entry["axis"]
			var about := Vector3(float(axis[0]), float(axis[1]), float(axis[2]))
			rotor.basis = Basis(about, deg_to_rad(float(swing["closed_deg"]))) * CapitalPosedPart.squeeze(about, float(swing.get("closed_width", 1.0)))
		_model.add_child(rotor)


# The guns that turn on a capital's mounts, drawn as the models the mounts name (`rig`), all turned as far outboard from their rest
# and tilted as far as `pose` says (degrees).
# The turning guns at a pose: "turn;tilt" for all, then any "mount=turn:tilt" for one mount by name; a part that goes
# round by itself on one is named the same way ("crest=-20").
func _add_guns(asset_id: String, root: String, pose: PackedStringArray) -> void:
	var hp: Variant = JSON.parse_string(FileAccess.get_file_as_string(root.path_join(asset_id).path_join("hardpoints.json")))
	if not hp is Dictionary:
		return
	var all_turn: float = deg_to_rad(pose[0].to_float()) if pose.size() > 0 else 0.0
	var all_tilt: float = deg_to_rad(pose[1].to_float()) if pose.size() > 1 else 0.0
	var own: Dictionary[String, Vector2] = {}
	for field: String in pose.slice(2):
		var angles: PackedFloat64Array = field.get_slice("=", 1).split_floats(":", false)
		own[field.get_slice("=", 0)] = Vector2(deg_to_rad(angles[0]), deg_to_rad(angles[1]) if angles.size() > 1 else 0.0)
	for mount: Dictionary in (hp as Dictionary).get("weapons", []) + (hp as Dictionary).get("gun_houses", []):
		var turn: float = own.get(str(mount.get("name", "")), Vector2(all_turn, all_tilt)).x
		var tilt: float = own.get(str(mount.get("name", "")), Vector2(all_turn, all_tilt)).y
		var rig_id: String = str(mount.get("rig", ""))
		var entry: Dictionary = TurretRig.entry_of(rig_id) if not rig_id.is_empty() else {}
		if entry.is_empty():
			continue
		var at: Vector3 = JsonFile.vec3(mount["position"])
		var up: Vector3 = JsonFile.vec3(mount["rig_up"])
		var forward: Vector3 = JsonFile.vec3(mount["forward"])
		var outboard: float = signf(up.cross(forward).x * at.x)
		if is_zero_approx(outboard):  # a gun that turns about an axis pointing off the ship's side: its twin mirrors it
			outboard = signf(up.x)
		if is_zero_approx(outboard):  # on the ship's middle line: the way its own turn counts
			outboard = 1.0
		var lowest: float = float(((mount.get("arc", {}) as Dictionary).get("tilt_deg", [0.0]) as Array)[0])
		var parents: Dictionary[String, Node3D] = {}
		for node: Dictionary in entry["rig"]:
			var holder := Node3D.new()
			var parent: Node3D = parents.get(str(node["parent"]))
			if parent == null:
				_model.add_child(holder)
				holder.transform = Transform3D(Basis.looking_at(forward, up).rotated(up, outboard * turn), at)
			else:
				parent.add_child(holder)
				holder.position = JsonFile.vec3(node["origin"])
				if node.get("motion") is Dictionary and str((node["motion"] as Dictionary)["kind"]) == CapitalGunCrest.MOTION:
					holder.rotation.y = own.get(str(node["name"]), Vector2.ZERO).x
				else:
					holder.rotation.x = clampf(tilt, deg_to_rad(lowest), deg_to_rad(float(entry["max_elevation_deg"])))
			parents[str(node["name"])] = holder
			for at_rest: Vector3 in _places(entry, str(node["name"])):
				var mesh := MeshInstance3D.new()
				mesh.mesh = MeshAssets.section_mesh(ShipSpec.ASSET_ROOT.path_join(rig_id), entry.get("mesh", {}), str(node["file"]))
				if at_rest != Vector3.ZERO:  # a round, on its place in the frame that tilts
					parent.add_child(mesh)
					mesh.position = at_rest
				else:
					holder.add_child(mesh)


# Where a turning gun's model draws its cut `node`: once at its own place, or where each of the rounds it holds lies.
func _places(entry: Dictionary, node: String) -> Array[Vector3]:
	for lying: Dictionary in entry.get("rounds", []):
		if str(lying["node"]) == node:
			var out: Array[Vector3] = []
			for at: Variant in lying["places"]:
				out.append(JsonFile.vec3(at))
			return out
	return [Vector3.ZERO]


# The model with its engines and lamps dark (M10-T68): its materials' glow off, to see what the glow hides.
func _no_glow(model: MeshInstance3D) -> void:
	for i: int in model.mesh.get_surface_count():
		var material: Material = model.mesh.surface_get_material(i)
		if material is BaseMaterial3D:
			var dark := material.duplicate() as BaseMaterial3D
			dark.emission_enabled = false
			model.set_surface_override_material(i, dark)
		elif material is ShaderMaterial:  # a hull with a sheen layer draws its glow in its own shader
			var unlit := material.duplicate() as ShaderMaterial
			unlit.set_shader_parameter(&"emission_energy", 0.0)
			model.set_surface_override_material(i, unlit)


# Stands the sun `right` and `up` degrees round from behind the camera, as seen from the model.
func _aim_sun(camera: Camera3D, right: float, up: float) -> void:
	var yaw: float = deg_to_rad(right)
	var pitch: float = deg_to_rad(up)
	var to_sun: Vector3 = camera.global_basis * Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	_key_star.global_transform = Transform3D(Basis.looking_at(-to_sun, camera.global_basis.y), _key_star.global_position)


# Scales the model's painted glow by `share`: how a hull that is its own drive looks at rest and at full thrust.
func _scale_glow(model: MeshInstance3D, share: float) -> void:
	for i: int in model.mesh.get_surface_count():
		var material: Material = model.mesh.surface_get_material(i)
		if material is ShaderMaterial:
			var energy: Variant = (material as ShaderMaterial).get_shader_parameter(&"emission_energy")
			if energy != null:
				var scaled := material.duplicate() as ShaderMaterial
				scaled.set_shader_parameter(&"emission_energy", float(energy) * share)
				model.set_surface_override_material(i, scaled)
		elif material is BaseMaterial3D:
			var lit := material.duplicate() as BaseMaterial3D
			lit.emission_energy_multiplier *= share
			model.set_surface_override_material(i, lit)


# Turns the key star as the look sheets do: over the camera's shoulder onto the model, or from behind it so only a rim shows.
func _light(camera: Camera3D, dark: bool) -> void:
	if _key_star == null:
		return
	var direction: Vector3 = (camera.global_basis * (LookScene.DARK_LIGHT if dark else LookScene.LIT_LIGHT)).normalized()
	_key_star.global_transform = Transform3D(Basis.looking_at(direction, camera.global_basis.y), _key_star.global_position)


# The model's turn for a view, in the camera's frame: its nose towards the camera and off to one side, or square on.
func _basis(camera: Camera3D, view: String) -> Basis:
	var cam: Basis = camera.global_basis
	var to_camera: Vector3 = cam.z
	if view.begins_with("turn:"):
		var yaw: float = deg_to_rad(float(view.get_slice(":", 1)))
		var pitch: float = deg_to_rad(float(view.get_slice(":", 2)))
		return Basis.looking_at(to_camera, cam.y).rotated(cam.y, yaw).rotated(cam.x, -pitch).orthonormalized()
	match view:
		"top":
			return Basis.looking_at(cam.y, to_camera).orthonormalized()
		"bottom":
			return Basis.looking_at(cam.y, -to_camera).orthonormalized()
		"front":
			return Basis.looking_at(to_camera, cam.y).orthonormalized()
		"side":
			return Basis.looking_at(-cam.x, cam.y).orthonormalized()
		"starboard":
			return Basis.looking_at(cam.x, cam.y).orthonormalized()
		"rear_quarter":
			return Basis.looking_at(to_camera, cam.y).rotated(cam.y, deg_to_rad(180.0 - YAW_DEG)).rotated(cam.x, deg_to_rad(-PITCH_DEG)).orthonormalized()
	return Basis.looking_at(to_camera, cam.y).rotated(cam.y, deg_to_rad(YAW_DEG)).rotated(cam.x, deg_to_rad(-PITCH_DEG)).orthonormalized()


func _on_frame() -> void:
	if _index < 0 or _index >= shots.size() or (_model == null and shots[_index][1] != "-"):
		return
	_only_our_lights()
	_frame += 1
	if _frame < int(options["settle"]):
		return
	var shot: PackedStringArray = shots[_index]
	var path: String = "%s/%s.png" % [options["out"], shot[0]]
	get_viewport().get_texture().get_image().save_png(path)
	print("[model sheet] %s: video memory %.0f MB, fov %.2f -> %s" % [shot[0], Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			get_viewport().get_camera_3d().fov, path])
	_next()
