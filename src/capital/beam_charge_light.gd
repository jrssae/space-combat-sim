class_name BeamChargeLight
extends Node
## The light of a hull's beam machinery that burns at all times and swells while its beam charges and fires (the Stormfalcon's bulb): a
## `drive` surface whose manifest entry says `lit_by` "beam" (`DriveLight`). The paint is the light at its brightest; it rests at `REST`.
## Unlike an engine's light it is one of the ship's outside lights: it goes out with them (`LightsOut`) and dies with a disabled ship.
## A child of the `CapitalShip`; only a hull with such a surface has one, and nothing is written while the level stands still.

const NODE_NAME: StringName = &"BeamChargeLight"
## The share of its full light it keeps while no beam charges.
const REST: float = 0.55
## How fast it swells and fades, a second.
const RISE_PER_S: float = 0.6
const FALL_PER_S: float = 0.25

var ship: CapitalShip = null
var level: float = REST

var _light: DriveLight = null


## Gives `p_ship` the light when its hull has the surface.
static func add_to(p_ship: CapitalShip) -> void:
	if not MeshAssets.read_manifest(p_ship.spec.asset_id).get("mesh", {}).get("surfaces", []).any(DriveLight.follows_beam):
		return
	var light: DriveLight = DriveLight.on(p_ship.hull_piece.outside_nodes(), PackedVector3Array([Vector3.ZERO]), REST)
	if light == null:
		return
	var made := BeamChargeLight.new()
	made.name = NODE_NAME
	made.ship = p_ship
	made._light = light
	p_ship.add_child(made)


## The light of `p_ship`, or null.
static func of(p_ship: Node) -> BeamChargeLight:
	return p_ship.get_node_or_null(NodePath(NODE_NAME)) as BeamChargeLight


func _process(delta: float) -> void:
	if ship.is_tier_parked():
		return
	var charging: bool = is_charging()
	level = move_toward(level, 1.0 if charging else REST, (RISE_PER_S if charging else FALL_PER_S) * delta)
	_light.show_levels(PackedFloat64Array([level]))


## Whether one of the ship's beams charges or fires now.
func is_charging() -> bool:
	var beams: CapitalBeams = CapitalBeams.of(ship.world)
	if beams == null:
		return false
	for k: int in beams.beams_of(ship):
		if int(beams.state(k).get("phase", 0)) in [CapitalBeams.PHASE_CHARGING, CapitalBeams.PHASE_FIRING]:
			return true
	return false
