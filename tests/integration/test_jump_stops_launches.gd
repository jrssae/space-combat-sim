extends TestSteps
## A jump of the player's stops the launches of the player's wings, on the real main scene: whoever has not left a bay yet stays aboard,
## ready, the HUD and the radio say so once a jump, and a new order is refused until the jump is over or called off. So it is at Babylon 5's
## Cobra bays, in a carrier the player flies, whatever its jump is, and for an allied carrier that leaves by itself. The station's own
## defense goes on launching.

const FURY: StringName = &"starfury_aurora"
const Phase = LaunchSequence.Phase

var main: Main = null
var cap: CapitalShip = null
var _saved: Dictionary = {}


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	for key: StringName in [FreeFlightShips.SETTING, FreeFlightLivery.SETTING]:
		_saved[key] = Settings.get_value(key)
	Settings.set_value(FreeFlightShips.SETTING, String(FURY))
	Settings.set_value(FreeFlightLivery.SETTING, "")


func after_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = false
	for key: StringName in _saved:
		Settings.set_value(key, _saved[key])


func _start(type: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.ally_pool_size = 24 if type == FURY else 2
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	cap = (main.ship as FlownCapital).capital if main.ship is FlownCapital else null


# Far from the station, whose gate and traffic keep a jump point from opening.
func _far_off() -> void:
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + main.ship.global_basis.z * 30000.0))
	await _ticks(3)


# The player waits in front of the gate, a run-in away from it.
func _to_gate(away_m: float) -> Jumpgate:
	var gate: Jumpgate = main.gates.gate()
	main.world.return_home()
	await _ticks(2)
	main.ship.reset_to(Transform3D(Basis.looking_at(gate.global_basis * gate.departure_forward, gate.global_basis.y),
			gate.global_transform * Vector3(0.0, 0.0, -away_m)))
	await _ticks(2)
	assert_true(main.ship.targeting.select_id(gate.targetable.get_instance_id()))
	return gate


func _launch(wing: String) -> bool:
	return bool(main.station_commands.run(&"launch", wing)["ok"])


func _rows() -> Dictionary:
	var out: Dictionary = {}
	for row: Dictionary in main._build_hud_input().ship_rows:
		out[row["label"]] = row["state"]
		assert_false(String(row["label"]).ends_with(" WING") and bool(row["down"]), "%s is not down" % row["label"])
	return out


func _phases(wing: String) -> Array:
	for launch: Dictionary in main.launches.launches:
		if launch["wing"] == wing:
			return (launch["seq"] as LaunchSequence).fighters.map(func(f: Dictionary) -> int: return f["phase"])
	return []


# Every line said from now on, by its text, those that wait for their turn on the radio too.
func _listen() -> Array:
	var heard: Array = []
	main.station_commands.queue.clear()
	main.station_commands.queue.started.connect(func(_ticket: int, line: DialogBook.Line) -> void: heard.append(line.text))
	return heard


# The radio has time for all that waits.
func _heard_out(heard: Array) -> Array:
	main.station_commands.queue.tick(60.0)
	return heard


func _count(heard: Array, text: String) -> int:
	return heard.filter(func(line: String) -> bool: return line.contains(text)).size()


func test_the_gate_keeps_babylon_5s_waiting_fighters_aboard() -> void:
	await _start(FURY)
	if main.far_props.station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	var gate: Jumpgate = await _to_gate(1800.0)
	assert_true(_launch("alpha"))
	assert_true(_launch("beta"))
	assert_eq(main.launches.launch_wing("zeta", 6), "", "the station's own defense")
	for i: int in 1800:
		if _phases("alpha").any(func(p: int) -> bool: return p >= Phase.DROPPING):
			break
		await _ticks(1)
	var on_rail: int = _phases("alpha").filter(func(p: int) -> bool: return p >= Phase.DROPPING).size()
	assert_between(on_rail, 1, 10)
	var beta_gone: int = _phases("beta").filter(func(p: int) -> bool: return p >= Phase.DROPPING).size()
	var zeta: int = _phases("zeta").size()
	var heard: Array = _listen()
	assert_eq(main.gates.start_jump(gate), "")
	await _ticks(3)
	assert_eq(main.launches.wings.aboard("alpha"), 11 - on_rail, "ready in the bay")
	assert_eq(main.launches.wings.aboard("beta"), 12 - beta_gone)
	assert_eq(main.wings.player_wing().members().size(), on_rail)
	assert_eq(_phases("zeta").size(), zeta, "the defense goes on")
	await _ticks(15)
	assert_eq([_rows().get("ALPHA WING"), _rows().get("BETA WING")], [CapitalStatus.CANCELED, CapitalStatus.CANCELED])
	assert_string_starts_with(_rows().get("ZETA WING", ""), "LAUNCHING ")
	for row: Dictionary in main._build_hud_input().roster:
		assert_false(bool(row["down"]), "%s was not shot down" % row["callsign"])
	assert_false(_launch("delta"), "no new launch")
	assert_eq(main.launches.wings.aboard("delta"), 12)
	# Called off: all of it works again, with the right counts.
	main.gates.cancel_jump()
	await _ticks(ceili(60.0 * JumpLaunchStop.SHOWN_S) + 20)
	assert_eq(_rows(), {}, "no count stays behind")
	assert_eq(_count(_heard_out(heard), "cancel the launch"), 1, str(heard))
	for i: int in 900:
		if not main.launches.is_launching("alpha"):
			break
		await _ticks(1)
	assert_true(_launch("alpha"), main.station_commands.last_line)
	assert_eq(main.launches.last_launch_size("alpha"), 11 - on_rail)
	assert_true(_launch("delta"))
	assert_eq(_phases("delta").size(), 12)
	# The next jump says it again.
	assert_eq(main.gates.start_jump(gate), "")
	await _ticks(20)
	assert_eq(_rows().get("DELTA WING"), CapitalStatus.CANCELED)
	assert_eq(main.launches.wings.aboard("delta"), 12)
	assert_eq(main.launches.wings.aboard("alpha"), 11 - on_rail)
	main.gates.cancel_jump()
	assert_push_error_count(0)


func test_a_repaired_wingman_stays_aboard_while_the_player_jumps() -> void:
	await _start(FURY)
	if main.far_props.station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	var gate: Jumpgate = await _to_gate(1800.0)
	assert_true(bool(main.station_commands.run(&"launch", "alpha", PackedStringArray(), 2)["ok"]))
	for i: int in 3000:
		if main.launches.launches.is_empty():
			break
		await _ticks(1)
	var wingman: Combatant = main.wings.player_wing().members()[0]
	assert_eq(main.docking.start_wingman(wingman), "")
	var entry: Dictionary = main.docking.passage.entry_named(wingman.display_name)
	main.docking.passage.dock_now(entry)
	assert_eq(main.gates.start_jump(gate), "")
	(entry["visit"] as DockVisit).enter(DockVisit.State.RELAUNCH)
	await _ticks(30)
	assert_true(main.launches.launches.is_empty(), "no bay launches it")
	assert_eq(main.wings.player_wing().members().size(), 1)
	assert_eq(main.launches.wings.tally("alpha")["out"], 2, "the player and one wingman")


func test_a_carrier_flown_through_the_gate_stops_with_nobody_out_yet() -> void:
	await _start(&"ea_hyperion")
	var gate: Jumpgate = await _to_gate(1800.0)
	assert_eq(main.gates.jump_refusal(gate), "")
	assert_true(main.own_ship.order_wings(cap, WingPage.LAUNCH, WingPage.ALL))
	var heard: Array = _listen()
	var out: int = cap.hangar.out_count()
	assert_eq(main.gates.start_jump(gate), "")
	await _ticks(20)
	await _is_stopped(heard, out)
	main.gates.cancel_jump()
	await _works_again(heard)


func test_its_own_jump_point_stops_them_from_the_call_on() -> void:
	await _start(&"ea_omega")
	await _far_off()
	assert_true(main.own_ship.order_wings(cap, WingPage.LAUNCH, 0))
	await _ticks(20)
	var out: int = cap.hangar.out_count()
	var heard: Array = _listen()
	assert_true(main.own_ship.order_jump(CapitalPage.JUMP_OPEN))
	await _ticks(20)
	await _is_stopped(heard, out)
	assert_true(main.own_ship.launches.is_jumping())
	# The pilot turns back: the point stands open still, and the wings may launch.
	if main.own_ship.jump.stage == OwnJumpPoint.Stage.CALLED:
		main.own_ship.jump.go()
	assert_eq(main.own_ship.jump.abort(), "")
	await _ticks(20)
	assert_eq(main.own_ship.jump.stage, OwnJumpPoint.Stage.OPEN)
	assert_true(main.own_ship.order_wings(cap, WingPage.LAUNCH, 1), main.own_ship.notice_text())
	assert_gt(int(WingPage.states(cap)[1]["launching"]), 0)
	# In after all: a jump of its own.
	assert_true(main.own_ship.order_jump(CapitalPage.JUMP_GO))
	await _ticks(20)
	assert_eq(int(WingPage.states(cap)[1]["launching"]) + cap.hangar.queued_count(), 0)
	assert_eq(_count(_heard_out(heard), "Cancel the launch"), 2, str(heard))
	main.own_ship.jump.cancel()
	await _works_again(heard)


func test_a_fading_ship_keeps_its_fighters_aboard() -> void:
	await _start(&"shadow_battlecrab_2000")
	assert_true(main.own_ship.order_wings(cap, WingPage.LAUNCH, WingPage.ALL))
	await _ticks(2)
	var heard: Array = _listen()
	var out: int = cap.hangar.out_count()
	assert_true(main.own_ship.order_fade(CapitalPage.FADE_OUT))
	await _ticks(20)
	await _is_stopped(heard, out)
	main.own_ship.fade.cancel()
	await _works_again(heard)


func test_the_racks_of_a_drakh_carrier_stop_too() -> void:
	await _start(&"drakh_carrier")
	await _far_off()
	var racks: WarshipRacks = WarshipRacks.of(cap)
	assert_gt(racks.launch(), 0)
	await _ticks(2)
	var heard: Array = _listen()
	assert_true(main.own_ship.order_jump(CapitalPage.JUMP_OPEN))
	await _ticks(20)
	assert_eq(racks._waiting, 0)
	assert_eq(racks.launch(-1, 7), 0)
	assert_eq(WingPage.states(cap)[7]["aboard"], 5, "they hang there still")
	assert_eq(_rows().get("%s WING" % racks.callsign(7).to_upper()), CapitalStatus.CANCELED)
	assert_eq(_count(_heard_out(heard), "Cancel the launch, we're jumping."), 1, str(heard))
	main.own_ship.jump.cancel()
	await _ticks(20)
	assert_gt(racks.launch(-1, 7), 0)


func test_an_allied_carrier_that_leaves_stops_what_it_launched_for_the_player() -> void:
	await _start(FURY)
	var ally: CapitalShip = _ally()
	await _ticks(10)
	assert_true(main.ship.targeting.select_id(ally.targetable.get_instance_id()))
	assert_true(bool(main.capital_orders.run(&"launch", "all")["ok"]), main.capital_orders.last_line)
	await _ticks(10)
	assert_gt(ally.hangar.queued_count(), 0)
	# The player's own jump is none of its business.
	var heard: Array = _listen()
	ally.hangar.form_to_jump(true)
	await _ticks(20)
	assert_eq(ally.hangar.queued_count(), 0)
	assert_true(_rows().values().any(func(state: String) -> bool: return state.ends_with(CapitalStatus.CANCELED)), str(_rows()))
	assert_eq(_count(_heard_out(heard), "Cancel the launch, we're jumping."), 1, str(heard))
	assert_false(bool(main.capital_orders.run(&"launch", "all")["ok"]))
	ally.hangar.form_to_jump(false)
	await _ticks(5)
	assert_true(bool(main.capital_orders.run(&"launch", "all")["ok"]), main.capital_orders.last_line)


func _ally() -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var ally: CapitalShip = CapitalShip.create(&"ea_nova", Factions.EARTH_ALLIANCE, "EAS Test", rest)
	main.world.spawn(ally, main.world.to_universe(main.ship.global_position + main.ship.global_basis.y * 3000.0), Basis.IDENTITY)
	ally.set_course(Vector3.ZERO, rest)
	return ally


# The flown carrier launches nobody more: those who wait are aboard, the rows say so, the captain said it once, and an order changes nothing.
func _is_stopped(heard: Array, out: int) -> void:
	assert_eq(cap.hangar.queued_count(), 0)
	assert_lte(cap.hangar.out_count(), out + cap.hangar.cradles.count(), "only those on their way out")
	assert_has(_rows().values(), CapitalStatus.CANCELED)
	var aboard: int = cap.hangar.fighters_aboard()
	assert_false(main.own_ship.order_wings(cap, WingPage.LAUNCH, WingPage.ALL))
	assert_string_contains(main.own_ship.notice_text(), "NO LAUNCH, JUMPING")
	await _ticks(20)
	assert_eq(cap.hangar.fighters_aboard(), aboard)
	assert_eq(_count(_heard_out(heard), "Cancel the launch, we're jumping."), 1, str(heard))


func _works_again(heard: Array) -> void:
	var said: int = _count(_heard_out(heard), "Cancel the launch")
	await _ticks(ceili(60.0 * JumpLaunchStop.SHOWN_S) + 20)
	assert_does_not_have(_rows().values(), CapitalStatus.CANCELED)
	assert_false(main.own_ship.launches.is_jumping())
	assert_true(main.own_ship.order_wings(cap, WingPage.LAUNCH, WingPage.ALL), main.own_ship.notice_text())
	await _ticks(20)
	assert_eq(_count(_heard_out(heard), "Cancel the launch"), said)
	assert_push_error_count(0)
