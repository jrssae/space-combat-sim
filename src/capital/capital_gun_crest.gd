class_name CapitalGunCrest
extends CapitalGunPair
## What goes round by itself on a turning gun (the Narn platform's crescent sensor): a body and a picture of their own, which turn and tilt
## with the gun and spin about their own upright axis on it. The gun's model names it by its node's motion, `spin`, and gives its shapes
## about that axis (`collision`'s piece `spinning`). Far away it is drawn at the turn it had when its ship was last near.

const CREST_PIECE: String = "spinning"
const MOTION: String = "spin"


## The crest on the gun of hardpoint `entry`, whose model is `rig`; null for a gun without.
static func on_gun(ship: CapitalShip, entry: Dictionary, rig: Dictionary) -> CapitalGunCrest:
	var solid: Dictionary = CollisionPieces.for_asset(str(entry["rig"])).piece(CREST_PIECE)
	for node: Dictionary in rig.get("rig", []):
		var motion: Dictionary = node["motion"] if node.get("motion") is Dictionary else {}
		if str(motion.get("kind", "")) == MOTION and not solid.is_empty():
			var made := CapitalGunCrest.new()
			made.axle = JsonFile.vec3(node.get("origin"), Vector3.ZERO)
			made.own_spin_rad_s = deg_to_rad(float(motion.get("deg_s", 0.0)))
			_fill(made, ship, entry, rig, solid)
			return made
	return null


func held(turn: Vector2) -> Transform3D:
	return super(turn) * Transform3D(Basis.IDENTITY, _unrest.inverse() * axle)


func pose_for(hull_xform: Transform3D, turn: float) -> Transform3D:
	return super(hull_xform, turn) * Transform3D(Basis(axis, turn), Vector3.ZERO)


func turns() -> bool:
	return false


func hand_stand(core: Object, body_id: int, index: int) -> void:
	super(core, body_id, index)
	core.capital_set_rotor_axle(body_id, index, _unrest.inverse() * axle)


func draw_turn(fraction: float) -> void:
	var turn := Vector2(lerp_angle(_was.x, _now.x, fraction), lerpf(_was.y, _now.y, fraction))
	var stands: Transform3D = held(turn) * Transform3D(Basis(axis, visual_angle(fraction)), Vector3.ZERO)
	visual_pivot.transform = Transform3D(stands.basis * size, stands.origin * size)


func picture_poses() -> Array[Transform3D]:
	return [visual_pivot.transform, visual_pivot.transform]


func tilts(_part: MeshInstance3D) -> bool:
	return false


func _label() -> String:
	return "crest_%s" % mount


func _build_picture(rig: Dictionary, rig_id: String) -> void:
	_make_pivot()
	for node: Dictionary in rig.get("rig", []):
		if node.get("motion") is Dictionary and str((node["motion"] as Dictionary).get("kind", "")) == MOTION:
			_add_part(visual_pivot, node, rig, rig_id)
	draw_turn(1.0)


func _stands_now() -> Transform3D:
	return held(_now) * Transform3D(Basis(axis, angle), Vector3.ZERO)
