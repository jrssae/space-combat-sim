class_name PartedHull
extends RefCounted
## What is left of a ship that comes apart (`JoinedPieces`), on the ship itself: without the pieces that are out or lost it is a smaller
## ship. Its skin is drawn without them, nothing of them can be hit or run into, their guns and drives are not its own, and it flies with
## the mass, the turning and the drive that are left, so it handles as the whole ship did.
##
## Its hull points: a piece that flies by itself has taken its own along; one that is lost still counts, so the display shows what is gone.

const PARTED_DIR: String = "parted"
const REST: String = "upper"
## No piece takes more than this off the whole ship's turning, whatever the numbers of its asset say.
const LEAST_INERTIA: float = 0.1

var names := PackedStringArray()
## Each piece's sections, its share of the whole hull, its mass, its turning about the ship's origin and its middle there.
var sections: Array[PackedStringArray] = []
var shares := PackedFloat64Array()

var _ship: CapitalShip = null
var _mass := PackedFloat64Array()
var _inertia := PackedVector3Array()
var _middle := PackedVector3Array()
var _whole_sections: CapitalSections = null
var _whole_spec: ShipSpec = null
var _whole_hardpoints: Dictionary = {}
var _whole_engine_shares: Dictionary = {}
var _shapes: Dictionary[String, Array] = {}  # section -> its collision nodes
var _looks: Dictionary = {}  # the parted meshes' entries, by what is left


func _init(ship: CapitalShip, raw: Array) -> void:
	_ship = ship
	for entry: Dictionary in raw:
		names.append(str(entry["name"]))
		sections.append(PackedStringArray(entry["sections"] as Array))
		shares.append(float(entry["hull_share"]))
		_mass.append(float(entry["mass_kg"]))
		_inertia.append(JsonFile.vec3(entry["inertia_kg_m2"]))
		_middle.append(JsonFile.vec3(entry["center_of_mass"]))
	_whole_sections = ship.sections
	_whole_spec = ship.spec
	_whole_hardpoints = ship.hardpoints()


## The ship is built: its nodes and its ledger are there to take apart.
func begin() -> void:
	_whole_engine_shares = _ship.damage.engine_shares.duplicate()
	var nodes: Array[Node] = _ship.get_children().filter(func(n: Node) -> bool: return n is CollisionShape3D)
	var at: int = 0
	for entry: Dictionary in _whole_sections.on(CapitalSections.HULL):
		var own: Array = nodes.slice(at, at + (entry["shapes"] as Array).size())
		_shapes[str(entry["name"])] = own
		at += own.size()


## The whole ship's hull points, whatever is left of it.
func whole_points() -> float:
	return _whole_spec.hull_max


## The points of piece `index` when whole, and of what is left without any of them.
func points_of(index: int) -> float:
	return shares[index] * whole_points()


func rest_points() -> float:
	var out: float = whole_points()
	for index: int in names.size():
		out -= points_of(index)
	return out


## The sections that belong to none of the pieces.
func rest_sections() -> PackedStringArray:
	var out := PackedStringArray()
	for name: String in _whole_sections.by_name:
		if not sections.any(func(own: PackedStringArray) -> bool: return own.has(name)):
			out.append(name)
	return out


## Loads the skins it may be drawn with, while nobody minds the time it takes.
func prepare() -> void:
	if not _looks.is_empty():
		return
	_looks = MeshAssets.read_manifest(_ship.spec.asset_id.path_join(PARTED_DIR)).get("pieces", {})
	for key: String in _looks:
		var mesh: Dictionary = (_looks[key] as Dictionary)["mesh"]
		for entry: Dictionary in [mesh] + (mesh.get("lods", []) as Array):
			MeshAssets.load_textured(_ship._dir.path_join(PARTED_DIR), entry)


## Makes the ship what is left of it without the pieces in `gone`; those of them in `lost` fly nowhere else.
func fit(gone: PackedInt32Array, lost: PackedInt32Array) -> void:
	prepare()
	var without := PackedStringArray()
	for index: int in gone:
		without.append_array(sections[index])
	_ship.sections = _sections_without(without)
	for section: String in _shapes:
		for node: CollisionShape3D in _shapes[section]:
			node.disabled = without.has(section)
	_fit_surface()
	_fit_damage(without)
	_fit_flight(gone, lost)
	_draw(gone)
	_ship._refit_drive()
	for table: Node in [CapitalBeams.of(_ship.get_parent()), CapitalGuns.of(_ship.get_parent())]:
		if table != null:
			(table as CapitalWeapons).refresh(_ship)


# The sections still there, their shares of the hull out of what is left.
func _sections_without(without: PackedStringArray) -> CapitalSections:
	if without.is_empty():
		return _whole_sections
	var out := CapitalSections.new()
	out.valid = true
	for entry: Dictionary in _whole_sections.pieces:
		if not without.has(str(entry["name"])):
			out.pieces.append(entry)
	var total: float = 0.0
	for name: String in _whole_sections.by_name:
		total += 0.0 if without.has(name) else float((_whole_sections.by_name[name] as Dictionary)["hull_share"])
	for name: String in _whole_sections.by_name:
		if not without.has(name):
			var section: Dictionary = (_whole_sections.by_name[name] as Dictionary).duplicate()
			section["hull_share"] = float(section["hull_share"]) / total
			out.by_name[name] = section
	return out


func _fit_surface() -> void:
	var surfaces: CapitalSurfaces = _ship.surfaces
	var volumes: Array[HitShape] = _ship.sections.volumes_of(CapitalSections.HULL)
	surfaces.packed_volumes = Station.pack_volumes(volumes)
	surfaces.packed_hulls = Station.pack_hulls(_ship.sections.shapes_of(CapitalSections.HULL), volumes)
	surfaces.volume_sections[CapitalSections.HULL] = _ship.sections.volume_sections(CapitalSections.HULL)
	if surfaces.core != null and is_instance_valid(surfaces.core):
		surfaces.register(surfaces.core, _ship.get_instance_id(), _ship.name, _ship.rotors, _ship.damageable, _ship.damage)


# What is not there counts as lost to whoever asks for a gun, a drive or a section, and as no loss of the drive's.
func _fit_damage(without: PackedStringArray) -> void:
	var damage: CapitalDamage = _ship.damage
	for section: String in without:
		damage.sections[section].hp = 0.0
		damage.sections[section].state = CapitalSection.State.DESTROYED
	damage.engine_shares.clear()
	for engine: String in _whole_engine_shares:
		if not without.has(damage.engine_sections[engine]):
			damage.engine_shares[engine] = _whole_engine_shares[engine]


func _fit_flight(gone: PackedInt32Array, lost: PackedInt32Array) -> void:
	var spec: ShipSpec = _whole_spec
	var hardpoints: Dictionary = _whole_hardpoints
	if not gone.is_empty():
		spec = _whole_spec.duplicate() as ShipSpec
		var middle: Vector3 = JsonFile.vec3(_whole_hardpoints["center_of_mass"])
		var moment: Vector3 = _whole_spec.mass * middle
		var inertia: Vector3 = _whole_spec.inertia + _whole_spec.mass * _about(middle)
		var left: float = _whole_spec.mass
		for index: int in gone:
			left -= _mass[index]
			moment -= _mass[index] * _middle[index]
			inertia -= _inertia[index]
		middle = moment / left
		inertia = (inertia - left * _about(middle)).max(LEAST_INERTIA * _whole_spec.inertia)
		var engines: Array = (_whole_hardpoints["engines"] as Array).filter(func(e: Dictionary) -> bool:
			return _ship.damage.engine_shares.has(str(e["name"])))
		var share: float = left / _whole_spec.mass
		spec.mass = left
		spec.inertia = inertia
		spec.rcs_force_max = share * _whole_spec.rcs_force_max
		spec.rcs_torque_max = _whole_spec.rcs_torque_max * inertia / _whole_spec.inertia
		spec.pod_main_thrust = share * _whole_spec.pod_main_thrust * float((_whole_hardpoints["engines"] as Array).size()) / float(engines.size())
		spec.pod_retro_thrust = spec.pod_main_thrust * _whole_spec.pod_retro_thrust / _whole_spec.pod_main_thrust
		for index: int in gone:
			spec.hull_max -= 0.0 if lost.has(index) else points_of(index)
		hardpoints = _whole_hardpoints.duplicate()
		hardpoints["engines"] = engines
		hardpoints["center_of_mass"] = [middle.x, middle.y, middle.z]
	_ship.spec = spec
	_ship._hardpoints = hardpoints
	_ship.drive.full_layout = CapitalPropulsion.layout(hardpoints, CapitalPropulsion.is_lopsided(hardpoints))
	_ship.mass = spec.mass
	_ship.inertia = spec.inertia
	# A body's velocity is its middle's: the hull that is left keeps the motion it had, turning included.
	var shift: Vector3 = _ship.global_basis * (_ship.drive.full_layout.center_of_mass - _ship.center_of_mass)
	_ship.center_of_mass = _ship.drive.full_layout.center_of_mass
	_ship.linear_velocity += _ship.angular_velocity.cross(shift)
	_ship.damageable.hull.max_hp = spec.hull_max
	_ship.damage.hull_max = spec.hull_max


static func _about(at: Vector3) -> Vector3:
	return Vector3(at.y * at.y + at.z * at.z, at.x * at.x + at.z * at.z, at.x * at.x + at.y * at.y)


func _draw(gone: PackedInt32Array) -> void:
	var key: String = REST
	for index: int in names.size():
		key += "" if gone.has(index) else "_" + names[index]
	if gone.is_empty():
		_ship.hull_piece.wear_own()
	elif _looks.has(key):
		_ship.hull_piece.wear(_ship._dir.path_join(PARTED_DIR), (_looks[key] as Dictionary)["mesh"])
