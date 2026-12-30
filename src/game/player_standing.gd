class_name PlayerStanding
extends CommsOrders
## How the factions stand to the player himself, apart from how they stand to his people: neutral, warned or hostile. In free flight, and
## in a mission that asks for it (`MissionApi.set_player_standing`), his hits on ships that are not his enemies bring radio
## warnings and then the ship's side and its friends against him (`StandingRule` counts); coming near a fight that is not his brings one
## call from each side (`StandingFights`). It lasts as long as the flight, through any change or loss of his ship.
## **His kin** are the people of the ship he flies. In a fight of theirs they tell him to join in or get clear, and his first hit on a
## warship or fighter of their enemy that he has selected makes him their **ally** (`join`): friendly to them until that fight is over,
## and their enemy hostile at once, with no warning. In all else he stays with his own people. Raiders chase him off, and the
## peoples of `NO_KIN` see through him. **Civilians under fire** in his hearing call for help (`StandingMaydays`).
## **Hostile** is a relation like any other, so everything that asks `Factions` follows: once somebody turns on him he flies for a side of
## his own (`SIDE`, `FactionTable.stand_apart`), which has his people's relations but for those who turned. With him go his wing and
## what his carrier holds (`PlayerSide`). When the Earth Alliance is among those who turned he is a **renegade**: his wing leaves him,
## and Babylon 5 fires on him, sends its fighters and lets him dock no more.
## **Whose hit it is:** each shot his trigger fires is noted as it leaves (`StandingShots`). A turret that fires by itself does not count.
## Console: provider and command `standing` (`StandingConsole`).

const SIDE: StringName = &"player_side"
## Peoples who take nobody in a ship of theirs for one of them.
const NO_KIN: Array[StringName] = [&"vorlons", &"shadows", &"drakh", &"exiles", Factions.NEUTRAL]
const CRAFT_CAPITAL: String = "capital"
const CRAFT_FIGHTER: String = "fighter"
const CRAFT_CIVILIAN: String = "civilian"
## How often it looks at the ships round the player, and at who flies with him, s.
const LOOK_S: float = 1.0
const MOST_WAITING: int = 2  # calls that may wait on the panel before another warning is left unsaid
const CALL_PREFIX: String = "standing_"  # what the ids of its lines on the shared radio begin with

## `faction` and its friends turned on him.
signal turned(faction: StringName)

## Whether his hits count at all: free flight. A mission says so for itself.
var on: bool = false
var rule: StandingRule = StandingRule.from_file()
var shots: StandingShots = StandingShots.new()
var fights: StandingFights = StandingFights.new()
var calls: StandingCalls = StandingCalls.new()
var maydays: StandingMaydays = StandingMaydays.new()
## The people he fights beside in a ship of theirs, "" for none; his own people are his friends anyway.
var ally: StringName = &""
## Hits of his that counted as part of an attack, and accidents, for the console.
var attacks: int = 0
var accidents: int = 0
## How far the weapons of his ship reach, m.
var reach_m: float = 0.0

var _scene: StandingScene = null
var _ship: Ship = null
var _rack: MissileRack = null
var _guns: CapitalGuns = null
var _look_in_s: float = 0.0
var _with_him: Dictionary[Object, bool] = {}  # Combatant or CapitalShip that flies for his side with him
var _done_with: Dictionary[int, bool] = {}  # ships of no side that have called him hostile
var _scrambled: bool = false
var _armed: bool = false
var struck_foe_s: float = -INF  # when he last hit an enemy, by his own trigger
var _struck_s: Dictionary[int, float] = {}  # ship -> when he last hit it


func _ready() -> void:
	name = "PlayerStanding"
	_scene = StandingScene.new(self)
	Factions.table().stand_together()
	_setup_comms()
	Damageable.watcher = _on_hit
	if services.ships != null:
		services.ships.renewed.connect(_on_renewed)
	StandingConsole.register(self)


func _exit_tree() -> void:
	super()
	if Damageable.watcher == _on_hit:
		Damageable.watcher = Callable()
		Damageable.watched_id = 0
		Factions.table().stand_together()


func _physics_process(delta: float) -> void:
	super(delta)
	_watch_ship()
	if not is_on():
		return
	_note_trigger()
	_look_in_s -= delta
	if _look_in_s <= 0.0:
		_look_in_s = LOOK_S
		_look()


## Whether his hits and his nearness count now.
func is_on() -> bool:
	if services.mission != null and services.mission.api != null:
		return services.mission.api.player_standing
	return on


# --- how they stand to him ---------------------------------------------------------------------------------------------


## "hostile", "warned", "friendly" or "neutral": how `faction` stands to him.
func standing_of(faction: StringName) -> StringName:
	var relation: Factions.Relation = Factions.relation(own_side(), faction)
	if relation == Factions.Relation.NEUTRAL or relation == Factions.Relation.FRIENDLY:
		if rule.has_warned(faction):
			return &"warned"
	return FactionTable.relation_name(relation)


## The side he flies for: his people's, or his own once somebody has turned on him.
func own_side() -> StringName:
	return services.player_faction


## The factions that turned on him in this flight.
func foes() -> Array[StringName]:
	return Factions.table().foes_apart() if own_side() == SIDE else ([] as Array[StringName])


func is_renegade() -> bool:
	return foes().has(Factions.EARTH_ALLIANCE)


## Whether Babylon 5 turned on him.
func station_hostile() -> bool:
	return babylon() != null and foes().has(babylon().targetable.faction)


## What the HUD's status line says of it, "" while nobody has turned on him.
func hud_line() -> String:
	if foes().is_empty():
		return ""
	var names := PackedStringArray()
	for faction: StringName in foes():
		if faction != Factions.EARTH_ALLIANCE:
			names.append(Factions.table().display_name(faction).to_upper())
	var parts := PackedStringArray()
	if is_renegade():
		parts.append("RENEGADE")
	if not names.is_empty():
		parts.append("HOSTILE: %s" % ", ".join(names))
	return "   ".join(parts)


## `faction` and every faction friendly to it treat him as hostile from now on; `by` is the ship he hit, null for none. "" or why not.
func turn(faction: StringName, by: Targetable = null) -> String:
	var table: FactionTable = Factions.table()
	if faction == Factions.NEUTRAL or not table.has(faction) or faction == SIDE:
		return "nobody of '%s' can turn on him" % faction
	if Factions.is_hostile(own_side(), faction):
		return "%s is hostile already" % faction
	var turning: Array[StringName] = [faction]
	for other: StringName in table.ids():
		if other != faction and other != Factions.NEUTRAL and table.relation(faction, other) == Factions.Relation.FRIENDLY \
				and not Factions.is_hostile(own_side(), other):
			turning.append(other)
	_stand_apart()
	for each: StringName in turning:
		table.turn_on(each)
	if turning.has(ally):
		_leave_ally()
	_answer(turning, by, faction)
	if turning.has(Factions.EARTH_ALLIANCE):
		_lose_wing()
	_let_loose(turning)
	_look()
	turned.emit(faction)
	return ""


## Everybody stands to him as at the start of the flight.
func clear() -> void:
	rule.forget()
	calls.forget()
	fights.forget()
	maydays.forget()
	_done_with.clear()
	_scrambled = false
	ally = &""
	if own_side() == SIDE:
		_stand_together()


## The people of the ship he flies, as far as they take him for one of theirs; "" for none. A ship with no weapon joins no fight.
func kin() -> StringName:
	if not is_instance_valid(services.ship) or not _armed:
		return &""
	var people := StringName(ShipCatalog.entry_text(services.player_type(), "faction"))
	return people if not NO_KIN.has(people) else &""


## Whether a hit on `marker`'s ship, which he has selected, is a blow in a fight of his kin.
func is_kins_enemy(marker: Targetable) -> bool:
	var people: StringName = kin()
	return not people.is_empty() and people != Factions.RAIDERS and marker.role == Targetable.Role.SHIP \
			and fights.is_going(people, marker.faction) and not Factions.is_hostile(own_side(), people)


## He fights beside his kin against `marker`'s side: their ally from now on, and that side his enemy.
func join(marker: Targetable) -> void:
	var people: StringName = kin()
	fights.join(people, marker.faction)
	if Factions.relation(own_side(), people) != Factions.Relation.FRIENDLY:
		_stand_apart()
		Factions.table().befriend(people)
		ally = people
	if not Factions.is_hostile(own_side(), marker.faction):
		turn(marker.faction, marker)


# From now on he flies for a side of his own.
func _stand_apart() -> void:
	if own_side() != SIDE:
		Factions.table().stand_apart(SIDE, services.player_faction)
		services.player_faction = SIDE
	_bring_over(services.combatant)


# He and who flies with him are with his people again.
func _stand_together() -> void:
	var people: StringName = Factions.people(SIDE)
	services.player_faction = people
	PlayerSide.give(services.combatant, people)
	for each: Object in _with_him.keys():
		if is_instance_valid(each):
			_give(each, people)
	_with_him.clear()
	if _panel != null:
		_panel.viewer_faction = people
	Factions.table().stand_together()


# The fight he joined is over, he flies another people's ship, or his ally has turned on him.
func _leave_ally() -> void:
	Factions.table().befriend(ally, false)
	ally = &""
	if foes().is_empty():
		_stand_together()


## `marker`'s ship thanks him: he came to its help.
func thank(marker: Targetable) -> void:
	_call("thanks", marker)


## Control's answer to a hostile who asks to dock.
func refuse_dock() -> void:
	_control_says("dock_refused", "Babylon 5", true)


## Puts his ship where he starts after a loss when Babylon 5 fires on him: out of its reach, the station ahead.
func place_away() -> void:
	var station: Station = babylon()
	if station == null:
		return
	var from: Vector3 = station.global_position
	var out: Vector3 = services.world.universe_to_local(services.spawn_position) - from
	out = out.normalized() if out.length() > 1.0 else station.global_basis.z
	var at: Vector3 = from + out * rule.number("exile_m")
	var up: Vector3 = Vector3.UP if absf(out.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	services.ship.reset_to(Transform3D(Basis.looking_at(-out, up), at))
	services.ship.linear_velocity = services.world.anchored_velocity()
	services.ship.reset_physics_interpolation()
	services.camera_rig.snap_chase()


# --- his hits ----------------------------------------------------------------------------------------------------------


# A hit by his ship landed on `hull`, `applied` points of it, by `cause`; `id` is the shot's (`HitInfo.shot`).
func _on_hit(hull: Damageable, applied: float, cause: StringName, id: int) -> void:
	var now_s: float = SimClock.now()
	var shot: StandingShots.Shot = shots.landed(cause, id, Engine.get_physics_frames(), now_s)
	if shot == null or not is_on():
		return
	var marker: Targetable = victim_of(hull)
	if marker == null:
		return
	var ship_id: int = marker.get_instance_id()
	_struck_s[ship_id] = now_s
	if Factions.is_hostile(own_side(), marker.faction):
		struck_foe_s = now_s
	if shot.target_id == ship_id and is_kins_enemy(marker):
		attacks += 1
		join(marker)
		return
	if not _minds(marker):
		return
	var verdict: StandingRule.Verdict = StandingRule.Verdict.NONE
	if shot.target_id == ship_id:
		attacks += 1
		verdict = rule.attack(marker.faction, ship_id, shot.bout, applied / _full_hull(marker, hull))
	else:
		var chances: int = int(rule.number("station_accidents" if marker.station else "accidents"))
		verdict = rule.accident(ship_id, shot.press, now_s, chances)
		if verdict != StandingRule.Verdict.NONE:
			accidents += 1
	match verdict:
		StandingRule.Verdict.WATCH_FIRE:
			_call("watch_fire", marker)
		StandingRule.Verdict.LAST_CHANCE:
			_call("last_chance", marker, true)
		StandingRule.Verdict.ATTACK_WARNING:
			_call("attack_warning", marker, true)
		StandingRule.Verdict.HOSTILE:
			if marker.faction == Factions.NEUTRAL:
				_done_with[ship_id] = true  # a ship of no side has no friends to call
				_call("hostile", marker, true)
			else:
				turn(marker.faction, marker)


## The marker of the ship `hull` is part of: its own, or the one that speaks for its body (a capital's rotor, the station's drum).
static func victim_of(hull: Damageable) -> Targetable:
	var body: Node3D = hull.body()
	if body == null:
		return null
	if body.has_meta(Targetable.SPEAKS_FOR):
		return body.get_meta(Targetable.SPEAKS_FOR) as Targetable
	return Targetable.of(body)


# Whether anybody aboard `marker`'s ship minds: not a buoy, a wreck, one of his own or one that fights him anyway.
func _minds(marker: Targetable) -> bool:
	var thing: bool = marker.kind in [Targetable.Kind.PROP, Targetable.Kind.STATIC, Targetable.Kind.MINE] and not marker.station
	if thing or marker.role == Targetable.Role.BEACON or _done_with.has(marker.get_instance_id()):
		return false
	var body: Node = marker.get_parent()
	if body == null or body == services.ship.flown_body() or (body is ShipBody and (body as ShipBody).hulk) \
			or (body is CapitalBody and (body as CapitalBody).is_hulk()):
		return false
	var own: StringName = own_side()
	return marker.faction != SIDE and not Factions.is_hostile(own, marker.faction) \
			and not Factions.is_hostile(own, marker.faction_seen_by(own))


static func _full_hull(marker: Targetable, hit: Damageable) -> float:
	var body := marker.get_parent() as Station
	if body != null and body.damage != null:
		return maxf(body.damage.hull_max, 1.0)
	var whole: Damageable = Damageable.of(marker.get_parent())
	return maxf((whole if whole != null else hit).hull.max_hp, 1.0)


# Listens to the guns of the ship he flies now.
func _watch_ship() -> void:
	var ship: Ship = services.ship
	if ship == _ship:
		return
	_ship = ship
	_rack = null
	if _guns != null and is_instance_valid(_guns) and _guns.trigger_shot.is_connected(_on_trigger_shot):
		_guns.trigger_shot.disconnect(_on_trigger_shot)
	_guns = null
	if ship == null:
		Damageable.watched_id = 0
		return
	Damageable.watched_id = ship.flown_body().get_instance_id()
	if own_side() == SIDE:
		_bring_over(services.combatant)
	reach_m = StandingScene.reach_of(ship)
	_armed = not (ship as FlownCapital).weapons.modes.is_empty() if ship is FlownCapital else not ship.get_muzzles().is_empty()
	if ship is FlownCapital:
		_guns = CapitalGuns.of(services.world)
		if _guns != null:
			_guns.trigger_shot.connect(_on_trigger_shot)
		return
	if not services.cannon.projectile_fired.is_connected(_on_bolt):
		services.cannon.projectile_fired.connect(_on_bolt)
	_rack = ship.get_node_or_null(NodePath(MissileRack.NODE_NAME)) as MissileRack
	if _rack != null and not _rack.launched.is_connected(_on_launched):
		_rack.launched.connect(_on_launched)


func _on_bolt(_muzzle: int, projectile: Projectile) -> void:
	if projectile != null and projectile.shooter_id == Damageable.watched_id:
		_note_shot(projectile.get_instance_id())


func _on_launched(_at: Vector3, _left: int) -> void:
	if _rack != null:
		_note_shot(_rack.latest_round)


func _on_trigger_shot(ship_id: int, bolt_id: int) -> void:
	if ship_id == Damageable.watched_id:
		_note_shot(bolt_id)


func _note_shot(id: int) -> void:
	_note_trigger()
	shots.left(id, _selected(), _bout(), SimClock.now())


# The trigger as it is this tick, and the beams it holds on.
func _note_trigger() -> void:
	if not is_instance_valid(_ship):
		return
	var seat := _ship as FlownCapital
	if seat == null:
		var command: CombatCommand = _ship.get_combat_command()
		shots.trigger(command != null and command.fire)
		return
	shots.trigger(seat.weapons.held)
	if seat.weapons.held and seat.weapons.mode in [FlownWeapons.Mode.BEAMS, FlownWeapons.Mode.MAIN_GUN]:
		shots.beam(_selected(), _bout(), SimClock.now())


func _selected() -> int:
	return _ship.targeting.selected_id()


# The number of the attack a shot fired now belongs to: one on the side of the ship selected.
func _bout() -> int:
	var marker: Targetable = _marker(_selected())
	return rule.fired_at(marker.faction, SimClock.now()) if marker != null else 0


static func _marker(id: int) -> Targetable:
	return instance_from_id(id) as Targetable if id != 0 and is_instance_id_valid(id) else null


# --- what follows ------------------------------------------------------------------------------------------------------


# Once a second: who flies with him, whose fight he has come into, and whether Babylon 5 sends its fighters.
func _look() -> void:
	if own_side() == SIDE:
		_keep_company()
		_send_patrols()
	if not services.player_alive or not is_instance_valid(services.ship):
		return
	for party: StandingFights.Party in fights.step(_scene.parties(), own_side(), rule.number("fight_range_m"), rule.number("fight_over_s"),
			SimClock.now(), kin()):
		_call(party.says, party.marker)
	if not ally.is_empty() and (kin() != ally or not fights.has_fight(ally)):
		_leave_ally()
	var caller: StandingMaydays.Civilian = maydays.step(_scene.in_hearing(_struck_s, 2.0 * LOOK_S), rule.number("mayday_gap_s"),
			rule.number("mayday_ship_gap_s"), SimClock.now())
	if caller != null and _call("under_fire", caller.marker):
		maydays.called(caller, SimClock.now())


func _bring_over(c: Combatant) -> void:
	PlayerSide.give(c, SIDE)
	if _panel != null:
		_panel.viewer_faction = SIDE


# Who flies with him flies for his side; whoever left goes back to its own.
func _keep_company() -> void:
	var now: Dictionary[Object, bool] = _scene.company()
	for each: Object in _with_him.keys():
		if not is_instance_valid(each):
			_with_him.erase(each)
		elif not now.has(each):
			_give(each, Factions.people(SIDE))
			_with_him.erase(each)
	for each: Object in now:
		_give(each, SIDE)
		_with_him[each] = true


static func _give(each: Object, side: StringName) -> void:
	if each is Combatant:
		PlayerSide.give(each as Combatant, side)
	elif each is CapitalShip and is_instance_valid(each) and (each as CapitalShip).faction != side:
		PlayerSide.give_capital(each as CapitalShip, side)


# A ship out of a pool is a new one: it does not fly with him, and has nothing against him.
func _on_renewed(marker: Targetable) -> void:
	_with_him.erase(_scene.flyer_of(marker))
	var id: int = marker.get_instance_id()
	_done_with.erase(id)
	_struck_s.erase(id)
	maydays.forget_ship(id)
	rule.forget_ship(id)


# His wing will not fight its own people: it says so and leaves him, and from then on it is among those who turned.
func _lose_wing() -> void:
	if services.wings == null:
		return
	var wing: Wing = services.wings.player_wing()
	if wing != null and wing.leader == services.combatant:
		for member: Combatant in wing.members():
			if WingDirector.is_in_play(member):
				_say_as("renegade", StandingCalls.WINGMAN, member.targetable, false)
				break
		services.wings.release_player(services.combatant)
	services.wings.forget_left_wing()


# Fleets of `sides` that were held in their places may fight, and Babylon 5 stops helping him if it is among them.
func _let_loose(sides: Array[StringName]) -> void:
	if services.fleets != null:
		for group: FleetGroup in services.fleets.groups:
			if group.held and sides.has(group.faction):
				group.held = false
				for cap: CapitalShip in group.live_capitals():
					cap.release_helm()
	var station: Station = babylon()
	if station == null or not sides.has(station.targetable.faction):
		return
	if services.docking != null:
		services.docking.cancel_player("hostile")
	if services.ship_docks != null:
		services.ship_docks.cancel_player("hostile")
	if services.station_commands != null and services.station_commands.support_on:
		services.station_commands.support_on = false
		station.grid.set_cover(null, 0.0)
	if station.grid != null:
		station.grid.set_free(SIDE, true)
		if station.grid.alert != null:
			station.grid.alert.poll(SimClock.now())


# Babylon 5's fighters launch against him once each time he comes within its alert's reach.
func _send_patrols() -> void:
	var station: Station = babylon()
	var near: bool = station_hostile() and services.player_alive and station.grid != null and station.grid.alert != null \
			and services.ship.global_position.distance_to(station.global_position) <= station.grid.alert.threat_radius_m
	if near and not _scrambled and services.traffic != null:
		services.traffic.scramble_for_raid()
	_scrambled = near


## Babylon 5, or null.
func babylon() -> Station:
	var here: Station = services.far_props.station if services.far_props != null else null
	return here if is_instance_valid(here) and here.targetable != null else null


# --- the radio ---------------------------------------------------------------------------------------------------------


# Who says that `turning` turned on him: the ship he hit, or another of its side.
func _answer(turning: Array[StringName], by: Targetable, faction: StringName) -> void:
	var case: String = "renegade" if turning.has(Factions.EARTH_ALLIANCE) else "hostile"
	var speaker: Targetable = by
	if speaker == null or not is_instance_valid(speaker) or not speaker.is_active():
		speaker = null
		for marker: Targetable in _scene.warships():
			if marker.faction == faction and (speaker == null or marker.global_position.distance_squared_to(services.ship.global_position)
					< speaker.global_position.distance_squared_to(services.ship.global_position)):
				speaker = marker
	if speaker != null:
		_call(case, speaker, true)
	else:
		_control_says(case, Factions.table().display_name(faction), true)


# `marker`'s ship calls him: Babylon 5 by its control, and control for a people that never speaks. Whether the call was given.
func _call(case: String, marker: Targetable, urgent: bool = false) -> bool:
	if marker.station or not calls.has_voice(String(marker.faction_seen_by(own_side())), case):
		return _control_says(case, "Babylon 5" if marker.station else marker.display_name, urgent)
	var craft: String = CRAFT_CIVILIAN if marker.role == Targetable.Role.CIVILIAN else \
			(CRAFT_CAPITAL if marker.kind == Targetable.Kind.CAPITAL else CRAFT_FIGHTER)
	return _say_as(case, craft, marker, urgent)


func _say_as(case: String, craft: String, marker: Targetable, urgent: bool) -> bool:
	var side: StringName = marker.faction_seen_by(own_side())
	var id := StandingScene.speaker_of(marker)
	_ensure_speaker(id, marker.display_name, marker.display_name.to_upper(), Factions.people(side))
	return _put(case, id, craft, String(side), marker.display_name, urgent, StandingScene.facts_of(marker))


# Control names every ship and people with a "the", but not Babylon 5.
func _control_says(case: String, ship: String, urgent: bool) -> bool:
	var named: String = ship if ship == "Babylon 5" or ship.begins_with("the ") else "the " + ship
	return _put(case, &"control", StandingCalls.CONTROL, "", named, urgent)


# An urgent call takes the place of the warnings said before it; a warning waits its turn, or is left unsaid when enough of them do.
func _put(case: String, speaker: StringName, craft: String, people: String, ship: String, urgent: bool, facts := PackedStringArray()) -> bool:
	var mine: int = queue.waiting_with(CALL_PREFIX)
	if urgent:
		queue.drop_waiting(CALL_PREFIX)
	elif mine >= MOST_WAITING:
		return false
	var mood: String = StandingCalls.mood_of(ship, services.scenario_seed) if craft == CRAFT_CIVILIAN else ""
	var text: String = calls.next(case, craft, people, {"you": his_name(), "ship": ship}, services.scenario_seed, mood, facts)
	if text.is_empty():
		return false
	given += 1
	var in_mission: bool = services.mission != null and services.mission.api != null
	var radio: DialogQueue = services.mission.api.dialog if in_mission else queue
	if not radio.started.is_connected(calls.on_line):
		radio.started.connect(calls.on_line)
	_say(StringName(CALL_PREFIX + case), speaker, text)
	if urgent and not in_mission:
		queue.hurry(CALL_PREFIX)
	return true


## What others call his ship: its class, without what the menu adds in brackets.
func his_name() -> String:
	return FreeFlightShips.display_name(services.player_type()).get_slice(" (", 0)
