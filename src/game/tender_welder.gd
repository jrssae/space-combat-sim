class_name TenderWelder
extends Node
## The construction tender's welder, for the ship the player flies: while fire is held it mends the nearest hull within reach of its tool
## (`WeldWork`), with an arc there to see and hear (`WeldArc`). Five times a second it looks for the damaged ships around, for the HUD's
## bars (`RepairMarks`), a station's too, and has the nearest one that the computer flies wait for it. In any other hull it does nothing.
## `grapple` flies the tender to the hull at hand and holds it there.
##
## Console: provider `welder`.

const LOOK_S: float = 0.2
## The welder's line shows from this near a hull on, m.
const LINE_M: float = 100.0
## From this near a capital on, its open sections are marked one by one, m.
const SECTIONS_M: float = 1500.0

## A ship with damage: what the HUD's bar shows of it.
class Need extends RefCounted:
	var body: Node3D = null
	var marker_id: int = 0
	## Its outline, body frame.
	var box: AABB = AABB()
	var life: ShipLife = null
	## Whether the welder can do anything for it.
	var open: bool = false
	## The places on a near capital that want work: `[section, the body it is on, its middle there, the share left]`.
	var sections: Array[Array] = []


var services: GameServices = null
## The damaged ships around, for the HUD.
var needs: Array[Need] = []
## The place nearest the tool on the ship nearest it, damaged or not; null with none near.
var work: WeldWork = null
## The hull points brought back so far.
var mended: float = 0.0
## Whether it is burning, and whether it mends something.
var burning: bool = false
var mending: bool = false
## The way to the hull and the hold on it.
var grapple: TenderGrapple = TenderGrapple.new()

var _pulled: bool = false
var _tool: Variant = null
var _look_in_s: float = 0.0
var _enemies := PackedVector3Array()
var _near: Array[Array] = []  # [body, its radius] of the ships of no enemy around, damaged or not
var _arc: WeldArc = null
var _wait: PatientHold = PatientHold.new()


func _init() -> void:
	name = "TenderWelder"


func _ready() -> void:
	grapple.services = services
	grapple.welder = self
	DebugConsole.registry.register_provider(&"welder", ConsoleVars.new({
		&"state": {"get": state_text, "doc": "What the tender's welder does now: none (another hull), off, burning, mending"},
		&"mended": {"get": func() -> float: return mended, "doc": "Hull points it brought back so far"},
		&"grapple": {"get": grapple.state_text, "doc": "Its autopilot to a hull: none, approach, or grappled (it moves with the ship)"},
		&"holds": {"get": func() -> String: return String(grapple.body.name) if is_instance_valid(grapple.body) else "", "doc": "The ship it flies to or holds"},
		&"hurt": {"get": func() -> int: return needs.size(), "doc": "Damaged ships the HUD marks for it"},
		&"waits": {"get": func() -> String: return String(_wait.ship.name) if _wait.ship != null else "", "doc": "The ship that lies still for it"},
	}), self)


func _exit_tree() -> void:
	grapple.end()
	_wait.release()
	DebugConsole.registry.unregister_owner(self)


## The pilot's trigger this tick.
func pull(on: bool) -> void:
	_pulled = on


## Whether the hull the player flies has one.
func is_carried() -> bool:
	return _tool != null


func state_text() -> String:
	return "none" if _tool == null else "mending" if mending else "burning" if burning else "off"


func _physics_process(delta: float) -> void:
	var ship: Ship = services.ship
	_tool = WeldWork.tool_of(services.player_hull) if ship != null and is_instance_valid(ship) and services.player_alive else null
	if _tool == null:
		_stand_down()
		return
	grapple.step(delta)
	var tool_at: Vector3 = ship.global_transform * (_tool as Vector3)
	_look_in_s -= delta
	var looks: bool = _look_in_s <= 0.0
	if looks:
		_look_in_s = LOOK_S
		_look(ship)
	work = _nearest(tool_at)
	if looks:
		grapple.look()
	_wait.step(_patient(), _enemies, services, grapple.has_ship(), grapple.lead())
	burning = _pulled
	var parts: CraftParts = parts_of(work.ship) if work != null else null
	mending = burning and in_reach() and work.is_open(parts)
	if mending:
		mended += work.mend(delta, parts, SimCore.for_tree(get_tree()))
	if _arc == null and burning:
		_arc = WeldArc.new()
		_arc.bus = AudioDirector.BUS
		_arc.audio = services.audio
		_arc.fx = services.hits.fx if services.hits != null else null
	if _arc != null:
		if _arc.get_parent() != ship:
			_arc.reparent_to(ship, _tool)
		_arc.burn(burning, work if mending else null)


## Whether the tool is near enough to the hull to work on it.
func in_reach() -> bool:
	return work != null and work.distance_m <= WeldWork.rule("reach_m")


## What the HUD writes over the bar in a gun's place, and how full that bar is: the place at hand.
func readout() -> Dictionary:
	if work == null or work.distance_m > LINE_M:
		return {"text": "WELDER", "share": 0.0}
	if not in_reach():
		return {"text": "WELDER   %.0f M TO THE HULL" % work.distance_m, "share": 0.0}
	return {"text": "%s  %s" % ["WELDING" if mending else "WELDER", _place(work.section)], "share": work.share()}


## What the pilot can do with it now, "" for nothing worth a line.
func prompt() -> String:
	if not grapple.notice.is_empty():
		return grapple.notice
	if grapple.state == TenderGrapple.State.APPROACH:
		return ""
	if grapple.is_towing() and not mending:
		return "IN TOW: YOU FLY HER ON HER OWN ENGINES"
	if not grapple.no_tow_text().is_empty():
		return grapple.no_tow_text()
	if work == null or work.distance_m > LINE_M or mending:
		return ""
	var parts: CraftParts = parts_of(work.ship)
	if not WeldWork.can_be_mended(work.ship, parts) and StoppedShips.can_be_towed(work.ship):
		return "GRAPPLE HER TO TOW HER HOME"
	if not WeldWork.can_be_mended(work.ship, parts):
		if not in_reach():
			return ""
		return "NOTHING TO WELD ON THE STATION" if work.ship is Station else "NOTHING TO WELD. NO TOW: HER CREW FLIES HER"
	if work.is_turning():
		return "THE DRUM TURNS, GO TO A MARKED PART" if in_reach() else ""
	if not in_reach():
		return "WELDER: GET WITHIN %.0f M OF THE HULL" % WeldWork.rule("reach_m")
	return "HOLD %s: WELD" % services.control_mark(InputAdapter.FIRE) if work.is_open(parts) else "NOTHING TO WELD HERE, GO TO A MARKED SECTION"


## The ship at hand whose name and hull stand below the crosshair when it is too near for its own bar: `{id, name, share, healable, word,
## open}`, or {} for none: a damaged one within the welder's line, or the one the grapple goes to or holds.
func at_hand() -> Dictionary:
	var body: Node3D = grapple.body if grapple.has_ship() else work.ship if work != null and work.distance_m <= LINE_M else null
	if not is_instance_valid(body):
		return {}
	var open: bool = grapple.has_ship()
	for need: Need in needs:
		open = open or need.body == body and need.open
	var marker: Targetable = (body as Station).targetable if body is Station else Targetable.of(body)
	var life: ShipLife = ShipLife.of(body)
	if not open or marker == null or life == null:
		return {}
	return {"id": marker.get_instance_id(), "name": marker.display_name, "share": life.share, "healable": life.healable,
			"word": ShipLife.word_of(life.part), "open": true}


## The ship that lies still for the tender, or null.
func waiting_ship() -> Node3D:
	return _wait.ship


# The ship the grapple goes to or holds, else the damaged one the tool is nearest to that can be helped, and how far its hull is:
# `[body, m]`, or [] for none.
func _patient() -> Array:
	if grapple.has_ship():
		return [grapple.body, 0.0] if grapple.body is not Station else []
	if work != null and work.ship is not Station and WeldWork.can_be_mended(work.ship, parts_of(work.ship)):
		return [work.ship, work.distance_m]
	return []


# The ships around: those with damage for the HUD, those the tool may touch, and where the enemies are.
func _look(ship: Ship) -> void:
	needs = []
	_near = []
	_enemies = PackedVector3Array()
	var own: StringName = services.combatant.faction
	var seen_m: float = WeldWork.rule("seen_m")
	for node: Node in get_tree().get_nodes_in_group(Targetable.GROUP):
		var marker := node as Targetable
		var body := marker.get_parent() as Node3D
		if not (body is CapitalShip or body is Ship) or body == ship:
			continue
		var tiered: bool = body.has_meta(TierDirector.TIER_META)
		if not tiered and not marker.is_active():
			continue
		var at: Vector3 = TierDirector.flying_position(body)
		var range_m: float = at.distance_to(ship.global_position)
		if range_m > seen_m or not _is_seen(marker, ship, range_m):
			continue
		var hostile: bool = Factions.is_hostile(own, marker.faction_seen_by(own))
		var hull: Damageable = Damageable.of(body)
		if hull == null or hull.hull.destroyed or body is CapitalShip and (body as CapitalShip).is_hulk():
			continue
		if hostile:
			if not SimCore.spares(own, body.get_instance_id()):
				_enemies.append(at)
		elif not tiered:
			_near.append([body, hull.bounding_radius])
		var life: ShipLife = ShipLife.of(body)
		if life == null or life.share >= WeldWork.WHOLE:
			continue
		var need := Need.new()
		need.body = body
		need.marker_id = marker.get_instance_id()
		need.box = (body as CapitalShip).outline() if body is CapitalShip else hull.ram_bounds
		need.life = life
		need.open = not hostile and WeldWork.can_be_mended(body, parts_of(body))
		if need.open and body is CapitalShip and range_m - hull.bounding_radius < SECTIONS_M:
			need.sections = _open_sections(body as CapitalShip)
		needs.append(need)
	for node: Node in get_tree().get_nodes_in_group(Station.GROUP):
		_look_at_station(node as Station, ship.global_position, own, seen_m)


# A station is as far as its hull's box is, not its middle.
func _look_at_station(station: Station, from: Vector3, own: StringName, seen_m: float) -> void:
	if station == null or station.damage == null or not station.has_power():
		return
	var local: Vector3 = station.global_transform.affine_inverse() * from
	var range_m: float = local.distance_to(local.clamp(-station.half_extent, station.half_extent))
	if range_m > seen_m:
		return
	var hostile: bool = Factions.is_hostile(own, station.targetable.faction_seen_by(own))
	if not hostile and range_m < WeldWork.rule("wait_release_m"):
		_near.append([station, station.half_extent.length()])
	var life: ShipLife = ShipLife.of(station)
	var hurt: PackedInt32Array = StationMend.hurt_areas(station)
	if life.share >= WeldWork.WHOLE and hurt.is_empty():
		return
	var need := Need.new()
	need.body = station
	need.marker_id = station.targetable.get_instance_id()
	need.box = AABB(-station.half_extent, station.half_extent * 2.0)
	need.life = life
	need.open = not hostile and WeldWork.can_be_mended(station, null)
	for area: int in (hurt if need.open else PackedInt32Array()):
		var middle: Vector3 = StationMend.middle_of(station, area)
		if not StationMend.is_mount(station, area) or middle.distance_to(local) < SECTIONS_M:
			need.sections.append([StationMend.name_of(station, area), station, middle, StationMend.fraction(station, area)])
	needs.append(need)


# A ship that keeps silent is there only for the sensors.
func _is_seen(marker: Targetable, ship: Ship, range_m: float) -> bool:
	return marker.broadcast_to(ship.get_instance_id()) >= marker.broadcast_range_m or range_m <= ship.targeting.system.sensor_range_m


static func _open_sections(cap: CapitalShip) -> Array[Array]:
	var out: Array[Array] = []
	for s: CapitalSection in cap.damage.sections.values():
		if not EngineMending.mendable(cap, s.name) or EngineMending.share_of(cap, s.name) >= WeldWork.WHOLE:
			continue
		var on: Node3D = cap
		var middle: Vector3 = s.box.get_center()
		for rotor: CapitalRotor in cap.rotors:
			if rotor.piece_name == s.piece:
				on = rotor
				middle -= rotor.pivot
		out.append([s.name, on, middle, s.fraction()])
	return out


# The place nearest the tool on the ships of no enemy; hulls that cannot be nearer than one already found are not measured.
func _nearest(tool_at: Vector3) -> WeldWork:
	var best: WeldWork = null
	var best_m: float = WeldWork.rule("wait_release_m")
	for near: Array in _near:
		if not is_instance_valid(near[0]) or not (near[0] as Node3D).is_inside_tree():
			continue
		var body: Node3D = near[0]
		if body.global_position.distance_to(tool_at) - float(near[1]) >= best_m:
			continue
		var found: WeldWork = WeldWork.nearest_on(body, tool_at)
		if found != null and found.distance_m < best_m:
			best = found
			best_m = found.distance_m
	return best


## The small craft `body`'s parts, null for any other.
func parts_of(body: Node3D) -> CraftParts:
	var c: Combatant = services.ships.combatant_of(body) if body is Ship else null
	return c.parts if c != null else null


static func _place(section: String) -> String:
	return section.replace("_", " ").to_upper()


func _stand_down() -> void:
	grapple.end()
	needs = []
	work = null
	burning = false
	mending = false
	_look_in_s = 0.0
	_wait.release()
	if _arc != null:
		_arc.burn(false, null)
