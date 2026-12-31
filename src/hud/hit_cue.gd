class_name HitCue
extends RefCounted
## The hits the player's ship took a moment ago, for the HUD: from which side each came (an arc round the crosshair) and that there was
## one at all (the hull's flash). It listens to the hull it is told to `watch`. Times are sim time.

## How long a hit shows, s.
const SHOWN_S: float = 0.6
## Two hits from nearly the same side are one arc (the cosine between them).
const SAME_SIDE: float = 0.94
const MOST_ARCS: int = 4


## One side hits came from: a unit vector toward it in the World's frame, and when the last one landed.
class Struck extends RefCounted:
	var toward: Vector3 = Vector3.ZERO
	var at_s: float = -INF


var _sides: Array[Struck] = []
var _last_s: float = -INF
var _hull: Damageable = null


## Listens to `hull` from now on (null: to none), and forgets another ship's hits.
func watch(hull: Damageable) -> void:
	if hull == _hull:
		return
	if is_instance_valid(_hull):
		_hull.hit_taken.disconnect(_on_hit)
		_hull.hits_landed.disconnect(_on_hits)
	_hull = hull
	_sides.clear()
	_last_s = -INF
	if hull != null:
		hull.hit_taken.connect(_on_hit)
		hull.hits_landed.connect(_on_hits)


## A hit at `now_s` from the side `toward` points to (any length; zero for none known: the hull flashes and no arc shows).
func note(toward: Vector3, now_s: float) -> void:
	_last_s = now_s
	if toward.is_zero_approx():
		return
	var unit: Vector3 = toward.normalized()
	for side: Struck in _sides:
		if side.toward.dot(unit) >= SAME_SIDE:
			side.toward = unit
			side.at_s = now_s
			return
	if _sides.size() >= MOST_ARCS:
		_sides.pop_front()
	var added := Struck.new()
	added.toward = unit
	added.at_s = now_s
	_sides.append(added)


## How strongly the last hit still shows, 1 as it lands to 0.
func flash(now_s: float) -> float:
	return _left(_last_s, now_s)


## The sides that still show: `xyz` toward each, `w` how strongly.
func sides(now_s: float) -> Array[Vector4]:
	var out: Array[Vector4] = []
	for i: int in range(_sides.size() - 1, -1, -1):
		var left: float = _left(_sides[i].at_s, now_s)
		if left <= 0.0:
			_sides.remove_at(i)
		else:
			out.append(Vector4(_sides[i].toward.x, _sides[i].toward.y, _sides[i].toward.z, left))
	return out


static func _left(since_s: float, now_s: float) -> float:
	return clampf(1.0 - (now_s - since_s) / SHOWN_S, 0.0, 1.0) if now_s >= since_s else 0.0


func _on_hit(info: HitInfo) -> void:
	var body: Node3D = _hull.body()
	note(_toward(body, info.shooter_id, info.point), SimClock.now())


func _on_hits(summary: HitSummary) -> void:
	var body: Node3D = _hull.body()
	for id: int in summary.attackers:
		note(_toward(body, id, body.global_position), SimClock.now())


# From the ship toward who shot, or toward where it was hit when nobody did.
static func _toward(body: Node3D, shooter_id: int, point: Vector3) -> Vector3:
	var shooter := instance_from_id(shooter_id) as Node3D if shooter_id != 0 and is_instance_id_valid(shooter_id) else null
	if shooter != null and shooter != body and shooter.is_inside_tree():
		return TierDirector.flying_position(shooter) - body.global_position
	return point - body.global_position
