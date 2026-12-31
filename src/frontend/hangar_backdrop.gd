class_name HangarBackdrop
extends MenuView
## The main menu's Cobra hall (Q182, Q183): the reference Babylon 5's Cobra hall under the top arm (`babylon5_station_ref`'s
## props: the hall, its lamps with the doors shut, the launch carriages with their arms and jaws, the shut door leaves) with one
## `wing`'s twelve real Starfuries hung from the carriages in their numbered livery, seen from `HangarCamera`'s slow loop. The
## station's four arms are alike but for the wing in them, so one hall serves for all; each begins the loop elsewhere. Lit dark
## and contrasty, as the show's Cobra bay: seven lamps through the light rig (all its omni slots, so none ever swaps), warm
## white over the row and red by the walls, short and steep so the dark stays between them; the key light a faint neutral fill
## and the ambient light capped low; the hall's blue and green panel lights dimmed and grayed on the backdrop's own copy of their
## material. Without the generated station it stays empty and the front end keeps M5's sky.
##
## The hall is drawn in its own frame, turned so the doors are the floor: x across, y up from the doors' plane, the fighters'
## noses toward -z.

const ASSET_ID: String = "babylon5_station_ref"
const FIGHTER: String = "starfury_aurora"
## Where in the camera's loop each wing's view begins and, a full round later, ends: the leg, and how much of it is left out.
const BEGINS: Dictionary[String, Array] = {
	"alpha": [HangarCamera.Leg.CATWALK, 0.0],
	"beta": [HangarCamera.Leg.FLOOR, 0.0],
	"delta": [HangarCamera.Leg.CATWALK, 0.5],
	"zeta": [HangarCamera.Leg.PAN_UP, 0.0],
}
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

## The wing whose Starfuries hang here, one of the station's arms'. Set before the view is built.
var wing: String = "alpha"

var _camera: HangarCamera = null
var _begins_s: float = 0.0  # into the camera's loop
var _emitters: Array[LightEmitter] = []
var _fighters: Array[MeshInstance3D] = []
var _props: Array[MultiMeshInstance3D] = []
var _glow: Image = null  # the dimmed glow map while the hall is built, null when it has no panel lights
var _dimmed: Dictionary = {}  # a prop material -> the backdrop's own copy, its panel lights dimmed


func _exit_tree() -> void:
	if Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.disconnect(_on_setting_changed)


## The environment's resource is shared: the ambient light goes back to the setting, the key light to the star, and the lamps go
## out of the rig.
func release() -> void:
	var rig: LightRig = LightRig.of(self)
	if rig != null:
		for emitter: LightEmitter in _emitters:
			rig.remove_emitter(emitter)
	if environment != null and is_instance_valid(environment) and is_loaded():
		environment.hold_ambient(-1.0)
		environment.hold_key_star(false)
		environment.use_star_of(&"local")


func files() -> PackedStringArray:
	var out: PackedStringArray = []
	var props: Dictionary = _props_entry()
	var dir: String = asset_root.path_join(ASSET_ID)
	for kind: String in _top_arm(props.get("groups", [])):
		out.append(dir.path_join(_kind_file(props, kind)))
	for file: String in maps_of(props.get("surface", {})):
		out.append(dir.path_join(file))
	var ship: Dictionary = MeshAssets.read_manifest(FIGHTER, asset_root).get("mesh", {})
	var ship_dir: String = asset_root.path_join(FIGHTER)
	if not ship.is_empty():
		out.append(ship_dir.path_join(String(ship.get("file", ""))))
	for surface: Dictionary in ship.get("surfaces", []):
		for file: String in maps_of(surface):
			if not out.has(ship_dir.path_join(file)):
				out.append(ship_dir.path_join(file))
	var digits: String = String((MeshAssets.livery_section(FIGHTER, asset_root).get("digits", {}) as Dictionary).get("file", ""))
	if not digits.is_empty():
		out.append(ship_dir.path_join(digits))
	return out


## The hall from the generated station: its dimmed panel lights, its props, the fighters, and the lamps.
func build_steps() -> Array[Callable]:
	return [_dim_glow, _build_hall, _load_fighter, _add_fighters, _add_lights]


func _props_entry() -> Dictionary:
	var pieces: Dictionary = MeshAssets.read_manifest(ASSET_ID, asset_root).get("pieces", {})
	return (pieces.get("drum", {}) as Dictionary).get("props", {})


static func _kind_file(props: Dictionary, kind: String) -> String:
	return String(((props.get("kinds", {}) as Dictionary).get(kind, {}) as Dictionary).get("file", ""))


func _build_hall() -> bool:
	var manifest: Dictionary = MeshAssets.read_manifest(ASSET_ID, asset_root)
	var props: Dictionary = _props_entry()
	var picked: Dictionary = _top_arm(props.get("groups", []))
	var cobra_arm: Dictionary = (manifest.get("hardpoints", {}) as Dictionary).get("cobra_arm", {})
	var has_wing: bool = (cobra_arm.get("arms", []) as Array).any(func(arm: Dictionary) -> bool: return String(arm.get("wing", "")) == wing)
	if not (picked.has("cobra_hall") and has_wing):
		return false
	var hall_at: Vector3 = (picked["cobra_hall"] as Array[Transform3D])[0].origin
	# Doors down: half a turn about the arm's length, the hall's middle on the doors' plane at the origin.
	var turned := Transform3D(Basis(Vector3.BACK, PI), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -hall_at)
	var dir: String = asset_root.path_join(ASSET_ID)
	for kind: String in picked:
		var mesh: Mesh = MeshAssets.prop_mesh(dir, props.get("surface", {}), _kind_file(props, kind))
		if mesh == null:
			return false
		_add_props(kind, mesh, picked[kind], turned)
	_glow = null
	var hang: Array[Vector3] = []
	for placed: Transform3D in picked.get("launch_carriage", []):
		hang.append(turned * placed.origin)
	var hall_z: Array = (cobra_arm.get("hall", {}) as Dictionary).get("z", [-106.5, 106.5])
	var half: float = 0.5 * (float(hall_z[1]) - float(hall_z[0]))
	_camera = HangarCamera.create(hang, Vector2(-half, half))
	var begins: Array = BEGINS.get(wing, BEGINS["alpha"])
	_begins_s = _camera.leg_time(begins[0] as HangarCamera.Leg, begins[1])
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


func period() -> float:
	return _camera.period() if _camera != null else 0.0


func leg_name() -> String:
	return HangarCamera.LEG_NAMES[_camera.leg_at(_begins_s + _elapsed_s)] if _camera != null else ""


func camera_pose() -> Transform3D:
	return _camera.pose(_begins_s + _elapsed_s) if _camera != null else Transform3D.IDENTITY


## The camera's loop (null before the hall is built).
func camera() -> HangarCamera:
	return _camera


func fighters() -> Array[MeshInstance3D]:
	return _fighters


func emitters() -> Array[LightEmitter]:
	return _emitters


func props() -> Array[MultiMeshInstance3D]:
	return _props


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


# A copy of the props' glow map with its panel lights dimmed, for `_dimmed_panels`.
func _dim_glow() -> bool:
	var props: Dictionary = _props_entry()
	var path: String = asset_root.path_join(ASSET_ID).path_join(MeshAssets.map_file(props.get("surface", {}), "emissive"))
	var map: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	# A copy: the headless renderer hands out the texture's own image, which the station in play shares.
	var glow: Image = map.get_image() if map != null else null
	glow = glow.duplicate() as Image if glow != null else null
	if glow != null and (not glow.is_compressed() or glow.decompress() == OK):
		glow.clear_mipmaps()
		glow.convert(Image.FORMAT_RGBA8)
		if dim_panel_cells(glow):
			glow.generate_mipmaps()
			_glow = glow
	return true


# The backdrop's own copy of the props' material with the dimmed glow map; the material itself (cached, the station in play draws
# with it) stays as it is. The material when it has no panel lights.
func _dimmed_panels(material: Material) -> Material:
	if _dimmed.has(material):
		return _dimmed[material]
	var made: Material = material
	var standard := material as StandardMaterial3D
	if standard != null and standard.emission_enabled and standard.emission_texture != null and _glow != null:
		var copy := standard.duplicate() as StandardMaterial3D
		copy.emission_texture = ImageTexture.create_from_image(_glow)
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


# The Starfury's mesh and materials, on their own: `MeshAssets` keeps them.
func _load_fighter() -> bool:
	MeshAssets.for_asset(FIGHTER, asset_root)
	return true


# The real Starfury at every carriage's hang point, nose fore, in the wing's livery: the first wave over the doors numbered 1
# to 6 fore to aft, the second wave (a slot aft of each) 7 to 12; each named <wing>_<door>_<wave>.
func _add_fighters() -> bool:
	var hang: Array[Vector3] = _camera.hang
	var mesh: Mesh = MeshAssets.for_asset(FIGHTER, asset_root)
	if mesh == null:
		push_warning("HangarBackdrop: %s is missing; the hall stays empty" % FIGHTER)
		return true
	var section: Dictionary = MeshAssets.livery_section(FIGHTER, asset_root)
	var doors: int = floori(hang.size() / 2.0)
	for k: int in hang.size():
		var door: int = floori(k / 2.0) + 1
		var wave: int = k % 2 + 1
		var ship := MeshInstance3D.new()
		ship.name = "%s_%d_%d" % [wing, door, wave]
		ship.mesh = mesh
		ship.position = hang[k]
		add_child(ship)
		Livery.for_wing(wing, door + (wave - 1) * doors, section).apply(ship)
		_fighters.append(ship)
	return true


# The six lamps down the row into the light rig, and the key light as the hall's dim red fill from above.
func _add_lights() -> bool:
	var hang: Array[Vector3] = _camera.hang
	var rig: LightRig = LightRig.of(self)
	if rig == null or hang.is_empty():
		return true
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
		return true
	if environment != null:
		environment.hold_key_star(true)  # the sun is not seen in here
		environment.hold_ambient(AMBIENT)
	rig.key_star.light_color = FILL_COLOR
	rig.key_star.light_energy = FILL_ENERGY
	rig.key_star.global_basis = Basis.looking_at(global_basis * FILL_DIRECTION.normalized(), Vector3.FORWARD)
	return true
