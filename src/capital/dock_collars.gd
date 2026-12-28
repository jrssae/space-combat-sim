class_name DockCollars
extends RefCounted
## A ship's docking collars (`ShipDock`): those that lie hidden in the hull until a craft is cleared to one (`DockCollarNode`), those shot
## off with their section, and what happens to a mated craft when the ship has to go.
##
## A hidden collar comes out as soon as a craft has its clearance, holds a craft on the lane until it is all the way out, and goes in
## again once the craft is let go, called off or lost, with the ship's power or without.
##
## Hidden or part of the hull, a collar goes with the section that holds it: whoever is on it or on the way to it is free, and it takes
## nobody until the section stands again.
##
## No ship with a collar keeps a craft on it when it goes. As it gets under way, turns faster than `turn_max_dps` or wants to open a jump
## point, everything at its collars is sent off at `cast_off_mps`. Unhurried, the ship keeps still (`holds_ship`) until the last of them is
## let go, `release_m` out and past the swing of its hull. In a fight (`CapitalFight`) it goes at once, and they get clear of it by
## themselves (`DockGetaway`). Craft in a bay never hold a ship.

## How fast a craft drifts off a collar that is shot away, m/s.
const DRIFT_MPS: float = 3.0
## A craft leaves its place only with nothing big in its way for this long, s.
const LOOK_AHEAD_S: float = 12.0

var dock: ShipDock = null
## Per place: its collar, null for a berth or a collar that is part of the hull.
var nodes: Array[DockCollarNode] = []
## Craft sent off because the ship had to go, so far.
var cast_offs: int = 0

var _sections: PackedStringArray = PackedStringArray()


func _init(p_dock: ShipDock) -> void:
	dock = p_dock
	nodes.resize(dock.ports.count())
	_sections.resize(dock.ports.count())
	var raw: Variant = dock.ship.hardpoints().get("docking_ports", [])
	for entry: Dictionary in raw if raw is Array else []:
		var place: int = dock.ports.index_of(str(entry.get("name", "")))
		if place < 0:
			continue
		nodes[place] = DockCollarNode.of_port(entry, dock.ship._dir)
		_sections[place] = str(entry.get("section", ""))
		if nodes[place] != null:
			dock.ship.hull_piece.add_child(nodes[place])
			dock.ship.hull_piece.hide_when_far()


## Whether a craft may move onto place `port`: its collar, if it has one that moves, is all the way out.
func is_out(port: int) -> bool:
	return nodes[port] == null or nodes[port].amount >= 1.0


## Hidden collars that are not in.
func out_count() -> int:
	return nodes.filter(func(node: DockCollarNode) -> bool: return node != null and not node.lost and node.amount > 0.0).size()


## Whether place `port` is gone: a collar with its section, a berth with its bay.
func is_lost(port: int) -> bool:
	if dock.ports.is_berth(port):
		return dock.ship.damage.bay_lost(dock.ports.bays[port])
	var section: CapitalSection = dock.ship.damage.sections.get(_sections[port])
	return section != null and section.lost()


## Why no craft can dock at a collar, or a `berth`, that is gone.
func lost_text(berth: bool = false) -> String:
	return "%s has lost its docking %s" % [dock.ship.targetable.display_name, "bay" if berth else "collar"]


## Why a craft of `type` finds no place (`port` -1), or not place `port`: it is gone, or the ship has none for it.
func no_place_text(type: String, has_lock: bool, port: int) -> String:
	if port >= 0:
		return lost_text(dock.ports.is_berth(port))
	var berth: bool = not dock.ports.mates(type, has_lock)
	return lost_text(berth) if not berth or dock.ports.berth_for(type) >= 0 else "%s has no place for a %s" % [dock.ship.targetable.display_name, type]


## Why no craft can dock because of the collars or the ship's own motion, or "".
func why_closed() -> String:
	var label: String = dock.ship.targetable.display_name
	if holds_ship():
		return "%s casts off" % label
	if _has_collars() and _turns():
		return "%s is turning" % label
	var gone: int = 0
	for port: int in nodes.size():
		gone += 1 if is_lost(port) else 0
	return lost_text(dock.ports.collar_count() == 0) if gone > 0 and gone == nodes.size() else ""


## Whether the ship keeps still for craft it has sent off.
func holds_ship() -> bool:
	return not dock.entries().is_empty() and dock.entries().any(func(entry: Dictionary) -> bool:
		return entry.has("cast_off") and not entry.has("getaway"))


## Whether `ship` may open a jump point as far as its dock goes; asking sends off whatever is at its collars.
static func clear_to_jump(ship: CapitalShip) -> bool:
	if ship.dock == null or not ship.dock.collars._has_collars():
		return true
	ship.dock.collars.cast_off()
	return not ship.dock.collars.holds_ship()


## Sends every craft at a collar on its way out at once, one still backing in as well. In a fight they get away by themselves, and with them
## one that is still coming round the hull and near enough to be hit.
func cast_off() -> void:
	var hurried: bool = dock.ship.fight.is_on()
	for entry: Dictionary in dock.entries():
		if bool(entry["berth"]) or bool(entry["waiting"]) or entry.has("getaway") or not is_instance_valid(entry["craft"]):
			continue
		var visit: DockVisit = entry["visit"]
		var on_lane: bool = visit.state != DockVisit.State.APPROACH
		if not on_lane and not (hurried and _is_near(entry["craft"])):
			continue  # its visit just ends
		if not entry.has("cast_off"):
			entry["cast_off"] = true
			if visit.can_cancel():
				entry["turned_back"] = true
			else:
				cast_offs += 1
			if visit.state != DockVisit.State.LAUNCHING:
				visit.enter(DockVisit.State.LAUNCHING)
		if hurried:
			entry["getaway"] = DockGetaway.new(dock, entry, on_lane)


## Whether the craft of visit `entry`, `along_m` out on its lane, flies on its own from here: one the ship waits for only once no turn of
## the hull can reach it.
func is_clear(entry: Dictionary, along_m: float, release_m: float) -> bool:
	if entry.has("getaway"):
		return (entry["getaway"] as DockGetaway).is_clear(release_m)
	return along_m >= release_m and (not entry.has("cast_off") or DockGetaway.is_past_swing(dock.ship, entry["craft"]))


## Whether the craft of visit `entry` may go on out from `from` along `out` (World): nothing big lies in its way until it is let go and its
## pilot has it. One the ship casts off goes in any case: it can only be worse off where it is.
func is_way_open(entry: Dictionary, from: Vector3, out: Vector3) -> bool:
	return entry.has("cast_off") or DockLookout.is_open(dock.get_tree(), dock.ship, from, dock.ship.linear_velocity + out * leave_mps(entry), LOOK_AHEAD_S)


## The speed a craft leaves place `entry` at, m/s.
func leave_mps(entry: Dictionary) -> float:
	return float(dock.options["cast_off_mps" if entry.has("cast_off") else "lane_mps"])


## Seconds until `craft`, on its way out, is let go: its lane as `ShipDock` flies it. INF on any other leg, while it waits for its door,
## and when the ship casts it off, which takes as long as the ship's own turn does.
func control_in_s(craft: Ship) -> float:
	for entry: Dictionary in dock.entries():
		if entry["craft"] != craft or (entry["visit"] as DockVisit).state != DockVisit.State.LAUNCHING or entry.has("getaway") \
				or entry.has("cast_off") or not bool(entry.get("leaving", false)):
			continue
		var hull: Transform3D = dock.ship.global_transform
		var out_m: float = dock.ports.along_of(int(entry["port"]), craft.global_position - hull * (entry["mate"] as Transform3D).origin, hull.basis)
		var release_m: float = float(dock.options["bay_release_m" if bool(entry["berth"]) else "release_m"])
		var speed: float = (craft.linear_velocity - dock.ship.linear_velocity).length()
		return DockAutopilot.lane_time_s([Vector2(release_m - out_m, leave_mps(entry))], speed, entry["capability"])
	return INF


## One tick: looks at the ship's motion before the visits are stepped.
func watch(delta: float) -> void:
	for port: int in nodes.size():
		var gone: bool = is_lost(port)
		if nodes[port] != null and nodes[port].lost != gone:
			nodes[port].lost = gone
		if not gone:
			continue
		if dock.ports.is_berth(port):
			_close_berth(port)
		else:
			_let_go(port)
	if _has_collars() and (_turns() or under_way() or dock.ship.fight.is_on() and holds_ship()):
		cast_off()
	for entry: Dictionary in dock.entries():
		if entry.has("getaway") and is_instance_valid(entry["craft"]) and (entry["craft"] as Ship).is_inside_tree():
			(entry["getaway"] as DockGetaway).step(delta)


## Whether the ship moves too fast against the place's rest for anyone to dock.
func under_way() -> bool:
	var world: WorldFrame = WorldFrame.of(dock.ship)
	var rest: Vector3 = world.rest_velocity() if world != null else Vector3.ZERO
	return ShipDockRules.under_way((dock.ship.linear_velocity - rest).length(), dock.options)


## Sends each collar to where its visits want it, after they are stepped.
func move() -> void:
	for port: int in nodes.size():
		if nodes[port] == null:
			continue
		var wanted: bool = dock.entries().any(func(entry: Dictionary) -> bool:
			return int(entry["port"]) == port and not bool(entry["waiting"]) and not entry.has("getaway"))
		if wanted != nodes[port].is_open():
			nodes[port].set_open(wanted)


# The collar of place `port` is gone: a craft on it, or on its way to it, is free where it is, drifting off. One that waits for it waits
# for another instead, unless it asked for this one.
func _let_go(port: int) -> void:
	for entry: Dictionary in dock.entries().duplicate():
		if int(entry["port"]) != port:
			continue
		if _waits_elsewhere(entry):
			continue
		var visit: DockVisit = entry["visit"]
		var craft: Ship = entry["craft"] if is_instance_valid(entry["craft"]) else null
		if visit.state == DockVisit.State.INSIDE and is_instance_valid(craft):
			craft.linear_velocity += dock.ship.global_basis * dock.ports.outs[port] * DRIFT_MPS
		dock._end(entry, "the docking collar is lost")


# Berth `port` is gone with its bay: whoever is on the way in or waits for it is turned away. One that rests in it may still leave.
func _close_berth(port: int) -> void:
	for entry: Dictionary in dock.entries().duplicate():
		if int(entry["port"]) == port and (entry["visit"] as DockVisit).can_cancel() and not _waits_elsewhere(entry):
			dock._call_off(entry, lost_text(true))


# Whether visit `entry`, which waited for a place that is gone, waits for another now. One that asked for that place by name does not.
func _waits_elsewhere(entry: Dictionary) -> bool:
	var other: int = dock.rules.place_wanted_by(entry) if bool(entry["waiting"]) and not bool(entry["named"]) else -1
	if other < 0:
		return false
	entry["port"] = other
	dock.rules.wait(entry)
	return true


func _has_collars() -> bool:
	return dock.ports.collar_count() > 0


# Whether the hull can come as far as `craft` when it turns.
func _is_near(craft: Ship) -> bool:
	return craft.global_position.distance_to(dock.ship.global_position) <= DockGetaway.swing_m(dock.ship) + DockGetaway.SPARE_M


func _turns() -> bool:
	return dock.ship.angular_velocity.length() > deg_to_rad(float(dock.options["turn_max_dps"]))
