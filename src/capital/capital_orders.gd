class_name CapitalOrders
extends CommsOrders
## Orders for an allied capital (M10-T77, Q74, Q100): with a capital that takes the player's orders (`CapitalOrderRule`) as the
## selected target, the comms menu shows these instead of the wing orders, as Babylon 5's (`StationCommands`, M8-T34), and its
## captain answers each on the comms panel. Main's child; the work is the capital's own brain's and hangar's:
##
## - **Attack my target**: the target the player designated last before selecting the capital (a ship, and the subsystem kind
##   picked on it, Q60), handed to its native brain as an order (`capital_set_orders`): it closes and its heavy weapons take it.
## - **Launch wing** (a ring of its wings by callsign, or all) and **recall** its fighters, carriers only (`CapitalHangar`). A
##   recall holds the hangar's own launches until the next launch order.
## - **Escort me**: it screens the player's ship (the brain's charge), a new body after a respawn too.
## - **Hold position**: its helm holds still on orders; its guns still fire.
## - **Jump out**, only hulls that open their own point (Q22): its brain withdraws as when hurt, a carrier recovering first.
## - **Sitrep**: its hull and systems lost, wings out, hostiles near.
##
## Console: command `capcmd`, provider `capital_orders`.

const DATA_PATH: String = "res://data/capitals/orders.json"
const PROVIDER: StringName = &"capital_orders"
## What a comms entry's payload starts with when it is a capital's order; the rest is `command[:arg]`.
const PAYLOAD_PREFIX: String = "capital:"
const COMMANDS: Array[StringName] = [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep", &"allow"]
const LAUNCH_ALL: String = "all"
## The native brain's part kinds (`capital_brain::PART_*`) by `CapitalSubsystems` kind.
const PARTS: Dictionary = {"bridge": 1, "reactor": 2, "engines": 3, "bays": 4, "turrets": 5, "beams": 6, "missiles": 7}

var rule: CapitalOrderRule = CapitalOrderRule.new()
var threat_scan_km: float = 15.0
## The target the player designated last that is not an orderable capital (a `Targetable` id, 0 none), and the subsystem kind
## picked on it then ("" the whole ship): what "attack my target" means once the capital is selected.
var designated_id: int = 0
var designated_kind: String = ""

var _attacking: Dictionary = {}  # capital -> the body it was ordered to attack
var _escorting: Array[CapitalShip] = []


## The comms menu's page of a capital's orders: `wings` its wings (`{callsign, out}` each, carriers only), whether it can open
## its own jump point, and what "attack" would name.
static func page(wings: Array[Dictionary], carrier: bool, can_jump: bool, attack_sub: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"label": "ATTACK", "sub": attack_sub, "payload": PAYLOAD_PREFIX + "attack"}]
	if carrier:
		var ring: Array[Dictionary] = []
		for k: int in wings.size():
			ring.append({"label": str(wings[k]["callsign"]).to_upper(), "sub": "out" if bool(wings[k]["out"]) else "aboard",
					"payload": "%slaunch:%d" % [PAYLOAD_PREFIX, k]})
		ring.append({"label": LAUNCH_ALL.to_upper(), "sub": "every wing", "payload": "%slaunch:%s" % [PAYLOAD_PREFIX, LAUNCH_ALL]})
		out.append({"label": "LAUNCH WING", "sub": "", "page": {"title": "LAUNCH WING", "entries": ring}})
		out.append({"label": "RECALL", "sub": "fighters", "payload": PAYLOAD_PREFIX + "recall"})
	out.append({"label": "ESCORT", "sub": "me", "payload": PAYLOAD_PREFIX + "escort"})
	out.append({"label": "HOLD POSITION", "sub": "", "payload": PAYLOAD_PREFIX + "hold"})
	if can_jump:
		out.append({"label": "JUMP OUT", "sub": "", "payload": PAYLOAD_PREFIX + "jump"})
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
	_note_designation()
	_follow_escorts()


## Whether a capital of `cap`'s faction takes the player's orders now (Q100).
func takes_orders(cap: CapitalShip) -> bool:
	if cap == null or main == null or main.combatant == null:
		return false
	var mission: Dictionary = main.mission.api.capital_orders if main.mission != null and main.mission.api != null else {}
	return rule.takes_orders(main.combatant.faction, cap.faction, mission)


## The capital whose marker is `target_id` when it is in play under a brain and takes the player's orders; else null.
func capital_of(target_id: int) -> CapitalShip:
	if target_id == 0 or not is_instance_id_valid(target_id):
		return null
	var marker := instance_from_id(target_id) as Targetable
	var cap := marker.get_parent() as CapitalShip if marker != null else null
	if cap == null or not cap.is_inside_tree() or cap.is_queued_for_deletion():
		return null
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	return cap if brains != null and brains.ships().has(cap) and takes_orders(cap) else null


## The selected target when it is a capital that takes the player's orders, else null.
func capital() -> CapitalShip:
	if main == null or main.ship == null or not main.ship.targeting.system.has_selection():
		return null
	return capital_of(main.ship.targeting.selected_id())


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
	var wings: Array[Dictionary] = []
	if cap.hangar != null:
		for k: int in cap.hangar.wing_count():
			wings.append({"callsign": HangarRules.callsign(cap.faction, k), "out": cap.hangar.wing_is_out(k)})
	var marker: Targetable = _designated_marker()
	return page(wings, cap.hangar != null, cap.can_open_jump_point(), designation_label().to_lower() if marker != null else "no target")


## The designated target as the captain names it ("" none): its name and the kind picked on it.
func designation_label() -> String:
	var marker: Targetable = _designated_marker()
	if marker == null:
		return ""
	var kind: String = str(CapitalSubsystems.GROUP_LABELS.get(designated_kind, ""))
	return marker.display_name + (" " + kind if not kind.is_empty() else "")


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
	if cap.is_hulk() and command != &"sitrep":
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
				cap.set_meta(&"capital_charge", main.ship.get_instance_id())
				_escorting.append(cap)
				CapitalBrains.of(main.world).refresh(cap)
				said.append(_text("escort"))
			&"hold":
				_clear_orders(cap)
				cap.set_course(Vector3.ZERO, main.world.rest_velocity())
				said.append(_text("hold"))
			&"jump":
				ok = _jump(cap, said)
			&"sitrep":
				_sitrep(cap, said)
			_:
				return {"ok": false, "lines": PackedStringArray(["no capital order '%s' (%s)" % [command, ", ".join(COMMANDS)]])}
	var speaker: StringName = _captain(cap)
	for text: String in said:
		_say(&"capital_order", speaker, text)
	given += 1
	return {"ok": ok, "lines": said}


# The designated target, its kind of part aimed at, to the brain; the capital's helm is its brain's again.
func _attack(cap: CapitalShip, said: PackedStringArray) -> bool:
	var marker: Targetable = _designated_marker()
	var body := marker.get_parent() as RigidBody3D if marker != null else null
	if body == null:
		said.append(_text("attack_none"))
		return false
	if not Factions.is_hostile(cap.faction, marker.faction_seen_by(cap.faction)):
		said.append(_text("attack_friendly", {"TARGET": marker.display_name}))
		return false
	_clear_orders(cap)
	var part: int = int(PARTS.get(designated_kind, 0)) if body is CapitalShip else 0
	_set_orders(cap, body.get_instance_id(), part, false)
	_attacking[cap] = body
	var hull: Damageable = Damageable.of(body)
	var down: Callable = _on_target_down.bind(cap, body)
	if hull != null and not hull.destroyed.is_connected(down):
		hull.destroyed.connect(down, CONNECT_ONE_SHOT)
	if part > 0:
		said.append(_text("attack_part", {"TARGET": marker.display_name, "PART": CapitalSubsystems.GROUP_LABELS[designated_kind]}))
	else:
		said.append(_text("attack", {"TARGET": marker.display_name}))
	return true


# One wing by its number or callsign, or every wing still aboard; the hangar decides for itself again.
func _launch(cap: CapitalShip, wing: String, said: PackedStringArray) -> bool:
	var hangar: CapitalHangar = cap.hangar
	if hangar == null:
		said.append(_text("no_hangar"))
		return false
	hangar.auto = true
	if wing == LAUNCH_ALL:
		var went := PackedStringArray()
		for k: int in hangar.wing_count():
			if not hangar.wing_is_out(k) and hangar.launch_wing(k) > 0:
				went.append(HangarRules.callsign(cap.faction, k).to_upper())
		if went.is_empty():
			said.append(_text("launch_none"))
			return false
		said.append(_text("launch_all", {"WINGS": ", ".join(went) + (" WINGS" if went.size() > 1 else " WING")}))
		return true
	var k: int = _wing_index(cap, wing)
	var label: String = HangarRules.callsign(cap.faction, k).to_upper() if k >= 0 else wing.to_upper()
	if k < 0:
		said.append(_text("launch_refused", {"WING": label}))
		return false
	if hangar.wing_is_out(k):
		said.append(_text("launch_out", {"WING": label}))
		return false
	if hangar.launch_wing(k) == 0:
		said.append(_text("launch_none" if hangar.fighters_aboard() == 0 else "launch_refused", {"WING": label}))
		return false
	said.append(_text("launch", {"WING": label}))
	return true


# Every craft out comes home, and the hangar launches nothing of its own until it is told to again.
func _recall(cap: CapitalShip, said: PackedStringArray) -> bool:
	var hangar: CapitalHangar = cap.hangar
	if hangar == null:
		said.append(_text("no_hangar"))
		return false
	if hangar.out_count() == 0:
		said.append(_text("recall_none"))
		return false
	hangar.recall_all()
	hangar.auto = false
	said.append(_text("recall", {"SHIP": cap.targetable.display_name}))
	return true


# Out through its own point, as its brain withdraws when hurt (a carrier recovers its craft first, `CapitalBrains.withdraw`).
func _jump(cap: CapitalShip, said: PackedStringArray) -> bool:
	if not cap.can_open_jump_point():
		said.append(_text("jump_cannot"))
		return false
	if not cap.jump_drive.is_ready(SimClock.now()):
		said.append(_text("jump_charging"))
		return false
	_clear_orders(cap)
	var core: Object = _core()
	if core != null:
		core.capital_set_exit(cap.get_instance_id(), 0, 0.0, 0.0, 0.0)  # a fresh exit search
	_set_orders(cap, 0, 0, true)
	said.append(_text("jump_wait" if cap.hangar != null and cap.hangar.out_count() > 0 else "jump"))
	return true


func _sitrep(cap: CapitalShip, said: PackedStringArray) -> void:
	var hull: float = cap.damage.hull_fraction() if cap.damage != null else cap.damageable.hull.fraction()
	var lost := PackedStringArray()
	for entry: Dictionary in CapitalSubsystems.list(cap.damage):
		if int(entry["live"]) < int(entry["total"]):
			lost.append("%s %d/%d" % [CapitalSubsystems.GROUP_LABELS[entry["key"]], entry["live"], entry["total"]])
	said.append(_text("sitrep_hull", {"HULL": roundi(hull * 100.0),
			"SYSTEMS": (", " + ", ".join(lost)) if not lost.is_empty() else ", ALL SYSTEMS WORKING"}))
	if cap.hangar != null:
		var out := PackedStringArray()
		for k: int in cap.hangar.wing_count():
			if cap.hangar.wing_is_out(k):
				out.append(HangarRules.callsign(cap.faction, k).to_upper())
		var wings: String = ", ".join(out) + " (%d CRAFT)" % cap.hangar.out_count() if not out.is_empty() else "NONE"
		said.append(_text("sitrep_wings", {"WINGS": wings}))
	var near: Vector2i = threats_near(cap)
	said.append(_text("sitrep_threats", {"FIGHTERS": near.x, "WARSHIPS": near.y, "KM": roundi(threat_scan_km)}))


## Hostile fighters (x) and warships (y) within `threat_scan_km` of `cap`, as it sees them.
func threats_near(cap: CapitalShip) -> Vector2i:
	var reach: float = threat_scan_km * 1000.0
	var near := Vector2i.ZERO
	if main.ships != null:
		for c: Combatant in main.ships.alive():
			if is_instance_valid(c.ship) and Factions.is_hostile(cap.faction, c.targetable.faction_seen_by(cap.faction)) \
					and c.ship.global_position.distance_to(cap.global_position) <= reach:
				near.x += 1
	for node: Node in get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var other := node as CapitalShip
		if other != null and other != cap and not other.is_hulk() and other.targetable != null \
				and Factions.is_hostile(cap.faction, other.targetable.faction_seen_by(cap.faction)) \
				and other.global_position.distance_to(cap.global_position) <= reach:
			near.y += 1
	return near


# What the player had selected before the capital: the target "attack" names.
func _note_designation() -> void:
	if main == null or main.ship == null or not main.ship.targeting.system.has_selection():
		return
	var id: int = main.ship.targeting.selected_id()
	if id != designated_id and capital_of(id) != null:
		return  # the capital itself: the designation stays
	designated_id = id
	designated_kind = main.ship.targeting.subsystem_key


# An escort screens the player's ship: after a respawn the new one.
func _follow_escorts() -> void:
	if _escorting.is_empty() or main.ship == null or not main.player_alive:
		return
	var body: int = main.ship.get_instance_id()
	for cap: CapitalShip in _escorting.duplicate():
		if not is_instance_valid(cap):
			_escorting.erase(cap)
		elif int(cap.get_meta(&"capital_charge", 0)) != body:
			cap.set_meta(&"capital_charge", body)
			CapitalBrains.of(main.world).refresh(cap)


func _designated_marker() -> Targetable:
	if designated_id == 0 or not is_instance_id_valid(designated_id):
		return null
	var marker := instance_from_id(designated_id) as Targetable
	return marker if marker != null and marker.is_inside_tree() and marker.get_parent() is RigidBody3D else null


func _wing_index(cap: CapitalShip, wing: String) -> int:
	if wing.is_valid_int():
		var k: int = wing.to_int()
		return k if k >= 0 and k < cap.hangar.wing_count() else -1
	for k: int in cap.hangar.wing_count():
		if HangarRules.callsign(cap.faction, k).to_lower() == wing:
			return k
	return -1


# A new order ends the last: no attack, no escort, its brain steers.
func _clear_orders(cap: CapitalShip) -> void:
	_attacking.erase(cap)
	_escorting.erase(cap)
	if cap.has_meta(&"capital_charge"):
		cap.remove_meta(&"capital_charge")
		CapitalBrains.of(main.world).refresh(cap)
	_set_orders(cap, 0, 0, false)
	cap.release_helm()


func _set_orders(cap: CapitalShip, target: int, part: int, out: bool) -> void:
	var core: Object = _core()
	if core != null:
		core.capital_set_orders(cap.get_instance_id(), target, part, out)


func _on_target_down(_info: HitInfo, cap: CapitalShip, body: Node) -> void:
	if is_instance_valid(cap) and _attacking.get(cap) == body:
		_attacking.erase(cap)
		_set_orders(cap, 0, 0, false)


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
	var target: Node = instance_from_id(int(raw[12])) as Node if int(raw[12]) > 0 and is_instance_id_valid(int(raw[12])) else null
	var named: String = BeamConsole.name_of(target) if target != null else "none"
	return "attack %s part %d%s" % [named, int(raw[13]), ", jump out" if bool(raw[14]) else ""]


# --- console -----------------------------------------------------------------------------------------------------


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"targeted": {"get": func() -> bool: return targeted(), "doc": "An allied capital that takes orders is the selected target: the comms menu shows its orders"},
		&"capital": {"get": func() -> String: return title() if targeted() else "none", "doc": "The capital the orders would go to"},
		&"designated": {"get": func() -> String: return designation_label() if not designation_label().is_empty() else "none",
				"doc": "What 'attack my target' names: the last target selected before the capital, and its subsystem kind"},
		&"brain_orders": {"get": _brain_orders, "doc": "The selected capital's orders as its native brain holds them"},
		&"given": {"get": func() -> int: return given, "doc": "Capital orders carried out"},
		&"last_line": {"get": func() -> String: return last_line if not last_line.is_empty() else "none", "doc": "The captain's last answer"},
		&"rule": {"get": func() -> String: return str(rule.per_faction) if not rule.per_faction.is_empty() else "by relation",
				"doc": "The scenario's word on which factions' capitals take orders (Q100; the mission's comes first)"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"capcmd",
			"Orders for the selected allied capital (M10-T77), as the comms menu gives them: attack, launch <wing number|callsign|all>, "
			+ "recall, escort, hold, jump, sitrep; allow <faction> <on|off> sets whether that faction's capitals take orders (Q100)",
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
