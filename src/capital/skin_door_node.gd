class_name SkinDoorNode
extends BayDoorNode
## A bay door that is the hull's own living skin (the Vorlon heavy cruiser's): an opening forms in it and closes again without a trace. The
## node draws nothing itself; it tells the hull how far its skin stands open on its side (`RenderPiece.set_skin_opening`), and the
## hull's shader draws the skin back. The hull's far mesh stays whole, so beyond its distance the door looks shut.


func _build(_door_entry: Dictionary, _hall_lit: bool) -> void:
	pass


func _show_at(at: float) -> void:
	var hull := get_parent() as RenderPiece
	if hull == null:
		return
	var share: Vector2 = hull.skin_opening
	if position.x > 0.0:
		share.x = at
	else:
		share.y = at
	hull.set_skin_opening(share)
