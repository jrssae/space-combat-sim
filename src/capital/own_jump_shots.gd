class_name OwnJumpShots
extends RefCounted
## The camera outside the player's own jump point (`OwnJumpPoint`): the ship going in and its fighters after it, and all of them
## coming out. Going in and while the point opens, the takes stand still in the point's frame, off by the size of the mouth and of the
## hull, and repeat until the jump goes on. Coming out they follow what the ship does (`update`): it bursts out at 300 m/s, passes into
## normal space as its stern leaves the mouth and loses its speed there, the most of it at once. One take from the side holds the mouth
## and the whole way it slows down on, still, so the change of speed is seen; the last stands ahead of where the ship comes to its cruise.

const TAKE_S: float = 2.8
const FOV_DEG: float = 60.0
## Each take's place and aim in the point's frame (+Z down the funnel): shares of the mouth's radius, then shares of the hull's length.
## Going in: from the side, from behind and above, from below the rim on the other side.
const WAY_IN: Array[Array] = [
	[Vector3(1.6, 0.5, 0.0), Vector3(0.35, 0.0, -0.9), Vector3(0.0, 0.0, -0.25)],
	[Vector3(-0.9, 1.3, 0.0), Vector3(0.0, 0.0, -1.5), Vector3.ZERO],
	[Vector3(-1.4, -0.8, -1.6), Vector3(0.0, 0.0, -0.1), Vector3.ZERO],
]
## Coming out: from ahead of the bow, then from the other side.
const WAY_OUT: Array[Array] = [
	[Vector3(1.0, 0.4, 0.0), Vector3(0.2, 0.0, -1.2), Vector3.ZERO],
	[Vector3(-1.5, 0.6, 0.0), Vector3(-0.35, 0.0, -0.5), Vector3(0.0, 0.0, -0.1)],
]
## How much nearer a take ends than it began.
const PUSH_IN: float = 0.06
## The takes of the slowing down start this long before the stern leaves the mouth: nobody cuts away from the moment itself.
const LEAD_S: float = 0.7
## An even share of a way out gives a take no more than this, and the last one runs on this much, so it never ends before the passage.
const SHARE_S: float = 2.6
const LATE_S: float = 0.3
## Behind: from the mouth's rim after the ship, shares of the mouth's radius. Ahead: off the place where it has slowed down, shares of
## the hull's length, or its width when it is wider than long.
const BEHIND: Vector3 = Vector3(1.3, 0.8, 0.0)
const AHEAD: Vector3 = Vector3(0.35, 0.15, -1.52)
const SLOWING_FOV_DEG: float = 52.0

enum Film { NONE, OPENING, FUNNEL, SLOWING }

var _services: GameServices = null
var _point: JumpVortex = null
var _at: Transform3D = Transform3D.IDENTITY
var _playing: CinematicShot = null
var _film: Film = Film.NONE  # which part of the way out is on screen
var _ship: CapitalShip = null
var _ship_at: Transform3D = Transform3D.IDENTITY
var _veil := VortexVeil.new()


func _init(services: GameServices) -> void:
	_services = services


func way_in(point: JumpVortex, length_m: float) -> void:
	_play(&"own_point_in", WAY_IN, point, length_m)


func way_out(point: JumpVortex, ship: CapitalShip) -> void:
	_ship = ship
	_film = Film.OPENING
	_play(&"own_point_out", WAY_OUT, point, ship.length_m())


## The pilot's own view again.
func stop() -> void:
	if _playing != null and _services.camera_rig.is_playing_shot():
		_services.camera_rig.stop_shot()
	_playing = null
	_film = Film.NONE
	_ship = null


## The ship is out of `point` and its pilot has the view again: the camera rides so far behind a long hull that it still looks through
## the funnel (`VortexVeil`).
func see_past(point: JumpVortex) -> void:
	_veil.see_past(point)


## Each frame.
func update() -> void:
	_veil.update(_services.camera_rig.active_camera())
	if (_film == Film.OPENING or _film == Film.FUNNEL) and is_instance_valid(_ship) and is_instance_valid(_point):
		_follow_out(VortexTransits.of(_services.world))


# The next part of the way out once it is time for it, by when the ship's stern leaves the mouth.
func _follow_out(transits: VortexTransits) -> void:
	if transits == null or not transits.has_emerged(_ship):
		return
	var left_s: float = transits.clears_in_s(_ship) - LEAD_S
	var on_screen: int = _playing.take_index(_services.camera_rig.shot_time_s())
	var next: Dictionary = next_out(_film, left_s, _age_s())
	if next.is_empty():
		return
	_film = next["film"]
	var length_m: float = _ship.length_m()
	var radius_m: float = _point.fit.mouth_radius_m
	if _film == Film.FUNNEL:
		_show(funnel_shot(1 - on_screen % 2, left_s, radius_m, length_m, _lit_side()))
	else:
		var side: float = -signf(_services.camera_rig.cinematic_camera.global_position.dot(_at.basis.x) - _at.origin.dot(_at.basis.x))
		_show(slowing_shot(Vector2(side if side != 0.0 else 1.0, _lit_side()), left_s + LEAD_S, radius_m, Vector2(_ship.widest_m(), length_m), _slow_m()))


# How far the ship flies while it slows down, m.
func _slow_m() -> float:
	var exit: float = maxf(_point.exit_mps, JumpPassageRules.EXIT_MPS) if is_instance_valid(_point) else JumpPassageRules.EXIT_MPS
	return JumpPassageRules.slow_m(JumpPassageRules.SETTLE_MPS, JumpPassageRules.SLOW_S, exit)


# The side of the ship's way that has the sun: 1 or -1.
func _lit_side() -> float:
	if _services.space_environment == null:
		return 1.0
	return 1.0 if _services.space_environment.key_star.global_basis.z.dot(_at.basis.x) >= 0.0 else -1.0


# Seconds the take on screen has played.
func _age_s() -> float:
	var t: float = fposmod(_services.camera_rig.shot_time_s(), _playing.duration_s)
	return t - _playing.keys[_playing.take_starts[_playing.take_index(t)]].t


## What comes on screen now, `left_s` before the takes of the slowing down are due, the take on screen `age_s` old: `{film}`, or nothing
## while it plays on. No take is cut off under its second, nor left with less than one to come. Pure.
static func next_out(film: Film, left_s: float, age_s: float) -> Dictionary:
	if film == Film.SLOWING:
		return {}
	if left_s <= 0.0 and (film == Film.FUNNEL or age_s >= CinematicShot.MIN_TAKE_S):
		return {"film": Film.SLOWING}
	if film != Film.OPENING or age_s < CinematicShot.MIN_TAKE_S or age_s + left_s <= TAKE_S:
		return {}
	return {"film": Film.FUNNEL if left_s >= CinematicShot.MIN_TAKE_S else Film.SLOWING}


## The ship down in the funnel and out of it, for `for_s`: the way out's takes in turn from take `first`, aimed at the ship. One more, when
## each keeps its second, where the last would stand on the `lit` side (1 or -1): the take after it is from the other side, in the sun.
static func funnel_shot(first: int, for_s: float, radius_m: float, length_m: float, lit: float) -> CinematicShot:
	var takes: Array[Dictionary] = []
	var count: int = ceili(for_s / SHARE_S)
	var last: Array = WAY_OUT[(first + count - 1) % WAY_OUT.size()]
	if signf((last[0] as Vector3).x) == lit and for_s / (count + 1) >= CinematicShot.MIN_TAKE_S:
		count += 1
	for k: int in count:
		var take: Array = WAY_OUT[(first + k) % WAY_OUT.size()]
		var from: Vector3 = (take[0] as Vector3) * radius_m + (take[1] as Vector3) * length_m
		takes.append(_take(_spot(from), _spot(from * (1.0 - PUSH_IN)), _spot(Vector3.ZERO, "ship"), for_s / count + (LATE_S if k == count - 1 else 0.0)))
	return _made(&"own_point_out", takes, false)


## The ship passing into normal space, from `clear_in_s` before its stern leaves the mouth until it has slowed down `slow_m` on: from the
## side with the mouth and its whole way in a still picture, from the rim after it when there is time for a third take, then from ahead
## of where it comes to its cruise. `sides`: which side (1 or -1) the first and the last stand on; `hull_m`: its width and its length.
static func slowing_shot(sides: Vector2, clear_in_s: float, radius_m: float, hull_m: Vector2, slow_m: float) -> CinematicShot:
	var for_s: float = clear_in_s + JumpPassageRules.SLOW_S
	var way_m: float = hull_m.y + slow_m
	var middle := Vector3(0.0, 0.0, -0.5 * way_m)
	var beside: Vector3 = middle + Vector3(sides.x * (0.2 * radius_m + 0.8 * way_m), 0.25 * radius_m, 0.0)
	var ahead := Vector3(sides.y * AHEAD.x, AHEAD.y, AHEAD.z) * maxf(hull_m.x, hull_m.y)
	var behind: Dictionary = _spot(Vector3(-sides.x * BEHIND.x, BEHIND.y, BEHIND.z) * radius_m)
	var places: Array[Array] = [[_spot(beside), _spot(middle)], [_spot(ahead, "slowed"), _spot(Vector3.ZERO, "ship")]]
	if for_s > 2.0 * SHARE_S + 0.05:
		places.insert(1, [behind, _spot(Vector3.ZERO, "ship")])
	var takes: Array[Dictionary] = []
	for k: int in places.size():
		takes.append(_take(places[k][0], places[k][0], places[k][1], for_s / places.size() + (LATE_S if k == places.size() - 1 else 0.0), SLOWING_FOV_DEG))
	return _made(&"own_point_slowing", takes, false)


## A shot of `takes` at a mouth `radius_m` wide for a hull `length_m` long.
static func shot(id: StringName, takes: Array[Array], radius_m: float, length_m: float) -> CinematicShot:
	var made: Array[Dictionary] = []
	for take: Array in takes:
		var from: Vector3 = (take[0] as Vector3) * radius_m + (take[1] as Vector3) * length_m
		var to: Vector3 = from.lerp((take[2] as Vector3) * length_m, PUSH_IN)
		made.append(_take(_spot(from), _spot(to), _spot((take[2] as Vector3) * length_m), TAKE_S))
	return _made(id, made, true)


static func _take(from: Dictionary, to: Dictionary, look_at: Dictionary, for_s: float, fov: float = FOV_DEG) -> Dictionary:
	return {"keys": [{"t": 0.0, "position": from, "look_at": look_at, "fov": fov}, {"t": for_s, "position": to, "look_at": look_at, "fov": fov}]}


static func _made(id: StringName, takes: Array[Dictionary], loop: bool) -> CinematicShot:
	var read: Dictionary = CinematicShot.from_dict(id, {"takes": takes, "loop": loop})
	if not bool(read["ok"]):
		push_error("OwnJumpShots: %s" % read["error"])
		return null
	return read["shot"]


static func _spot(offset: Vector3, actor: String = "point") -> Dictionary:
	return {"actor": actor, "offset": [offset.x, offset.y, offset.z]}


func _play(id: StringName, takes: Array[Array], point: JumpVortex, length_m: float) -> void:
	_point = point
	_show(shot(id, takes, point.fit.mouth_radius_m, length_m))


func _show(next: CinematicShot) -> void:
	_playing = next
	if _playing != null:
		_services.camera_rig.play_shot(_playing, _pose, func(_offset: PackedFloat64Array) -> Vector3: return Vector3.ZERO)


# The point's frame (the last one while it is shut), the ship coming out of it, and the place where that ship has slowed down.
func _pose(actor: String) -> Variant:
	if is_instance_valid(_point):
		_at = _point.true_frame()
	match actor:
		"point":
			return _at
		"ship":
			if is_instance_valid(_ship):
				_ship_at = _ship.get_global_transform_interpolated()
			return _ship_at
		"slowed":
			var run_out_m: float = _point.run_out_m if is_instance_valid(_point) else 0.0
			return _at * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -run_out_m - _slow_m()))
	return null
