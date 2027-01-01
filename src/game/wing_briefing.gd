class_name WingBriefing
extends RefCounted
## What each wing's pilots are told every tick, and what its rosters show. Each member's `AiContext` gets the wing's view: its
## order, the leader's id and selected target, the engage radius, its slot offset, the link to the leader that a member
## beyond sensor range flies on, and an AI flight's rules. Static; the director passes the wing's state per call.


## Briefs `wing`'s leader and members under `order` (`alive`: the leader leads; `detached`: the player is docking, so its
## wingmen break off). Returns the AI leader's context, or null when the leader is the player or down.
static func brief(wing: Wing, alive: bool, detached: bool, order: AiContext.Order, abort: bool, world: WorldFrame,
		flight_rules: FlightRules) -> AiContext:
	var leader_id: int = 0
	var target_id: int = 0
	var link: UniversePos = null
	var link_velocity := Vector3.ZERO
	if wing.leader != null and wing.leader.targetable != null and not detached:
		leader_id = wing.leader.targetable.get_instance_id()
	if alive:
		var ship: Ship = wing.leader.ship
		target_id = ship.targeting.selected_id()
		if world != null:
			link = world.to_universe(ship.global_position)
		link_velocity = WorldFrame.against_rest(world, ship.linear_velocity)
	var ids := PackedInt64Array()
	if wing.leader != null and wing.leader.targetable != null and alive:
		ids.append(wing.leader.targetable.get_instance_id())
	for member: Combatant in wing.members():
		if member.targetable != null and not wing.is_away(member):
			ids.append(member.targetable.get_instance_id())
	var leader_pilot: AiPilot = pilot_of(wing.leader) if alive else null
	if leader_pilot != null and leader_pilot.context.carrier_wing:
		leader_pilot = null  # it leaves with its carrier, which says where it flies
	if leader_pilot != null:
		_set_wing_ids(leader_pilot.context, ids, wing.leader)
		leader_pilot.context.capital_abort = abort
		# An AI flight's lead knows where its wingmen count as back, so with nothing to do it waits for them instead of
		# stopping dead. No cohesion distance: a later flight's lead forms on the squadron's first lead off any leash.
		var lead_flight: bool = wing.flight > 0 and not wing.leader.is_player
		leader_pilot.context.rejoined_m = flight_rules.rejoined_m if lead_flight else 0.0
	for member: Combatant in wing.members():
		if wing.is_away(member):
			continue
		var ctx: AiContext = pilot_of(member).context
		if ctx.carrier_wing:
			continue
		_set_wing_ids(ctx, ids, member)
		ctx.capital_abort = abort
		ctx.order = order
		ctx.leader_id = leader_id
		ctx.leader_target_id = target_id
		ctx.engage_radius_m = wing.engage_radius_m
		ctx.has_slot = not detached
		ctx.slot_offset = wing.slot_offset(wing.slot_of(member))
		ctx.leader_link_position = link
		ctx.leader_link_velocity = link_velocity
		# An AI flight's wingmen cover their flight and stay near their lead; the player's own follow its orders.
		var ai_flight: bool = wing.flight > 0 and alive and not wing.leader.is_player
		ctx.cover = ai_flight
		ctx.cohesion_m = flight_rules.cohesion_m if ai_flight else 0.0
		ctx.rejoined_m = flight_rules.rejoined_m if ai_flight else 0.0
		# An evading wingman of a flight, or of a wing told to form up, turns back at the cohesion distance.
		var forming: bool = order == AiContext.Order.FORM_ON_ME or order == AiContext.Order.FORM_HOLD_FIRE
		ctx.leash_m = flight_rules.cohesion_m if ai_flight or (alive and forming) else 0.0
		# Far off its slot (a respawn, a gate, a recall) it closes fast and brakes in time.
		ctx.catch_up_m = flight_rules.catch_up_beyond_m
		ctx.catch_up_mps = minf(flight_rules.catch_up_mps, member.ship.spec.assist_speed_max_mps) if member.ship.spec != null \
				else flight_rules.catch_up_mps
		# FORM ON ME is weapons free near the player; not while the wing follows the player through a gate.
		var weapons_free: bool = order == AiContext.Order.FORM_ON_ME and alive and not wing.jumping
		ctx.form_engage_m = flight_rules.form_engage_m if weapons_free else 0.0
		ctx.form_leash_m = flight_rules.form_leash_m if weapons_free else 0.0
		ctx.form_off_slot_s = flight_rules.form_off_slot_s if weapons_free else 0.0
		if alive and wing.leader.is_player:
			member.ship.running_lights = wing.leader.ship.running_lights
	return leader_pilot.context if leader_pilot != null else null


# `ids` without `self_ship`'s own.
static func _set_wing_ids(ctx: AiContext, ids: PackedInt64Array, self_ship: Combatant) -> void:
	var own: int = self_ship.targetable.get_instance_id() if self_ship.targetable != null else 0
	var mates := PackedInt64Array()
	for id: int in ids:
		if id != own:
			mates.append(id)
	ctx.wing_ids = mates  # assigned whole: the context notes the change for a pilot the host steps


## The `AiPilot` a member flies under, or null.
static func pilot_of(member: Combatant) -> AiPilot:
	if member == null or member.driver == null:
		return null
	return member.driver.brain as AiPilot


## Whether a ship still counts for its wing: active, or flying as a low-attention tier row and not destroyed.
static func in_play(c: Combatant) -> bool:
	if c.damageable == null:
		return false
	if c.damageable.is_active():
		return true
	var body: Node3D = c.damageable.body()
	if body != null and body.is_inside_tree() and body.get_tree().paused:
		# Nobody moves while the game stands still, which takes nobody out of play: only a parked ship is switched off.
		return body.is_visible_in_tree() and body.process_mode != Node.PROCESS_MODE_DISABLED and not c.damageable.hull.destroyed
	return (
		is_instance_valid(c.ship) and c.ship.is_inside_tree() and c.ship.is_tier_parked()
		and not c.damageable.hull.destroyed
	)


## Whether `wing`'s leader flies and counts for the wing.
static func leader_alive(wing: Wing) -> bool:
	var leader: Combatant = wing.leader
	return leader != null and is_instance_valid(leader.ship) and in_play(leader)


## One row per member of `wing`, in slot order: `callsign`, `slot`, `hull` (0..1), `behaviour` and `state`.
static func roster(wing: Wing) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for member: Combatant in wing.members():
		var d: Dictionary = member.driver.brain.describe() if pilot_of(member) != null else {}
		out.append({"callsign": member.display_name, "slot": wing.slot_of(member),
				"hull": member.damageable.hull.fraction() if member.damageable != null else 0.0,
				"behaviour": _activity(wing, member, d), "state": str(d.get("state", "none"))})
	return out


## The HUD roster of `wing`, one row per slot flown or lost, in slot order: `callsign`, `hull`, `behaviour`, `target` and
## `down`. A lost slot reads `down` under the callsign of the wingman that went down (the hole it left, at the back once the
## wing closed up) until a replacement takes it; a slot never flown is left out.
static func hud_roster(wing: Wing) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot: int in range(1, wing.size + 1):
		var member: Combatant = wing.member_at(slot)
		if member == null:
			if wing.is_lost(slot):
				out.append({"callsign": wing.lost_callsign(slot), "hull": 0.0, "behaviour": "", "target": "", "down": true})
			continue
		var d: Dictionary = member.driver.brain.describe() if pilot_of(member) != null else {}
		out.append({"callsign": member.display_name,
				"hull": member.damageable.hull.fraction() if member.damageable != null else 0.0,
				"behaviour": _activity(wing, member, d), "target": str(d.get("target", "")), "down": false})
	return out


# What a roster row says a member is doing: its pilot's behaviour, or `docking` on its way to the docking bay and `docked`
# while it is inside, whatever the docking pilot flies meanwhile; `holding` while it is stopped under the order to hold
# position.
static func _activity(wing: Wing, member: Combatant, described: Dictionary) -> String:
	var docking: String = wing.dock_status(member)
	if not docking.is_empty():
		return docking
	var behaviour: String = str(described.get("behaviour", "none"))
	if wing.leader_away and (behaviour == "follow_path" or behaviour == "idle"):
		# Broken off while the leader docks, with nothing to fight: holding its fire, or standing by.
		return "holding" if wing.holds_fire() else "standing_by"
	return "holding" if str(described.get("state", "")) == "holding" else behaviour
