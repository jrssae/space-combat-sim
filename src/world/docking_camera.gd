class_name DockingCamera
extends RefCounted
## The player's docking shots: short takes from `SHOTS_PATH`, a stage each part of the visit, filmed only on the lane and in the
## bay (the way to the lane and the way out past the mouth are the pilot's free look). A take must keep its camera off the hull,
## out of the inner void and in sight of the ship; the shared key light follows the ship while a take plays.

## The docking shots, a pool per stage.
const SHOTS_PATH: String = "res://data/station/docking_shots.json"
## A docking camera keeps this clear of the station's hull, metres; a take may lose sight of the ship for at most this share.
const SHOT_CLEAR_M: float = 12.0
const SHOT_MAX_BLOCKED: float = 0.2

var shots: ShotSequencer = ShotSequencer.new(ShotPool.load_file(SHOTS_PATH), "docking")

var _services: GameServices = null
var _lane: DockingLane = null
var _my_shot: CinematicShot = null
var _key_light: CinematicKeyLight = CinematicKeyLight.new()
var _player_pose: Variant = null


## Ties the sequencer to the scene: each take is placed against the view on screen, so a cut never lands on nearly the same angle.
func wire(services: GameServices, lane: DockingLane) -> void:
	_services = services
	_lane = lane
	shots.actor_pose = actor_pose
	shots.origin_to_local = origin_to_local
	shots.barred = take_barred
	# Deep in the tunnel no take that follows the ship stays out of the void: the bay, seen from outside, stands in.
	shots.stand_in = &"tunnel"
	shots.camera_now = func() -> Variant:
		var rig: CameraRig = services.camera_rig if services != null else null
		# The free autopilot camera counts too; the pilot's camera in free flight is exempt.
		return rig.view_before_cut(services.autopilot_look_point() != null) if rig != null else null


## Ends the player's docking shots now, the ones still to come included: the one call an abort makes.
func stop_shots() -> void:
	shots.stop(func() -> void:
		if _my_shot != null and _services.camera_rig.playing_shot() == _my_shot:
			_services.camera_rig.stop_shot()
			_services.camera_rig.snap_chase()
		_my_shot = null)


func play_shot(shot: CinematicShot) -> void:
	if _services == null or _services.camera_rig == null:
		return
	_my_shot = shot
	_services.camera_rig.play_shot(shot, actor_pose, origin_to_local)


## Moves the shots on to `stage`.
func to_stage(stage: StringName) -> void:
	shots.to_stage(stage, play_shot)


func tick(delta: float) -> void:
	shots.tick(delta, play_shot)


## Starts the shots at `stage`, each take checked for a clear view.
func begin_clear(stage: StringName) -> void:
	shots.usable = take_clear
	shots.begin(stage, play_shot)


## The ship is out of sight from now: the player's pose is taken afresh.
func reset_pose() -> void:
	_player_pose = null


func detach_light() -> void:
	_key_light.detach()


## The shared key light on the player's ship while its docking shots play and it is in sight.
func light_player() -> void:
	var lit: bool = shots.is_running() and _services.ship != null and _services.ship.visible and _services.camera_rig.is_playing_shot()
	if not lit:
		_key_light.detach()
		return
	var to_sun: Vector3 = _services.space_environment.key_star.global_basis.z if _services.space_environment != null else Vector3.ZERO
	_key_light.attach(_services.ship, to_sun)


## The lane's shots: the docking's cinematic starts as the ship takes the lane, from the pilot's free look.
func lane_shots() -> void:
	if shots.is_running():
		shots.to_stage(&"lane", play_shot)
	else:
		shots.usable = take_clear
		shots.begin(&"lane", play_shot, roundi(SimClock.now() * 10.0))


## Hands the camera back to the pilot's free look once the take on screen has had its second, so none flashes by.
func end_shots_when_held() -> void:
	if shots.is_running() and shots.take_held():
		stop_shots()


## The departure's shots in `stage`, begun anew when a skip has stopped them.
func depart_stage(stage: StringName) -> void:
	if shots.is_running():
		shots.to_stage(stage, play_shot)
	else:
		shots.usable = take_clear
		shots.begin(stage, play_shot)


## Whether a docking take keeps its camera off the station's hull and in sight of the ship over its length, the ship flying on
## as it flies now.
func take_clear(stage: StringName, id: String) -> bool:
	var made: Dictionary = CinematicShot.from_dict(&"check", {"keys": shots.pool.keys(stage, id)})
	if not bool(made["ok"]) or _services == null or _services.ship == null:
		return false
	var shot: CinematicShot = made["shot"]
	var ship: Ship = _services.ship
	# A take framed on the bay waits until the Fury is near enough to be in it (`near_m`).
	var bay: Variant = actor_pose("bay")
	var near: float = shots.pool.number(stage, id, "near_m", INF)
	if bay != null and ship.global_position.distance_to((bay as Transform3D).origin) > near:
		return false
	var space: PhysicsDirectSpaceState3D = _services.world.get_world_3d().direct_space_state
	var velocity: Vector3 = ship.linear_velocity - _services.world.anchored_velocity()
	var blocked: int = 0
	var looked: int = 0
	var t: float = 0.0
	while t <= shots.pool.max_s(stage, id):
		var at: Transform3D = Transform3D(ship.global_basis, ship.global_position + velocity * t)
		var poses: Callable = func(actor: String) -> Variant: return at if actor == "player" else actor_pose(actor)
		var camera: Vector3 = shot.pose_at(t, poses, origin_to_local).transform.origin
		if _solid_near(space, camera, ship):
			return false
		# A ship in the void is inside the station: a take then films the bay, not the ship.
		if ship.visible and not _in_void(at.origin):
			looked += 1
			var ray := PhysicsRayQueryParameters3D.create(camera, at.origin, CollisionLayers.ROCK | CollisionLayers.CAPITAL | CollisionLayers.HELD_WRECK,
					[ship.get_rid()])
			if not space.intersect_ray(ray).is_empty():
				blocked += 1
		t += 0.5
	return looked == 0 or float(blocked) / float(looked) <= SHOT_MAX_BLOCKED


## Whether a take may never play now: its camera would enter the void, or it films the mouth from outside (`front_m`) while the
## Fury will not stay that far in front of the mouth over its length (deeper in, the tunnel's walls hide it from there).
func take_barred(stage: StringName, id: String) -> bool:
	return take_in_void(stage, id) or _passes_mouth(stage, id)


func _passes_mouth(stage: StringName, id: String) -> bool:
	var front: float = shots.pool.number(stage, id, "front_m", -INF)
	var bay: Variant = actor_pose("bay")
	if front == -INF or bay == null or _services == null or _services.ship == null:
		return false
	var ship: Ship = _services.ship
	var velocity: Vector3 = ship.linear_velocity - _services.world.anchored_velocity()
	var to_bay: Transform3D = (bay as Transform3D).affine_inverse()
	return (to_bay * (ship.global_position + velocity * shots.pool.max_s(stage, id))).z > -front \
			or (to_bay * ship.global_position).z > -front


## Whether a docking take's camera would stand in the inner void over its length, the ship flying on as it flies now: never
## allowed.
func take_in_void(stage: StringName, id: String) -> bool:
	var made: Dictionary = CinematicShot.from_dict(&"check", {"keys": shots.pool.keys(stage, id)})
	if not bool(made["ok"]) or _services == null or _services.ship == null or _lane.station() == null:
		return false
	var ship: Ship = _services.ship
	return BayVoid.take_enters(made["shot"], shots.pool.max_s(stage, id), ship.global_transform,
			ship.linear_velocity - _services.world.anchored_velocity(), actor_pose, _in_void, origin_to_local)


# Whether a World point lies in the station's inner void.
func _in_void(point: Vector3) -> bool:
	var s: Station = _lane.station()
	return s != null and s.airlock != null and s.airlock.holds(s.global_transform.affine_inverse() * point)


static func _solid_near(space: PhysicsDirectSpaceState3D, at: Vector3, ship: Ship) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = SHOT_CLEAR_M
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, at)
	query.collision_mask = CollisionLayers.ROCK | CollisionLayers.CAPITAL | CollisionLayers.HELD_WRECK
	query.exclude = [ship.get_rid()]
	return not space.intersect_shape(query, 1).is_empty()


## The shots' actors: `player` (where it was last seen once it is inside), `bay` (the mouth, in the station's frame) and `drum`
## (the mouth turning with the drum).
func actor_pose(actor: String) -> Variant:
	if actor == "player":
		if _services.ship == null:
			return null
		if _services.ship.visible or _player_pose == null:
			_player_pose = _services.ship.get_global_transform_interpolated()
		return _player_pose
	var s: Station = _lane.station()
	var plan: DockingPlan = _lane.plan
	if actor == "bay" and s != null and plan != null:
		return s.get_global_transform_interpolated() * Transform3D(Basis.IDENTITY, plan.mouth)
	if actor == "drum" and s != null and plan != null and s.drum_body != null:
		var mouth: Vector3 = s.get_global_transform_interpolated() * plan.mouth
		return Transform3D(s.drum_body.global_basis.orthonormalized(), mouth)
	return null


func origin_to_local(offset: PackedFloat64Array) -> Vector3:
	return _services.world.universe_to_local(UniversePos.new(offset[0], offset[1], offset[2], _services.world.origin.system_id))
