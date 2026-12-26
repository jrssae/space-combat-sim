class_name LaunchSequence
extends RefCounted
## One wing's launch from its Cobra arm (M7-T08, D76, AC7; Q3 as corrected): up to twelve Starfuries, six on the racks over the
## arm's six doors (wave 1) and six in the second row (wave 2). Starfuries launch front first (maintainer): stored on the rack at
## 90 degrees to the launch, each one's door opens and the clamp turns it nose-out (`rotate_s`; about its arm's bearing where the
## layout gives one, `turn_pivot_m`), then it drops nose first down its rail and is let go past the release point with the drum's
## surface velocity plus the rail's speed along the drop direction. The ejection is quick (`drop_s`, under a second), and a wave's
## doors fire in turn along the arm a seeded 0.25 to 0.5 s apart (maintainer, after the show's launch). The second row moves onto
## the racks once they are free and drops `wave_gap_s` after the first wave's last release. On a track (a bay's `conveyor`, the
## reference station's) the second wave waits between the doors and the whole track moves it forward together, once the first wave
## has gone and its arms are back up (`track_share`). Pure: it lives in the drum's frame and is told the drum's angle each tick, so
## a rebase or the drum's turn moves nothing in it.
##
## Hold under the spine: a drop waits until the arm and the fighter's way out stay clear of the blocked sectors (`LaunchFit`).
##
## Steps and timings come from a `LaunchProfile`, so M8's squadron launch runs this for several wings in turn.

enum Phase { STAGED, MOVING, RACKED, ROTATING, HELD, DROPPING, RELEASED }
enum DoorState { CLOSED, OPENING, OPEN, CLOSING }

const PHASE_NAMES: PackedStringArray = ["staged", "moving", "racked", "rotating", "held", "dropping", "released"]
const DOOR_NAMES: PackedStringArray = ["closed", "opening", "open", "closing"]
const EPS_S: float = 1e-6
## How long a launch arm takes to swing back up after its fighter is let go (the second row reaches the rack in `row_move_s`).
const ARM_RETURN_S: float = 3.0
## How long a launch arm's grip takes to open once the drop begins.
const GRIP_OPEN_S: float = 0.08
## How far ahead a launch is forecast (`release_in_s`), and in what steps: the physics tick's, so the forecast is the launch itself.
const FORECAST_S: float = 180.0
const FORECAST_STEP_S: float = 1.0 / 60.0

var valid: bool = false
var error: String = ""
var wing: String = ""
var profile: LaunchProfile = null
## The wing's launch doors (`StationHardpoints.cobra_bays` entries), door 1 first.
var bays: Array[Dictionary] = []
## The arm's outward normal at drum angle 0, degrees (its `cobra_arm` angle).
var arm_angle_deg: float = 0.0
## Seconds since the launch began.
var time_s: float = 0.0
## The drum's turn and spin as last given to `advance`.
var drum_angle: float = 0.0
var spin_rate_rad_s: float = 0.0
## Each fighter: `id`, `bay` (index into `bays`), `wave` (1 or 2), `k` (its place in the wave's order), `phase`, `step_since`,
## `drop_start`, `released_at` (-1 until then), `held_s` (seconds spent holding), `skip`, `turn` (0 stored to 1 turned nose-out).
var fighters: Array[Dictionary] = []
## Each door (by bay index): `state`, `open` (0 shut to 1 open), `last_release` (-1 until one left).
var doors: Array[Dictionary] = []
## When the first wave's last fighter was let go (-1 until then).
var first_wave_done_s: float = -1.0
## Each wave's firing times from its start, by place in the wave (seeded gaps between `stagger_min_s` and `stagger_max_s`).
var slots: Array[PackedFloat64Array] = []
## The launch's seed: the gaps between the doors come from it.
var seed_value: int = 0

var _hardpoints: StationHardpoints = null
var _pivot := Vector3.ZERO  # what the fighter turns about from where it hangs, door frame (`cobra_arm`'s `turn_pivot_m`)


## A launch of `ids` from `wing_name`'s arm: the first six take the racks, starting at door `first_door`, then the doors aft of it
## along the arm, then those forward of it, and fire in that order; the next six wait in the second row behind the same doors. The
## gaps between the doors come from `p_seed`. Check `valid`.
static func create(hardpoints: StationHardpoints, wing_name: String, ids: PackedStringArray, p_profile: LaunchProfile,
		first_door: int = 1, p_drum_angle: float = 0.0, p_spin: float = 0.0, p_seed: int = 0) -> LaunchSequence:
	var made := LaunchSequence.new()
	made.seed_value = p_seed
	made.error = made._setup(hardpoints, wing_name, ids, p_profile, first_door)
	made.valid = made.error.is_empty()
	made.drum_angle = p_drum_angle
	made.spin_rate_rad_s = p_spin
	return made


## Moves the launch on by `delta` seconds with the drum at `p_drum_angle` (radians about +Z) turning at `p_spin` rad/s. Returns what
## happened, in order: each `{kind, id, bay}` with kind `door_opening`, `door_open`, `door_closing`, `door_closed`, `move`,
## `racked`, `rotate`, `turned`, `hold`, `drop`, `release`.
func advance(delta: float, p_drum_angle: float, p_spin: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not valid:
		return events
	time_s += delta
	drum_angle = p_drum_angle
	spin_rate_rad_s = p_spin
	_step_doors(delta, events)
	for f: Dictionary in fighters:
		_step_fighter(f, delta, events)
	if first_wave_done_s < 0.0 and _wave_released(1):
		first_wave_done_s = time_s
	return events


## Cuts the fighter `id`'s launch short (the player's skip): it is let go from its release point at once, with the hand-off
## state a played launch ends in, unless its arm is under the spine now; then it waits on its rack, door open, and goes the
## moment the arm is clear (never inside a blocked sector).
func skip(id: String) -> void:
	var f: Dictionary = fighter(id)
	if f.is_empty() or f["phase"] == Phase.RELEASED:
		return
	f["skip"] = true
	f["turn"] = 1.0
	var door: Dictionary = doors[f["bay"]]
	door["state"] = DoorState.OPEN
	door["open"] = 1.0
	if blocked_now():
		_enter(f, Phase.HELD)
	else:
		_release(f, [] as Array[Dictionary])


## The fighter called `id`, or empty.
func fighter(id: String) -> Dictionary:
	for f: Dictionary in fighters:
		if f["id"] == id:
			return f
	return {}


## Every fighter let go and every door shut again.
func finished() -> bool:
	for f: Dictionary in fighters:
		if f["phase"] != Phase.RELEASED:
			return false
	for d: Dictionary in doors:
		if d["state"] != DoorState.CLOSED:
			return false
	return true


## Seconds from now until the fighter `id` is let go, by this launch's own plan: a copy of it is run on, the drum turning as it does
## now, so a hold under the spine counts. 0 once it is gone; INF when it does not go within `FORECAST_S`.
func release_in_s(id: String) -> float:
	var f: Dictionary = fighter(id)
	return _run_on(func(ahead: LaunchSequence) -> bool: return ahead.fighter(id)["phase"] == Phase.RELEASED) if not f.is_empty() else INF


## Seconds from now until every fighter is gone and every door shut (`finished`), forecast the same way.
func finish_in_s() -> float:
	return _run_on(func(ahead: LaunchSequence) -> bool: return ahead.finished())


# How long a copy of this launch runs until `done` says so of it.
func _run_on(done: Callable) -> float:
	var ahead: LaunchSequence = _copy()
	var angle: float = drum_angle
	while valid and ahead.time_s - time_s < FORECAST_S:
		if done.call(ahead):
			return ahead.time_s - time_s
		angle += spin_rate_rad_s * FORECAST_STEP_S
		ahead.advance(FORECAST_STEP_S, angle, spin_rate_rad_s)
	return INF


func _copy() -> LaunchSequence:
	var made := LaunchSequence.new()
	for key: StringName in [&"valid", &"wing", &"profile", &"bays", &"arm_angle_deg", &"time_s", &"drum_angle", &"spin_rate_rad_s",
			&"first_wave_done_s", &"slots", &"seed_value", &"_hardpoints", &"_pivot"]:
		made.set(key, get(key))
	made.fighters = fighters.duplicate(true)
	made.doors = doors.duplicate(true)
	return made


## Whether the arm is in a blocked sector now.
func blocked_now() -> bool:
	return _hardpoints.launch_blocked(arm_angle_now())


## The arm's outward normal now, degrees about +Z from +X.
func arm_angle_now() -> float:
	return fposmod(arm_angle_deg + rad_to_deg(drum_angle), 360.0)


## The fighter's step for the launch camera: `door` (stored on its rack, its door opening), `rotate` (the clamp turning it, then
## waiting nose-out for its drop), `hold`, `drop`, `release`, or `&""` while it waits in the second row.
func step_of(id: String) -> StringName:
	var f: Dictionary = fighter(id)
	if f.is_empty():
		return &""
	match int(f["phase"]):
		Phase.RACKED:
			return &"door" if float(f["turn"]) < 1.0 else &"rotate"
		Phase.ROTATING:
			return &"rotate"
		Phase.HELD:
			return &"hold"
		Phase.DROPPING:
			return &"drop"
		Phase.RELEASED:
			return &"release"
	return &""


## Seconds the fighter has been in its step.
func step_time(id: String) -> float:
	var f: Dictionary = fighter(id)
	return time_s - float(f["step_since"]) if not f.is_empty() else 0.0


## How far a door's leaves have slid apart now: 0 shut to 1 fully back (eased).
func door_share(bay_index: int) -> float:
	return smoothstep(0.0, 1.0, float(doors[bay_index]["open"]))


## How far a bay's launch arm has turned now: 0 up (holding its fighter stored) to 1 down (nose out), eased as the fighter turns.
## It stays down through the drop and swings back up over `ARM_RETURN_S` after the release, before the second row reaches the rack.
## `wave` 1 or 2 is that wave's arm alone (on a track each fighter has its own carriage), 0 the door's.
func arm_share(bay_index: int, wave: int = 0) -> float:
	var share: float = 0.0
	for f: Dictionary in fighters:
		if int(f["bay"]) != bay_index or f["phase"] == Phase.STAGED or f["phase"] == Phase.MOVING or (wave != 0 and int(f["wave"]) != wave):
			continue
		if f["phase"] != Phase.RELEASED:
			return smoothstep(0.0, 1.0, float(f["turn"]))
		var back: float = clampf((time_s - float(f["released_at"])) / ARM_RETURN_S, 0.0, 1.0)
		share = maxf(share, 1.0 - smoothstep(0.0, 1.0, back))
	return share


## How far the grip holding a bay's `wave` fighter (1 or 2) by its cockpit has opened now: 0 holding to 1 open. It opens in
## `GRIP_OPEN_S` as the drop begins, so the fighter slides out nose first, and shuts as the arm swings back up.
func grip_share(bay_index: int, wave: int) -> float:
	for f: Dictionary in fighters:
		if int(f["bay"]) == bay_index and int(f["wave"]) == wave and f["phase"] == Phase.DROPPING:
			return smoothstep(0.0, 1.0, clampf((time_s - float(f["drop_start"])) / GRIP_OPEN_S, 0.0, 1.0))
		if int(f["bay"]) == bay_index and int(f["wave"]) == wave and f["phase"] == Phase.RELEASED:
			return arm_share(bay_index, wave)
	return 0.0


## How far the track has carried the second wave forward: 0 at rest to 1 over its doors (eased, as the fighters on it move). 0
## without a second wave.
func track_share() -> float:
	var share: float = 0.0
	for f: Dictionary in fighters:
		if int(f["wave"]) != 2:
			continue
		match int(f["phase"]):
			Phase.STAGED:
				pass
			Phase.MOVING:
				share = maxf(share, smoothstep(0.0, 1.0, clampf((time_s - float(f["step_since"])) / profile.row_move_s, 0.0, 1.0)))
			_:
				return 1.0
	return share


## The fighter's pose in the drum's frame: stored on its rack, turning in the clamp, on its way up, or nose first on its rail.
func local_pose(id: String) -> Transform3D:
	var f: Dictionary = fighter(id)
	var bay: Dictionary = bays[f["bay"]]
	return Transform3D(_local_basis(f, bay), _local_point(f, bay))


## The fighter's state in the station's frame with the drum's axis through `drum_pivot`: `transform`, `velocity` (against the
## station: the rail's speed plus the drum's turn) and `angular` (the drum's spin, plus the clamp's turn while it turns). A released
## fighter reads its hand-off state.
func state_of(id: String, drum_pivot: Vector3) -> Dictionary:
	var f: Dictionary = fighter(id)
	if f.is_empty():
		return {}
	var bay: Dictionary = bays[f["bay"]]
	return _state(_local_point(f, bay), _local_velocity(f, bay), _local_basis(f, bay), drum_pivot, _local_turn_rate(f, bay))


## The hand-off state of the fighter `id` with the drum as it is now: nose out at its release point, with the drum's surface
## velocity there plus the rail's speed along the drop direction, turning with the drum (see `state_of`).
func handoff_of(id: String, drum_pivot: Vector3) -> Dictionary:
	var f: Dictionary = fighter(id)
	if f.is_empty():
		return {}
	var bay: Dictionary = bays[f["bay"]]
	return _state(release_point(bay), (bay["release_direction"] as Vector3).normalized() * release_speed(bay), launch_basis(bay),
			drum_pivot)


## The rail's speed at the release point, m/s (from rest at a steady acceleration over `drop_s`).
func release_speed(bay: Dictionary) -> float:
	return 2.0 * LaunchFit.path_length(_rail(bay)) / profile.drop_s


## Where a nose-first fighter is let go: the station's release point, `release_extra_m` further out along the drop.
func release_point(bay: Dictionary) -> Vector3:
	return (bay["release"] as Vector3) + (bay["release_direction"] as Vector3).normalized() * profile.release_extra_m + _aside(bay)


## The stored attitude in the drum's frame (the profile's, in the bay's door frame).
func stored_basis(bay: Dictionary) -> Basis:
	return door_frame(bay).basis * profile.stored_basis()


## The launch attitude in the drum's frame: nose out through the door.
func launch_basis(bay: Dictionary) -> Basis:
	return door_frame(bay).basis * profile.launch_basis()


## How far the station's rack pose (its hardpoint `forward` and `up`) is from the profile's stored pose, degrees: 0 when they agree.
func stored_pose_offset_deg(bay: Dictionary) -> float:
	return rad_to_deg(rack_basis(bay).get_rotation_quaternion().angle_to(stored_basis(bay).get_rotation_quaternion()))


## How a fighter of bounds `fighter_aabb` fits the arm `cobra_arm` lays out, in metres to spare (`LaunchFit.clearances`).
static func clearances(fighter_aabb: AABB, arm: Dictionary, p_profile: LaunchProfile) -> Dictionary:
	return LaunchFit.clearances(fighter_aabb, arm, p_profile)


## Room across between a nose-first fighter and `bay`'s door leaves slid `share` of their way back, m (`LaunchFit.leaf_clearance`).
static func leaf_clearance(fighter_aabb: AABB, bay: Dictionary, share: float, p_profile: LaunchProfile) -> float:
	return LaunchFit.leaf_clearance(fighter_aabb, bay, share, p_profile)


## A racked fighter's attitude in the drum's frame as the station's hardpoints give it: its nose along `forward`, its top along `up`.
static func rack_basis(bay: Dictionary) -> Basis:
	var back: Vector3 = -(bay["forward"] as Vector3).normalized()
	var up: Vector3 = (bay["up"] as Vector3).normalized()
	return Basis(up.cross(back).normalized(), up, back).orthonormalized()


## A door's frame in the drum's frame: at its middle, x across the arm, y out of the drum (its normal), z aft. The launch camera's
## `bay` actor.
static func door_frame(bay: Dictionary) -> Transform3D:
	var x: Vector3 = (bay["across"] as Vector3).normalized()
	var y: Vector3 = (bay["normal"] as Vector3).normalized()
	return Transform3D(Basis(x, y, x.cross(y)).orthonormalized(), bay["door"])


## One line a fighter, for the console.
func describe() -> String:
	var parts := PackedStringArray()
	for f: Dictionary in fighters:
		parts.append("%s %s wave %d %s%s" % [f["id"], (bays[f["bay"]] as Dictionary)["name"], f["wave"], PHASE_NAMES[f["phase"]],
				" (held %.1f s)" % f["held_s"] if float(f["held_s"]) > 0.0 else ""])
	return "; ".join(parts)


# --- steps -----------------------------------------------------------------------------------------------------------


func _step_doors(delta: float, events: Array[Dictionary]) -> void:
	for i: int in doors.size():
		var d: Dictionary = doors[i]
		var name: String = (bays[i] as Dictionary)["name"]
		if _door_wanted(i) and (d["state"] == DoorState.CLOSED or d["state"] == DoorState.CLOSING):
			d["state"] = DoorState.OPENING
			events.append({"kind": "door_opening", "id": "", "bay": name})
		elif d["state"] == DoorState.OPEN and _door_done(i):
			d["state"] = DoorState.CLOSING
			events.append({"kind": "door_closing", "id": "", "bay": name})
		if d["state"] == DoorState.OPENING:
			d["open"] = minf(1.0, float(d["open"]) + (delta / profile.door_open_s if profile.door_open_s > 0.0 else 1.0))
			if float(d["open"]) >= 1.0 - EPS_S:
				d["open"] = 1.0
				d["state"] = DoorState.OPEN
				events.append({"kind": "door_open", "id": "", "bay": name})
		elif d["state"] == DoorState.CLOSING:
			d["open"] = maxf(0.0, float(d["open"]) - (delta / profile.door_close_s if profile.door_close_s > 0.0 else 1.0))
			if float(d["open"]) <= EPS_S:
				d["open"] = 0.0
				d["state"] = DoorState.CLOSED
				events.append({"kind": "door_closed", "id": "", "bay": name})


func _step_fighter(f: Dictionary, delta: float, events: Array[Dictionary]) -> void:
	var bay_name: String = (bays[f["bay"]] as Dictionary)["name"]
	match int(f["phase"]):
		Phase.STAGED:
			if _rack_free(f):
				_enter(f, Phase.MOVING)
				events.append({"kind": "move", "id": f["id"], "bay": bay_name})
		Phase.MOVING:
			if time_s - float(f["step_since"]) >= profile.row_move_s - EPS_S:
				_enter(f, Phase.RACKED)
				events.append({"kind": "racked", "id": f["id"], "bay": bay_name})
		Phase.DROPPING:
			if time_s - float(f["drop_start"]) >= profile.drop_s - EPS_S:
				_release(f, events)
		Phase.ROTATING:
			var turning: float = time_s - float(f["step_since"])
			f["turn"] = clampf(turning / profile.rotate_s, 0.0, 1.0) if profile.rotate_s > 0.0 else 1.0
			if float(f["turn"]) >= 1.0 - EPS_S:
				f["turn"] = 1.0
				f["phase"] = Phase.RACKED  # nose out, waiting for its drop: still the `rotate` step
				events.append({"kind": "turned", "id": f["id"], "bay": bay_name})
				_step_fighter(f, 0.0, events)
		Phase.RACKED, Phase.HELD:
			if f["phase"] == Phase.HELD:
				f["held_s"] = float(f["held_s"]) + delta
			if bool(f["skip"]):
				if not blocked_now() and _flight_clear(bays[f["bay"]], 0.0):
					_release(f, events)
				return
			if float(f["turn"]) < 1.0:
				if time_s >= _nominal_due(f) - profile.rotate_s - EPS_S:
					_enter(f, Phase.ROTATING)
					events.append({"kind": "rotate", "id": f["id"], "bay": bay_name})
					_step_fighter(f, delta, events)
				return
			if not _due(f) or (doors[f["bay"]] as Dictionary)["state"] != DoorState.OPEN:
				return
			if _clear_for_drop() and _flight_clear(bays[f["bay"]], profile.drop_s):
				f["drop_start"] = time_s
				_enter(f, Phase.DROPPING)
				events.append({"kind": "drop", "id": f["id"], "bay": bay_name})
			elif f["phase"] != Phase.HELD:
				_enter(f, Phase.HELD)
				events.append({"kind": "hold", "id": f["id"], "bay": bay_name})


func _enter(f: Dictionary, phase: Phase) -> void:
	f["phase"] = phase
	f["step_since"] = time_s


func _release(f: Dictionary, events: Array[Dictionary]) -> void:
	if float(f["drop_start"]) < 0.0:
		f["drop_start"] = time_s  # a skip: it counts as started for the wave's order
	f["released_at"] = time_s
	_enter(f, Phase.RELEASED)
	(doors[f["bay"]] as Dictionary)["last_release"] = time_s
	events.append({"kind": "release", "id": f["id"], "bay": (bays[f["bay"]] as Dictionary)["name"]})


# When a fighter's drop is due by the clock alone: its door open and its turn done for the first wave, `wave_gap_s` after the
# first wave's last release for the second (INF until then).
func _nominal_due(f: Dictionary) -> float:
	var k: int = f["k"]
	if int(f["wave"]) == 1:
		return slots[0][k] + profile.lead_s()
	if first_wave_done_s < 0.0:
		return INF
	return first_wave_done_s + profile.wave_gap_s + slots[1][k]


# The drop is due: its time has come, and no other fighter of its wave started its drop less than `stagger_min_s` ago (so held fighters
# that come clear together still ripple out in order).
func _due(f: Dictionary) -> bool:
	if time_s < _nominal_due(f) - EPS_S:
		return false
	for other: Dictionary in fighters:
		if other != f and int(other["wave"]) == int(f["wave"]) and float(other["drop_start"]) >= 0.0 \
				and time_s < float(other["drop_start"]) + profile.stagger_min_s - EPS_S:
			return false
	return true


# The arm stays clear of every blocked sector from now to the end of a drop started now.
func _clear_for_drop() -> bool:
	return LaunchFit.clear_for_drop(_hardpoints, arm_angle_now(), spin_rate_rad_s, profile.drop_s)


# The fighter's first seconds of flight after a release `lead_s` from now stay out of every blocked sector.
func _flight_clear(bay: Dictionary, lead_s: float) -> bool:
	return LaunchFit.flight_clear(_hardpoints, drum_angle, spin_rate_rad_s, lead_s, release_point(bay),
			(bay["release_direction"] as Vector3).normalized() * release_speed(bay))


# A door opens for its first-wave fighter's turn, and stays open while any fighter of its own is still to go.
func _door_wanted(bay_index: int) -> bool:
	for f: Dictionary in fighters:
		if int(f["bay"]) != bay_index or f["phase"] == Phase.RELEASED:
			continue
		if int(f["wave"]) == 1 and time_s > slots[0][int(f["k"])] + EPS_S:
			return true
		if int(f["wave"]) == 2 and first_wave_done_s >= 0.0:
			return true
	return false


func _door_done(bay_index: int) -> bool:
	var d: Dictionary = doors[bay_index]
	for f: Dictionary in fighters:
		if int(f["bay"]) == bay_index and f["phase"] != Phase.RELEASED:
			return false
	return float(d["last_release"]) >= 0.0 and time_s - float(d["last_release"]) > profile.door_close_after_s + EPS_S


# The second row's fighter may move up once the rack in front of it is empty; on a track, once the whole first wave has gone and
# its arms are back up, since the track moves every carriage at once.
func _rack_free(f: Dictionary) -> bool:
	if bool((bays[f["bay"]] as Dictionary).get("conveyor", false)):
		return first_wave_done_s >= 0.0 and time_s >= first_wave_done_s + ARM_RETURN_S - EPS_S
	for other: Dictionary in fighters:
		if other != f and int(other["bay"]) == int(f["bay"]) and int(other["wave"]) == 1 and other["phase"] != Phase.RELEASED:
			return false
	return true


func _wave_released(wave: int) -> bool:
	var any: bool = false
	for f: Dictionary in fighters:
		if int(f["wave"]) == wave:
			any = true
			if f["phase"] != Phase.RELEASED:
				return false
	return any


# --- poses -------------------------------------------------------------------------------------------------------------


func _local_point(f: Dictionary, bay: Dictionary) -> Vector3:
	match int(f["phase"]):
		Phase.STAGED:
			return bay["staging"]
		Phase.MOVING:
			var u: float = clampf((time_s - float(f["step_since"])) / profile.row_move_s, 0.0, 1.0)
			var path: Array[Vector3] = bay["staging_path"]
			return LaunchFit.along(path, smoothstep(0.0, 1.0, u) * LaunchFit.path_length(path))
		Phase.DROPPING:
			var u: float = clampf((time_s - float(f["drop_start"])) / profile.drop_s, 0.0, 1.0)
			var rail: Array[Vector3] = _rail(bay)
			return LaunchFit.along(rail, u * u * LaunchFit.path_length(rail))
		Phase.RELEASED:
			return release_point(bay)
	return (bay["rail_start"] as Vector3) + _shift(f, bay)


# Against the drum: along the second row's path or down the rail.
func _local_velocity(f: Dictionary, bay: Dictionary) -> Vector3:
	match int(f["phase"]):
		Phase.MOVING:
			var u: float = clampf((time_s - float(f["step_since"])) / profile.row_move_s, 0.0, 1.0)
			var path: Array[Vector3] = bay["staging_path"]
			var length: float = LaunchFit.path_length(path)
			return LaunchFit.tangent(path, smoothstep(0.0, 1.0, u) * length) * (length * 6.0 * u * (1.0 - u) / profile.row_move_s)
		Phase.DROPPING:
			var u: float = clampf((time_s - float(f["drop_start"])) / profile.drop_s, 0.0, 1.0)
			var rail: Array[Vector3] = _rail(bay)
			var length: float = LaunchFit.path_length(rail)
			return LaunchFit.tangent(rail, u * u * length) * (2.0 * length * u / profile.drop_s)
		Phase.RELEASED:
			return (bay["release_direction"] as Vector3).normalized() * release_speed(bay)
		Phase.ROTATING:
			return _local_turn_rate(f, bay).cross(_shift(f, bay) - door_frame(bay).basis * _pivot)
	return Vector3.ZERO


# Stored, turning in the clamp (eased), or nose out.
func _local_basis(f: Dictionary, bay: Dictionary) -> Basis:
	var turned: float = smoothstep(0.0, 1.0, float(f["turn"]))
	var q: Quaternion = profile.stored_basis().get_rotation_quaternion().slerp(profile.launch_basis().get_rotation_quaternion(), turned)
	return door_frame(bay).basis * Basis(q)


# The clamp's turn rate against the drum while it turns (rad/s, drum frame).
func _local_turn_rate(f: Dictionary, bay: Dictionary) -> Vector3:
	if f["phase"] != Phase.ROTATING or profile.rotate_s <= 0.0:
		return Vector3.ZERO
	var u: float = clampf((time_s - float(f["step_since"])) / profile.rotate_s, 0.0, 1.0)
	return door_frame(bay).basis * LaunchFit.turn_rate(profile.stored_basis(), profile.launch_basis(), u, profile.rotate_s)


func _state(point: Vector3, rail_velocity: Vector3, basis: Basis, drum_pivot: Vector3, turn_rate: Vector3 = Vector3.ZERO) -> Dictionary:
	var turn := Basis(Vector3.BACK, drum_angle)
	var omega := Vector3(0.0, 0.0, spin_rate_rad_s)
	var arm: Vector3 = turn * point
	return {"transform": Transform3D(turn * basis, drum_pivot + arm), "velocity": turn * rail_velocity + omega.cross(arm),
			"angular": omega + turn * turn_rate}


# Down the rail from where the turn left the fighter: beside the station's rail by the turn's sideways part (`_aside`), and shorter
# by its part along the rail.
func _rail(bay: Dictionary) -> Array[Vector3]:
	return [(bay["rail_start"] as Vector3) + _shift({"turn": 1.0}, bay), (bay["rail_end"] as Vector3) + _aside(bay),
			release_point(bay)] as Array[Vector3]


func _aside(bay: Dictionary) -> Vector3:
	var shift: Vector3 = _shift({"turn": 1.0}, bay)
	return shift - shift.project((bay["rail_end"] as Vector3) - (bay["rail_start"] as Vector3))


# How far the fighter's middle has moved from where it hangs as it turns about its arm's bearing (`_pivot`), drum frame.
func _shift(f: Dictionary, bay: Dictionary) -> Vector3:
	return LaunchFit.turn_shift(door_frame(bay).basis * _pivot, stored_basis(bay), _local_basis(f, bay))


# --- setup -------------------------------------------------------------------------------------------------------------


func _setup(hardpoints: StationHardpoints, wing_name: String, ids: PackedStringArray, p_profile: LaunchProfile,
		first_door: int) -> String:
	if hardpoints == null or not hardpoints.valid:
		return "the station's hardpoints are not loaded"
	if p_profile == null:
		return "no launch profile"
	_hardpoints = hardpoints
	profile = p_profile
	wing = wing_name.to_lower()
	bays = hardpoints.bays_of(wing)
	bays.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["door_number"]) < int(b["door_number"]))
	if bays.is_empty():
		return "no Cobra arm flies wing '%s'" % wing_name
	for bay: Dictionary in bays:
		for key: String in ["rail_start", "rail_end", "release", "release_direction", "forward", "up", "staging", "door",
				"across", "normal"]:
			if not bay.get(key) is Vector3:
				return "%s has no %s" % [bay["name"], key]
		if not bay.get("staging_path") is Array or (bay["staging_path"] as Array).size() < 2:
			return "%s has no staging_path" % bay["name"]
	var arm: Dictionary = {}
	for a: Variant in hardpoints.cobra_arm.get("arms", []):
		if a is Dictionary and str((a as Dictionary).get("wing", "")) == wing:
			arm = a
	if arm.is_empty():
		return "the cobra_arm layout has no arm for wing '%s'" % wing_name
	arm_angle_deg = float(arm.get("angle_deg", 0.0))
	var pivot: Array = hardpoints.cobra_arm.get("turn_pivot_m", [0.0, 0.0])
	_pivot = Vector3(0.0, float(pivot[0]), float(pivot[1]))
	var per_wave: int = bays.size()
	if first_door < 1 or first_door > per_wave:
		return "wing %s has doors 1 to %d, not %d" % [wing_name, per_wave, first_door]
	if ids.is_empty() or ids.size() > 2 * per_wave:
		return "a wing launches 1 to %d fighters, not %d" % [2 * per_wave, ids.size()]
	for i: int in per_wave:
		doors.append({"state": DoorState.CLOSED, "open": 0.0, "last_release": -1.0})
	# The named door first, then the doors aft of it along the arm, then those forward of it, nearest first: a ripple along the row.
	var order: Array[int] = []
	for d: int in range(first_door - 1, per_wave):
		order.append(d)
	for d: int in range(first_door - 2, -1, -1):
		order.append(d)
	for wave: int in 2:
		var times := PackedFloat64Array([0.0])
		for k: int in range(1, per_wave):
			var gap: float = lerpf(profile.stagger_min_s, profile.stagger_max_s, LaunchCut.unit(seed_value, "stagger %d" % wave, k))
			times.append(times[k - 1] + gap)
		slots.append(times)
	for i: int in ids.size():
		var wave: int = 1 if i < per_wave else 2
		var k: int = i % per_wave
		fighters.append({"id": ids[i], "bay": order[k], "wave": wave, "k": k,
				"phase": Phase.RACKED if wave == 1 else Phase.STAGED, "step_since": 0.0, "drop_start": -1.0, "released_at": -1.0,
				"held_s": 0.0, "skip": false, "turn": 0.0})
	return ""
