class_name LaunchDirector
extends Node
## Cobra-bay launches in the game (M7-T08, D76, AC7): the node side of `LaunchSequence`. Each tick it moves the launches on with
## the drum's angle, carries every fighter still on its rack or rail with the drum, slides the doors' leaves, hands each fighter
## over at its release point and, for the player, plays the launch camera's shots and holds the controls.
##
## - **Carried with the drum** (`LaunchCarry`): a fighter on its rack or rail rides the drum, out of the flight model, until its release.
## - **The player** is first in the wave: the controls stay held until the hand-off, and `LaunchCamera` films the launch. A or Start
##   (`Main`'s skip) jumps to the hand-off state; under the spine it waits for clear space.
##   After a played hand-off its engines light for `burn_s` (`step_player`, as the gate jump's autopilot), so it clears the arm
##   under thrust; a skip leaves the controls to the player at once.
##   Wingmen (the player's wing) take the other racks of the arm, in the wave order, and the second row behind them.
## - **Wing launches** (`launch wing <wing>`, `launch wing all`, `LaunchWings`): twelve AI Starfuries from the ally pool, launched in
##   two waves; a wing the player leads takes them as its wingmen, a wing the station commands flies as flights of three.
## - **The squadron launch** (`launch squadron`, `MissionApi.launch_squadron`; M8-T03, D81): a `SquadronLaunch` cinematic: the
##   squadron's flights launch, flip and form up filmed from outside, then the player launches alone with the exterior shots
##   (`LaunchFilms.exterior_cut`, also the relaunch after a repair, M8-T06); a skip lands in the end state.
##
## Console: provider and command `launch` (`LaunchConsole`).

## The player's fighter was handed over (its release, or a skip's).
signal player_released
## Every fighter of a launch is away and its doors are shut.
signal launch_finished(wing: String)
## A fighter of wing `wing` is held on its rack: a big ship or a wreck lies across its way out. Once a launch.
signal lane_blocked(wing: String)
## The squadron-launch cinematic ended: the player was handed over and the squadron let go on its slots.
signal squadron_finished

const NODE_NAME: StringName = &"LaunchDirector"
## After the drum is turned (`Station.SPIN_PRIORITY`, -50) and before the tier (-12) and the core's sync (-11).
const PRIORITY: int = -45
const PROVIDER: StringName = &"launch"
const WINGS: PackedStringArray = ["alpha", "beta", "delta", "zeta"]
## Starfuries in a full wing launch.
const WING_SIZE: int = 12
## What a wing launch's Starfuries fly once away.
const WING_PROFILE: String = "ally_starfury"
## How far a fighter under AI flies straight on from its release before it forms up, m, and how fast at least, m/s: a flight whose lead has
## nowhere to go would stop where it was let go, its wingmen circling among the drum's arms.
const WAY_OUT_M: float = 900.0
const WAY_OUT_MPS: float = 90.0

var services: GameServices = null
## The shots the launches are filmed with, and how a launch goes.
var films := LaunchFilms.new()
var profile: LaunchProfile:
	get: return films.profile
	set(value): films.profile = value
## The launches running: each `{seq: LaunchSequence, ships: Dictionary (id -> Combatant), player: String, wing: String}`.
var launches: Array[Dictionary] = []
## The player's last hand-off in the World: `id`, `bay`, `transform`, `velocity`, `angular`, `drum_angle` (the drum's angle it
## was given at), `skipped`.
var last_handoff: Dictionary = {}
## The scenario's start bay (`player.launch_bay`), relaunched on a respawn; empty for none.
var start_bay: String = ""

var _leaves: StationDoorLeaves = null
var _hall: StationLaunchHall = null
## The launching hall's light where the drum draws a hall (`StationLaunchHall.light`), or null.
var hall_light: LightEmitter:
	get: return _hall.light if _hall != null else null
var _prev_angle: float = NAN  # the drum's angle last tick: its body's pose before this tick's step
## The launch camera, the wing launches and the fighters carried with the drum.
var camera: LaunchCamera = null
var wings: LaunchWings = null
var _carried := LaunchCarry.new()
## The fighters parked on the player's arm in free flight, or null.
var rack_wing: LaunchRackWing = null
## When the player's launch cuts and the fill light of the shot playing (the camera's).
var sequencer: LaunchShotSequencer:
	get: return camera.sequencer if camera != null else null
var fill: LightEmitter:
	get: return camera.fill if camera != null else null
var _skip_asked: bool = false
var _burn_left_s: float = 0.0  # the player's engines after the hand-off
var _countdown := LaunchCountdown.new()
## The last squadron-launch cinematic run, or null.
var squadron: SquadronLaunch = null


func _init() -> void:
	name = NODE_NAME
	process_physics_priority = PRIORITY
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _ready() -> void:
	camera = LaunchCamera.new(services, station, func() -> LightRig: return LightRig.of(self),
			func() -> SquadronLaunch: return squadron)
	wings = LaunchWings.new(services)
	if services != null:
		services.player_respawned.connect(_on_player_respawned)
	LaunchConsole.register(self)


func _exit_tree() -> void:
	if _hall != null:
		_hall.put_out(LightRig.of(self))
	DebugConsole.registry.unregister_owner(self)
	camera.put_out()


func _process(_delta: float) -> void:
	camera.follow_lights()


## The station launches come from, or null.
func station() -> Station:
	if services == null or services.far_props == null:
		return null
	var s: Station = services.far_props.station
	return s if s != null and is_instance_valid(s) and s.hardpoints != null else null


## Puts the player on wing `wing`'s rack over door `door` with its wingmen on the arm's other racks, and starts the launch;
## `exterior` films it from outside the station (`LaunchFilms.exterior_cut`). Returns "" or why it cannot.
func launch_player(wing: String, door: int, with_wingmen: bool = true, exterior: bool = false) -> String:
	if services == null or not services.player_alive:
		return "no player to launch"
	if player_launch().size() > 0:
		return "the player is already launching"
	var ships: Array[Combatant] = [services.combatant]
	if with_wingmen:
		var own: Wing = services.wings.player_wing() if services.wings != null else null
		if own != null and own.leader == services.combatant:
			for member: Combatant in own.members():
				if _can_carry(member) and ships.size() < 12:
					ships.append(member)
	var seed_value: int = player_seed(wing, door)
	var why: String = _start(wing, door, ships, services.combatant.display_name, seed_value)
	if why.is_empty():
		films.launch_count += 1
		var outside: bool = exterior and films.exterior_cut != null
		_film(camera.filmed, films.exterior_cut if outside else films.cut, seed_value, ships.size())
		camera.filmed["exterior"] = outside
	return why


## What the player's next launch, from door `door` of wing `wing`, is seeded with.
func player_seed(wing: String, door: int) -> int:
	return films.seed_of(services.scenario_seed, [wing.to_lower(), door])


# Gives a launch about to be filmed its camera cut from `bag` and resets the cutting.
func _film(launch: Dictionary, bag: LaunchCut, seed_value: int, size: int) -> void:
	camera.film(launch, bag, seed_value, size)
	_skip_asked = false


## The squadron-launch cinematic (M8-T03, D81) from wing `wing`'s arm (empty: the player's wing, else alpha): `flights` flights
## of three (0: the data's), the player's own included, then the player alone from door `door` (0: the data's). Returns "" or
## why not.
func launch_squadron(wing: String = "", door: int = 0, flights: int = 0) -> String:
	var s: Station = station()
	var refused: String = SquadronLaunch.problem(films.squadron_settings, services, squadron, not player_launch().is_empty(), s)
	if not refused.is_empty():
		return refused
	var own: Wing = services.wings.player_wing() if services.wings != null else null
	if own != null and (own.leader != services.combatant):
		own = null
	if wing.is_empty():
		wing = own.name.to_lower() if own != null and WINGS.has(own.name.to_lower()) else "alpha"
	door = door if door > 0 else int(films.squadron_settings["player_door"])
	flights = clampi(flights if flights > 0 else int(films.squadron_settings["flights"]), 1, 4)
	var extra: Array[Combatant] = []
	if own != null:
		for member: Combatant in own.members():
			if _can_carry(member):
				extra.append(member)
	var count: int = mini(3 * (flights - 1), WING_SIZE - extra.size())
	if count <= 0 and extra.is_empty():
		return "a squadron of one flight with no wingmen: launch the player alone (launch <wing> <door>)"
	services.world.return_home()  # the player's launch is the last of it: the station's rail first (M7-T71)
	var why: String = launch_wing(wing, count, extra, true) if count > 0 \
			else _start(wing, 1, extra, "", hash([services.scenario_seed, wing, "squadron"]))
	if not why.is_empty():
		return why
	var launch: Dictionary = launches[-1]
	launch["squadron"] = true
	squadron = SquadronLaunch.new(self, wing, door, films.squadron_settings)
	squadron.begin(launch, s)
	var seed_value: int = films.seed_of(services.scenario_seed, [wing, "squadron"])
	_film(launch, films.squadron_cut, seed_value, (launch["ships"] as Dictionary).size())
	return ""


## A scenario's `launch_bay` start (`cobra_bay_<wing>_<door>`); "" or why not.
func launch_from_bay(bay_name: String, with_wingmen: bool = true) -> String:
	var s: Station = station()
	if s == null:
		return "no station in this scenario (anchor it on babylon5)"
	if not s.has_power():
		return "%s has no power" % Station.DISPLAY_NAME  # a hulk or a wreck launches nothing (M10-T65)
	var bay: Dictionary = s.hardpoints.bay(bay_name)
	if bay.is_empty():
		return "no launch bay '%s'" % bay_name
	return launch_player(str(bay["wing"]), int(bay["door_number"]), with_wingmen)


## Whether wing `wing` was launched in this run (it may be gone since).
func has_flown(wing: String) -> bool:
	return wings.has_flown(wing)


## Whether a launch of wing `wing` is running now.
func is_launching(wing: String) -> bool:
	for launch: Dictionary in launches:
		if launch["wing"] == wing.to_lower():
			return true
	return false


## How many of wing `wing`'s launched Starfuries still fly for it: in play, not shot down and not handed to someone else.
func wing_strength(wing: String) -> int:
	return wings.strength(wing)


## `count` AI Starfuries (a full wing of twelve by default) launch from wing `wing`'s arm in two waves; "" or why not. `extra`
## ships in play go first in the same launch, and `as_flights` keeps the player's wing as it is: the new ships fill only its empty
## slots and fly in flights from 2 on (the squadron launch). `names`: `LaunchWings.launch`'s.
func launch_wing(wing: String, count: int = WING_SIZE, extra: Array[Combatant] = [], as_flights: bool = false, names := PackedStringArray()) -> String:
	var s: Station = station()
	if s == null:
		return "no station in this scenario"
	if not s.has_power():
		return "%s has no power" % Station.DISPLAY_NAME  # a hulk or a wreck launches nothing (M10-T65)
	if not WINGS.has(wing.to_lower()):
		return "no wing '%s' (%s)" % [wing, ", ".join(WINGS)]
	for launch: Dictionary in launches:
		if launch["wing"] == wing.to_lower():
			return "wing %s is launching already" % wing
	return wings.launch(wing, count, extra, as_flights, s, _start, names)


## Launches ships already in play from wing `wing`'s arm, from door `door` on: fighters repaired in the main docking bay go
## out again this way (M8-T06). They keep their pilots and their wings. Returns "" or why not.
func launch_ships(wing: String, door: int, ships: Array[Combatant]) -> String:
	if ships.is_empty():
		return "no ship to launch"
	if not WINGS.has(wing.to_lower()):
		return "no wing '%s' (%s)" % [wing, ", ".join(WINGS)]
	for c: Combatant in ships:
		if not _can_carry(c):
			return "%s cannot be carried" % (c.display_name if c != null else "a ship")
	return _start(wing, door, ships, "", hash([services.scenario_seed, wing.to_lower(), "relaunch", SimClock.now()]))


## Launches every wing the station has (`launch wing all`). Returns `{lines, launched}`: one line per wing (how many launched,
## or why it did not) and how many wings went.
func launch_all_wings() -> Dictionary:
	var lines := PackedStringArray()
	var launched: int = 0
	for wing: String in WINGS:
		var why: String = launch_wing(wing)
		if why.is_empty():
			launched += 1
		lines.append("wing %s: %s" % [wing, why if not why.is_empty() else "%d launching" % last_launch_size(wing)])
	return {"lines": lines, "launched": launched}


## How many fighters the running launch of `wing` carries.
func last_launch_size(wing: String) -> int:
	for launch: Dictionary in launches:
		if launch["wing"] == wing.to_lower():
			return (launch["ships"] as Dictionary).size()
	return 0


# A scenario that starts in a bay starts there again after a respawn, without the wingmen (they flew on).
func _on_player_respawned() -> void:
	if not start_bay.is_empty():
		var why: String = launch_from_bay(start_bay, false)
		if not why.is_empty():
			push_warning("LaunchDirector: respawn in %s: %s" % [start_bay, why])


## The launch the player is in (not yet handed over), or empty.
func player_launch() -> Dictionary:
	for launch: Dictionary in launches:
		var id: String = launch["player"]
		if not id.is_empty() and (launch["seq"] as LaunchSequence).fighter(id)["phase"] != LaunchSequence.Phase.RELEASED:
			return launch
	return {}


## The player is on a rack or a rail: the controls are held (`Main.controls_locked`).
func locks_controls() -> bool:
	return not player_launch().is_empty() or (squadron != null and squadron.running())


## The launch flies the player's ship: on its rack or rail, waiting for the squadron ahead of it, or its engines burning clear.
func flies_player() -> bool:
	return locks_controls() or _burn_left_s > 0.0


## Seconds until the launch gives the player the controls, 0 when it does not have them (`LaunchCountdown`; ask every tick).
func control_in_s() -> float:
	return _burn_left_s if _burn_left_s > 0.0 else _countdown.left_s(self, _skip_asked)


## The player asked to skip the launch (A or Start during its shots, `launch skip`, a skipped mission step).
func skip() -> void:
	_burn_left_s = 0.0
	if squadron != null and squadron.stage == SquadronLaunch.Stage.WINGS:
		squadron.skip_asked = true
		return
	if player_launch().is_empty():
		return
	_skip_asked = true
	camera.shots_cut = true


## The player's flight command for this tick while its engines burn after the hand-off (`Main` flies it as the gate jump's
## autopilot), else null.
func step_player(delta: float) -> FlightCommand:
	if _burn_left_s <= 0.0 or profile == null or services == null or not services.player_alive:
		_burn_left_s = 0.0
		return null
	_burn_left_s -= delta
	if _burn_left_s <= 0.0:
		_burn_left_s = 0.0
		if not camera.review_holding:
			cut_shots()  # the thrusters cut: the controls are the pilot's at once (M8-T30)
		return null
	var burn := FlightCommand.new()
	burn.main_left = profile.burn_throttle
	burn.main_right = profile.burn_throttle
	return burn


## Where the camera looks while the launch flies the player (M10-T110, `AutopilotLook`): straight out ahead of the ship, a world
## point; null while it does not hold the ship.
func autopilot_look_point() -> Variant:
	if services == null or not is_instance_valid(services.ship) or not flies_player():
		return null
	return AutopilotLook.ahead_of(services.ship)


## Ends the launch's camera at once, the launch itself going on (the thrusters cutting, an abort): the shot on screen stops if it
## is one of this director's, and no more are played for this launch.
func cut_shots() -> void:
	camera.cut_shots()


## Pins shot `id` for the next launch that draws from its pool, and holds it to its end (`LaunchFilms.force`); "" or why not.
func force_variant(id: StringName) -> String:
	var why: String = films.force(id)
	if why.is_empty():
		camera.review_variant = id
	return why


## Every launch's state, one line each.
func describe() -> String:
	var lines := PackedStringArray()
	for launch: Dictionary in launches:
		var seq: LaunchSequence = launch["seq"]
		lines.append("wing %s, %.1f s, arm %.1f deg%s: %s" % [launch["wing"], seq.time_s, seq.arm_angle_now(),
				" (under the spine)" if seq.blocked_now() else "", seq.describe()])
	return " | ".join(lines) if not lines.is_empty() else "no launch"


## Whether the player's latest launch was filmed from outside the station (the exterior shots).
func filmed_exterior() -> bool:
	return bool(camera.filmed.get("exterior", false))


## The station's door leaves as the launches slide them; null until a launch has run.
func door_leaves() -> StationDoorLeaves:
	return _leaves


## The launch arms and hall lamps the drum draws (none on a station without them), or null before the first launch.
func launch_hall() -> StationLaunchHall:
	return _hall


func _physics_process(delta: float) -> void:
	var s: Station = station()
	if s == null:
		_prev_angle = NAN
		return
	var rate: float = s.spin.rate_rad_s if s.spinning else 0.0
	# The drum's body is still at last tick's angle until Jolt steps: carry the fighters from there.
	var angle: float = s.drum_angle - rate * delta if is_nan(_prev_angle) else _prev_angle
	_prev_angle = s.drum_angle
	var cinematic: bool = squadron != null and squadron.running()
	if cinematic:
		squadron.advance(delta)
		if squadron.skip_asked:
			squadron.skip_now(s)
	if launches.is_empty() and not cinematic:
		if _hall != null:
			_hall.put_out(LightRig.of(self))
		return
	if _leaves == null:
		_leaves = StationDoorLeaves.find(s.drum_piece, s.hardpoints)
		_hall = StationLaunchHall.find(s.drum_piece, s.hardpoints)
	for launch: Dictionary in launches.duplicate():
		_step(launch, s, delta, angle, rate)
	if squadron != null:
		squadron.place(s)


func _step(launch: Dictionary, s: Station, delta: float, angle: float, rate: float) -> void:
	var seq: LaunchSequence = launch["seq"]
	var player_id: String = launch["player"]
	if is_same(launch, camera.filmed) and _skip_asked and not player_id.is_empty():
		_skip_asked = false
		seq.drum_angle = angle
		seq.spin_rate_rad_s = rate
		seq.skip(player_id)
		if seq.fighter(player_id)["phase"] == LaunchSequence.Phase.RELEASED:
			_hand_over(launch, player_id, s, true)
	for e: Dictionary in seq.advance(delta, angle, rate):
		if e["kind"] == "release":
			_hand_over(launch, String(e["id"]), s, bool(seq.fighter(String(e["id"]))["skip"]))  # a skip held under the spine is still one
		LaunchSounds.play(services, launch, e, s)
	for f: Dictionary in seq.fighters:
		if f["phase"] != LaunchSequence.Phase.RELEASED:
			_carry(launch, String(f["id"]), s)
	if _leaves != null:
		for i: int in seq.bays.size():
			_leaves.set_open(String(seq.bays[i]["name"]), seq.door_share(i))
	if _hall != null:
		_hall.show(seq, s, LightRig.of(self))
	if is_same(launch, camera.filmed):
		camera.direct(launch, profile, get_physics_process_delta_time())
	if seq.finished():
		launches.erase(launch)
		launch_finished.emit(String(launch["wing"]))


## Ends a launch at once with its doors shut (the squadron cinematic's skip; its fighters are already placed elsewhere).
func end_launch(launch: Dictionary) -> void:
	launches.erase(launch)
	var seq: LaunchSequence = launch["seq"]
	if _leaves != null:
		for bay: Dictionary in seq.bays:
			_leaves.set_open(String(bay["name"]), 0.0)
	if _hall != null:
		_hall.rest(seq)
	launch_finished.emit(String(launch["wing"]))


## Holds a ship out of the flight model at the station-frame `state` this tick (a scripted cinematic flight, M8-T03), as the
## drum carries a fighter on its rack.
func hold(ship: Ship, state: Dictionary, s: Station) -> void:
	var first: bool = _carried.grip(ship)
	LaunchCarry.place(ship, _world_state(state, s))
	if first:
		ship.reset_physics_interpolation()


## Gives a held ship back to the flight model.
func let_go(ship: Ship) -> void:
	_carried.release(ship)


## Whether a ship is in play and alive.
func is_flying(c: Combatant) -> bool:
	return _alive(c)


# Puts a fighter where the drum carries it this tick.
func _carry(launch: Dictionary, id: String, s: Station) -> void:
	var c: Combatant = (launch["ships"] as Dictionary).get(id)
	if not _alive(c):
		if c != null and is_instance_valid(c) and c.ship != null and is_instance_valid(c.ship):
			_carried.release(c.ship)  # lost on the rack: it falls as any wreck does
		return
	var ship: Ship = c.ship
	var first: bool = _carried.grip(ship)
	LaunchCarry.place(ship, _world_state((launch["seq"] as LaunchSequence).state_of(id, s.drum_origin), s))
	if first:
		ship.reset_physics_interpolation()


# Lets a fighter go at its release point with the hand-off state.
func _hand_over(launch: Dictionary, id: String, s: Station, skipped: bool) -> void:
	var c: Combatant = (launch["ships"] as Dictionary).get(id)
	if not _alive(c):
		return
	var seq: LaunchSequence = launch["seq"]
	if bool(launch.get("squadron", false)) and squadron != null and squadron.running():
		squadron.take(id, seq.handoff_of(id, s.drum_origin), s)  # held on: it flies its way to its slot
		return
	var state: Dictionary = _world_state(seq.handoff_of(id, s.drum_origin), s)
	var ship: Ship = c.ship
	LaunchCarry.place(ship, state)
	_carried.release(ship)
	_send_clear(c)
	if id == launch["player"]:
		last_handoff = state.merged({"id": id, "bay": seq.bays[seq.fighter(id)["bay"]]["name"], "drum_angle": seq.drum_angle,
				"skipped": skipped})
		_burn_left_s = 0.0 if skipped else profile.burn_s
		var cinematic: bool = squadron != null and squadron.running()
		if cinematic:
			squadron.finish()
		player_released.emit()
		if cinematic:
			squadron_finished.emit()


# A fighter under AI with no route of its own flies on along its release path, which the launch keeps clear of the station.
func _send_clear(c: Combatant) -> void:
	var pilot: AiPilot = c.driver.brain as AiPilot if c.driver != null else null
	if services == null or c.is_player or pilot == null or pilot.context.route != null:
		return
	var velocity: Vector3 = c.ship.linear_velocity - _rest()
	var route := Route.new()
	route.name = "CLEAR OF THE STATION"
	route.pace = Route.PACE_NONE
	route.cruise_mps = maxf(velocity.length(), WAY_OUT_MPS)
	route.add(services.world.to_universe(c.ship.global_position + velocity.normalized() * WAY_OUT_M))
	BehaviourFollowPath.attach(pilot, route)


# The station frame's state in the World, the station's velocity against the World added.
func _world_state(state: Dictionary, s: Station) -> Dictionary:
	return LaunchCarry.world_state(state, s, _rest())


func _rest() -> Vector3:
	return services.world.anchored_velocity() if services != null else Vector3.ZERO


func _start(wing: String, door: int, ships: Array[Combatant], player_id: String, seed_value: int) -> String:
	var s: Station = station()
	if s == null:
		return "no station in this scenario (anchor it on babylon5)"
	if not s.has_power():
		return "%s has no power" % Station.DISPLAY_NAME  # a hulk or a wreck launches nothing (M10-T65)
	if profile == null:
		return "no launch profile (%s)" % LaunchProfile.DEFAULT_PATH
	for launch: Dictionary in launches:
		if launch["wing"] == wing.to_lower():
			return "wing %s is launching already" % wing
	if not player_id.is_empty():
		services.world.return_home()  # the player's launch: the station's rail first (M7-T71)
	var ids := PackedStringArray()
	var by_id: Dictionary = {}
	for c: Combatant in ships:
		ids.append(c.display_name)
		by_id[c.display_name] = c
	var rate: float = s.spin.rate_rad_s if s.spinning else 0.0
	var angle: float = s.drum_angle if is_nan(_prev_angle) else _prev_angle
	var seq := LaunchSequence.create(s.hardpoints, wing, ids, profile, door, angle, rate, seed_value,
			rack_wing.places(wing, door, ids, player_id) if rack_wing != null else PackedInt32Array())
	if not seq.valid:
		return seq.error
	var offset: float = seq.stored_pose_offset_deg(seq.bays[0])
	if offset > 1.0:
		push_warning("LaunchDirector: the station's rack pose is %.1f deg from the profile's stored pose; the profile's is used" % offset)
	var launch: Dictionary = {"seq": seq, "ships": by_id, "player": player_id, "wing": wing.to_lower()}
	launches.append(launch)
	seq.way_open = _way_is_open.bind(launch)
	if not player_id.is_empty():
		camera.filmed = launch
	# Launched from this station's bays, a fighter belongs here: it comes back to its docking bay for repair (M8-T06).
	for c: Combatant in ships:
		if not c.home_assigned:
			c.home = s.home_id
		var own: Wing = services.wings.player_wing() if c.is_player and services.wings != null else null
		if own != null and own.leader == c and own.home == &"":
			own.home = c.home
	for id: String in ids:
		_carry(launch, id, s)
	return ""


# Whether a fighter of `launch` let go from `bay` `lead_s` from now would meet no big ship and no wreck; its wing is told once.
func _way_is_open(bay: Dictionary, lead_s: float, launch: Dictionary) -> bool:
	var open: bool = LaunchCarry.is_way_out_open(launch["seq"], bay, lead_s, station(), _rest())
	if not open and not launch.has("blocked"):
		launch["blocked"] = true
		lane_blocked.emit(String(launch["wing"]))
	return open


func _can_carry(c: Combatant) -> bool:
	return _alive(c) and not c.ship.is_tier_parked() and not _carried.holds(c.ship)


func _alive(c: Combatant) -> bool:
	return LaunchCarry.is_alive(c, services)


# The player's last launch's camera cut (tests read it).
func _cut_text() -> String:
	return camera.cut_text()
