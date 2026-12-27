class_name TargetMenuFacts
extends RefCounted
## What the target menu reads from the world about one of its contacts, by target id (architecture §18.19, §18.20): what the
## candidate list does not carry (its hull, its class, its cargo pods, whether it is after the pilot) and the meshes its
## preview draws. Read once per highlight or once per list, while the game is paused. The hull is drawn from
## a ship's own hull with its pods, or (a capital) the parts the HUD's target box draws (`HudWires.parts_of`).

## The class column's word for the station.
const STATION_CLASS: String = "Station"


## The body a marker sits on, or null once it is gone.
static func owner_of(id: int) -> Node:
	var marker := instance_from_id(id) as Targetable if id != 0 and is_instance_id_valid(id) else null
	return marker.get_parent() if marker != null else null


## Whether ship `own_id` has the lock on contact `id`, or needs none.
static func is_locked(own_id: int, id: int) -> bool:
	return Stealth.lock_state(own_id, id)[Stealth.Lock.LOCKED] != 0


## `{asset_id}` or `{class, wire}` (a bay or a dock's collars: a place on a hull, and its wireframe's name; the station: its own
## name), with a ship's `cargo_pods`, `cargo_mounts` and `attacking_you` (whether it has `own_marker` selected and is attacking).
static func facts(id: int, own_marker: Targetable) -> Dictionary:
	var body: Node = owner_of(id)
	var ship := body as Ship
	if ship != null and ship.spec != null:
		var out: Dictionary = {"asset_id": ship.spec.asset_id}
		var pods: CargoPods = CargoPods.of(ship)
		if pods != null:
			out["cargo_pods"] = pods.count
			out["cargo_mounts"] = pods.mount_count()
		out["attacking_you"] = _attacks(ship, own_marker)
		return out
	return _what(body)


## What the list's class column says about contact `id` ("Starfury", "Omega destroyer", "Nav buoy"), "" when nothing is known.
static func class_text(id: int) -> String:
	var body: Node = owner_of(id)
	var ship := body as Ship
	var what: Dictionary = {"asset_id": ship.spec.asset_id} if ship != null and ship.spec != null else _what(body)
	var asset_id: String = String(what.get("asset_id", ""))
	if not asset_id.is_empty():
		return TargetPreviewModel.class_text(asset_id)
	var marker := instance_from_id(id) as Targetable if id != 0 and is_instance_id_valid(id) else null
	if what.has("class"):
		return String(what["class"])
	return marker.class_label.capitalize() if marker != null and not marker.class_label.is_empty() else ""


## The hull's meshes in its own frame: a ship's hull and its mounted pods; a buoy's, the gate's or a display model's own mesh; a docking place's piece of its hull;
## anything else (a capital) as the HUD's target box draws it.
static func parts(id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var body: Node = owner_of(id)
	var ship := body as Ship
	if ship != null and not ship.boxes_off.is_empty():
		out = CargoHull.parts(ship)
	elif ship != null:
		if ship.hull_mesh() != null:
			out.append({"mesh": ship.hull_mesh(), "transform": Transform3D.IDENTITY})
			var pods: CargoPods = CargoPods.of(ship)
			if pods != null:
				out.append_array(pods.mounted_parts())
	elif body is NavBuoy or body is Jumpgate:
		var mesh: Mesh = MeshAssets.for_asset(NavBuoy.ASSET_ID if body is NavBuoy else Jumpgate.ASSET_ID)
		if mesh != null:
			out.append({"mesh": mesh, "transform": Transform3D.IDENTITY})
	elif body is DisplayModel:
		var shown: Mesh = (body as DisplayModel).preview_mesh()
		if shown != null:
			out.append({"mesh": shown, "transform": Transform3D.IDENTITY})
	elif body is NavPoint:
		out = DockWires.parts((body as NavPoint).wire)
	elif body != null:
		out = HudWires.parts_of(body)
	return out


## The hull's outline solids (`HudWires.outline_parts_of`): what an unknown contact shows (Q181); empty for anything without.
static func outline_parts(id: int) -> Array[Dictionary]:
	return HudWires.outline_parts_of(owner_of(id))


## Names what the wireframe shows: the asset (with its pods), a capital's type, the station's name; `fallback` for the rest.
static func hull_key(id: int, fallback: String) -> String:
	var body: Node = owner_of(id)
	if body is Ship or body is CapitalBody or body is Station:
		return HudWires.hull_key_of(body)
	return fallback


# The asset or class of a body that is not a ship with a spec.
static func _what(body: Node) -> Dictionary:
	if body is CapitalBody and (body as CapitalBody).spec != null:
		return {"asset_id": (body as CapitalBody).spec.asset_id}
	if body is NavBuoy:
		return {"asset_id": NavBuoy.ASSET_ID}
	if body is Jumpgate:
		return {"asset_id": Jumpgate.ASSET_ID}
	if body is DisplayModel:
		return {"asset_id": (body as DisplayModel).asset_id}
	if body is NavPoint:
		return {"class": (body as NavPoint).class_text, "wire": (body as NavPoint).wire}
	if body is Station:
		return {"class": STATION_CLASS, "wire": HudWires.hull_key_of(body)}
	return {}


# Whether `ship`'s pilot has `own_marker` selected and is attacking (not idling, fleeing or flying past).
static func _attacks(ship: Ship, own_marker: Targetable) -> bool:
	var driver := ship.get_node_or_null(^"AiPilotDriver") as AiPilotDriver
	if own_marker == null or driver == null or driver.brain == null or ship.targeting == null:
		return false
	if ship.targeting.selected_id() != own_marker.get_instance_id():
		return false
	var doing: Dictionary = driver.brain.describe()
	return TargetPreviewModel.is_attacking(str(doing.get("behaviour", "")))
