class_name CapitalEventPlaces
extends RefCounted
## Where the sides of a capital encounter come in, for `CapitalEncounters`: near the player, ahead of the jumpgate or on the lane before it
## (`CapitalEventSpot` finds a place in the open), clear of the station, the gate, the lanes, a planet and every other warship.

## Warships keep this far from the station, those of its enemies much farther, and from the gate, other warships and a planet, m.
const STATION_CLEAR_M: float = 5000.0
const HOSTILE_CLEAR_M: float = 20000.0
const GATE_CLEAR_M: float = 5000.0
const SHIP_CLEAR_M: float = 4000.0
const PLANET_CLEAR_M: float = 200000.0
## A fleet that comes through the gate gathers this far along its axis, over the small ships' lanes (`BigLane`); the player must be this near the gate to see it, m.
const GATE_OUT_M: float = 7000.0
const GATE_REACH_M: float = 25000.0
## One that leaves through the gate starts this far before it, and one that is after it this far to the side of the middle of its way, m.
const DEPART_M: float = 15000.0
const BESIDE_M: float = 9500.0
## Nobody but those that use the gate comes this near the small ships' lanes between the gate and the station, m.
const LANES_CLEAR_M: float = 3500.0
## How far a ship that limps goes toward the station: it starts at least this far from it, m.
const LIMP_CLEAR_M: float = 16000.0

var _services: GameServices = null
var _seed: int = 0


func _init(services: GameServices, seed_value: int) -> void:
	_services = services
	_seed = seed_value


## The places of the sides that come as `chosen`, a built event (`CapitalEncounters`), begins; [] when nowhere is clear.
func places_for(chosen: Dictionary) -> Array[Dictionary]:
	return places_of(chosen["event"], int(chosen["index"]), (chosen["sides"] as Array[Dictionary]).filter(func(s: Dictionary) -> bool:
		return s["joins"] != CapitalEventData.NEAR), chosen["groups"])


## The places of `sides`, the first of the event's or the one that joins it; [] when nowhere is clear.
func places_of(wanted: Dictionary, index: int, sides: Array[Dictionary], fleets: Array[FleetGroup]) -> Array[Dictionary]:
	var keep_off: Array[Dictionary] = _keep_off(sides)
	var player_at: Vector3 = _services.ship.global_position
	var altitude_m: float = _services.flight_reference.frame.altitude_m if _services.flight_reference != null else NAN
	if not is_nan(altitude_m) and altitude_m < PLANET_CLEAR_M:
		return []
	var view: Vector3 = -_services.ship.global_basis.z
	if sides[0]["does"] == CapitalEventData.DEPART:
		return _places_before_gate(sides, player_at, view, keep_off)
	if fleets.any(func(g: FleetGroup) -> bool: return g.arrive == FleetData.GATE):
		return _places_at_gate(sides, player_at, keep_off)
	for side: Dictionary in sides:
		side["way_m"] = CapitalEventActs.PASS_MPS * float(wanted["stay_s"]) if side["does"] == CapitalEventData.PASS else 0.0
	if sides[0]["does"] == CapitalEventData.LIMP and _services.far_props != null and _services.far_props.station != null:
		sides[0]["toward"] = _services.far_props.station.global_position
	return CapitalEventSpot.find(sides, float(wanted["apart_m"]), player_at, view, func(salt: int) -> float:
		return CapitalEventData.unit(_seed, index, salt), keep_off)


# A fleet through the gate gathers ahead of it; the one that meets it there comes from the side.
func _places_at_gate(sides: Array[Dictionary], player_at: Vector3, keep_off: Array[Dictionary]) -> Array[Dictionary]:
	var gate: Jumpgate = _services.gates.gate() if _services.gates != null else null
	if gate == null or gate.global_position.distance_to(player_at) > GATE_REACH_M:
		return []
	var out: Transform3D = gate.arrival_transform()
	var ahead: Vector3 = -out.basis.z
	var at: Vector3 = gate.global_transform * BigLane.way_out(BigLane.WARSHIP_M, GATE_OUT_M)
	var side: Vector3 = out.basis.x if out.basis.x.dot(player_at - at) < 0.0 else -out.basis.x
	var places: Array[Dictionary] = []
	for each: Dictionary in sides:
		places.append({"at": at, "forward": ahead} if each["arrive"] == FleetData.GATE
				else {"at": at + (ahead + side).normalized() * CapitalEventData.APART_M.y, "forward": -(ahead + side).normalized()})
	var others: Array[Dictionary] = keep_off.filter(func(each: Dictionary) -> bool: return not each.has("gate"))  # it gathers near it
	return places if CapitalEventSpot.is_clear(places, player_at, others) else ([] as Array[Dictionary])


# A ship that leaves by the gate is already on its lane, out of the player's sight; whoever is after it comes from the side it has room on.
func _places_before_gate(sides: Array[Dictionary], player_at: Vector3, view: Vector3, keep_off: Array[Dictionary]) -> Array[Dictionary]:
	var gate: Jumpgate = _services.gates.gate() if _services.gates != null else null
	if gate == null or gate.global_position.distance_to(player_at) > GATE_REACH_M:
		return []
	var at: Vector3 = gate.global_transform * BigLane.way_out(BigLane.WARSHIP_M, DEPART_M)
	if (at - player_at).normalized().dot(view) > CapitalEventSpot.UNSEEN_COS:
		return []
	var ahead: Vector3 = (gate.arrival_transform().basis.z).normalized()
	var side: Vector3 = gate.arrival_transform().basis.x.normalized()
	if side.dot(player_at - at) > 0.0:
		side = -side
	var places: Array[Dictionary] = [{"at": at, "forward": ahead}]
	if sides.size() > 1:
		places.append({"at": at + ahead * 0.4 * DEPART_M + side * BESIDE_M, "forward": -side})
	var others: Array[Dictionary] = keep_off.filter(func(each: Dictionary) -> bool: return not each.has("gate"))
	return places if CapitalEventSpot.is_clear(places, player_at, others) else ([] as Array[Dictionary])


# What the sides stay clear of: the station (its enemies far more), the gate, the small ships' lanes between them and every warship there, wrecks too.
func _keep_off(sides: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var station: Station = _services.far_props.station if _services.far_props != null else null
	if station != null:
		for k: int in sides.size():
			# Nor do strangers fight each other near it.
			var foe: bool = Factions.is_hostile(Factions.EARTH_ALLIANCE, sides[k]["faction"]) or sides.size() == 2 \
					and sides[k]["does"] == CapitalEventData.FIGHT and Factions.relation(Factions.EARTH_ALLIANCE, sides[k]["faction"]) != Factions.Relation.FRIENDLY
			var clear_m: float = LIMP_CLEAR_M if sides[k]["does"] == CapitalEventData.LIMP else STATION_CLEAR_M + station.half_extent.length()
			out.append({"at": station.global_position, "m": HOSTILE_CLEAR_M if foe else clear_m, "side": k})
	var gate: Jumpgate = _services.gates.gate() if _services.gates != null else null
	if gate != null:
		out.append({"at": gate.global_position, "m": GATE_CLEAR_M, "gate": true})
		if station != null:
			out.append({"at": gate.global_position, "to": station.global_position, "m": LANES_CLEAR_M, "gate": true})
	for ship: CapitalShip in CapitalFlight.attach(_services.world).ships():
		if FleetGroup.is_in_the_way(ship):
			out.append({"at": TierDirector.flying_position(ship), "m": SHIP_CLEAR_M})
	return out
