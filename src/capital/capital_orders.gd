class_name CapitalOrders
extends CommsOrders
## Orders for an allied capital (M10-T77, Q74, Q100, Q101): with a capital that shows the player its orders (`CapitalOrderRule`,
## by the faction the player sees) as the selected target, the comms menu shows these instead of the wing orders, as Babylon 5's
## (`StationCommands`, M8-T34), and its captain answers each on the comms panel. A disguised renegade's captain acknowledges as
## its disguise would and does nothing. Main's child; the work is the capital's own brain's and hangar's:
##
## - **Attack my target**: the player's current target, followed live (a hostile ship, and the subsystem kind picked on it,
##   Q60), handed to its native brain (`capital_set_orders`); while the player has no hostile target selected it takes the
##   hostile nearest to itself. Its guns that cannot bear on a fighter target take the nearest hostile.
## - **Launch wing** (a ring of its wings by callsign, or all) and **recall** its fighters, carriers only (`CapitalHangar`). After
##   a recall it launches on its own again only for a new threat (`CapitalHangar.recall_and_hold`).
## - **Escort me**: it screens the player's ship (the brain's charge), a new body after a respawn too.
## - **Hold position**: its helm holds still on orders; its guns still fire.
## - **Jump out**, only hulls that open their own point (Q22): its brain withdraws as when hurt, a carrier recovering first.
## - **Sitrep**: its hull and systems lost, wings out, hostiles near.
##
## The ring offers only the orders the ship can carry out (`CapitalOrderSet`, Q171): no attack without guns, no launch or recall
## without fighters aboard, no jump out without its own jump engine. The captain refuses any other order with a reason.
##
## Console: command `capcmd`, provider `capital_orders`.

const DATA_PATH: String = "res://data/capitals/orders.json"
const PROVIDER: StringName = &"capital_orders"
## What a comms entry's payload starts with when it is a capital's order; the rest is `command[:arg]`.
const PAYLOAD_PREFIX: String = "capital:"
const COMMANDS: Array[StringName] = [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep", &"repairs", &"allow"]
const LAUNCH_ALL: String = "all"
## What the captain of a ship made of several says instead (`JoinedPieces`).
const PIECE_LINES: Dictionary[String, String] = {"launch": "part", "launch_out": "part_out", "launch_none": "part_refused", "launch_refused": "part_refused",
		"no_bay": "part_refused"}
## The native brain's part kinds (`capital_brain::PART_*`) by `CapitalSubsystems` kind.
const PARTS: Dictionary = {"bridge": 1, "reactor": 2, "engines": 3, "bays": 4, "turrets": 5, "beams": 6, "missiles": 7}

var rule: CapitalOrderRule = CapitalOrderRule.new()
var threat_scan_km: float = 15.0
## Whether the last order was carried out (false: a disguised renegade's captain only said so).
var last_complied: bool = true

var _attacking: Array[CapitalShip] = []  # capitals attacking the player's target
var _pushed: Array[int] = [-1, -1]  # the player's target body and part the attackers were last given (64-bit ids)
var _escorting: Array[CapitalShip] = []
var _carriers: Array[CapitalShip] = []  # whose fighters the player sent or called home last


## The comms menu's page of a capital's orders: `orders` those it can carry out (`CapitalOrderSet`), `wings` its wings
## (`{callsign, out}` each) and what "attack" would name.
static func page(orders: Array[StringName], wings: Array[Dictionary], attack_sub: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if orders.has(&"attack"):
		out.append({"label": "ATTACK", "sub": attack_sub, "payload": PAYLOAD_PREFIX + "attack"})
	var pieces: bool = wings.size() == 1 and bool(wings[0].get("joined", false))
	if orders.has(&"launch") and pieces:
		out.append({"label": WingPage.PART, "sub": "out" if bool(wings[0]["out"]) else "", "payload": "%slaunch:%s" % [PAYLOAD_PREFIX, LAUNCH_ALL]})
	elif orders.has(&"launch"):
		var ring: Array[Dictionary] = []
		for k: int in wings.size():
			var recalled: String = WingPage.recalled_text(wings[k]).to_lower()
			ring.append({"label": str(wings[k]["callsign"]).to_upper(), "sub": recalled if not recalled.is_empty() else "out" if bool(wings[k]["out"]) else "aboard",
					"payload": "%slaunch:%d" % [PAYLOAD_PREFIX, k]})
		# Every wing stands last, but on a ring too full for that first, with the last wings behind MORE.
		ring.insert(0 if ring.size() >= CommsMenu.MAX_SLOTS else ring.size(),
				{"label": LAUNCH_ALL.to_upper(), "sub": "every wing", "payload": "%slaunch:%s" % [PAYLOAD_PREFIX, LAUNCH_ALL]})
		out.append({"label": "LAUNCH WING", "sub": "", "page": {"title": "LAUNCH WING", "entries": WingPage.folded(ring)}})
	if orders.has(&"recall"):
		var home: String = (WingPage.recalled_text(wings[0]) if pieces else WingPage.all_recalled_text(wings)).to_lower()
		out.append({"label": WingPage.JOIN if pieces else "RECALL", "sub": home if not home.is_empty() else "" if pieces else "fighters", "payload": PAYLOAD_PREFIX + "recall"})
	if orders.has(&"escort"):
		out.append({"label": "ESCORT", "sub": "me", "payload": PAYLOAD_PREFIX + "escort"})
	if orders.has(&"hold"):
		out.append({"label": "HOLD POSITION", "sub": "", "payload": PAYLOAD_PREFIX + "hold"})
	if orders.has(&"jump"):
		out.append({"label": "JUMP OUT", "sub": "", "payload": PAYLOAD_PREFIX + "jump"})
	if orders.has(&"sitrep"):
		out.append({"label": "SITREP", "sub": "", "payload": PAYLOAD_PREFIX + "sitrep"})
	return out


## Whether `payload` (a comms entry's) is a capital's order.
static func is_payload(payload: Variant) -> bool:
	return payload is String and (payload as String).begins_with(PAYLOAD_PREFIX)


func _ready() -> void:
	name = "CapitalOrders"
	var data: Dictionary = _read_data(DATA_PATH, "CapitalOrders")
	threat_scan_km = float(data.get("threat_scan_km", threat_scan_km))
	lines = data.get("lines", {})
	_setup_comms()
	_register_console()


func _physics_process(delta: float) -> void:
	super(delta)
	var brains: CapitalBrains = CapitalBrains.of(services.world) if services != null else null
	if brains != null and not brains.jump_called.is_connected(_on_jump_called):
		brains.jump_called.connect(_on_jump_called)
		brains.calls.jumping.connect(_on_jumping)
	_follow_target()
	_follow_escorts()


## Whether `cap` shows the player its orders (Q100), judged by the faction the player sees: a disguised renegade passes (Q101).
func takes_orders(cap: CapitalShip) -> bool:
	if cap == null or cap.civilian or cap.post != null or services == null or services.combatant == null:
		return false  # a civilian liner has no captain to command (Q122), a platform none at all
	return rule.takes_orders(services.combatant.faction, cap.targetable.faction_seen_by(services.combatant.faction), _mission_word())


## Whether `cap` carries the player's orders out, by its true faction: a disguised renegade only says it will (Q101).
func complies(cap: CapitalShip) -> bool:
	return cap != null and services.combatant != null and rule.takes_orders(services.combatant.faction, cap.faction, _mission_word())


func _mission_word() -> Dictionary:
	return services.mission.api.capital_orders if services.mission != null and services.mission.api != null else {}


## The capital whose marker is `target_id` when it is in play under a brain and takes the player's orders; else null.
func capital_of(target_id: int) -> CapitalShip:
	if target_id == 0 or not is_instance_id_valid(target_id):
		return null
	var marker := instance_from_id(target_id) as Targetable
	var cap := marker.get_parent() as CapitalShip if marker != null else null
	if cap == null or not cap.is_inside_tree() or cap.is_queued_for_deletion():
		return null
	var brains: CapitalBrains = CapitalBrains.of(services.world)
	return cap if brains != null and brains.ships().has(cap) and takes_orders(cap) else null


## The selected target when it is a capital that takes the player's orders, else null.
func capital() -> CapitalShip:
	if services == null or services.ship == null or not services.ship.targeting.system.has_selection():
		return null
	return capital_of(services.ship.targeting.selected_id())


## Whether the comms menu shows a capital's orders now.
func targeted() -> bool:
	return capital() != null


## The first ring's title: the capital's name.
func title() -> String:
	var cap: CapitalShip = capital()
	return cap.targetable.display_name if cap != null else ""


## The orders page for the selected capital as things stand.
func current_page() -> Array[Dictionary]:
	var cap: CapitalShip = capital()
	if cap == null:
		return []
	var orders: Array[StringName] = CapitalOrderSet.of_ship(cap)
	var wings: Array[Dictionary] = []
	if orders.has(&"launch"):
		var racks: WarshipRacks = WarshipRacks.of(cap)
		for w: RackWing in racks.wings.list if racks != null else ([] as Array[RackWing]):
			wings.append({"callsign": racks.callsign(w.index), "out": racks.wings.out(w) > 0, "joined": racks is JoinedPieces, "recalled": racks.wings.state(w)["recalled"]})
		for k: int in cap.hangar.wing_count() if cap.hangar != null else 0:
			wings.append({"callsign": HangarRules.callsign(cap.faction, k), "out": cap.hangar.wing_is_out(k), "recalled": cap.hangar.wings.state(k)["recalled"]})
	var out: Array[Dictionary] = page(orders, wings, "my target")
	out.append_array(services.repairs.offers(cap) if services.repairs != null else ([] as Array[Dictionary]))
	return out


## What the attackers go for now: the player's hostile target and the kind picked on it, else the hostile nearest each.
func target_label() -> String:
	var t: Dictionary = player_target()
	return name_of(t) if not t.is_empty() else "nearest hostile"


## What `player_target` found, by name, with the kind of part picked on it.
func name_of(t: Dictionary) -> String:
	var kind: String = _picked_kind() if int(t["part"]) > 0 else ""
	return (t["marker"] as Targetable).display_name + (" " + kind if not kind.is_empty() else "")


func _picked_kind() -> String:
	var targeting: TargetingController = services.ship.targeting
	return str(CapitalSubsystems.find(targeting.subsystem_entries(), targeting.subsystem_key).get("name", ""))


## Carries out a comms entry's payload (`capital:command[:arg]`). Returns `{ok, lines}`.
func run_payload(payload: String) -> Dictionary:
	var parts: PackedStringArray = payload.trim_prefix(PAYLOAD_PREFIX).split(":")
	return run(StringName(parts[0]), parts[1] if parts.size() > 1 else "")


## Gives the selected capital `command` (`COMMANDS` but `allow`) with `arg` (a wing's number, callsign or `all` for launch) and
## has its captain answer. Returns `{ok, lines}`: what the captain said.
func run(command: StringName, arg: String = "") -> Dictionary:
	var cap: CapitalShip = capital()
	if cap == null:
		return {"ok": false, "lines": PackedStringArray(["no allied capital that takes orders is the selected target"])}
	var said := PackedStringArray()
	var ok: bool = true
	last_complied = complies(cap)
	if CapitalOrderSet.ORDERS.has(command) and not CapitalOrderSet.of_ship(cap).has(command):
		said.append(_text(CapitalOrderSet.refusal(command)))  # not an order this ship can carry out (Q171)
		ok = false
	elif not last_complied:
		ok = _pretend(cap, command, arg, said)
	elif cap.is_hulk() and command != &"sitrep":
		said.append(_text("no_power"))
		ok = false
	else:
		match command:
			&"attack":
				ok = _attack(cap, said)
			&"launch":
				ok = _launch(cap, arg.to_lower(), said)
			&"recall":
				ok = _recall(cap, said)
			&"escort":
				_clear_orders(cap)
				cap.set_meta(&"capital_charge", services.ship.get_instance_id())
				_escorting.append(cap)
				CapitalBrains.of(services.world).refresh(cap)
				said.append(_text("escort"))
			&"hold":
				_clear_orders(cap)
				cap.set_course(Vector3.ZERO, services.world.rest_velocity())
				if _core() != null:
					_core().capital_forget_course(cap.get_instance_id())  # it rests here after its next fight too
				said.append(_text("hold"))
			&"jump":
				ok = _jump(cap, said)
			&"sitrep":
				_sitrep(cap, said)
			&"repairs":
				ok = _repair(cap, said)
			_:
				return {"ok": false, "lines": PackedStringArray(["no capital order '%s' (%s)" % [command, ", ".join(COMMANDS)]])}
	var speaker: StringName = _captain(cap)
	if ok and last_complied and command in [&"launch", &"recall"] and not _carriers.has(cap):
		_carriers.append(cap)
	for text: String in said:
		_say(&"capital_order", speaker, text)
	given += 1
	return {"ok": ok, "lines": said}


# Alongside Babylon 5 for repairs, or off again; a refusal is Control's to say.
func _repair(cap: CapitalShip, said: PackedStringArray) -> bool:
	var answer: String = services.repairs.order(cap)
	if not answer.is_empty():
		said.append(_text(answer))
	return not answer.is_empty()


# From now on it attacks the player's target, followed live; its helm is its brain's again.
func _attack(cap: CapitalShip, said: PackedStringArray) -> bool:
	_clear_orders(cap)
	_attacking.append(cap)
	var t: Dictionary = player_target()
	_set_orders(cap, int(t.get("body", 0)), int(t.get("part", 0)), true, false)
	said.append(_text("attack"))
	return true


# A disguised renegade's captain (Q101): the answer an ally would give, and nothing done. A sitrep is only talk.
func _pretend(cap: CapitalShip, command: StringName, arg: String, said: PackedStringArray) -> bool:
	match command:
		&"attack", &"escort", &"hold", &"repairs":
			said.append(_text(String(command)))
		&"launch":
			if arg == LAUNCH_ALL:
				said.append(_text("part" if WarshipRacks.of(cap) is JoinedPieces else "launch_all", {"WINGS": "all wings"}))
			else:
				var k: int = _wing_index(cap, arg)
				said.append(_text("launch", {"WING": HangarRules.callsign(cap.faction, k).capitalize() if k >= 0 else arg.capitalize()}))
		&"recall":
			said.append(_text("join" if WarshipRacks.of(cap) is JoinedPieces else "recall", {"SHIP": cap.targetable.display_name}))
		&"jump":
			said.append(_text("jump"))
		&"sitrep":
			_sitrep(cap, said)
		_:
			return false
	return true


# One wing by its number or callsign, or every wing still aboard; the hangar decides for itself again.
func _launch(cap: CapitalShip, wing: String, said: PackedStringArray) -> bool:
	if LaunchStop.of(cap).holds(cap, WarshipRacks.is_held(cap) or (cap.hangar != null and cap.hangar.jumping)):
		said.append(_text("launch_jump"))
		return false
	if WarshipRacks.of(cap) != null:
		return _racks_launch(cap, WarshipRacks.of(cap), wing, said)
	var hangar: CapitalHangar = cap.hangar
	if not hangar.has_fighter_bay():
		said.append(_text("no_bay"))
		return false
	hangar.launch_held = false
	if wing == LAUNCH_ALL:
		var went := PackedStringArray()
		for k: int in hangar.wing_count():
			if not hangar.wing_is_out(k) and hangar.launch_wing(k) > 0:
				went.append(HangarRules.callsign(cap.faction, k).capitalize())
		if went.is_empty():
			said.append(_text("launch_none"))
			return false
		var wings: String = ", ".join(went) + (" Wings" if went.size() > 1 else " Wing")
		said.append(_text("launch_hold" if hangar.lanes_blocked() else "launch_all", {"WINGS": wings}))
		return true
	var k: int = _wing_index(cap, wing)
	var label: String = HangarRules.callsign(cap.faction, k).capitalize() if k >= 0 else wing.capitalize()
	if k < 0:
		said.append(_text("launch_refused", {"WING": label}))
		return false
	if hangar.wing_is_out(k):
		said.append(_text("launch_out", {"WING": label}))
		return false
	if hangar.launch_wing(k) == 0:
		said.append(_text("launch_none" if hangar.fighters_aboard() == 0 else "launch_refused", {"WING": label}))
		return false
	said.append(_text("launch_hold" if hangar.lanes_blocked() else "launch", {"WING": label, "WINGS": label + " Wing"}))
	return true


# The warships on a ship's racks, as many as may be out at once.
func _racks_launch(cap: CapitalShip, racks: WarshipRacks, wing: String, said: PackedStringArray) -> bool:
	var all: bool = wing == LAUNCH_ALL
	var index: int = WingPage.ALL if all else _wing_index(cap, wing)
	var known: bool = all or index >= 0
	var line: String = "no_bay" if not racks.has_racks() else "launch_none" if racks.aboard() == 0 else "launch_refused" if not known \
			else "launch_out" if racks.room() <= 0 or not all and racks.wings.out(racks.wings.list[index]) > 0 \
			else "launch" if racks.launch(-1, index) > 0 else "launch_refused"
	var goes: RackWing = racks.wings.list[index] if index >= 0 else racks.wings.next()
	var label: Dictionary = {"WING": racks.callsign(goes.index if goes != null else 0).capitalize(), "WINGS": "all wings"}
	if line == "launch" and racks.wings.flying() > 1 and all:
		line = "launch_all"
	said.append(_text(PIECE_LINES.get(line, line) if racks is JoinedPieces else line, label if known else {"WING": wing.capitalize()}))
	return line.begins_with("launch") and line not in ["launch_none", "launch_refused", "launch_out"]


# Every craft out comes home, and the hangar launches nothing of its own until a new threat comes or it is told to.
func _recall(cap: CapitalShip, said: PackedStringArray) -> bool:
	var hangar: CapitalHangar = cap.hangar
	var racks: WarshipRacks = WarshipRacks.of(cap)
	if (racks.out_count() if racks != null else hangar.out_count()) == 0:
		said.append(_text("join_none" if racks is JoinedPieces else "recall_none"))
		return false
	if not racks.has_racks() if racks != null else hangar.homeward_count() == 0:
		said.append(_text("no_bay"))
		return false
	if racks != null:
		racks.recall_and_hold()
	else:
		hangar.recall_and_hold()
	said.append(_text("join" if racks is JoinedPieces else "recall", {"SHIP": cap.targetable.display_name}))
	return true


# Out through its own point, as its brain withdraws when hurt (a carrier recovers its craft first, `CapitalBrains.withdraw`).
func _jump(cap: CapitalShip, said: PackedStringArray) -> bool:
	if not cap.jump_drive.is_ready(SimClock.now()):
		said.append(_text("jump_charging"))
		return false
	_clear_orders(cap)
	var core: Object = _core()
	if core != null:
		core.capital_set_exit(cap.get_instance_id(), 0, 0.0, 0.0, 0.0)  # a fresh exit search
	_set_orders(cap, 0, 0, false, true)
	var going: String = "jump_fade" if CapitalData.fades(cap.type_id) else "jump"
	said.append(_text("jump_wait" if cap.hangar != null and cap.hangar.homeward_count() > 0 or WarshipRacks.awaited(cap) > 0 and not WarshipRacks.of(cap) is JoinedPieces else going))
	return true


func _sitrep(cap: CapitalShip, said: PackedStringArray) -> void:
	var hull: float = cap.damage.hull_fraction() if cap.damage != null else cap.damageable.hull.fraction()
	var lost := PackedStringArray()
	for entry: Dictionary in CapitalSubsystems.list(cap.damage):
		if int(entry["live"]) < int(entry["total"]):
			lost.append("%s %d/%d" % [str(entry["name"]).to_lower(), entry["live"], entry["total"]])
	said.append(_text("sitrep_hull", {"HULL": roundi(hull * 100.0),
			"SYSTEMS": (", " + ", ".join(lost)) if not lost.is_empty() else ", all systems working"}))
	if WarshipRacks.of(cap) != null:
		var racks: WarshipRacks = WarshipRacks.of(cap)
		said.append(_text("sitrep_wings", {"WINGS": "%s (%d %s)" % [", ".join(racks.wings.list.filter(func(w: RackWing) -> bool: return racks.wings.out(w) > 0).map(func(w: RackWing) -> String: return racks.callsign(w.index).capitalize())), racks.out_count(), "ships" if racks is JoinedPieces else "craft"] if racks.out_count() > 0 else "none"}))
	if cap.hangar != null:
		var out := PackedStringArray()
		for k: int in cap.hangar.wing_count():
			if cap.hangar.wing_is_out(k):
				out.append(HangarRules.callsign(cap.faction, k).capitalize())
		var wings: String = ", ".join(out) + " (%d craft)" % cap.hangar.out_count() if not out.is_empty() else "none"
		said.append(_text("sitrep_wings", {"WINGS": wings}))
	var near: Vector2i = threats_near(cap)
	said.append(_text("sitrep_threats", {"FIGHTERS": near.x, "WARSHIPS": near.y, "KM": roundi(threat_scan_km)}))


## Hostile fighters (x) and warships (y) within `threat_scan_km` of `cap`, as it sees them; none without a gun that it leaves alone.
func threats_near(cap: CapitalShip) -> Vector2i:
	var reach: float = threat_scan_km * 1000.0
	var near := Vector2i.ZERO
	if services.ships != null:
		for c: Combatant in services.ships.alive():
			if is_instance_valid(c.ship) and Factions.is_hostile(cap.faction, c.targetable.faction_seen_by(cap.faction)) \
					and c.ship.global_position.distance_to(cap.global_position) <= reach and not SimCore.spares(cap.faction, c.ship.get_instance_id()):
				near.x += 1
	for node: Node in get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var other := node as CapitalShip
		if other != null and other != cap and not other.is_hulk() and other.targetable != null \
				and Factions.is_hostile(cap.faction, other.targetable.faction_seen_by(cap.faction)) \
				and other.global_position.distance_to(cap.global_position) <= reach and not SimCore.spares(cap.faction, other.get_instance_id()):
			near.y += 1
	return near


## The wings that launch or come home on the player's word (`WingPage.states`), by their ship's name.
func called_wings() -> Dictionary[String, Array]:
	var out: Dictionary[String, Array] = {}
	for cap: CapitalShip in _carriers.duplicate():
		var busy: Array[Dictionary] = []
		if is_instance_valid(cap) and cap.is_inside_tree() and not cap.is_hulk():
			busy = WingPage.states(cap).filter(func(w: Dictionary) -> bool:
				return int(w["launching"]) > 0 or (w["recalled"] as Vector2i).y > 0)
		if busy.is_empty():
			_carriers.erase(cap)
		else:
			out[cap.targetable.display_name] = busy
	return out


# The attackers follow the player's target as it changes: a hostile one, or none (each takes the hostile nearest itself).
func _follow_target() -> void:
	if _attacking.is_empty():
		return
	var t: Dictionary = player_target()
	var now: Array[int] = [int(t.get("body", 0)), int(t.get("part", 0))]
	if now == _pushed:
		return
	_pushed = now
	for cap: CapitalShip in _attacking.duplicate():
		if not is_instance_valid(cap):
			_attacking.erase(cap)
		else:
			_set_orders(cap, now[0], now[1], true, false)


## The player's selected target when it is a hostile ship as the player sees it: `{marker, body, part}`, else {}.
func player_target() -> Dictionary:
	if services == null or services.ship == null or services.combatant == null or not services.ship.targeting.system.has_selection():
		return {}
	var id: int = services.ship.targeting.selected_id()
	var marker := instance_from_id(id) as Targetable if is_instance_id_valid(id) else null
	var body := marker.get_parent() as RigidBody3D if marker != null and marker.is_inside_tree() else null
	if body == null or not (body is Ship or body is CapitalShip):
		return {}
	var player: StringName = services.combatant.faction
	if not Factions.is_hostile(player, marker.faction_seen_by(player)):
		return {}
	var part: int = int(PARTS.get(services.ship.targeting.subsystem_key, 0)) if body is CapitalShip else 0
	return {"marker": marker, "body": body.get_instance_id(), "part": part}


# An escort screens the player's ship: after a respawn the new one.
func _follow_escorts() -> void:
	if _escorting.is_empty() or services.ship == null or not services.player_alive:
		return
	var body: int = services.ship.get_instance_id()
	for cap: CapitalShip in _escorting.duplicate():
		if not is_instance_valid(cap):
			_escorting.erase(cap)
		elif int(cap.get_meta(&"capital_charge", 0)) != body:
			cap.set_meta(&"capital_charge", body)
			CapitalBrains.of(services.world).refresh(cap)


func _wing_index(cap: CapitalShip, wing: String) -> int:
	if WarshipRacks.of(cap) != null:
		return maxi(WarshipRacks.of(cap).wings.find(wing), -1)
	if wing.is_valid_int():
		var k: int = wing.to_int()
		return k if k >= 0 and k < cap.hangar.wing_count() else -1
	for k: int in cap.hangar.wing_count():
		if HangarRules.callsign(cap.faction, k).to_lower() == wing:
			return k
	return -1


# A new order ends the last: no attack, no escort, its brain steers.
func _clear_orders(cap: CapitalShip) -> void:
	CapitalBrains.of(services.world).calls.excuse(cap)
	_attacking.erase(cap)
	_escorting.erase(cap)
	if cap.has_meta(&"capital_charge"):
		cap.remove_meta(&"capital_charge")
		CapitalBrains.of(services.world).refresh(cap)
	_set_orders(cap, 0, 0, false, false)
	cap.release_helm()


func _set_orders(cap: CapitalShip, target: int, part: int, attack: bool, out: bool) -> void:
	var core: Object = _core()
	if core != null:
		core.capital_set_orders(cap.get_instance_id(), target, part, attack, out)


# The player's own ship calls its jump at once: its allies are to come along.
func _on_jump_called(ship: CapitalShip, via: StringName) -> void:
	if ship.pilot != null and services.combatant != null:
		_say_jump(ship, via)


# A friend says that it leaves when it goes, one line, whoever follows.
func _on_jumping(ship: CapitalShip, via: StringName) -> void:
	var player: Combatant = services.combatant
	if player != null and ship.pilot == null \
			and Factions.relation(player.faction, ship.targetable.faction_seen_by(player.faction)) == Factions.Relation.FRIENDLY:
		_say_jump(ship, via)


func _say_jump(ship: CapitalShip, via: StringName) -> void:
	_say(&"jump_call", _captain(ship), _text("jump_call_gate" if via == CapitalWithdraw.VIA_GATE else "jump_call"))


## The player's own `ship` tells its wings to follow it through a gate.
func call_wings(ship: CapitalShip) -> void:
	_say(&"jump_call", _captain(ship), _text("jump_call_wings"))


## `ship` is about to jump and keeps aboard whoever has not left it yet.
func cancel_launch(ship: CapitalShip) -> void:
	_say(&"jump_call", _captain(ship), _text("launch_jump"))


## The allied carriers that launch or call home wings on the player's word.
func carriers() -> Array[CapitalShip]:
	return _carriers.filter(is_instance_valid)


# The captain as a comms speaker: the ship's name as the callsign, in its faction's colour.
func _captain(cap: CapitalShip) -> StringName:
	var id := StringName("captain_%d" % cap.get_instance_id())
	var label: String = cap.targetable.display_name
	_ensure_speaker(id, "Captain of the %s" % label, label, cap.faction if Factions.is_known(cap.faction) else Factions.NEUTRAL)
	return id


func _core() -> Object:
	var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
	return sim.core if sim != null else null


# The ordered target, its part and jump of the selected capital as its brain holds them (`capital_brain_state`'s tail).
func _brain_orders() -> String:
	var cap: CapitalShip = capital()
	var core: Object = _core()
	var raw: Array = core.capital_brain_state(cap.get_instance_id()) if cap != null and core != null else []
	if raw.size() < 15:
		return "none"
	var target: Node = instance_from_id(int(raw[11])) as Node if int(raw[11]) > 0 and is_instance_id_valid(int(raw[11])) else null
	var named: String = BeamConsole.name_of(target) if target != null else ("nearest hostile" if bool(raw[14]) else "none")
	return "attack %s part %d%s" % [named, int(raw[12]), ", jump out" if bool(raw[13]) else ""]


# --- console -----------------------------------------------------------------------------------------------------


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"targeted": {"get": func() -> bool: return targeted(), "doc": "An allied capital that takes orders is the selected target: the comms menu shows its orders"},
		&"capital": {"get": func() -> String: return title() if targeted() else "none", "doc": "The capital the orders would go to"},
		&"orders": {"get": func() -> String: return ", ".join(CapitalOrderSet.of_ship(capital())) if targeted() else "none",
				"doc": "The orders the selected capital can carry out, as its ring offers them (Q171)"},
		&"player_target": {"get": target_label,
				"doc": "What capitals told to attack go for now: the player's hostile target and its subsystem kind, else the nearest hostile"},
		&"attacking": {"get": func() -> int: return _attacking.size(), "doc": "Capitals attacking the player's target"},
		&"complied": {"get": func() -> bool: return last_complied, "doc": "The last order was carried out (false: a disguised renegade only said so)"},
		&"brain_orders": {"get": _brain_orders, "doc": "The selected capital's orders as its native brain holds them"},
		&"given": {"get": func() -> int: return given, "doc": "Capital orders carried out"},
		&"last_line": {"get": func() -> String: return last_line if not last_line.is_empty() else "none", "doc": "The captain's last answer"},
		&"rule": {"get": func() -> String: return str(rule.per_faction) if not rule.per_faction.is_empty() else "by relation",
				"doc": "The scenario's word on which factions' capitals take orders (Q100; the mission's comes first)"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"capcmd",
			"Orders for the selected allied capital (M10-T77), as the comms menu gives them: attack, launch <wing number|callsign|all>, "
			+ "recall, escort, hold, jump, sitrep, repairs (alongside Babylon 5, or off again) (each refused when the ship cannot carry it out); allow <faction> <on|off> sets whether that faction's capitals take orders (Q100)",
			[ConsoleArg.enum_required(&"command", COMMANDS), ConsoleArg.string_optional(&"arg", ""), ConsoleArg.string_optional(&"value", "")]),
			_cmd, self)


func _cmd(args: Dictionary) -> ConsoleResult:
	var command := StringName(args[&"command"])
	var arg: String = String(args[&"arg"]).strip_edges()
	if command == &"allow":
		var value: String = String(args[&"value"]).strip_edges().to_lower()
		if arg.is_empty() or not (value in ["on", "off"]):
			return ConsoleResult.failure("capcmd allow <faction> <on|off>")
		var why: String = rule.set_for(StringName(arg), value == "on")
		return ConsoleResult.failure(why) if not why.is_empty() else ConsoleResult.line("%s capitals %s the player's orders" % [arg, "take" if value == "on" else "refuse"])
	if command == &"launch" and arg.is_empty():
		return ConsoleResult.failure("capcmd launch <wing number|callsign|all>")
	var result: Dictionary = run(command, arg)
	var text: String = "; ".join(result["lines"] as PackedStringArray)
	var who: String = title() if targeted() else "CAPTAIN"
	return ConsoleResult.line("%s: %s" % [who, text]) if bool(result["ok"]) else ConsoleResult.failure("%s: %s" % [who, text])
