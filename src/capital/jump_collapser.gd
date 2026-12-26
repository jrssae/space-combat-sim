class_name JumpCollapser
extends Node
## The big Shadow hulls' weapon against ships that run: a slow ball of energy fired into an enemy's jump point, or into a jumpgate's vortex as
## an enemy goes in, which collapses `fuse_s` after the hit. A child of `World`, made on first use, with the numbers of `jump_collapser` in
## `capitals.json`. A pilot who flies one fires it as a weapon mode (`CollapserAim`). Sounds are not made yet.
##
## - **When.** A few times a second every hull of the table's list that is fit to fire and flown by the AI looks for an opening toward
##   hyperspace within `range_m` that an enemy is about to use: a point an enemy holds, or a gate's vortex with an enemy cleared to go in; none
##   that a friend uses. One ball is fired at an opening, whoever fires it, and only if it can still get there in time.
## - **Recharge.** A ship whose ball has left it fires no other for `recharge_s`, whatever became of the ball; meanwhile another in range takes
##   the shot. A ball that never left costs nothing.
## - **The ball** grows at the hull's `collapse_ball` mark while its veins light up, waits for the funnel to be open, then flies round into the
##   mouth (`BallPath`). Nothing can shoot it down; an opening that is gone meanwhile leaves it to go out.
## - **The hit.** The opening is doomed (`VortexTiming.doom`): nobody new is sent in, the HUD warns (`VortexHazard`), and a computer ship on
##   its way in breaks off if it can still get clear (`CollapseZone.can_get_clear`), at a gate as `GateTraffic.goes_on` says.
##   Until the collapse the walls are seen to buckle and tear into a net; at the collapse it bursts outward (`VortexRuin`).
## - **The collapse** destroys every ship in the funnel or within a mouth radius (`CollapseZone.catches`), whoever's it is, and throws its
##   pieces outward. A gate itself stays, out of action for `gate_out_s` (`Jumpgate.is_shut`).

signal fired(ship: CapitalShip, vortex: JumpVortex)
signal hit(vortex: JumpVortex)
signal collapsed(vortex: JumpVortex, killed: int)

const NODE_NAME: StringName = &"JumpCollapser"
const MARK: String = "collapse_ball"
## The ball's radius at the throat, at most this share of the mouth's.
const THROAT_SHARE: float = 0.06
## Before the jumps' own tick, so that a point ends by its collapse and not by its opener's drive.
const PRIORITY: int = -20
const LOOK_S: float = 0.25
const FIZZLE_S: float = 0.4
## It is kept open this much longer than the ball needs, s.
const SPARE_S: float = 0.5

var fired_count: int = 0
var hits: int = 0
var collapses: int = 0
var kills: int = 0
var fizzled: int = 0
## Ships that broke off before a collapse.
var broke_off: int = 0
## How often a glowing ship's meshes were looked up (a readout for the tests).
var vein_looks: int = 0
## Where in the mouth the last ball went in, in the point's frame (a readout).
var last_aim: Vector3 = Vector3.ZERO

var _shots: Array[CollapseShot] = []
var _shot_at: Dictionary[int, int] = {}  # vortex -> the opening of it a ball was fired at
# By ship, untyped: a typed dictionary cannot erase a key that was freed.
var _glow: Dictionary = {}  # how brightly its veins glow
var _veins: Dictionary = {}  # while they glow: [its meshes, the level they show]
var _drives: Dictionary = {}  # its recharge (`JumpDrive`), from its first ball on
var _turning: Dictionary = {}  # ships steered away until the collapse is over -> the shot
var _look_in_s: float = 0.0


static func of(world: Node) -> JumpCollapser:
	return world.get_node_or_null(NodePath(NODE_NAME)) as JumpCollapser if world != null and is_instance_valid(world) else null


static func attach(world: Node) -> JumpCollapser:
	var found: JumpCollapser = of(world)
	if found == null and world != null:
		found = JumpCollapser.new()
		found.name = NODE_NAME
		world.add_child(found)
	return found


static func rule(key: String) -> float:
	return float(CapitalData.table("jump_collapser").get(key, 0.0))


## Where `ship`'s ball grows, in its body frame; zero for a hull without the mark.
static func muzzle_of(ship: CapitalShip) -> Vector3:
	for raw: Variant in ship.hardpoints().get("marks", []):
		var mark: Dictionary = raw
		if str(mark.get("name", "")) == MARK:
			var at: Array = mark["position"]
			return Vector3(float(at[0]), float(at[1]), float(at[2]))
	return Vector3.ZERO


func _ready() -> void:
	process_physics_priority = PRIORITY
	CollapserConsole.new(self).register()
	for node: MeshInstance3D in VortexRuin.warm_nodes():
		node.add_to_group(WorldFrame.SHIFTABLE_GROUP)
		add_child(node)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## The balls under way, oldest first.
func shots() -> Array[CollapseShot]:
	return _shots


## `ship`'s ball, or null.
func ball_of(ship: CapitalShip) -> CollapseBall:
	for shot: CollapseShot in _shots:
		if shot.ship == ship:
			return shot.ball
	return null


## How far the ball `ship` is about to fire has grown, 0 to 1; -1 with none growing.
func growth_of(ship: CapitalShip) -> float:
	for shot: CollapseShot in _shots:
		if shot.ship == ship and shot.stage == CollapseShot.Stage.CHARGE:
			return shot.share()
	return -1.0


## Seconds until `ship` can fire again, 0 for one that can.
func recharge_left_s(ship: CapitalShip) -> float:
	var drive: JumpDrive = _drives.get(ship)
	return drive.left_s(SimClock.now()) if drive != null else 0.0


## What the HUD tells the pilot of `ship`: `{left_s, level}`, its recharge; empty while it can fire.
func recharge_state(ship: CapitalShip) -> Dictionary:
	var left_s: float = recharge_left_s(ship)
	return {"left_s": left_s, "level": (_drives[ship] as JumpDrive).level(SimClock.now())} if left_s > 0.0 else {}


## `ship` is as new: it can fire at once (a respawn).
func recharge_now(ship: CapitalShip) -> void:
	_drives.erase(ship)


## `ship` fires at `vortex` now, whoever uses it (the console, a mission). Returns "" or why it does not.
func fire_at(ship: CapitalShip, vortex: JumpVortex) -> String:
	if not is_instance_valid(ship) or muzzle_of(ship) == Vector3.ZERO:
		return "this hull has no such weapon"
	if not is_fit(ship):
		return "the ship cannot fire now"
	if recharge_left_s(ship) > 0.0:
		return "the vortex collapser recharges, %.0f s" % ceilf(recharge_left_s(ship))
	if ball_of(ship) != null:
		return "the ship cannot fire now"
	if vortex == null or not is_open_way_out(vortex) or not _is_in_range(ship, vortex):
		return "no open way out within %.0f km" % (rule("range_m") / 1000.0)
	_shot_at[vortex.get_instance_id()] = vortex.openings
	var shot := CollapseShot.new(ship, vortex, rule("charge_s"))
	shot.ball = CollapseBall.new(rule("ball_radius_m"))
	add_child(shot.ball)
	_shots.append(shot)
	_draw(shot, 0.0)
	return ""


func _physics_process(delta: float) -> void:
	for shot: CollapseShot in _shots.duplicate():
		shot.stage_s += delta
		_step(shot)
		if shot.lasts_s < 0.0:
			_shots.erase(shot)
			shot.ball.queue_free()
		else:
			_draw(shot, delta)
	_step_veins(delta)
	_look_in_s -= delta
	if _look_in_s <= 0.0:
		_look_in_s = LOOK_S
		_look()


func _step(shot: CollapseShot) -> void:
	match shot.stage:
		CollapseShot.Stage.CHARGE:
			if not is_instance_valid(shot.ship) or not is_fit(shot.ship) or not shot.can_hit():
				_fizzle(shot, true)
			elif shot.left_s() <= 0.0:
				_launch(shot)
		CollapseShot.Stage.FLIGHT:
			if not shot.can_hit():
				_fizzle(shot, false)
			elif shot.left_s() <= 0.0:
				_strike(shot)
		CollapseShot.Stage.SINK:
			if shot.left_s() <= 0.0:
				_collapse(shot)
				shot.lasts_s = -1.0
		CollapseShot.Stage.FIZZLE:
			if shot.left_s() <= 0.0:
				shot.lasts_s = -1.0


# Off it goes, as soon as the funnel will be open by the time it is there.
func _launch(shot: CollapseShot) -> void:
	if not _is_in_range(shot.ship, shot.vortex):
		_fizzle(shot, true)
		return
	var path := BallPath.new(shot.vortex.fit, shot.vortex.true_frame().affine_inverse() * _muzzle(shot.ship))
	var takes_s: float = path.length_m() / maxf(rule("speed_mps"), 1.0)
	if takes_s < shot.vortex.open_in_s(JumpVortex.Direction.DEPARTURE):
		return
	shot.path = path
	shot.enter(CollapseShot.Stage.FLIGHT, takes_s)
	var drive := JumpDrive.new(rule("recharge_s"))
	drive.fire(SimClock.now())
	_drives[shot.ship] = drive
	fired_count += 1
	last_aim = path.at(1.0)
	fired.emit(shot.ship, shot.vortex)


# The ball is in the mouth: the opening has `fuse_s` left, and whoever still can gets clear of it.
func _strike(shot: CollapseShot) -> void:
	var fuse_s: float = rule("fuse_s")
	shot.enter(CollapseShot.Stage.SINK, fuse_s)
	shot.vortex.timing.doom(shot.vortex.age_s, fuse_s)
	shot.vortex.ruin.strike(shot.path)
	shot.ball.sorting_offset = 4.0 * (shot.vortex.fit.mouth_half_width_m + shot.vortex.fit.depth_m)  # shines through the walls
	shot.vortex.extend(fuse_s + SPARE_S)
	hits += 1
	if shot.gate == null:
		_send_away(shot, fuse_s)
	hit.emit(shot.vortex)


# The computer ships on their way into the point that can still be out of reach in time break off; the rest go on in.
func _send_away(shot: CollapseShot, seconds: float) -> void:
	var into: Transform3D = shot.vortex.true_frame().affine_inverse()
	var rest: Vector3 = _rest()
	for entry: Dictionary in _bound_for(shot.vortex):
		var body := entry["body"] as RigidBody3D
		if not is_instance_valid(body) or _is_players(body):
			continue
		var pose: Transform3D = _pose(body)
		if not CollapseZone.can_get_clear(shot.vortex.fit, into * pose, into.basis * (TierDirector.flying_velocity(body) - rest),
				_half_length(body), GateDepartureOrder.capability_of(body), seconds):
			continue
		entry["until_s"] = 0.0
		broke_off += 1
		var ship := body as CapitalShip
		if ship != null:
			_turning[ship] = shot


# Holds the ships that broke off on their way back out, bow where it is, until the collapse is over.
func _steer_away(shot: CollapseShot, over: bool) -> void:
	for ship: Variant in _turning.keys():
		if not is_instance_valid(ship) or JumpCapability.is_destroyed(ship as Node):
			_turning.erase(ship)
		elif _turning[ship] == shot and over:
			_turning.erase(ship)
			(ship as CapitalShip).release_helm()
		elif _turning[ship] == shot and (ship as CapitalShip).course_heading() == Vector3.ZERO:
			var cap := ship as CapitalShip
			var out: Vector3 = shot.vortex.true_frame().basis.z * -1.0
			cap.set_course(-cap.global_basis.z, _rest() + out * CapitalWithdraw.approach_mps(), true)


func _collapse(shot: CollapseShot) -> void:
	_steer_away(shot, true)
	if shot.gate != null and is_instance_valid(shot.gate):
		shot.gate.out_until_s = SimClock.now() + rule("gate_out_s")
	if not shot.is_opening_there() or not shot.vortex.timing.is_doomed():
		return  # it has closed behind the last ship by itself
	var vortex: JumpVortex = shot.vortex
	var caught: Array[Damageable] = _caught(vortex)
	var frame: Transform3D = vortex.true_frame()
	for hull: Damageable in caught:
		var body := hull.body() as RigidBody3D
		if TierDirector.current() != null:
			TierDirector.current().promote_body(body.get_instance_id())  # its pieces fly from where it is, as they are thrown
		body.linear_velocity = _rest() + frame.basis * CollapseZone.outward(vortex.fit, frame.affine_inverse() * body.global_position) * rule("throw_mps")
	var pool := vortex.get_parent() as JumpPointPool
	if pool != null:
		pool.collapse(vortex, JumpCapability.SHOT)
	else:
		vortex.collapse(JumpCapability.SHOT)
	var transits: VortexTransits = VortexTransits.of(get_parent())
	var killed: int = 0
	for hull: Damageable in caught:
		if not is_instance_valid(hull):
			continue
		if not hull.hull.destroyed:
			hull.kill(HitInfo.CAUSE_VORTEX_COLLAPSE)
		killed += 1 if hull.hull.destroyed else 0
		if transits != null and is_instance_valid(hull.body()):
			transits.cancel(hull.body())
	collapses += 1
	kills += killed
	collapsed.emit(vortex, killed)


# The hulls of the ships that `vortex` takes with it.
func _caught(vortex: JumpVortex) -> Array[Damageable]:
	var out: Array[Damageable] = []
	var into: Transform3D = vortex.true_frame().affine_inverse()
	var transits: VortexTransits = VortexTransits.of(get_parent())
	var fading: PhaseTransit = PhaseTransit.of(get_parent())
	var in_funnel: Array[RigidBody3D] = transits.bodies_in(vortex) if transits != null else ([] as Array[RigidBody3D])
	for node: Node in get_tree().get_nodes_in_group(Damageable.GROUP):
		var hull := node as Damageable
		var body := hull.body() as RigidBody3D if hull != null else null
		if body == null or not body.is_inside_tree() or hull.hull.destroyed or not (body is Ship or body is CapitalBody):
			continue
		if in_funnel.has(body):
			out.append(hull)
			continue
		if not (body.is_visible_in_tree() or body.has_meta(TierDirector.TIER_META)) or not body.can_process() and not body.has_meta(TierDirector.TIER_META):
			continue  # in a pool, or away
		if body is Ship and (body as Ship).flown_body() != body or body is CapitalShip and fading != null and fading.is_covered(body as CapitalShip):
			continue
		if CollapseZone.catches(vortex.fit, into * _pose(body), _half_length(body)):
			out.append(hull)
	return out


# It goes out with nothing hit. One that never left its ship (`free_again`) leaves the opening to another.
func _fizzle(shot: CollapseShot, free_again: bool) -> void:
	if free_again and is_instance_valid(shot.vortex):
		_shot_at.erase(shot.vortex.get_instance_id())
	fizzled += 1
	shot.enter(CollapseShot.Stage.FIZZLE, FIZZLE_S)


# --- whom to fire at ---------------------------------------------------------------------------------------------------


func _look() -> void:
	for ship: Variant in _drives.keys():
		if not is_instance_valid(ship) or (_drives[ship] as JumpDrive).is_ready(SimClock.now()):
			_drives.erase(ship)
	var brains: CapitalBrains = CapitalBrains.of(get_parent())
	if brains == null:
		return
	var hulls: Array = CapitalData.table("jump_collapser").get("hulls", [])
	for ship: CapitalShip in brains.ships():
		if not is_instance_valid(ship) or not hulls.has(String(ship.type_id)) or ship.pilot != null or not is_fit(ship) or ball_of(ship) != null \
				or recharge_left_s(ship) > 0.0:
			continue
		var target: JumpVortex = _target_of(ship)
		if target != null:
			fire_at(ship, target)


# The nearest opening `ship` is to close.
func _target_of(ship: CapitalShip) -> JumpVortex:
	var best: JumpVortex = null
	var best_m: float = INF
	for node: Node in get_tree().get_nodes_in_group(JumpVortex.GROUP):
		var vortex := node as JumpVortex
		if not is_open_way_out(vortex) or not _is_in_range(ship, vortex) or _shot_at.get(vortex.get_instance_id(), -1) == vortex.openings:
			continue
		var far_m: float = away_m(ship, vortex)
		if far_m < best_m and _is_enemy_leaving(ship, vortex) and is_in_time(vortex, far_m):
			best = vortex
			best_m = far_m
	return best


## Whether `vortex` is a way out that a ball can still hit: open or forming, not closing nor hit already.
func is_open_way_out(vortex: JumpVortex) -> bool:
	return vortex.is_active() and vortex.direction == JumpVortex.Direction.DEPARTURE and not vortex.timing.is_doomed() \
			and vortex.timing.phase(vortex.age_s) < VortexTiming.Phase.CLOSING


## How far `ship` is from the mouth of `vortex`, m.
static func away_m(ship: CapitalShip, vortex: JumpVortex) -> float:
	return _pose(ship).origin.distance_to(vortex.true_frame().origin)


func _is_in_range(ship: CapitalShip, vortex: JumpVortex) -> bool:
	return away_m(ship, vortex) <= rule("range_m")


# Whether a ship hostile to `ship` is about to go through `vortex`, and none of its friends.
func _is_enemy_leaving(ship: CapitalShip, vortex: JumpVortex) -> bool:
	var gate := vortex.frame_owner as Jumpgate
	var users: Array[Node] = []
	if gate != null:
		for entry: Dictionary in gate.traffic.departures():
			if StringName(entry.get("instruction", &"")) == TrafficControl.CLEARED and is_instance_valid(entry["body"]):
				users.append(entry["body"] as Node)
	else:
		for entry: Dictionary in _bound_for(vortex):
			users.append(entry["body"] as Node)
	var transits: VortexTransits = VortexTransits.of(get_parent())
	var opener: Node3D = vortex.opener if is_instance_valid(vortex.opener) else null
	if opener != null and vortex.opener_through_at_s < 0.0 and not users.has(opener) and (transits == null or not transits.is_passing(opener)):
		users.append(opener)
	var enemies: int = 0
	for user: Node in users:
		enemies += 1 if _relation(ship, user) == Factions.Relation.HOSTILE else 0
	var going: Array[Node] = users.duplicate()
	going.append(opener)
	if transits != null:
		going.append_array(transits.bodies_in(vortex))
	var friends: bool = going.any(func(user: Node) -> bool: return user != null and _relation(ship, user) == Factions.Relation.FRIENDLY)
	return enemies > 0 and not friends


## Whether a ball fired from `far_m` off now is there before the point's opener lets it go; always at a gate.
func is_in_time(vortex: JumpVortex, far_m: float) -> bool:
	if vortex.frame_owner is Jumpgate:
		return true
	var left_s: float = JumpRun.left_s(vortex) if vortex.opener_through_at_s < 0.0 else vortex.behind_opener_s()
	return rule("charge_s") + far_m / maxf(rule("speed_mps"), 1.0) < left_s


# What `ship` takes `other` for, a disguised one for the side it shows.
static func _relation(ship: CapitalShip, other: Node) -> Factions.Relation:
	if other == null or not is_instance_valid(other):
		return Factions.Relation.NEUTRAL
	var marker: Targetable = Targetable.of(other)
	if marker != null:
		return Factions.relation(ship.faction, Transponder.seen_faction(marker.faction, marker.transponder, ship.faction))
	var hull: Damageable = Damageable.of(other)
	return Factions.relation(ship.faction, hull.faction) if hull != null else Factions.Relation.NEUTRAL


## Whether `ship` is whole and free enough to fire: no hulk, not in shock, not told to hold its fire, not fading out.
func is_fit(ship: CapitalShip) -> bool:
	if not ship.is_inside_tree() or ship.is_hulk() or JumpCapability.is_destroyed(ship) or ship.in_shock:
		return false
	var guns: CapitalGuns = CapitalGuns.of(get_parent())
	var fading: PhaseTransit = PhaseTransit.of(get_parent())
	return (guns == null or not guns.is_held(ship)) and (fading == null or fading.stage_of(ship) < PhaseTransit.Stage.OUT)


# --- drawing -----------------------------------------------------------------------------------------------------------


func _draw(shot: CollapseShot, delta: float) -> void:
	var share: float = shot.share()
	match shot.stage:
		CollapseShot.Stage.CHARGE:
			if is_instance_valid(shot.ship) and shot.ship.is_inside_tree():
				shot.ball.show_at(_muzzle(shot.ship), smoothstep(0.0, 1.0, share), clampf(2.0 * share, 0.0, 1.0), delta)
		CollapseShot.Stage.FLIGHT:
			shot.ball.show_at(shot.vortex.true_frame() * shot.path.at(share), 1.0, 1.0, delta)
		CollapseShot.Stage.SINK:
			if shot.is_opening_there():
				# It gets smaller on its way down, as far as a small point's throat asks for.
				var fits: float = minf(THROAT_SHARE * shot.vortex.fit.mouth_radius_m / rule("ball_radius_m"), 1.0)
				shot.ball.show_at(shot.vortex.true_frame() * shot.path.sunk(share), lerpf(1.0, fits, smoothstep(0.0, 0.5, share)), 1.0, delta)
				_steer_away(shot, false)
		CollapseShot.Stage.FIZZLE:
			shot.ball.show_at(shot.ball.position, 1.0 - share, 1.0 - share, delta)


# The veins of a firing ship light up with its ball and fade once it is away.
func _step_veins(delta: float) -> void:
	for shot: CollapseShot in _shots:
		if shot.stage == CollapseShot.Stage.CHARGE and is_instance_valid(shot.ship):
			_glow[shot.ship] = shot.share()
	_watch_meshes(not _glow.is_empty())
	for ship: Variant in _glow.keys():
		if not is_instance_valid(ship):
			_glow.erase(ship)
			_veins.erase(ship)
			continue
		var level: float = _glow[ship]
		var cap := ship as CapitalShip
		_show_veins(cap, level)
		if level <= 0.0:
			_glow.erase(ship)
			_veins.erase(ship)
		elif not _is_charging(cap):
			_glow[ship] = maxf(level - delta / maxf(rule("vein_fade_s"), 1.0e-3), 0.0)


# Every mesh of `ship` shows its veins at `level`. Its meshes are looked up when it starts to glow and again after one came or went.
func _show_veins(ship: CapitalShip, level: float) -> void:
	if not _veins.has(ship) or not ship.is_inside_tree():
		_veins[ship] = [ship.find_children("*", "MeshInstance3D", true, false), NAN]
		vein_looks += 1
	var shown: Array = _veins[ship]
	if level == float(shown[1]):
		return
	shown[1] = level
	for node: Variant in shown[0]:
		if is_instance_valid(node):
			ShadowSkinMaterial.set_vein_glow(node as MeshInstance3D, level)


# Whether the tree tells of every mesh that comes or goes: only while some ship's veins glow.
func _watch_meshes(on: bool) -> void:
	var tree: SceneTree = get_tree()
	if tree.node_added.is_connected(_on_node_moved) == on:
		return
	for told: Signal in [tree.node_added, tree.node_removed]:
		if on:
			told.connect(_on_node_moved)
		else:
			told.disconnect(_on_node_moved)


func _on_node_moved(node: Node) -> void:
	if not node is MeshInstance3D:
		return
	for ship: Variant in _veins.keys():
		if is_instance_valid(ship) and (ship as Node).is_ancestor_of(node):
			_veins.erase(ship)


## How brightly `ship`'s veins glow, 0 to 1.
func glow_of(ship: CapitalShip) -> float:
	return _glow.get(ship, 0.0)


func _is_charging(ship: CapitalShip) -> bool:
	return growth_of(ship) >= 0.0


# --- where things are --------------------------------------------------------------------------------------------------


func _bound_for(vortex: JumpVortex) -> Array[Dictionary]:
	var jumps := get_parent().get_node_or_null(NodePath(CarrierJumps.NODE_NAME)) as CarrierJumps
	if jumps == null:
		return []
	return jumps.departures.filter(func(entry: Dictionary) -> bool: return is_same(entry["point"], vortex) and is_instance_valid(entry["body"]))


func _muzzle(ship: CapitalShip) -> Vector3:
	return _pose(ship) * muzzle_of(ship)


# Where `body` flies now, also as a far row whose body is parked elsewhere.
static func _pose(body: Node3D) -> Transform3D:
	var row: Array = TierDirector.row_pose(body) if body.has_meta(TierDirector.TIER_META) else []
	return row[0] if not row.is_empty() else body.global_transform


static func _half_length(body: Node3D) -> float:
	return (body as CapitalBody).half_extents().z if body is CapitalBody else 0.5 * JumpCapability.length_of(body)


# Whether the player flies it: warned, never steered.
static func _is_players(body: Node) -> bool:
	return body is Ship and (body as Ship).console_owner or body is CapitalShip and (body as CapitalShip).pilot != null


func _rest() -> Vector3:
	var world := get_parent() as WorldFrame
	return world.rest_velocity() if world != null else Vector3.ZERO
