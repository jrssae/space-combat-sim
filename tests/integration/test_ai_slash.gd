extends GutTest
## AC26, the slashing pass in Jolt (M3-T18, Q19): a Starfury on the `ally_starfury` profile, its pilot a rookie (who slashes on every run), flies the slashing pass and
## chase against a straight-flying drone; the same pilot with the pass turned off (`AiProfile.slashing` false) flies the
## standard gun run on the same seed, 10 km away in the same world. Over 60 s each of them has the drone inside its fire
## gate (range, cone and miss distance, measured here from the ship's muzzles, nose and the intercept lead) for most of the time,
## and the slashing one fires within 1 s of its first closest approach. Real ships, Jolt and the real drivers; sim time sped up.

const STARFURY_SPEC: String = "res://assets/ships/starfury_aurora.tres"
const RAIDER_SPEC: String = "res://assets/ships/raider_delta_v.tres"
const SPEED_UP: float = 2.0
const RUN_S: float = 60.0
const SEED: int = 1919
## A pilot of this skill flies every run as a slashing pass.
const ROOKIE_SKILL: float = 0.2
const APART_M: float = 10000.0
## The least time either pilot has the drone in its fire gate, of `RUN_S`.
const LEAST_GATE_S: float = 45.0

var _scale_backup: float = 1.0


func before_each() -> void:
	_scale_backup = Engine.time_scale
	ContactScan.invalidate()


func after_each() -> void:
	Engine.time_scale = _scale_backup
	ContactScan.invalidate()


func _ship(world: WorldFrame, projectiles: Node3D, spec_path: String, faction: StringName, ship_name: String, at: Vector3,
		velocity: Vector3) -> Combatant:
	var c: Combatant = ShipAssembly.build(load(spec_path) as ShipSpec, world, projectiles, {
		ShipAssembly.OPT_FACTION: faction,
		ShipAssembly.OPT_DISPLAY_NAME: ship_name,
		ShipAssembly.OPT_FORCE_ASSIST: true,
		ShipAssembly.OPT_AI: true,
	})
	world.spawn(c.ship, world.to_universe(at))
	c.ship.linear_velocity = velocity
	c.damageable.hull = HullHealth.new(1.0e6)
	return c


## A rookie, balanced Starfury pilot 2 km behind a drone flying straight at 60 m/s; `slashing` false flies the standard run.
func _setup(world: WorldFrame, projectiles: Node3D, at: Vector3, slashing: bool, tag: String) -> Dictionary:
	var drone: Combatant = _ship(world, projectiles, RAIDER_SPEC, Factions.RAIDERS, "DRONE %s" % tag, at, Vector3(60.0, 0.0, 0.0))
	var hunter: Combatant = _ship(world, projectiles, STARFURY_SPEC, Factions.EARTH_ALLIANCE, "ALPHA %s" % tag,
			at + Vector3(0.0, 0.0, 2000.0), Vector3.ZERO)
	var profile := (AiProfile.load_named(&"ally_starfury") as AiProfile).duplicate() as AiProfile
	profile.slashing = slashing
	var pilot := AiPilot.new(profile, SEED, [] as Array[AiBehaviour], AiTemperament.new(ROOKIE_SKILL, 0.5))
	hunter.driver.brain = pilot
	return {"drone": drone, "hunter": hunter, "pilot": pilot, "gate_s": 0.0, "closest_m": INF, "closest_at_s": -1.0,
			"fire_times": [], "passed": false}


# The fire gate as the brains apply it, measured from the ship: the intercept lead from the mean muzzle, the nose's angle off
# it, the cone capped by the miss distance at this range, inside the fire range.
func _in_gate(run: Dictionary) -> bool:
	var hunter: Combatant = run["hunter"]
	var drone: Combatant = run["drone"]
	var tactics: RaiderTactics = (run["pilot"] as AiPilot).profile.tactics
	var muzzle := Vector3.ZERO
	var muzzles: Array[Transform3D] = hunter.ship.get_muzzle_transforms()  # a lean ship has no marker nodes (M4-T35)
	for m: Transform3D in muzzles:
		muzzle += hunter.ship.global_transform * m.origin
	muzzle /= float(muzzles.size())
	var lead: Dictionary = InterceptMath.solve(muzzle, hunter.ship.linear_velocity, drone.ship.global_position,
			drone.ship.linear_velocity, hunter.cannon.weapon.muzzle_speed_mps, hunter.cannon.weapon.lifetime_s)
	if not bool(lead["ok"]):
		return false
	var range_m: float = hunter.ship.global_position.distance_to(drone.ship.global_position)
	var off_deg: float = rad_to_deg(hunter.ship.forward().angle_to(lead["aim_dir"] as Vector3))
	var cone_deg: float = minf(tactics.fire_cone_deg, rad_to_deg(atan(tactics.fire_miss_m / range_m)))
	return range_m < tactics.fire_range_m and off_deg < cone_deg


func _sample(run: Dictionary, dt: float, t: float) -> void:
	if _in_gate(run):
		run["gate_s"] = float(run["gate_s"]) + dt
	var range_m: float = (run["hunter"] as Combatant).ship.global_position.distance_to((run["drone"] as Combatant).ship.global_position)
	if not bool(run["passed"]):
		if range_m < float(run["closest_m"]):
			run["closest_m"] = range_m
			run["closest_at_s"] = t
		elif range_m > float(run["closest_m"]) + 50.0:
			run["passed"] = true  # the first closest approach is behind it


func test_the_slashing_pass_and_the_standard_run_both_keep_the_drone_in_the_gate() -> void:
	var world := WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	var projectiles := Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	var slashing: Dictionary = _setup(world, projectiles, Vector3(APART_M / 2.0, 0.0, 0.0), true, "S")
	var standard: Dictionary = _setup(world, projectiles, Vector3(-APART_M / 2.0, 0.0, 0.0), false, "N")
	(slashing["hunter"] as Combatant).cannon.shot_fired.connect(func(_i: int, _at: Vector3) -> void:  # on either bolt path (M4-T35)
		(slashing["fire_times"] as Array).append(SimClock.now()))  # an Array: a reference, unlike a packed array
	var t0: float = SimClock.now()
	var ticker := PhysicsTicker.new()
	ticker.on_tick = func() -> void:
		var dt: float = Engine.time_scale / float(Engine.physics_ticks_per_second)
		_sample(slashing, dt, SimClock.now())
		_sample(standard, dt, SimClock.now())

	add_child_autofree(ticker)
	Engine.time_scale = SPEED_UP
	while SimClock.now() - t0 < RUN_S:
		await get_tree().physics_frame
	Engine.time_scale = 1.0
	var slash := (slashing["pilot"] as AiPilot).behaviour(&"attack") as BehaviourAttack
	assert_true(slash.uses_slash, "a rookie slashes")
	assert_false(((standard["pilot"] as AiPilot).behaviour(&"attack") as BehaviourAttack).uses_slash, "turned off: the standard run")
	gut.p("slashing: %.1f s in the gate (%d passes, %s); standard: %.1f s; first closest approach %.0f m at %.1f s" % [
			slashing["gate_s"], slash.passes, (slashing["pilot"] as AiPilot).describe()["state"], standard["gate_s"], slashing["closest_m"],
			float(slashing["closest_at_s"]) - t0])
	assert_gt(float(standard["gate_s"]), LEAST_GATE_S, "the standard run stays on target")
	assert_gt(float(slashing["gate_s"]), LEAST_GATE_S, "so does the slashing pilot")
	var near: bool = false
	for t: float in slashing["fire_times"] as Array:
		near = near or absf(t - float(slashing["closest_at_s"])) <= 1.0
	assert_true(near, "it fired within 1 s of its first closest approach")


## Whether `pilot` flies its first run on a hostile 2 km ahead as a slashing pass.
func _slashes(native: NativeThink, pilot: AiPilot) -> bool:
	var target := Contact.new()
	target.id = 5
	target.relation = Factions.Relation.HOSTILE
	target.position = Vector3(0.0, 0.0, -2000.0)
	target.is_ship = true
	target.bounding_radius = 8.0
	var p := Perception.new()
	p.contacts = [target]
	native.think(pilot, p, 1.0 / 60.0)
	assert_eq(pilot.wanted_target_id, 5, "it goes for the hostile")
	return (pilot.behaviour(&"attack") as BehaviourAttack).uses_slash


func _attacker(profile_name: StringName, seed_value: int, skill: float) -> AiPilot:
	return AiPilot.new(AiProfile.load_named(profile_name), seed_value, [BehaviourAttack.new()], AiTemperament.new(skill, 0.5))


func test_every_skill_slashes_rookies_always_and_profiles_may_opt_out() -> void:
	var native := NativeThink.new()
	var rookies: int = 0
	var aces: int = 0
	for s: int in 200:
		rookies += 1 if _slashes(native, _attacker(&"raider", s, ROOKIE_SKILL)) else 0
		aces += 1 if _slashes(native, _attacker(&"raider", s, 0.95)) else 0
	assert_eq(rookies, 200, "a rookie always slashes")
	assert_between(aces, 70, 130, "about half of an ace's runs are slashing passes (%d of 200)" % aces)
	for profile_name: StringName in [&"instructor", &"civilian"]:
		assert_false(AiProfile.load_named(profile_name).slashing, "%s never slashes" % profile_name)
	var opted := (AiProfile.load_named(&"raider") as AiProfile).duplicate() as AiProfile
	opted.slashing = false
	for s: int in 20:
		assert_false(_slashes(native, AiPilot.new(opted, s, [BehaviourAttack.new()], AiTemperament.new(ROOKIE_SKILL, 0.5))),
				"a profile without the pass flies the standard run")
	var live := _attacker(&"raider", 1, 0.95)
	live.set_temperament(AiTemperament.new(ROOKIE_SKILL, 0.5))
	assert_true(_slashes(native, live), "retuned live")
