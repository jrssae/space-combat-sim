extends TestSteps
## The Drakh raider (200 m) in the real main scene, on its generated asset: it spawns from its catalog entry as a cruiser with one beam
## in its nose tip and no plume; the beam is teal, burns steadily on what it touches while pulses travel along it, and flashes where it
## strikes; its brain turns its bow to a warship and lands the beam; the hull heals as the Drakh ships do.

const RAIDER: StringName = &"drakh_raider"
const DRAKH: StringName = &"drakh"

var main: Main
var _tier_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)  # every ship here a real body
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


# A capital `ahead_m` along the player's nose, its bow along the player's turned by `yaw_deg`; it holds still, or its brain flies it.
func _spawn(type: StringName, faction: StringName, ahead_m: float, yaw_deg: float = 0.0, brain: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	var basis: Basis = nose.rotated(nose.y, deg_to_rad(yaw_deg))
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), basis)
	if not brain:
		cap.set_course(-basis.z, rest)
	return cap


# A silent Hyperion that cannot die, to be shot at.
func _target(ahead_m: float) -> CapitalShip:
	var cap: CapitalShip = _spawn(&"ea_hyperion", Factions.EARTH_ALLIANCE, ahead_m)
	if cap != null:
		cap.damageable.invulnerable = true
		CapitalGuns.of(main.world).hold(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
	return cap


func test_it_spawns_as_a_cruiser_with_one_beam_in_its_nose_tip_and_no_plume() -> void:
	var cap: CapitalShip = _spawn(RAIDER, DRAKH, 3000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq([cap.faction, cap.capital_class], [DRAKH, &"cruiser"])
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(RAIDER))["hull"]), "the loadout's hull points")
	assert_eq(cap.damage.sections.size(), 9)
	var mounts: Array[Dictionary] = BeamMounts.of_hardpoints(cap.hardpoints(), RAIDER)
	assert_eq(mounts.map(func(m: Dictionary) -> String: return m["weapon"]), ["drakh_raider_beam"])
	assert_eq(mounts[0]["forward"], Vector3.FORWARD)
	assert_true(CapitalGunMounts.of_hardpoints(cap.hardpoints(), RAIDER).is_empty(), "no other weapon")
	assert_null(CapitalPlumes.of(cap).multimesh, "no plume: its lights are its drive")
	assert_almost_eq(cap.spec.engine_idle_glow, 0.2, 1e-6)
	assert_eq(CapitalData.healing_rule(RAIDER), CapitalData.healing_rule(&"isa_whitestar"), "it heals at the half rate")


func test_its_teal_beam_burns_steadily_while_pulses_travel_along_it() -> void:
	var cap: CapitalShip = _spawn(RAIDER, DRAKH, 1000.0)
	var enemy: CapitalShip = _target(4000.0)
	if cap == null or enemy == null:
		return
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var draw: BeamDraw = BeamDraw.of(main.world)
	var spec: WeaponSpec = BeamMounts.of_hardpoints(cap.hardpoints(), RAIDER)[0]["spec"]
	assert_gt(minf(spec.bolt_color.g, spec.bolt_color.b), 4.0 * spec.bolt_color.r, "teal")
	var ticks: Array[float] = []
	enemy.damageable.hits_landed.connect(func(summary: HitSummary) -> void: ticks.append(summary.damage / float(summary.hits)))
	var on_s: Array[float] = []
	var seen: Dictionary = {}
	for k: int in 60 * 12:
		await get_tree().physics_frame
		var lines: Array[BeamDraw.Line] = draw.lines_shown()
		if lines.is_empty():
			if not on_s.is_empty():
				break
			continue
		on_s.append(lines[0].on_s)
		seen["flash"] = lines[0].flash_m > lines[0].width_m
		seen["strike"] = lines[0].strike_m > 0.0
	assert_almost_eq(float(on_s.size()) / 60.0, spec.beam_on_s, 0.05, "on for its time")
	assert_almost_eq(on_s[-1] if not on_s.is_empty() else 0.0, spec.beam_on_s, 0.05, "the pulses' clock runs with it from 0")
	assert_eq(on_s[0] if not on_s.is_empty() else -1.0, 0.0)
	assert_eq(seen, {"flash": true, "strike": true})
	assert_gt(ticks.size(), 150, "it lands on every tick")
	assert_almost_eq(ticks.min(), ticks.max(), 1e-6, "the same on each: a pulse adds nothing")
	assert_almost_eq(ticks.max(), spec.beam_dps * BeamMounts.damage_scale(RAIDER, spec) / 60.0, 1e-6)
	assert_eq(beams.beams_of(cap).size(), 1)


func test_its_brain_turns_its_bow_to_a_warship_and_lands_the_beam() -> void:
	var enemy: CapitalShip = _target(5000.0)
	var cap: CapitalShip = _spawn(RAIDER, DRAKH, 2000.0, 90.0, true)
	if cap == null or enemy == null:
		return
	var landed: Array[int] = [0]
	enemy.damageable.hits_landed.connect(func(summary: HitSummary) -> void: landed[0] += summary.hits if summary.last_shooter == cap.get_instance_id() else 0)
	for k: int in 60 * 40:
		await get_tree().physics_frame
		if landed[0] > 60:
			break
	assert_gt(landed[0], 60, "a second of its beam and more")
	var to: Vector3 = (enemy.global_position - cap.global_position).normalized()
	assert_gt(-cap.global_basis.z.dot(to), 0.9, "with its bow on it")
