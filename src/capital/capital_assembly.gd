class_name CapitalAssembly
extends RefCounted
## Builds a `CapitalShip`'s body and look from its generated asset: the manifest and `hardpoints.json` are read, the hull
## piece, its marks, doors, bay interiors, hangar, hit volumes and docking collars are added, then every rotating piece.
## Static; it writes into the ship it is given, once, at creation, and keeps no reference to it.
##
## The `hardpoints.json` keys the build reads (a new hull needs no code, only these): `jump_point` (`position`)
## here; `mark_atlas` and the marks list (`HullMarks`); `doors` and `bays` (`BayDoors`, `InteriorZones`,
## `CapitalBayLamps`, `BayBerths` through the hangar); `chunks`; the engines and the rest through `CapitalPropulsion`,
## `CapitalSections`, `CapitalDamage` and `ShipDock` (`docking_ports`); `emitters` and `meeting_point` (`BeamFocus`).
##
## Child order, which the rest relies on: the hull's collision shapes, `Hull` (its marks and doors inside it), the bay
## interiors, the hangar, `Targetable`, `Damageable`, the docking collars, the cradles (`cradles`: `CarrierDock`) and what
## holds the doors open for them; then each rotor's pivot and body, each turning gun pair's, and the engines'
## plumes (`CapitalPlumes`), the light that follows its beam's charge (`BeamChargeLight`), a station's `Mooring` and a platform's `CapitalPost`.


## Fills `ship` from `loaded` (its catalogue spec); false, with a warning, when its asset is missing or broken.
static func build(ship: CapitalShip, loaded: ShipSpec, display_name: String) -> bool:
	ship._manifest = loaded.manifest()
	ship.sections = CapitalSections.from_manifest(ship._manifest)
	ship._hardpoints = JsonFile.object_if_any(loaded.hardpoints_path())
	CapitalData.drop_lost_weapons(ship._hardpoints)
	ship.layout = CapitalPropulsion.layout(ship._hardpoints, CapitalPropulsion.is_lopsided(ship._hardpoints), CapitalPropulsion.is_gravitic(loaded))
	ship.drive.full_layout = ship.layout
	var pieces: Dictionary = ship._manifest.get("pieces", {}) if ship._manifest.get("pieces") is Dictionary else {}
	if not ship.sections.valid or not ship.layout.valid or not pieces.has(CapitalSections.HULL):
		push_warning("CapitalShip: %s is not generated or is broken (%s %s); run scripts/gen_assets.sh, then import" % [
				loaded.asset_id, ship.sections.error, ship.layout.error])
		return false
	var wrong: String = CapitalPosedPart.problem_of(pieces)
	ship.beam_focus = BeamFocus.of_hardpoints(ship._hardpoints, ship.sections)
	if wrong.is_empty() and ship.beam_focus != null:
		wrong = ship.beam_focus.error
	if not wrong.is_empty():
		push_warning("CapitalShip: %s is broken: %s" % [loaded.asset_id, wrong])
		return false
	ship.spec = loaded
	ship._dir = ShipSpec.ASSET_ROOT.path_join(loaded.asset_id)
	ship.flight_spec = CapitalPropulsion.flight_spec(ship.spec, CapitalPropulsion.main_count(ship.layout))
	ship.mass = ship.spec.mass
	ship.inertia = ship.spec.inertia
	ship.max_contacts_reported = CapitalShip.CONTACTS_REPORTED
	ship.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	ship.center_of_mass = ship.layout.center_of_mass
	var dims: Dictionary = ship._manifest.get("dimensions_m", {})
	ship._half = 0.5 * Vector3(float(dims.get("span", 0.0)), float(dims.get("height", 0.0)), float(dims.get("length", 0.0)))
	ship.jump_drive.recharge_s = CapitalData.jump_recharge_s(ship.capital_class)
	_read_jump_anchor(ship)
	ship.skin_variant = HullSheenMaterial.variant_of_mesh((pieces[CapitalSections.HULL] as Dictionary).get("mesh", {}), display_name)
	_build_hull(ship, pieces[CapitalSections.HULL], display_name)
	for piece_name: String in ship.sections.bodies():
		ship.surfaces.volume_sections[piece_name] = ship.sections.volume_sections(piece_name)
		if piece_name != CapitalSections.HULL and pieces.has(piece_name):
			_build_rotor(ship, piece_name, pieces[piece_name])
	ship.fight = CapitalFight.new(ship)
	ship.poses = CapitalPoses.make(ship)
	ship.gather = CapitalGather.make(ship)
	CapitalGunPair.add_to(ship)
	CapitalPlumes.add_to(ship)
	CapitalJets.add_to(ship)
	CapitalRetros.add_to(ship)
	BeamChargeLight.add_to(ship)
	BellPaint.wear(ship)
	ship.mooring = Mooring.add_to(ship)
	ship.post = CapitalPost.add_to(ship)
	CapitalOverheat.add_to(ship)
	return true


## Shows the marks painted for `faction` only (the renegades' red X) and hides the rest.
static func show_marks_for_faction(marks: Array[HullMarkNode], faction: StringName) -> void:
	for mark: HullMarkNode in marks:
		mark.visible = HullMarks.shown_for({"only_faction": String(mark.only_faction)}, faction)


static func _build_hull(ship: CapitalShip, entry: Dictionary, display_name: String) -> void:
	var shapes: Array[Dictionary] = ship.sections.shapes_of(CapitalSections.HULL)
	for shape: Dictionary in shapes:
		var node := CollisionShape3D.new()
		node.name = str(shape["name"]).to_pascal_case().validate_node_name()
		node.shape = shape["shape"]
		node.transform = shape["transform"]
		ship.add_child(node, true)
	ship._hull_shapes = shapes.size()
	ship.hull_piece = RenderPiece.new()
	ship.hull_piece.name = "Hull"
	ship.hull_piece.section_shadows = false  # a sliced hull draws as its whole one does, casting no shadow
	ship.hull_piece.build(ship._dir, entry)
	ship.hull_piece.set_skin_variant(ship.skin_variant)
	ship.add_child(ship.hull_piece)
	_add_marks(ship, display_name)
	_add_doors(ship)
	var fittings: HangarFittings = HangarFittings.make(ship._hardpoints, ship._dir)
	if fittings != null:
		ship.hull_piece.add_child(fittings)
	ship.hull_piece.hide_when_far()  # its marks, doors and bays go with the full mesh past the swap
	_add_bay_interiors(ship)
	ship.tip_lights = CapitalTipLights.make(ship._hardpoints, ship.sections)
	if ship.tip_lights != null:
		ship.add_child(ship.tip_lights)  # on the ship, so they still show on its far mesh
	ship.hangar = CapitalHangar.make(ship)
	if ship.hangar != null:
		ship.add_child(ship.hangar)
		ship.section_changed.connect(ship.hangar.on_section_changed)
	ship.targetable = Targetable.new()
	ship.targetable.name = "Targetable"
	ship.targetable.display_name = display_name
	ship.targetable.faction = ship.faction
	ship.targetable.kind = Targetable.Kind.CAPITAL
	if ship.civilian:
		ship.targetable.role = Targetable.Role.CIVILIAN
		if not CapitalOrderSet.is_armed(ship.hardpoints()):
			SimCore.set_harmless(ship.get_instance_id())
	ship.targetable.broadcast_range_m = CapitalData.broadcast_range_m(ship.civilian)
	ship.add_child(ship.targetable)
	ship.targetable.disguise_as(Factions.table().transponder(ship.faction))  # capitals broadcast it too
	ship.targetable.set_stealth(Stealth.level_for(ship.type_id))
	ship.damageable = Damageable.new()
	ship.damageable.name = "Damageable"
	ship.damageable.ram_safe_dv_mps = ship.spec.ram_safe_dv_mps
	ship.damageable.ram_lethal_dv_mps = ship.spec.ram_lethal_dv_mps
	ship.add_child(ship.damageable)
	var volumes: Array[HitShape] = ship.sections.volumes_of(CapitalSections.HULL)
	var entries: Array[Dictionary] = []
	for v: HitShape in volumes:
		entries.append(Station.volume_entry(v))
	ship.damageable.setup(entries, ship.spec.hull_max, ship.faction)
	ship.dock = ShipDock.make(ship)
	if ship.dock != null:
		ship.add_child(ship.dock)
	_add_pads(ship)
	ship.surfaces.packed_volumes = Station.pack_volumes(volumes)
	ship.surfaces.packed_hulls = Station.pack_hulls(shapes, volumes)


# The cradles its fighters ride outside the hull (the raiders' strike carrier), and the doors held open while they fly.
static func _add_pads(ship: CapitalShip) -> void:
	var raw: Variant = ship._hardpoints.get("cradles")
	var racks: WarshipRacks = WarshipRacks.make(ship, raw if raw is Array else [])
	if racks != null:
		ship.add_child(racks)
		return
	var cradles: CarrierCradles = CarrierCradles.from_hardpoints(raw if raw is Array else [])
	if cradles.count() == 0:
		return
	ship.pads = CarrierDock.new()
	ship.pads.name = CarrierDock.PADS_NAME
	ship.pads.setup(cradles)
	ship.add_child(ship.pads)
	ship.section_changed.connect(ship.pads.on_section_changed)
	ship.pad_doors = CarrierBayDoors.make(ship)
	if ship.pad_doors != null:
		ship.add_child(ship.pad_doors)
	var complement: CarrierComplement = CarrierComplement.make(ship)
	if complement != null:
		ship.add_child(complement)


# The doors the hull carries, all shut.
static func _add_doors(ship: CapitalShip) -> void:
	for door: Dictionary in BayDoors.doors_of(ship._hardpoints):
		var bay: String = BayDoors.bay_of(str(door.get("name", "")))
		var node: BayDoorNode = BayDoorNode.create(door, BayDoors.door_light_of(ship._hardpoints, bay), BayDoors.is_steady(BayDoors.light_of(ship._hardpoints, bay)),
				BayGlow.of(ship._hardpoints, bay), ship._dir)
		ship.bay_doors[node.bay] = node
		ship.hull_piece.add_child(node)
		if node.glow != null:
			ship.hull_piece.add_child(node.glow)
		if node is PlateDoorNode:
			(node as PlateDoorNode).solid = BayLeaves.make(ship, node, door)
			if (node as PlateDoorNode).solid != null:
				ship.surfaces.doors.append((node as PlateDoorNode).solid)


# The bays' halls, out of the sun's light: a ship flying into one goes into the interior light, and an open bay's lamp
# lights it. The halls' own faces are on the interior layer already (`RenderPiece`).
static func _add_bay_interiors(ship: CapitalShip) -> void:
	ship.bay_zones = InteriorZones.for_bays(ship._hardpoints)
	if ship.bay_zones != null:
		ship.add_child(ship.bay_zones)
	ship.bay_lamps = CapitalBayLamps.make(ship, ship._hardpoints)
	if ship.bay_lamps != null:
		ship.add_child(ship.bay_lamps)


# The painted lettering the hull carries (an Omega's name letter on each shield), chosen by the name it spawns under. A type with
# no name list has no name of its own to letter.
static func _add_marks(ship: CapitalShip, display_name: String) -> void:
	if ShipNames.names_for(ship.type_id).is_empty() or not ship._hardpoints.get("mark_atlas") is Dictionary:
		return
	var hull_piece: RenderPiece = ship.hull_piece
	for node: HullMarkNode in HullMarkNode.build_all(HullMarks.marks_of(ship._hardpoints), ship._hardpoints["mark_atlas"], ship._dir,
			display_name):
		var holder: Node3D = hull_piece
		var section: MeshInstance3D = null
		if hull_piece.sections != null:
			section = hull_piece.section_node(hull_piece.sections.section_at(node.position.z))
		if section != null:
			holder = section
			node.position -= holder.position
		holder.add_child(node)
		ship._marks.append(node)
	show_marks_for_faction(ship._marks, ship.faction)


static func _build_rotor(ship: CapitalShip, piece_name: String, entry: Dictionary) -> void:
	var rotor: CapitalRotor = CapitalPosedPart.new() if CapitalPosedPart.has_poses(entry) else CapitalRotor.new()
	rotor.setup(ship, piece_name, entry, ship.sections.shapes_of(piece_name), ship.sections.volumes_of(piece_name))
	rotor.visual_pivot = Node3D.new()
	rotor.visual_pivot.name = "%sPivot" % piece_name.to_pascal_case()
	rotor.visual_pivot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # turned each frame, not each tick
	rotor.visual_pivot.position = rotor.pivot
	ship.add_child(rotor.visual_pivot)
	rotor.picture = RenderPiece.new()
	rotor.picture.name = piece_name.to_pascal_case()
	rotor.picture.build(ship._dir, entry)
	rotor.picture.set_skin_variant(ship.skin_variant)
	if rotor.runs_open:
		InteriorLight.set_inside(rotor.picture, true)  # it runs in the hold, lit by the lamps there and not by the sun
	rotor.visual_pivot.add_child(rotor.picture)
	rotor.tip_lights = CapitalTipLights.make(ship._hardpoints, ship.sections, piece_name, rotor.pivot)
	if rotor.tip_lights != null:
		rotor.visual_pivot.add_child(rotor.tip_lights)
	ship.add_child(rotor)
	ship.rotors.append(rotor)


static func _read_jump_anchor(ship: CapitalShip) -> void:
	var anchor: Variant = ship._hardpoints.get("jump_point")
	if anchor is Dictionary and (anchor as Dictionary).get("position") is Array and ((anchor as Dictionary)["position"] as Array).size() == 3:
		var at: Array = (anchor as Dictionary)["position"]
		ship.jump_anchor = {"position": Vector3(float(at[0]), float(at[1]), float(at[2]))}
