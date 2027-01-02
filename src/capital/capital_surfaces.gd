class_name CapitalSurfaces
extends RefCounted
## A capital ship's sections as the native core's surface: the packed hit volumes of the hull and of each rotor, which section
## each volume belongs to, and how a hit is named by them. The ship hands in what it has per call and this keeps no reference
## to it; `core` is the native core while the ship is registered, else null.

## The hull's sections as the core's surface takes them.
var packed_volumes := PackedFloat64Array()
var packed_hulls := PackedFloat64Array()
## Per body: each surface volume's section, as the core holds them.
var volume_sections: Dictionary[String, PackedStringArray] = {}
var core: Object = null
## The doors whose leaves are hull while they are not open: the last volumes, after the sections'.
var doors: Array[BayLeaves] = []

var _hull_count: int = 0  # the hull's own volumes, before the doors'; known once it has a door


## Gives the sections' hit volumes to `sim_core` as the body's surface and each rotor's, with how the rotors turn and the `middle` the
## body turns about (its center of mass), and sets how the beams' batch lands.
func register(sim_core: Object, body_id: int, ship_name: String, rotors: Array[CapitalRotor], damageable: Damageable,
		damage: CapitalDamage, middle: Vector3) -> void:
	core = sim_core
	core.set_surface(body_id, packed_volumes, packed_hulls, 0.0)
	core.set_surface_owner(body_id, 0, false)
	core.set_surface_middle(body_id, middle)
	_check_volume_count(CapitalSections.HULL, body_id, ship_name)
	for rotor: CapitalRotor in rotors:
		# No spin in the core: a ram on the rotor takes the rotor's own motion (the hull's) instead of its skin's turn alone. The
		# pilots learn from the rotors' rows that it goes round (`Surface::turns`).
		core.set_surface(rotor.get_instance_id(), rotor.packed_volumes, rotor.packed_hulls, 0.0)
		core.set_surface_owner(rotor.get_instance_id(), body_id, false)
		_check_volume_count(rotor.piece_name, rotor.get_instance_id(), ship_name)
	CapitalRotorRows.register(core, body_id, rotors)
	_set_landing(damageable, damage, rotors)


## Puts `ship`'s doors into its hull as they stand now: their leaves are the last volumes of its surface, each hit as its bay's section.
## Doors that stand open are not there.
func lay_doors(ship: CapitalShip) -> void:
	if doors.is_empty() or core == null or not is_instance_valid(core):
		return
	var shapes: Array[Dictionary] = []
	var volumes: Array[HitShape] = []
	var names := PackedStringArray()
	for door: BayLeaves in doors:
		door.follow(ship.damage, ship.damageable)
		for leaf: HitShape in door.volumes():
			volumes.append(leaf)
			names.append(door.section)
		shapes.append_array(door.shapes())
	if _hull_count == 0:
		_hull_count = ship.sections.volume_sections(CapitalSections.HULL).size()
	core.set_surface_tail(ship.get_instance_id(), _hull_count, Station.pack_volumes(volumes), Station.pack_hulls(shapes, volumes))
	var had: PackedStringArray = volume_sections.get(CapitalSections.HULL, PackedStringArray())
	if not had.is_empty() and had.slice(_hull_count, _hull_count + names.size()) != names:  # leaves that are gone may stay named
		volume_sections[CapitalSections.HULL] = had.slice(0, _hull_count) + names
		_set_landing(ship.damageable, ship.damage, ship.rotors)


## Takes the body's surfaces (and each rotor's) out of the core and forgets it; the rotors keep the turn they had there.
func clear(body_id: int, rotors: Array[CapitalRotor]) -> void:
	if core != null and is_instance_valid(core):
		core.clear_surface(body_id)
		var names: PackedStringArray = volume_sections.get(CapitalSections.HULL, PackedStringArray())
		volume_sections[CapitalSections.HULL] = names.slice(0, _hull_count) if _hull_count > 0 else names
		CapitalRotorRows.take_turns(core, body_id, rotors)
		core.capital_clear_rotors(body_id)
		for rotor: CapitalRotor in rotors:
			core.clear_surface(rotor.get_instance_id())
	core = null


## Names the section a hit landed on, by the surface volume the core's sweep entered when it gives one (a bolt), else by the
## point (a ram, the console), and where it landed with the rotating pieces at rest, where the mounts are listed.
func name_hit(info: HitInfo, body: Node3D, rotors: Array[CapitalRotor], sections: CapitalSections) -> void:
	var piece: String = str(info.get_meta(CapitalShip.PIECE_META, CapitalSections.HULL))
	var node: Node3D = body
	var rest_offset := Vector3.ZERO
	for rotor: CapitalRotor in rotors:
		if rotor.piece_name == piece:
			node = rotor
			rest_offset = rotor.pivot
	var local: Vector3 = _pose_of(node).affine_inverse() * info.point if node.is_inside_tree() else info.point
	var by_volume: PackedStringArray = volume_sections.get(piece, PackedStringArray())
	var section: String = by_volume[info.volume] if info.volume >= 0 and info.volume < by_volume.size() else sections.section_at(piece, local)
	info.set_meta(CapitalShip.SECTION_META, section)
	info.set_meta(CapitalShip.REST_POINT_META, local + rest_offset)


# Where the ship's body or rotor `node` stands: one flying in the tier where the core's rows have it, not where it was parked.
func _pose_of(node: Node3D) -> Transform3D:
	var far: Variant = core.far_pose(node.get_instance_id()) if core != null and is_instance_valid(core) else null
	return far if far != null else node.global_transform


# How the beams' batch lands on the hull and each rotor: by the ship's sections, each piece's surface volumes named by their
# sections' slots, a rotor's hits at its pivot (a rotor passes its summaries on to the hull's, as every signal).
func _set_landing(damageable: Damageable, damage: CapitalDamage, rotors: Array[CapitalRotor]) -> void:
	damageable.set_landing(Damageable.LANDING_CAPITAL, damage.ledger, 0, _volume_slots(CapitalSections.HULL, damage))
	for rotor: CapitalRotor in rotors:
		if rotor.hull != null:
			rotor.hull.set_landing(Damageable.LANDING_CAPITAL, damage.ledger, 0, _volume_slots(rotor.piece_name, damage), rotor.pivot)


func _volume_slots(piece: String, damage: CapitalDamage) -> PackedInt32Array:
	var out := PackedInt32Array()
	for section: String in volume_sections.get(piece, PackedStringArray()):
		out.append(damage.section_slot(section))
	return out


# The core drops a volume that is not finite, which would shift the sweep's volume numbers: that body's hits are then named by
# their point instead.
func _check_volume_count(piece: String, body_id: int, ship_name: String) -> void:
	if int(core.surface_volume_count(body_id)) != volume_sections.get(piece, PackedStringArray()).size():
		push_warning("CapitalShip %s: the core holds a different count of %s volumes; hits there are named by point" % [ship_name, piece])
		volume_sections[piece] = PackedStringArray()
