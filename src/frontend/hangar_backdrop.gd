class_name HangarBackdrop
extends Node3D
## The front end's backdrop (Q182, Q183): the reference Babylon 5's Cobra hall under the top arm (`babylon5_station_ref`'s
## props: the hall, its lamps with the doors shut, the launch carriages with their arms and jaws, the shut door leaves) with Alpha
## wing's twelve real Starfuries hung from the carriages in their numbered livery, seen from `HangarCamera`'s slow loop. Lit dark
## and contrasty, as the show's Cobra bay: seven lamps through the light rig (all its omni slots, so none ever swaps), warm
## white over the row and red by the walls, short and steep so the dark stays between them; the key light a faint neutral fill
## and the ambient light capped low; the hall's blue and green panel lights dimmed and grayed on the backdrop's own copy of their
## material. Without the generated station it stays empty and the front end keeps M5's sky.
##
## The hall is drawn in its own frame, turned so the doors are the floor: x across, y up from the doors' plane, the fighters'
## noses toward -z.
##
## Console (§6.4): `backdrop [time_s]` puts the camera that far into its loop; provider `backdrop`.

const ASSET_ID: String = "babylon5_station_ref"
const FIGHTER: String = "starfury_aurora"
const ARM: String = "top"
## The hall's props by kind (`station_ref_cobra_hall`): its box and fittings, its lamps as lit with the doors shut, the launch
## carriages, their arms and their jaws; and the door leaves (`door_leaf_*`).
const HALL_KINDS: Array[String] = ["cobra_hall", "cobra_hall_white", "launch_carriage", "launch_arm", "launch_jaw_xpos", "launch_jaw_xneg"]
const LEAF_PREFIX: String = "door_leaf_"
## The lamps down the row (every omni slot the light rig has, so none ever swaps): warm white ones over the fighters, which turn
## the hall's gray metal brown, and small red ones by the walls between them, alternating sides; a short reach and a steep
## falloff, so the hall stays dark between them and the red stays a spot, never a wash.
const LAMPS: int = 7
const LAMP_Y: float = 12.5
const WHITE := Color(1.0, 0.7, 0.45)
const WHITE_ENERGY: float = 14.0
const RED := Color(1.0, 0.15, 0.07)
const RED_ENERGY: float = 3.0
const RED_RANGE_M: float = 14.0
const RED_ATTENUATION: float = 2.0
const RED_X: float = 10.0
const LAMP_RANGE_M: float = 30.0
const LAMP_ATTENUATION: float = 1.5
## The key light as a faint neutral fill from above, so the dark keeps its shapes, and the way it shines.
const FILL_COLOR := Color(0.75, 0.68, 0.6)
const FILL_ENERGY: float = 0.05
## The ambient light in the hall, at most: lower than in space, so the lamps' pools stand out of the dark.
const AMBIENT: float = 0.04
const FILL_DIRECTION := Vector3(0.2, -1.0, -0.3)
## How much of their glow the hall's blue and green panel lights keep behind the menu, and how much of their color (the rest
## goes gray), so they do not outshine the fighters; the station in play keeps them as they are.
const PANEL_GLOW_KEPT: float = 0.3
const PANEL_COLOR_KEPT: float = 0.3
## How finely the glow map is sampled for its panel cells: this many samples across (its swatches are uniform blocks).
const PANEL_GRID: int = 128

## Where the generated assets are read from (tests point it elsewhere).
var asset_root: String = ShipSpec.ASSET_ROOT
## The sky's environment, whose key light becomes the hall's fill; null leaves the key light alone.
var environment: SpaceEnvironment = null

var _camera: HangarCamera = null
var _elapsed_s: float = 0.0
var _wing: String = "alpha"
var _emitters: Array[LightEmitter] = []
var _fighters: Array[MeshInstance3D] = []
var _props: Array[MultiMeshInstance3D] = []
var _dimmed: Dictionary = {}  # a prop material -> the backdrop's own copy, its panel lights dimmed


func _ready() -> void:
	DebugConsole.registry.register_command(ConsoleCommand.new(&"backdrop",
			"Put the menu's camera this far into its loop round the Cobra hall (catwalk, pan down, floor, pan up)",
			[ConsoleArg.float_optional(&"time_s", 0.0, 0.0, 100000.0)]), _cmd_backdrop, self)
	DebugConsole.registry.register_provider(&"backdrop", ConsoleVars.new({
		&"loaded": {"get": is_loaded, "doc": "The Cobra hall is behind the menu (else M5's sky)"},
		&"fighters": {"get": func() -> int: return _fighters.size(), "doc": "Starfuries hung in the hall"},
		&"lights": {"get": func() -> int: return _emitters.size(), "doc": "Lamps entered into the light rig"},
		&"time_s": {"get": func() -> float: return snappedf(_elapsed_s, 0.01), "unit": "s", "doc": "How far into the camera's loop"},
		&"loop_s": {"get": func() -> float: return snappedf(_camera.period(), 0.01) if _camera != null else 0.0, "unit": "s",
				"doc": "One time round the loop"},
		&"leg": {"get": func() -> String: return HangarCamera.LEG_NAMES[_camera.leg_at(_elapsed_s)] if _camera != null else "",
				"doc": "The loop's leg: catwalk, pan down, floor or pan up"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.disconnect(_on_setting_changed)
	if environment != null and is_instance_valid(environment) and is_loaded():
		environment.hold_ambient(-1.0)  # the environment's resource is shared: give the ambient back to the setting


## Builds the hall from the generated station; false (and nothing built) when it is missing or not imported.
func load_interior() -> bool:
	_clear()
	var manifest: Dictionary = MeshAssets.read_manifest(ASSET_ID, asset_root)
	var drum: Dictionary = (manifest.get("pieces", {}) as Dictionary).get("drum", {})
	var props: Dictionary = drum.get("props", {})
	var picked: Dictionary = _top_arm(props.get("groups", []))
	if not picked.has("cobra_hall"):
		return false
	var hall_at: Vector3 = (picked["cobra_hall"] as Array[Transform3D])[0].origin
	# Doors down: half a turn about the arm's length, the hall's middle on the doors' plane at the origin.
	var turned := Transform3D(Basis(Vector3.BACK, PI), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -hall_at)
	var dir: String = asset_root.path_join(ASSET_ID)
	var kinds: Dictionary = props.get("kinds", {})
	for kind: String in picked:
		var mesh: Mesh = MeshAssets.prop_mesh(dir, props.get("surface", {}), String((kinds.get(kind, {}) as Dictionary).get("file", "")))
		if mesh == null:
			_clear()
			return false
		_add_props(kind, mesh, picked[kind], turned)
	var hang: Array[Vector3] = []
	for placed: Transform3D in picked.get("launch_carriage", []):
		hang.append(turned * placed.origin)
	var hall: Dictionary = ((manifest.get("hardpoints", {}) as Dictionary).get("cobra_arm", {}) as Dictionary).get("hall", {})
	var hall_z: Array = hall.get("z", [-106.5, 106.5])
	var half: float = 0.5 * (float(hall_z[1]) - float(hall_z[0]))
	for arm: Dictionary in ((manifest.get("hardpoints", {}) as Dictionary).get("cobra_arm", {}) as Dictionary).get("arms", []):
		if String(arm.get("name", "")) == ARM:
			_wing = String(arm.get("wing", _wing))
	_camera = HangarCamera.create(hang, Vector2(-half, half))
	_add_fighters(_camera.hang)
	_add_lights(_camera.hang)
	return true


# The top arm's instances of the hall's prop kinds, by kind: those standing up (+y), as the arm on top of the drum does.
static func _top_arm(groups: Array) -> Dictionary:
	var out: Dictionary = {}
	for group: Dictionary in groups:
		var kind: String = String(group.get("kind", ""))
		if not (kind in HALL_KINDS or kind.begins_with(LEAF_PREFIX)):
			continue
		var placed: Array[Transform3D] = []
		for flat: Variant in group.get("transforms", []):
			var at: Transform3D = PieceSections.transform_of(flat as Array)
			if (at.basis * Vector3.UP).normalized().dot(Vector3.UP) >= 0.99:
				placed.append(at)
		if not placed.is_empty():
			out[kind] = placed
	return out


func is_loaded() -> bool:
	return _camera != null


## The camera's pose after `delta` more seconds of the loop.
func advance(delta: float) -> Transform3D:
	_elapsed_s += delta
	return camera_pose()


func camera_pose() -> Transform3D:
	return _camera.pose(_elapsed_s) if _camera != null else Transform3D.IDENTITY


## The camera's loop (null before the hall is built).
func camera() -> HangarCamera:
	return _camera


func fighters() -> Array[MeshInstance3D]:
	return _fighters


func emitters() -> Array[LightEmitter]:
	return _emitters


func props() -> Array[MultiMeshInstance3D]:
	return _props


## Puts the camera `time_s` into its loop.
func set_time(time_s: float) -> void:
	_elapsed_s = maxf(time_s, 0.0)


func _add_props(kind: String, mesh: Mesh, placed: Array[Transform3D], turned: Transform3D) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = placed.size()
	for k: int in placed.size():
		MultiMeshUpload.set_instance_transform(multimesh, k, turned * placed[k])
	var node := MultiMeshInstance3D.new()
	node.name = kind
	node.multimesh = multimesh
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	if mesh.get_surface_count() > 0 and mesh.surface_get_material(0) != null:
		var own: Material = _dimmed_panels(mesh.surface_get_material(0))
		if own != mesh.surface_get_material(0):
			node.material_override = own
	add_child(node)
	_props.append(node)


# The backdrop's own copy of a prop material with the blue and green panel lights dimmed and grayed in a copy of its glow map;
# the material itself (cached, the station in play draws with it) stays as it is. The material when it has no such lights.
func _dimmed_panels(material: Material) -> Material:
	if _dimmed.has(material):
		return _dimmed[material]
	var made: Material = material
	var standard := material as StandardMaterial3D
	if standard != null and standard.emission_enabled and standard.emission_texture != null:
		# A copy: the headless renderer hands out the texture's own image, which the station in play shares.
		var glow: Image = standard.emission_texture.get_image()
		glow = glow.duplicate() as Image if glow != null else null
		if glow != null and (not glow.is_compressed() or glow.decompress() == OK):
			glow.clear_mipmaps()
			glow.convert(Image.FORMAT_RGBA8)
			if dim_panel_cells(glow):
				glow.generate_mipmaps()
				var copy := standard.duplicate() as StandardMaterial3D
				copy.emission_texture = ImageTexture.create_from_image(glow)
				made = copy
				if not Settings.changed.is_connected(_on_setting_changed):
					Settings.changed.connect(_on_setting_changed)
	_dimmed[material] = made
	return made


## Dims and grays a glow map's cool (blue and green) swatches in place, found on a coarse grid; true when it had any.
static func dim_panel_cells(glow: Image) -> bool:
	var step: int = maxi(1, glow.get_width() / PANEL_GRID)
	var found: bool = false
	for y: int in range(0, glow.get_height() - step + 1, step):
		for x: int in range(0, glow.get_width() - step + 1, step):
			var c: Color = glow.get_pixel(x + step / 2, y + step / 2)
			var cool: float = maxf(c.g, c.b)
			if cool > 0.05 and cool > 1.5 * c.r:
				var gray: float = c.get_luminance()
				var dimmed: Color = Color(gray, gray, gray).lerp(c, PANEL_COLOR_KEPT) * PANEL_GLOW_KEPT
				dimmed.a = c.a
				glow.fill_rect(Rect2i(x, y, step, step), dimmed)
				found = true
	return found


# The copies follow the hull sheen setting as their materials do (MeshAssets has already updated those when this runs).
func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key != &"hull_sheen":
		return
	for source: Material in _dimmed:
		var copy := _dimmed[source] as StandardMaterial3D
		var from := source as StandardMaterial3D
		if copy == null or from == null or copy == from:
			continue
		copy.clearcoat_enabled = from.clearcoat_enabled
		copy.clearcoat = from.clearcoat
		copy.clearcoat_roughness = from.clearcoat_roughness


# The real Starfury at every carriage's hang point, nose fore, in the arm's wing livery: the first wave over the doors numbered 1
# to 6 fore to aft, the second wave (a slot aft of each) 7 to 12; each named <wing>_<door>_<wave>.
func _add_fighters(hang: Array[Vector3]) -> void:
	var mesh: Mesh = MeshAssets.for_asset(FIGHTER, asset_root)
	if mesh == null:
		push_warning("HangarBackdrop: %s is missing; the hall stays empty" % FIGHTER)
		return
	var section: Dictionary = MeshAssets.livery_section(FIGHTER, asset_root)
	var doors: int = floori(hang.size() / 2.0)
	for k: int in hang.size():
		var door: int = floori(k / 2.0) + 1
		var wave: int = k % 2 + 1
		var ship := MeshInstance3D.new()
		ship.name = "%s_%d_%d" % [_wing, door, wave]
		ship.mesh = mesh
		ship.position = hang[k]
		add_child(ship)
		Livery.for_wing(_wing, door + (wave - 1) * doors, section).apply(ship)
		_fighters.append(ship)


# The six lamps down the row into the light rig, and the key light as the hall's dim red fill from above.
func _add_lights(hang: Array[Vector3]) -> void:
	var rig: LightRig = LightRig.of(self)
	if rig == null or hang.is_empty():
		return
	for k: int in LAMPS:
		var white: bool = k % 2 == 1
		var at := Vector3(0.0 if white else RED_X * (1.0 if k % 4 == 0 else -1.0), LAMP_Y, lerpf(hang[0].z, hang[-1].z, k / (LAMPS - 1.0)))
		var emitter := LightEmitter.new("hall lamp %d" % (k + 1), LightEmitter.PRIORITY_CABIN, WHITE if white else RED,
				WHITE_ENERGY if white else RED_ENERGY, LAMP_RANGE_M if white else RED_RANGE_M)
		emitter.attenuation = LAMP_ATTENUATION if white else RED_ATTENUATION
		emitter.position = to_global(at)
		rig.add_emitter(emitter)
		_emitters.append(emitter)
	if rig.key_star == null:
		return
	if environment != null:
		environment.hold_key_star(true)  # the sun is not seen in here
		environment.hold_ambient(AMBIENT)
	rig.key_star.light_color = FILL_COLOR
	rig.key_star.light_energy = FILL_ENERGY
	rig.key_star.global_basis = Basis.looking_at(global_basis * FILL_DIRECTION.normalized(), Vector3.FORWARD)


func _clear() -> void:
	for node: Node3D in _props + _fighters:
		node.queue_free()
	for emitter: LightEmitter in _emitters:
		emitter.energy = 0.0  # dark, so the rig no longer picks it
	_props.clear()
	_fighters.clear()
	_emitters.clear()
	_camera = null


func _cmd_backdrop(args: Dictionary) -> ConsoleResult:
	if not is_loaded():
		return ConsoleResult.failure("the Cobra hall is not loaded (run scripts/gen_assets.sh, then import)")
	set_time(float(args[&"time_s"]))
	return ConsoleResult.line("backdrop at %.1f s of %.1f s (%s)" % [_elapsed_s, _camera.period(), HangarCamera.LEG_NAMES[_camera.leg_at(_elapsed_s)]])
