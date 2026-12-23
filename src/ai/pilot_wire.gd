class_name PilotWire
extends RefCounted
## What an `AiPilot` hands its native slot (architecture §17.13): the encoders that turn a profile, tactics, behaviours and a
## ship's capability into the host's arrays, and the cache of the context last pushed, so a think pushes only what changed.
## Owned by the pilot's `AiPilotSlot`; it holds no reference to the pilot.

const TIE_ORDER: Array[StringName] = [&"ram", &"retreat", &"evade", &"attack", &"guard", &"formation", &"rally", &"follow_path",
		&"idle"]
## The classes a native brain stands in for, by `TIE_ORDER` place; a subclass or a test's scripted behaviour keeps the GDScript path.
const NATIVE_CLASSES: Array[StringName] = [&"BehaviourRam", &"BehaviourRetreat", &"BehaviourEvade", &"BehaviourAttack",
		&"BehaviourGuard", &"BehaviourFormation", &"BehaviourRally", &"BehaviourFollowPath", &"BehaviourIdle"]

var _had_wing: bool = false
var _pushed_order: int = -1
var _pushed_leader: int = 0
var _pushed_leader_target: int = 0
var _pushed_radius: float = 0.0
var _pushed_has_slot: bool = false
var _pushed_slot_offset: Vector3 = Vector3.ZERO
var _pushed_wing_ids: PackedInt64Array = PackedInt64Array()
var _pushed_link: bool = false
var _pushed_link_x: float = 0.0
var _pushed_link_y: float = 0.0
var _pushed_link_z: float = 0.0
var _pushed_link_velocity: Vector3 = Vector3.ZERO
var _pushed_cover: bool = false
var _pushed_cohesion: float = 0.0
var _pushed_leash: float = 0.0
var _pushed_capital_abort: bool = false
var _pushed_carrier_wing: bool = false
var _pushed_reach_ship: int = 0
var _pushed_reach: Vector2 = Vector2.ZERO
var _pushed_reach_place: Vector3 = Vector3.ZERO
var _pushed_rejoined: float = 0.0
var _pushed_catch_up: Vector2 = Vector2.ZERO
var _pushed_form_fire: Vector3 = Vector3.ZERO
var _pushed_objective: String = ""
var _pushed_guard_post: UniversePos = null
var _pushed_guard_name: String = ""
var _pushed_guard_offset: Vector3 = Vector3.ZERO
var _pushed_guard_radius: float = -1.0
var _pushed_route: Route = null
var _pushed_route_count: int = -1
var _pushed_route_pace: int = 0
var _pushed_route_cruise: float = 0.0
var _pushed_route_loop: bool = false
var _pushed_route_yield: bool = false


## The wing order last pushed to the slot (-1 before the first push).
func pushed_order() -> int:
	return _pushed_order


## A new slot was made and given the whole of `c` (`native_push_context`): the cache stands where that push left it.
func mark(c: AiContext) -> void:
	_pushed_order = -1
	_pushed_cover = c.cover
	_pushed_cohesion = c.cohesion_m
	_pushed_rejoined = c.rejoined_m
	_pushed_catch_up = Vector2(c.catch_up_m, c.catch_up_mps)
	_pushed_form_fire = Vector3(c.form_engage_m, c.form_leash_m, c.form_off_slot_s)
	_pushed_leash = c.leash_m
	_pushed_capital_abort = c.capital_abort
	_pushed_carrier_wing = c.carrier_wing
	_mark_reach(c)
	_pushed_objective = ""
	_pushed_guard_radius = -1.0
	_pushed_route_count = -1
	_had_wing = false


## Pushes the context's wing, objective, guard and route to `slot` when any of them changed since the last push. A route
## given in place of another restarts the slot's, and `restart` brings the pilot's own route follower back with it.
func sync(host: Object, slot: int, c: AiContext, restart: Callable) -> void:
	var in_wing: bool = c.has_slot or c.leader_id != 0 or not c.wing_ids.is_empty() or c.order != AiContext.Order.ENGAGE_AT_WILL
	if in_wing or _had_wing:
		var link: UniversePos = c.leader_link_position
		var lx: float = link.x if link != null else 0.0
		var ly: float = link.y if link != null else 0.0
		var lz: float = link.z if link != null else 0.0
		if c.order != _pushed_order or c.leader_id != _pushed_leader or c.leader_target_id != _pushed_leader_target \
				or c.engage_radius_m != _pushed_radius or c.has_slot != _pushed_has_slot or c.slot_offset != _pushed_slot_offset \
				or c.wing_ids != _pushed_wing_ids or (link != null) != _pushed_link or lx != _pushed_link_x or ly != _pushed_link_y \
				or lz != _pushed_link_z or c.leader_link_velocity != _pushed_link_velocity:
			_pushed_order = c.order
			_pushed_leader = c.leader_id
			_pushed_leader_target = c.leader_target_id
			_pushed_radius = c.engage_radius_m
			_pushed_has_slot = c.has_slot
			_pushed_slot_offset = c.slot_offset
			_pushed_wing_ids = c.wing_ids.duplicate()
			_pushed_link = link != null
			_pushed_link_x = lx
			_pushed_link_y = ly
			_pushed_link_z = lz
			_pushed_link_velocity = c.leader_link_velocity
			host.set_wing(slot, c.order, c.leader_id, c.leader_target_id, c.engage_radius_m, c.has_slot, c.slot_offset, c.wing_ids,
					link != null, lx, ly, lz, c.leader_link_velocity)
		_had_wing = in_wing
	if c.cover != _pushed_cover or c.cohesion_m != _pushed_cohesion or c.rejoined_m != _pushed_rejoined:
		_pushed_cover = c.cover
		_pushed_cohesion = c.cohesion_m
		_pushed_rejoined = c.rejoined_m
		host.set_flight(slot, c.cover, c.cohesion_m, c.rejoined_m)
	if c.capital_abort != _pushed_capital_abort:
		_pushed_capital_abort = c.capital_abort
		host.set_capital_abort(slot, c.capital_abort)
	if c.carrier_wing != _pushed_carrier_wing:
		_pushed_carrier_wing = c.carrier_wing
		host.set_carrier_wing(slot, c.carrier_wing)
	if c.reach_ship != _pushed_reach_ship or Vector2(c.reach_out_m, c.reach_back_m) != _pushed_reach \
			or c.reach_place != _pushed_reach_place:
		_mark_reach(c)
		host.set_reach(slot, c.reach_ship, c.reach_out_m, c.reach_back_m, c.reach_place)
	if c.leash_m != _pushed_leash:
		_pushed_leash = c.leash_m
		host.set_leash(slot, c.leash_m)
	if Vector2(c.catch_up_m, c.catch_up_mps) != _pushed_catch_up:
		_pushed_catch_up = Vector2(c.catch_up_m, c.catch_up_mps)
		host.set_catch_up(slot, c.catch_up_m, c.catch_up_mps)
	if Vector3(c.form_engage_m, c.form_leash_m, c.form_off_slot_s) != _pushed_form_fire:
		_pushed_form_fire = Vector3(c.form_engage_m, c.form_leash_m, c.form_off_slot_s)
		host.set_form_fire(slot, c.form_engage_m, c.form_leash_m, c.form_off_slot_s)
	if c.objective_name != _pushed_objective:
		_pushed_objective = c.objective_name
		host.set_objective(slot, c.objective_name)
	if c.guard_post != _pushed_guard_post or c.guard_name != _pushed_guard_name or c.guard_offset != _pushed_guard_offset \
			or c.guard_radius_m != _pushed_guard_radius:
		_pushed_guard_post = c.guard_post
		_pushed_guard_name = c.guard_name
		_pushed_guard_offset = c.guard_offset
		_pushed_guard_radius = c.guard_radius_m
		_push_guard(host, slot, c)
	var route: Route = c.route
	var count: int = route.count() if route != null else 0
	if route != _pushed_route or count != _pushed_route_count or (route != null and (route.pace_id != _pushed_route_pace \
			or route.cruise_mps != _pushed_route_cruise or route.loop != _pushed_route_loop \
			or route.yield_to_attack != _pushed_route_yield)):
		# A new route starts at its first waypoint, so a ship sent on after its lane flies the new route rather than counting
		# the old route's end as the new one's.
		if route != null and route != _pushed_route and (route.lane or _pushed_route != null):
			host.restart_route(slot)
			restart.call()
		_pushed_route = route
		_pushed_route_count = count
		if route != null:
			_pushed_route_pace = route.pace_id
			_pushed_route_cruise = route.cruise_mps
			_pushed_route_loop = route.loop
			_pushed_route_yield = route.yield_to_attack
		_push_route(host, slot, route)


## Whether `b` holds what the pilot, the wing and `attach` give a behaviour of its kind: the seeded ones carry the pilot's
## `seed_value` under their label, idle the profile's hold, the station keepers the profile's cruise (the slot rebuilds them so).
static func built_as_default(b: AiBehaviour, seed_value: int, profile: AiProfile) -> bool:
	match b.id:
		&"ram":
			return (b as BehaviourRam)._seed == hash([seed_value, "ram"])
		&"evade":
			return (b as BehaviourEvade)._seed == hash([seed_value, "evade"])
		&"attack":
			return (b as BehaviourAttack)._seed == hash([seed_value, "attack"])
		&"idle":
			return (b as BehaviourIdle).hold == profile.idle_hold
		&"guard":
			return (b as BehaviourGuard).cruise_mps == profile.cruise_mps
		&"formation":
			return (b as BehaviourFormation).far_closure_mps == profile.cruise_mps + BehaviourFormation.FAR_EXTRA_MPS
		&"rally":
			return (b as BehaviourRally).closure_mps == profile.cruise_mps + BehaviourRally.EXTRA_MPS
	return true


## The `TIE_ORDER` place of a behaviour a native brain stands in for, by its class, or -1 for any other.
static func native_kind_of(b: AiBehaviour) -> int:
	var script: Script = b.get_script()
	var kind: int = NATIVE_CLASSES.find(script.get_global_name()) if script != null else -1
	return kind if kind >= 0 and b.id == TIE_ORDER[kind] else -1


## `AiProfile` as the host takes it: the nine weights by `TIE_ORDER`, then stickiness, emergency_margin, min_dwell_s,
## retreat_below, retreat_within_m, cruise_mps, aim_error_deg, fires, slashing, idle_hold, fight_odds.
static func native_profile(p: AiProfile) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for id: StringName in TIE_ORDER:
		out.append(p.weight(id))
	out.append_array([p.stickiness, p.emergency_margin, p.min_dwell_s, p.retreat_below, p.retreat_within_m, p.cruise_mps,
			p.aim_error_deg, 1.0 if p.fires else 0.0, 1.0 if p.slashing else 0.0, 1.0 if p.idle_hold else 0.0,
			float(p.fight_odds)])
	return out


## `RaiderTactics` as the host takes it, in field order; a pilot never opens fire from beyond its weapon's `reach_m` (a
## lance's range).
static func native_tactics(t: RaiderTactics, reach_m: float = INF) -> PackedFloat64Array:
	return PackedFloat64Array([t.closing_far_mps, t.closing_near_mps, t.near_range_m, t.face_lead_delta_v_mps, minf(t.fire_range_m, reach_m),
			t.fire_cone_deg, t.fire_miss_m, t.break_range_m, t.max_time_on_target_s, t.break_speed_mps, t.break_duration_s,
			t.extend_min_s, t.extend_range_m, t.max_speed_mps])


## The behaviours as kinds (`TIE_ORDER` places), in their order.
static func native_kinds(list: Array[AiBehaviour]) -> PackedByteArray:
	var out := PackedByteArray()
	for b: AiBehaviour in list:
		out.append(TIE_ORDER.find(b.id))
	return out


## `ShipCapability` as the host takes it: a_main, a_retro, a_rcs x and y, the rate maxima, the angular acceleration maxima.
static func native_capability(cap: ShipCapability) -> PackedFloat64Array:
	return PackedFloat64Array([cap.a_main, cap.a_retro, cap.a_rcs.x, cap.a_rcs.y, cap.rate_max_rad.x, cap.rate_max_rad.y,
			cap.rate_max_rad.z, cap.alpha_max_rad.x, cap.alpha_max_rad.y, cap.alpha_max_rad.z])


func _mark_reach(c: AiContext) -> void:
	_pushed_reach_ship = c.reach_ship
	_pushed_reach = Vector2(c.reach_out_m, c.reach_back_m)
	_pushed_reach_place = c.reach_place


## Pushes everything of `ctx` the slot keeps: the wing, the objective, the guard post and the route.
static func native_push_context(host: Object, slot: int, ctx: AiContext) -> void:
	var link: UniversePos = ctx.leader_link_position
	host.set_wing(slot, ctx.order, ctx.leader_id, ctx.leader_target_id, ctx.engage_radius_m, ctx.has_slot, ctx.slot_offset,
			ctx.wing_ids, link != null, link.x if link != null else 0.0, link.y if link != null else 0.0,
			link.z if link != null else 0.0, ctx.leader_link_velocity)
	host.set_flight(slot, ctx.cover, ctx.cohesion_m, ctx.rejoined_m)
	host.set_leash(slot, ctx.leash_m)
	host.set_capital_abort(slot, ctx.capital_abort)
	host.set_carrier_wing(slot, ctx.carrier_wing)
	host.set_reach(slot, ctx.reach_ship, ctx.reach_out_m, ctx.reach_back_m, ctx.reach_place)
	host.set_catch_up(slot, ctx.catch_up_m, ctx.catch_up_mps)
	host.set_form_fire(slot, ctx.form_engage_m, ctx.form_leash_m, ctx.form_off_slot_s)
	host.set_objective(slot, ctx.objective_name)
	_push_guard(host, slot, ctx)
	_push_route(host, slot, ctx.route)


static func _push_guard(host: Object, slot: int, ctx: AiContext) -> void:
	var post: UniversePos = ctx.guard_post
	host.set_guard(slot, post != null, post.x if post != null else 0.0, post.y if post != null else 0.0,
			post.z if post != null else 0.0, ctx.guard_name, ctx.guard_offset, ctx.guard_radius_m)


static func _push_route(host: Object, slot: int, route: Route) -> void:
	if route == null:
		host.clear_route(slot)
		return
	var points := PackedFloat64Array()
	var demos := PackedByteArray()
	for i: int in route.count():
		var w: Route.Waypoint = route.waypoint(i)
		points.append_array([w.position.x, w.position.y, w.position.z, w.hold_s])
		demos.append(Manoeuvres.NAMES.find(w.demo) + 1 if w.demo != &"" else 0)
	host.set_route(slot, points, demos, route.cruise_mps, route.pace_id, route.loop, route.yield_to_attack)
	if route.lane:
		var attitudes := PackedFloat64Array()
		for i: int in route.count():
			var w: Route.Waypoint = route.waypoint(i)
			attitudes.append_array([w.face.x, w.face.y, w.face.z, w.spin.x, w.spin.y, w.spin.z, w.roll])
		host.set_route_lane(slot, attitudes, route.lane_arrival_m)
