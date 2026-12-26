class_name RackLook
extends Node3D
## The warships that hang on a carrier's racks (`WarshipRacks`) as they are seen: a picture of each at its place under the hull, with its own
## far mesh, and no ship behind it. A picture goes as its ship drops clear or is lost, and is back once one is home. They hang on the hull's
## own piece, so they go with its full mesh past the swap to its far one, and are gone when it breaks up.

const NODE_NAME: StringName = &"HungShips"

var _places: Array[Transform3D] = []
var _pictures: Array[RenderPiece] = []


## Hangs a picture of `type` at each of `cradles` on `ship`'s hull.
static func hang(ship: CapitalShip, cradles: CarrierCradles, type: StringName) -> RackLook:
	var made := RackLook.new()
	made.name = NODE_NAME
	var asset: String = ShipCatalog.entry_text(type, "asset")
	var piece: Dictionary = (MeshAssets.read_manifest(asset).get("pieces", {}) as Dictionary).get(CapitalSections.HULL, {})
	var middle: Vector3 = RackHulls.box_of(type).get_center()
	for index: int in cradles.count():
		var picture := RenderPiece.new()
		picture.name = "Hung%d" % index
		picture.section_shadows = false
		picture.build(ShipSpec.ASSET_ROOT.path_join(asset), piece)
		picture.transform = cradles.docked_transform(index, middle)
		made.add_child(picture)
		made._places.append(picture.transform)
		made._pictures.append(picture)
	ship.hull_piece.add_child(made)
	ship.hull_piece.hide_when_far()
	return made


## Where the ship on rack `index` hangs, the carrier's frame.
func place_of(index: int) -> Transform3D:
	return _places[index]


## Shows a ship on each rack of `cradles` that holds one.
func match_racks(cradles: CarrierCradles) -> void:
	for index: int in _pictures.size():
		_pictures[index].visible = cradles.states[index] == CarrierCradles.State.DOCKED


func shown_count() -> int:
	return _pictures.filter(func(p: RenderPiece) -> bool: return p.visible).size()
