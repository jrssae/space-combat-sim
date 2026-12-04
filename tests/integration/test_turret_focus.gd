extends GutTest
## The player's trigger over a turreted hull's turrets (M10-T100 follow-up, Q119: "auto plus trigger"), in the core: with the
## trigger held on a target, every turret that can bear on it fires at it; the others keep their own pick, and so do all of
## them with the trigger let go. A ship with no focus (every AI ship) runs exactly as before. A Saturn 4 transport holds still
## with one raider off each side; skips, saying why, without the Saturn 4's generated asset.

const TRANSPORT: StringName = &"saturn_4_transport"
const RAIDER: StringName = &"raider_fighter"
## Body frame (the Saturn at the origin, unturned): one raider off each side, a little below.
const STARBOARD := Vector3(450.0, -60.0, 0.0)
const PORT := Vector3(-450.0, -60.0, 0.0)
const TICKS: int = 240
## Long enough for each turret that bears to fire twice after its first shot: the first leaves while the turret still slews
## (the gate passes a miss as wide as the raider's contact radius), and a settled shot hits or misses on its spread's roll.
const AIMED_TICKS: int = 480


func _skipped() -> bool:
	if not MeshAssets.read_manifest(String(TRANSPORT)).has("turret"):
		pending("the Saturn 4 is not generated (scripts/gen_assets.sh), so it has no turrets")
		return true
	return false


## Nobody attacks it, so its turrets pick nothing; the trigger held on the port raider makes the ones that bear fire at it.
func test_a_held_trigger_makes_the_turrets_that_bear_fire_at_the_target() -> void:
	if _skipped():
		return
	var calm: Dictionary = await _hold(false, false)
	assert_eq(int(calm["shots"]), 0, "no attacker and no trigger: the turrets hold fire")
	var held: Dictionary = await _hold(false, true, false, AIMED_TICKS)
	assert_gt(int(held["on_port"]), 0, "a turret that bears on the port raider aims at it")
	assert_gt(int(held["shots"]), 0, "and fires")
	assert_gt(int(held["hits_port"]), 0, "its bolts land on the target")
	assert_lt(int(held["on_port"]), int(held["mounts"]), "a turret that cannot bear (the starboard flank) does not")


## The starboard raider attacks; the port raider is the player's target but the trigger is let go: the turrets keep their own pick.
func test_without_the_trigger_the_turrets_keep_their_own_targets() -> void:
	if _skipped():
		return
	var run: Dictionary = await _hold(true, false)
	assert_gt(int(run["on_starboard"]), 0, "a turret fights the attacker it picked")
	assert_eq(int(run["on_port"]), 0, "none turns to the player's target")
	assert_eq(int(run["hits_port"]), 0)
	var held: Dictionary = await _hold(true, true)
	assert_gt(int(held["on_port"]), 0, "with the trigger held the port side's turrets take the target")
	assert_gt(int(held["on_starboard"]), 0, "the starboard flank, which cannot bear on it, keeps fighting its attacker")


## An AI ship (no focus) runs byte for byte as it did, whatever focus another ship holds.
func test_an_ai_ship_is_unchanged() -> void:
	if _skipped():
		return
	var plain: Dictionary = await _hold(true, false)
	var other: Dictionary = await _hold(true, false, true)
	assert_eq(int(other["digest"]), int(plain["digest"]), "the turrets' aim, picks, gates and shots are the same")
	assert_eq(int(other["shots"]), int(plain["shots"]))
	assert_eq(int(other["focus_mismatch"]), 0, "every turret aims at its own pick")


# The Saturn and the two raiders, all still, for `ticks` ticks: the starboard raider an attacker when `attacked`, the trigger
# held on the port raider when `trigger`; `elsewhere` sets a focus on a body with no turrets instead. Counts the mounts that
# aimed at each raider, the shots, the hits on the port raider and the core's digest.
func _hold(attacked: bool, trigger: bool, elsewhere: bool = false, ticks: int = TICKS) -> Dictionary:
	await get_tree().process_frame
	await get_tree().physics_frame
	var scene: TurretScene = TurretScene.build(self, &"threaded", 1)
	var saturn: Combatant = scene.ship(TRANSPORT, Factions.EARTH_ALLIANCE, "SATURN", Vector3.ZERO, {}, 1, true)
	var starboard: Combatant = scene.ship(RAIDER, Factions.RAIDERS, "STARBOARD", STARBOARD)
	var port: Combatant = scene.ship(RAIDER, Factions.RAIDERS, "PORT", PORT)
	scene.attach()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var body: int = saturn.ship.get_instance_id()
	var port_id: int = port.ship.get_instance_id()
	var starboard_id: int = starboard.ship.get_instance_id()
	if trigger:
		scene.sim.core.set_turret_focus(body, port_id)
	if elsewhere:
		scene.sim.core.set_turret_focus(starboard_id, port_id)
	var on_port: Dictionary = {}
	var on_starboard: Dictionary = {}
	var mismatch: int = 0
	for t: int in ticks:
		if attacked:
			scene.sim.note_hit(body, starboard_id)
		await get_tree().physics_frame
		for m: TurretMount in saturn.turrets:
			var state: Dictionary = scene.state(m)
			var aimed: int = int(state["aimed_at"])
			if aimed == port_id:
				on_port[m] = true
			elif aimed == starboard_id:
				on_starboard[m] = true
			if not trigger and aimed != 0 and aimed != int(state["target"]):
				mismatch += 1
	var out: Dictionary = {"mounts": saturn.turrets.size(), "on_port": on_port.size(), "on_starboard": on_starboard.size(),
			"shots": scene.shots_total(), "hits_port": scene.hits_on(port, saturn), "focus_mismatch": mismatch,
			"digest": int(scene.sim.core.turret_digest())}
	gut.p("attacked %s, trigger %s, elsewhere %s: %s" % [attacked, trigger, elsewhere, out])
	await scene.free_scene(get_tree())
	return out
