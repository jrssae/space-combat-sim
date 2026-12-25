class_name DockingBayFit
extends RefCounted
## Which hulls may use Babylon 5's main docking bay, and so how each one launches (M10-T100, Q122). Pure.
##
## - **Size rule:** a hull fits when its collision shapes seen from ahead, lying square in the opening (its top along the opening's
##   short side, its wings along the long one: the manifest's `up`, turned in the drum on the reference model), stay `MARGIN_M`
##   inside the mouth's clear outline (the station manifest's `main_docking_bay_opening`, M7-T25's band across a taller core), and
##   it lies wholly in the black void behind the inner doors with `WALL_GAP_M` to spare at each end. A craft that folds its wings
##   for the station (`WingFold.folds_for_station`) is measured folded. Whatever fits may dock; anything bigger is refused.
## - **One list:** a hull must also fit the old 8 km station's bay (`list_bay`, its outline kept here), so the ships that dock did
##   not change with the reference model (its wider mouth would take the Bokmai and a Saturn).
## - **Launch:** Starfuries and Thunderbolts (the catalogue's `wing` hulls, Q120) launch from a Cobra bay; any other hull that fits
##   launches out of the docking bay; a hull too big for it starts outside, off the docking sphere.
##
## The bay comes from the station's manifest; `of_type` caches each hull's answer.

enum Launch { COBRA_BAY, DOCKING_BAY, OUTSIDE }
const LAUNCH_NAMES: Array[String] = ["cobra_bay", "docking_bay", "outside"]

## Room kept between the hull and the mouth's outline all round, metres (as `test_docking_fit.gd`, M7-T25).
const MARGIN_M: float = 2.0
## Room kept between the hull and the inner doors, and the void's back wall, metres.
const WALL_GAP_M: float = 10.0
## Points on each round end of a capsule's outline.
const RING_POINTS: int = 16
## The old 8 km station's mouth outline (level, x across, y up) and the depth behind its inner doors, metres: the bay that keeps
## the list of ships that dock (numbers copied from its manifest).
const LIST_OPENING: Array[Vector2] = [Vector2(36.6222, 0.0), Vector2(34.2222, 8.3556), Vector2(22.7556, 8.3556),
		Vector2(19.9111, 15.0222), Vector2(0.0, 15.0222), Vector2(-19.9111, 15.0222), Vector2(-22.7556, 8.3556),
		Vector2(-34.2222, 8.3556), Vector2(-36.6222, 0.0), Vector2(-34.2222, -8.3556), Vector2(-22.7556, -8.3556),
		Vector2(-19.9111, -15.0222), Vector2(0.0, -15.0222), Vector2(19.9111, -15.0222), Vector2(22.7556, -8.3556),
		Vector2(34.2222, -8.3556)]
const LIST_VOID_DEPTH_M: float = 187.6

var valid: bool = false
var error: String = ""
## The mouth's clear outline about the bay's axis (x across, y up, the drum's frame), metres.
var opening := PackedVector2Array()
## How far the opening's up is turned about the axis from the drum's, degrees (counter-clockwise seen from ahead): a hull lying
## square in the opening is turned as much.
var turn_deg: float = 0.0
## How deep the void runs from the inner doors to its back wall, metres.
var void_depth_m: float = 0.0

static var _bay: DockingBayFit = null
static var _list_bay: DockingBayFit = null  # the old station's bay, which keeps the list
static var _answers: Dictionary = {}  # type -> {"fits": bool, "level_only": bool}


## The station's bay, read once.
static func bay() -> DockingBayFit:
	if _bay == null:
		_bay = from_hardpoints(StationHardpoints.from_manifest(MeshAssets.read_manifest(Station.ASSET_ID)))
	return _bay


## The bay of `hardpoints`; `valid` false when its docking bay lacks the outline or the doors.
static func from_hardpoints(hardpoints: StationHardpoints) -> DockingBayFit:
	var made := DockingBayFit.new()
	var dock: Dictionary = hardpoints.main_docking_bay if hardpoints != null and hardpoints.valid else {}
	for key: String in ["main_docking_bay_opening", "main_docking_bay_mouth", "main_docking_bay_doors", "main_docking_bay_airlock"]:
		if not dock.has(key):
			made.error = "the main docking bay has no %s" % key
			return made
	made.opening = dock["main_docking_bay_opening"]
	var up: Vector3 = dock.get("up", Vector3.UP)
	made.turn_deg = rad_to_deg(atan2(-up.x, up.y))
	var mouth: Vector3 = dock["main_docking_bay_mouth"]
	var doors: Vector3 = dock["main_docking_bay_doors"]
	made.void_depth_m = ((dock["main_docking_bay_airlock"] as Vector3) - doors).dot((doors - mouth).normalized())
	made.valid = made.opening.size() >= 3 and made.void_depth_m > 0.0
	made.error = "" if made.valid else "the main docking bay's outline or void is empty"
	return made


## The old 8 km station's bay, which keeps the list of ships that dock.
static func list_bay() -> DockingBayFit:
	if _list_bay == null:
		_list_bay = DockingBayFit.new()
		_list_bay.opening = PackedVector2Array(LIST_OPENING)
		_list_bay.void_depth_m = LIST_VOID_DEPTH_M
		_list_bay.valid = true
	return _list_bay


## Forgets the cached bay and answers (tests that swap assets).
static func reset() -> void:
	_bay = null
	_list_bay = null
	_answers.clear()


## Whether a hull of catalogue `type` fits the docking bay.
static func fits(type: StringName) -> bool:
	return bool(_answer(type)["fits"])


## Whether `type` fits the bay only lying square in the opening (its top along the opening's short side), not on its side.
static func level_only(type: StringName) -> bool:
	return bool(_answer(type)["level_only"])


## How a hull of `type` launches at Babylon 5.
static func launch_of(type: StringName) -> Launch:
	if ShipCatalog.is_wing_hull(type):
		return Launch.COBRA_BAY
	return Launch.DOCKING_BAY if fits(type) else Launch.OUTSIDE


static func launch_name(type: StringName) -> String:
	return LAUNCH_NAMES[launch_of(type)]


## Why the player in `type` may not dock, or "".
static func refusal(type: StringName) -> String:
	if fits(type):
		return ""
	var hull_name: String = ShipCatalog.entry_text(type, "name")
	return "the %s is too big for the docking bay" % (hull_name if not hull_name.is_empty() else String(type))


## Whether a hull with these collision shapes (`Hardpoints.collision`) fits, turned `roll_deg` about the bay's axis from lying
## square in the opening.
func fits_shapes(collision: Array[Dictionary], roll_deg: float = 0.0) -> bool:
	if not valid or collision.is_empty():
		return false
	var shrunk: Array[PackedVector2Array] = Geometry2D.offset_polygon(opening, -MARGIN_M, Geometry2D.JOIN_MITER)
	if shrunk.size() != 1:
		return false
	var turn := Transform2D(deg_to_rad(turn_deg + roll_deg), Vector2.ZERO)
	for entry: Dictionary in collision:
		if not Geometry2D.clip_polygons(turn * front_outline(entry), shrunk[0]).is_empty():
			return false
	var reach: Vector2 = reach_of(collision)
	return reach.x + reach.y + 2.0 * WALL_GAP_M <= void_depth_m


## One collision shape seen from ahead: the convex outline of its projection on the hull's x, y.
static func front_outline(entry: Dictionary) -> PackedVector2Array:
	var t: Transform3D = entry["transform"]
	var shape: Shape3D = entry["shape"]
	var points := PackedVector2Array()
	if shape is BoxShape3D:
		var half: Vector3 = 0.5 * (shape as BoxShape3D).size
		for i: int in 8:
			var p: Vector3 = t * Vector3(half.x * (1.0 if i & 1 else -1.0), half.y * (1.0 if i & 2 else -1.0), half.z * (1.0 if i & 4 else -1.0))
			points.append(Vector2(p.x, p.y))
	elif shape is CapsuleShape3D:
		var capsule := shape as CapsuleShape3D
		# Each end's circle, its polygon drawn just outside it so the outline never undercuts the round.
		var r: float = capsule.radius / cos(PI / float(RING_POINTS))
		for end: float in [-1.0, 1.0]:
			var c: Vector3 = t * Vector3(0.0, end * (0.5 * capsule.height - capsule.radius), 0.0)
			for k: int in RING_POINTS:
				var a: float = TAU * (float(k) + 0.5) / float(RING_POINTS)
				points.append(Vector2(c.x + r * cos(a), c.y + r * sin(a)))
	return Geometry2D.convex_hull(points)


## How far a hull's shapes reach ahead of its origin (`x`, the nose is -Z) and behind it (`y`), metres.
static func reach_of(collision: Array[Dictionary]) -> Vector2:
	var fore: float = 0.0
	var aft: float = 0.0
	for entry: Dictionary in collision:
		var t: Transform3D = entry["transform"]
		var shape: Shape3D = entry["shape"]
		var half := Vector3.ZERO
		if shape is BoxShape3D:
			half = 0.5 * (shape as BoxShape3D).size
		elif shape is CapsuleShape3D:
			half = Vector3((shape as CapsuleShape3D).radius, 0.5 * (shape as CapsuleShape3D).height, (shape as CapsuleShape3D).radius)
		var reach: float = absf(t.basis.x.z) * half.x + absf(t.basis.y.z) * half.y + absf(t.basis.z.z) * half.z
		fore = maxf(fore, reach - t.origin.z)
		aft = maxf(aft, t.origin.z + reach)
	return Vector2(fore, aft)


## A hull's collision shapes as it flies into the bay: the wings folded when the craft folds them for the station.
static func docking_shapes(type: StringName) -> Array[Dictionary]:
	var spec: ShipSpec = ShipCatalog.spec_for(type) if ShipCatalog.has_type(type) else null
	if spec == null:
		return [] as Array[Dictionary]
	if WingFold.folds_for_station(spec.asset_id):
		return folded_shapes(spec.asset_id)
	var hp: Hardpoints = Hardpoints.load_file(spec.hardpoints_path())
	return hp.collision if hp.valid else [] as Array[Dictionary]


## The collision shapes of craft `asset` with its wings folded, as they are when it has no fold; empty for an unknown asset.
static func folded_shapes(asset: String) -> Array[Dictionary]:
	var path: String = "%s/%s/hardpoints.json" % [ShipSpec.ASSET_ROOT, asset]
	var hp: Hardpoints = Hardpoints.load_file(path) if FileAccess.file_exists(path) else null
	if hp == null or not hp.valid:
		return [] as Array[Dictionary]
	var fold: Dictionary = WingFold.of_asset(asset)
	if fold.is_empty():
		return hp.collision
	var out: Array[Dictionary] = []
	for entry: Dictionary in hp.collision:
		var turned: Dictionary = entry.duplicate()
		for chunk: Variant in hp.raw.get("chunks", []) as Array:
			var chunk_name: String = str((chunk as Dictionary).get("name", "")) if chunk is Dictionary else ""
			if WingFold.WINGS.has(chunk_name) and str(entry["name"]).begins_with(chunk_name):
				turned["transform"] = WingFold.wing_turn(chunk, 1.0, float(fold.get("fold_deg", 0.0))) * (entry["transform"] as Transform3D)
		out.append(turned)
	return out


static func _answer(type: StringName) -> Dictionary:
	bay()  # forgets another model's answers
	if not _answers.has(type):
		var shapes: Array[Dictionary] = docking_shapes(type)
		var bays: Array[DockingBayFit] = [bay()]
		if list_bay() != bay():
			bays.append(list_bay())
		var level: bool = true
		var rolled: bool = true
		for each: DockingBayFit in bays:
			level = level and each.fits_shapes(shapes)
			rolled = rolled and each.fits_shapes(shapes, 90.0)
		_answers[type] = {"fits": level, "level_only": level and not rolled}
	return _answers[type]
