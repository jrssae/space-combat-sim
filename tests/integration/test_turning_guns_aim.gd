extends TestSteps
## Every capital's guns that turn are seen to turn, under the computer and under the player: with a hostile hull abeam each drawn barrel comes
## round and lifts onto it, and each shot leaves a drawn muzzle along its barrel. A gun that swings with its barrels part of the hull's mesh
## is in `STILL`, so a new one is noticed.

## The hulls whose guns turn and fire at ships, with how many of them each has. The Narn stations' wait for an attacker (`test_narn_jadul`,
## `test_narn_jastat`), and the Drakh carrier's stand in housings (`test_drakh_carrier`).
const TURNING: Dictionary[StringName, int] = {
	&"ea_nova": 10, &"ea_omega": 16, &"ea_hyperion": 6, &"ea_warlock": 24, &"centauri_primus": 8, &"centauri_primus_driver": 6}
## Guns that aim with their barrels drawn still, by hull and weapon: how far each swings off its line, deg.
const STILL: Dictionary[StringName, Dictionary] = {
	&"brakiri_avioki": {"brakiri_pulse_laser": 15.0}, &"centauri_vorchan": {"centauri_light_particle": 30.0},
	&"centauri_vorchan_ii": {"centauri_light_particle": 30.0}, &"varn_exile": {"exile_light_gun": 60.0},
	&"vree_xill": {"vree_antimatter": 10.0}, &"shadow_scout": {"shadow_scout_bolt": 180.0}}
const SPEED_UP: float = 4.0
## How far off the target each ship's side lies, m.
const ASIDE_M: float = 1900.0
## How far a shot may start from a drawn muzzle, and how far off its target's middle a barrel's line may pass, m.
const MUZZLE_NEAR_M: float = 3.5
const TARGET_M: float = 700.0

var main: Main = null


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	DebugConsole.flags.invulnerable = false
	_hurry(1.0)


func _hurry(times: float) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * times)
	Engine.time_scale = times
	Engine.max_physics_steps_per_frame = maxi(8, roundi(times))


func test_no_other_gun_aims_with_its_barrels_drawn_still() -> void:
	for type: StringName in ShipCatalog.types():
		if not ShipCatalog.is_capital(type):
			continue
		var cap: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "T", Vector3.ZERO)
		if cap == null:
			continue
		var still: Dictionary = {}
		for m: Dictionary in CapitalGunMounts.of_hardpoints(cap.hardpoints(), type):
			if m["kind"] == "turret" and not m.has("arc") and not m.has("crossing_m") and float(m["half_deg"]) > FlownWeapons.LOCKED_SWING_DEG:
				var swing: float = float(m["half_deg"]) if bool(m["on_axis"]) else 180.0
				still[m["weapon"]] = maxf(still.get(m["weapon"], 0.0), swing)
		assert_eq(still, STILL.get(type, {}), "%s: guns that swing unseen" % type)
		cap.free()


func _put(ship: Node3D, at: Vector3) -> void:
	main.world.spawn(ship, main.world.to_universe(at), Basis.IDENTITY)


# What `cap`'s turning guns did, filled in as it fires.
func _watch(cap: CapitalShip, target: CapitalShip) -> Dictionary:
	var seen: Dictionary = {"cap": cap, "target": target, "muzzle_m": 0.0, "miss_m": 0.0, "fired": {}, "turned": {}}
	CapitalGuns.of(main.world).shot_fired.connect(func(at: Vector3, weapon: String, ship_id: int) -> void:
		if ship_id != cap.get_instance_id():
			return
		var best: float = INF
		var line := Vector3.ZERO
		var mount: String = ""
		for pair: CapitalGunPair in cap.gun_pairs:
			if pair.turns_only or pair is CapitalGunCrest:
				continue
			var stands: Transform3D = cap.global_transform * pair.tilted(pair.aimed)
			for raw: Variant in TurretRig.entry_of(_rig(cap, pair.mount))["pitch_muzzles"]:
				var off_m: float = (stands * JsonFile.vec3(raw, Vector3.ZERO)).distance_to(at)
				if off_m < best:
					best = off_m
					line = -stands.basis.z
					mount = pair.mount
		if not _has_arc(cap, weapon):
			return
		seen["fired"][mount] = true
		seen["muzzle_m"] = maxf(seen["muzzle_m"], best)
		var to: Vector3 = target.global_position - at
		seen["miss_m"] = maxf(seen["miss_m"], (to - line * to.dot(line)).length() if to.dot(line) > 0.0 else INF))
	return seen


func _rig(cap: CapitalShip, mount: String) -> String:
	for entry: Dictionary in cap.hardpoints()["weapons"]:
		if str(entry["name"]) == mount:
			return str(entry["rig"])
	return ""


func _has_arc(cap: CapitalShip, weapon: String) -> bool:
	for entry: Dictionary in cap.hardpoints()["weapons"]:
		if str(entry.get("weapon", "")) == weapon and CapitalGunArcs.has_arc(entry):
			return true
	return false


func test_every_turning_gun_is_seen_to_aim_under_the_computer_and_the_player() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 0
	add_child_autofree(main)
	await _ticks(2)
	DebugConsole.flags.invulnerable = true
	var rest: Vector3 = main.world.rest_velocity()
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var all: Array[Dictionary] = []
	for type: StringName in TURNING:
		var middle: Vector3 = main.ship.global_position + Vector3(0.0, 15000.0 * (all.size() + 1), 0.0)
		var target: CapitalShip = CapitalShip.create(&"ea_nova", Factions.RAIDERS, "Target", rest)
		target.tier_exempt = true
		_put(target, middle + Vector3(0.0, 250.0, 0.0))
		target.set_course(Vector3.ZERO, rest)
		guns.hold(target, true)
		guns.hold_interceptors(target, true)
		target.damageable.invulnerable = true
		for flown: bool in [false, true]:
			var cap: CapitalShip = null
			if flown:
				if not FreeFlightShips.has(type):
					continue
				var c: Combatant = FlownCapital.build(type, main.world, Factions.EARTH_ALLIANCE, String(type))
				c.ship.console_owner = false
				cap = (c.ship as FlownCapital).capital
			else:
				cap = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), rest)
				cap.tier_exempt = true
			_put(cap.pilot if flown else cap, middle + Vector3((ASIDE_M + cap.half_extents().x) * (1.0 if flown else -1.0), 0.0, 0.0))
			cap.damageable.invulnerable = true
			CapitalBeams.of(main.world).hold(cap, true)
			if not flown:
				cap.set_course(Vector3.ZERO, rest)
			var turning: int = cap.hardpoints()["weapons"].filter(func(e: Dictionary) -> bool:
				return e["kind"] == "turret" and CapitalGunArcs.has_arc(e) and float(e["arc"]["from_deg"]) != float(e["arc"]["to_deg"])).size()
			assert_eq(turning, TURNING[type], "%s: guns that turn" % type)
			all.append(_watch(cap, target))
	_hurry(SPEED_UP)
	await _ticks(60 * 22)
	_hurry(1.0)
	for seen: Dictionary in all:
		var cap: CapitalShip = seen["cap"]
		var who: String = "%s (%s)" % [cap.type_id, "player" if cap.pilot != null else "computer"]
		gut.p("%s: %d guns fired, at most %.2f m from a drawn muzzle, the barrel's line %.0f m off the target's middle" % [who, seen["fired"].size(), seen["muzzle_m"], seen["miss_m"]])
		assert_gt(seen["fired"].size(), 1, "%s: its guns on that side fire" % who)
		assert_lt(seen["muzzle_m"], MUZZLE_NEAR_M, "%s: from a drawn muzzle" % who)
		assert_lt(seen["miss_m"], TARGET_M, "%s: along a barrel that points at the target" % who)
