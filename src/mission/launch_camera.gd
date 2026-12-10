class_name LaunchCamera
extends RefCounted
## The launch camera of `LaunchDirector`: the shots of the player's launch, their fill light and the key light on the fighter
## they follow. Driven from the director's own physics and process callbacks, so it keeps the director's place in the tick.
##
## Each launch gets its own camera cut, one variant per phase from the profile's pools (`LaunchCut`, seeded by the scenario's
## seed, the bay and the run's launch count, or the director's `cut_seed` when pinned), each played as the fighter has been long
## enough in its step. Between the cut's phases another shot of the pool fills in, so the cockpit never shows between shots.

var services: GameServices = null
## The squadron-launch cinematic running (its formation anchor is an actor), or null: the director's, read through.
var squadron: SquadronLaunch:
	get: return _squadron.call() if _squadron.is_valid() else null
## The player's latest launch: its shots, its skip.
var filmed: Dictionary = {}
## When the player's launch cuts: the least hold, and a row shot held over several ejections (`LaunchShotSequencer`).
var sequencer: LaunchShotSequencer = null
## The player skipped, or a review shot holds: no more of the cut's shots this launch.
var shots_cut: bool = false
## The fill light of the shot playing (a profile's `fill`), lit through the scene's `LightRig` only while its shot is on screen.
var fill: LightEmitter = null
## A variant pinned for the review sheets (`launch force`): the next launch plays it in its phase and holds it to its end.
var review_variant: StringName = &""
var review_holding: bool = false

var _station: Callable  # the station launches come from, or null
var _light_rig: Callable  # the scene's light rig, or null
var _squadron: Callable  # the director's squadron launch, or null
var _step_starts: Dictionary = {}  # each step the player's fighter has been in -> when it began (launch time)
var _fill_shot: CinematicShot = null
var _fill_spec: Dictionary = {}
var _fill_id: String = ""
## The shot this camera put on screen last (null none): `cut_shots` stops only its own.
var _playing: CinematicShot = null
## The `bay_fixed` actor: the followed fighter's door in the station's frame as the shot began, so a camera stays put in space
## while the drum turns on.
var _fixed_bay: Transform3D = Transform3D.IDENTITY
## The shot on screen ends early once its fighter reaches this step (a variant's `until`), and that fighter.
var _playing_until: StringName = &""
var _playing_subject: String = ""
## The shared key light on the subject of the launch shot playing (the show kept a hard key light on its fighters).
var _key_light: CinematicKeyLight = CinematicKeyLight.new()


func _init(p_services: GameServices, station: Callable, light_rig: Callable, squadron_now: Callable) -> void:
	services = p_services
	_station = station
	_light_rig = light_rig
	_squadron = squadron_now


## Gives a launch about to be filmed its camera cut from `bag` and resets the cutting.
func film(launch: Dictionary, bag: LaunchCut, seed_value: int, size: int) -> void:
	filmed = launch
	launch["cut"] = bag.pick(seed_value, mini(size, (launch["seq"] as LaunchSequence).bays.size()))
	launch["pool"] = bag.profile
	launch["used"] = {}
	launch["cut_seed"] = seed_value
	_step_starts.clear()
	sequencer = LaunchShotSequencer.new(bag.profile)
	shots_cut = false


## The fill follows its actor as drawn, and goes out with its shot; the key light follows the shot's fighter.
func follow_lights() -> void:
	_light_subject()
	if fill == null:
		return
	if services == null or services.camera_rig == null or services.camera_rig.playing_shot() != _fill_shot:
		_drop_fill()
		return
	var pose: Variant = _actor_pose_of(String(_fill_spec["actor"]), _fill_id)
	if pose != null:
		fill.position = (pose as Transform3D) * (_fill_spec["offset"] as Vector3)


## Puts out the fill and the key light (the director leaves the tree).
func put_out() -> void:
	_drop_fill()
	_key_light.detach()


## Ends the launch's camera at once, the launch itself going on: the shot on screen stops if it is one of this camera's, and no
## more are played for this launch.
func cut_shots() -> void:
	shots_cut = true
	review_holding = false
	_drop_fill()
	if services != null and services.camera_rig != null and _playing != null and services.camera_rig.playing_shot() == _playing:
		services.camera_rig.stop_shot()
	_playing = null


## Plays each shot of the cut once the fighter it follows has been long enough in its step (the player in its own launch).
## `physics_delta` is the tick's length; `profile` gives the least hold.
func direct(launch: Dictionary, profile: LaunchProfile, physics_delta: float) -> void:
	var seq: LaunchSequence = launch["seq"]
	var shots: Array[Dictionary] = launch.get("cut", [] as Array[Dictionary])
	for follows: String in LaunchProfile.FOLLOWS:
		var id: String = follow_id(launch, follows)
		var step: StringName = seq.step_of(id) if not id.is_empty() else &""
		if not step.is_empty() and not _step_starts.has("%s|%s" % [id, step]):
			_step_starts["%s|%s" % [id, step]] = seq.time_s - seq.step_time(id)
	if review_holding:
		if services != null and services.camera_rig != null and services.camera_rig.playing_shot() == _playing:
			if not _until_reached(launch, profile):
				return  # a review shot plays to its end, whatever launch comes next
			services.camera_rig.stop_shot()  # its own end: the ship has left the hall
		review_holding = false
	if shots_cut or services == null or services.camera_rig == null or sequencer == null:
		return
	var due := PackedInt32Array()
	for i: int in shots.size():
		var entry: Dictionary = shots[i]
		var key: String = "%s|%s" % [follow_id(launch, String(entry.get("follows", "lead"))), entry["step"]]
		if _step_starts.has(key) and seq.time_s - float(_step_starts[key]) >= float(entry["at_s"]) - LaunchSequence.EPS_S:
			due.append(i)
	var play: int = sequencer.next(seq.time_s, due, shots, released_count(seq), wave_left(seq))
	if play >= 0:
		var subject: String = follow_id(launch, String(shots[play].get("follows", "lead")))
		var take: Dictionary = shots[play]
		if review_variant == &"" or take["variant"] != review_variant:
			take = _on_a_new_angle(launch, take, subject)
			sequencer.log[sequencer.log.size() - 1]["variant"] = take["variant"]
		_play(take["shot"], subject, take.get("until", &""))
		_light_fill(take, subject)
		if review_variant != &"" and take["variant"] == review_variant:
			review_variant = &""
			review_holding = true
			shots_cut = true  # held to its end for the review sheet
		(launch["used"] as Dictionary)[take["variant"]] = seq.time_s
	elif _shot_ending(launch, profile, physics_delta):
		_fill(launch)


## Plays `variant` of a pool's `phase` on the player's launch now, held to its end, the cut's own shots standing aside.
func preview(variant: Dictionary, phase: Dictionary) -> void:
	shots_cut = true
	review_holding = true
	var subject: String = follow_id(filmed, String(phase.get("follows", "lead")))
	_play(variant["shot"], subject, variant.get("until", &""))
	_light_fill(variant, subject)


## The player's last launch's camera cut: its seed and each phase's shot variant.
func cut_text() -> String:
	if filmed.is_empty() or not filmed.has("cut"):
		return "none"
	var parts := PackedStringArray()
	for entry: Dictionary in filmed["cut"] as Array[Dictionary]:
		parts.append("%s %s" % [entry["phase"], entry["variant"]])
	return "seed %d: %s" % [int(filmed["cut_seed"]), ", ".join(parts)]


# The camera's shot ends this tick (its last key, or its `until`), or nothing is on screen: the next shot must go on now, so the
# cockpit never shows between.
func _shot_ending(launch: Dictionary, profile: LaunchProfile, physics_delta: float) -> bool:
	var rig: CameraRig = services.camera_rig
	if not rig.is_playing_shot():
		return true
	if rig.playing_shot() != _playing:
		return false
	return rig.shot_time_s() + physics_delta >= _playing.duration_s - 1e-6 or _until_reached(launch, profile)


# The shot on screen has had its least hold and its fighter has reached the variant's `until` step.
func _until_reached(launch: Dictionary, profile: LaunchProfile) -> bool:
	if _playing_until == &"" or services.camera_rig.shot_time_s() < profile.min_shot_s - LaunchSequence.EPS_S:
		return false
	var seq: LaunchSequence = launch["seq"]
	var step: int = LaunchProfile.STEPS.find(seq.step_of(_playing_subject))
	return step >= LaunchProfile.STEPS.find(_playing_until)


# Between the cut's phases, another shot of the launch's pool (no angle held 3 s or longer, the sequence keeps its length): from
# the latest phase its fighter has reached, one not yet played in this launch, else the one played longest ago; a hold shot only
# while its fighter holds. Seeded like the cut.
func _fill(launch: Dictionary) -> void:
	var seq: LaunchSequence = launch["seq"]
	if launch.get("pool") == null:
		return
	# A cut never lands on nearly the angle on screen: any choice that keeps it before any that does not.
	var chosen: Dictionary = _fill_choice(launch, true)
	if chosen.is_empty():
		chosen = _fill_choice(launch, false)
	if chosen.is_empty():
		return
	var used: Dictionary = launch["used"]
	var variant: Dictionary = chosen["variant"]
	used[variant["id"]] = seq.time_s
	_play(variant["shot"], chosen["subject"], variant.get("until", &""))
	_light_fill(variant, chosen["subject"])
	sequencer.note(seq.time_s, variant["id"], released_count(seq))


# The filler `_fill` plays (`{variant, subject}`, {} none), only from takes on a new angle when `fresh_only`.
func _fill_choice(launch: Dictionary, fresh_only: bool) -> Dictionary:
	var seq: LaunchSequence = launch["seq"]
	var pool: LaunchProfile = launch["pool"]
	var used: Dictionary = launch["used"]
	var best: Array[Dictionary] = []  # the latest eligible phase's unused variants
	var oldest: Dictionary = {}
	var oldest_at: float = INF
	for p: int in range(pool.phases.size() - 1, -1, -1):
		var phase: Dictionary = pool.phases[p]
		var subject: String = follow_id(launch, String(phase.get("follows", "lead")))
		var now: int = LaunchProfile.STEPS.find(seq.step_of(subject)) if not subject.is_empty() else -1
		var at: int = LaunchProfile.STEPS.find(phase["step"])
		if now < 0 or at > now or (phase["step"] == &"hold" and now != at):
			continue
		for variant: Dictionary in phase["variants"]:
			if fresh_only and not _lands_new(variant["shot"], subject):
				continue
			var entry: Dictionary = {"variant": variant, "subject": subject}
			if not used.has(variant["id"]):
				if best.is_empty() or best[0]["phase"] == p:
					entry["phase"] = p
					best.append(entry)
			elif float(used[variant["id"]]) < oldest_at:
				oldest_at = float(used[variant["id"]])
				oldest = entry
	if best.is_empty():
		return oldest
	return best[mini(int(LaunchCut.unit(int(launch.get("cut_seed", 0)), "fill", used.size()) * best.size()), best.size() - 1)]


# The cut's shot `take`, or when it would land on nearly the angle on screen another variant of its phase that does not, one not
# yet played in this launch first; `take` when none does.
func _on_a_new_angle(launch: Dictionary, take: Dictionary, subject: String) -> Dictionary:
	var pool: LaunchProfile = launch.get("pool")
	if pool == null or _lands_new(take["shot"], subject):
		return take
	var used: Dictionary = launch["used"]
	var spare: Array[Dictionary] = []
	for phase: Dictionary in pool.phases:
		if phase["phase"] != take["phase"]:
			continue
		for v: Dictionary in phase["variants"]:
			if v["id"] != take["variant"] and bool(v["row"]) == bool(take["row"]) and _lands_new(v["shot"], subject):
				spare.insert(spare.size() if used.has(v["id"]) else 0, v)
	if spare.is_empty():
		return take
	var v: Dictionary = spare[0]
	return take.merged({"variant": v["id"], "shot": v["shot"], "fill": v["fill"], "subject": v["subject"],
			"until": v.get("until", &"")}, true)


# Whether `shot` would open on a clearly new angle on the shot on screen (`CutAngle`); a cut from the pilot's camera is exempt.
func _lands_new(shot: CinematicShot, subject: String) -> bool:
	if services == null or services.camera_rig == null or not services.camera_rig.is_playing_shot():
		return true
	var pose: CinematicShot.Pose = shot.pose_at(0.0, _actor_pose_of.bind(subject), _origin_to_local)
	if pose == null:
		return true
	var fighter: Variant = _actor_pose_of("fighter", subject)
	var filmed_at: Vector3 = CutAngle.subject_of(pose.transform, pose.look_at, pose.fov,
			(fighter as Transform3D).origin if fighter is Transform3D else null)
	return CutAngle.is_new(services.camera_rig.active_camera().global_transform, pose.transform, filmed_at)


func _play(shot: CinematicShot, subject: String, until: StringName = &"") -> void:
	_playing = shot
	_playing_until = until
	_playing_subject = subject
	var door: Variant = _door_in_station(subject, 1.0)
	_fixed_bay = door if door != null else Transform3D.IDENTITY  # `bay_fixed`: the door where it was as the shot began
	services.camera_rig.play_shot(shot, _actor_pose_of.bind(subject), _origin_to_local)


## The fighter a camera phase follows in `launch` (`LaunchProfile.FOLLOWS`), or "" when the launch has none.
static func follow_id(launch: Dictionary, follows: String) -> String:
	var seq: LaunchSequence = launch["seq"]
	if seq.fighters.is_empty():
		return ""
	match follows:
		"wave2":
			for f: Dictionary in seq.fighters:
				if int(f["wave"]) == 2 and int(f["k"]) == 0:
					return String(f["id"])
			return ""
		"last":
			return String(seq.fighters[-1]["id"])
	var player: String = launch["player"]
	return player if not player.is_empty() else String(seq.fighters[0]["id"])


## How many fighters of a launch were let go so far.
static func released_count(seq: LaunchSequence) -> int:
	return seq.fighters.filter(func(f: Dictionary) -> bool: return f["phase"] == LaunchSequence.Phase.RELEASED).size()


## How many of a launch's first wave are still to go.
static func wave_left(seq: LaunchSequence) -> int:
	return seq.fighters.filter(func(f: Dictionary) -> bool:
		return int(f["wave"]) == 1 and f["phase"] != LaunchSequence.Phase.RELEASED).size()


# Lights the shot's fill (replacing the last one), or puts the last one out when this shot has none.
func _light_fill(entry: Dictionary, subject: String = "") -> void:
	_drop_fill()
	var spec: Dictionary = entry.get("fill", {})
	var rig: LightRig = _light_rig.call()
	if spec.is_empty() or rig == null:
		return
	fill = LightEmitter.new("launch fill", LightEmitter.PRIORITY_MUZZLE_FLASH, spec["color"], float(spec["energy"]),
			float(spec["range_m"]))
	_fill_shot = entry["shot"]
	_fill_spec = spec
	_fill_id = subject
	var pose: Variant = _actor_pose_of(String(spec["actor"]), subject)
	if pose != null:
		fill.position = (pose as Transform3D) * (spec["offset"] as Vector3)
	rig.add_emitter(fill)


func _drop_fill() -> void:
	if fill == null:
		return
	var rig: LightRig = _light_rig.call()
	if rig != null:
		rig.remove_emitter(fill)
	fill = null
	_fill_shot = null
	_fill_spec = {}


# The shots' actors as drawn: `fighter` (the followed fighter, `id`; "" the player), `bay` (its door as the drum turns), `bay_fixed`
# (that door where it was as the shot began, fixed in space), `fighter_fixed` (the fighter's place with that door's axes: a camera that
# follows the ship without turning with it, so its flip shows), `station`, and `formation` (the squadron launch's formation anchor).
func _actor_pose_of(actor: String, id: String) -> Variant:
	var s: Station = _station.call()
	if actor == "station":
		return s.get_global_transform_interpolated() if s != null else null
	if actor == "formation":
		return s.get_global_transform_interpolated() * squadron.anchor if s != null and squadron != null else null
	var player: String = String(filmed.get("player", "")) if not filmed.is_empty() else ""
	if id.is_empty():
		id = player
	if actor == "fighter" or actor == "player":
		if id == player or id.is_empty() or actor == "player":
			return services.ship.get_global_transform_interpolated() if services != null and services.player_alive else null
		var c: Combatant = (filmed["ships"] as Dictionary).get(id)
		return c.ship.get_global_transform_interpolated() if LaunchCarry.is_alive(c, services) else null
	if actor == "bay":
		var door: Variant = _door_in_station(id, Engine.get_physics_interpolation_fraction())
		return s.get_global_transform_interpolated() * (door as Transform3D) if door != null else null
	if actor == "bay_fixed":
		return s.get_global_transform_interpolated() * _fixed_bay if s != null else null
	if actor == "fighter_fixed":
		var ship: Ship = _subject_ship(id)
		if s == null or ship == null:
			return null
		return Transform3D((s.get_global_transform_interpolated() * _fixed_bay).basis, ship.get_global_transform_interpolated().origin)
	return null


# The followed fighter's door in the station's frame as the drum is drawn (`fraction` of the way to this tick), or null.
func _door_in_station(id: String, fraction: float) -> Variant:
	var s: Station = _station.call()
	if s == null or filmed.is_empty():
		return null
	var seq: LaunchSequence = filmed["seq"]
	var f: Dictionary = seq.fighter(id if not id.is_empty() else String(filmed.get("player", "")))
	if f.is_empty():
		return null
	var drum := Transform3D(Basis(Vector3.BACK, s.visual_angle(fraction)), s.drum_origin)
	return drum * LaunchSequence.door_frame(seq.bays[f["bay"]])


# The followed fighter carries the key light while one of this camera's shots is on screen, and loses it after.
func _light_subject() -> void:
	var ship: Ship = null
	if services != null and services.camera_rig != null and _playing != null and services.camera_rig.playing_shot() == _playing:
		ship = _subject_ship(_playing_subject)
	if ship == null:
		_key_light.detach()
		return
	var to_sun: Vector3 = services.space_environment.key_star.global_basis.z \
			if services.space_environment != null and services.space_environment.key_star != null else Vector3.ZERO
	_key_light.attach(ship, to_sun)


# The ship of the fighter `id` in the filmed launch ("" the player), or null.
func _subject_ship(id: String) -> Ship:
	var player: String = String(filmed.get("player", "")) if not filmed.is_empty() else ""
	if id.is_empty() or id == player:
		return services.ship if services.player_alive else null
	var c: Combatant = (filmed.get("ships", {}) as Dictionary).get(id)
	return c.ship if LaunchCarry.is_alive(c, services) else null


func _origin_to_local(offset: PackedFloat64Array) -> Vector3:
	return services.world.universe_to_local(UniversePos.new(offset[0], offset[1], offset[2], services.world.origin.system_id))
