extends WithdrawCase
## The fighters a computer-flown strike carrier has out come along as it leaves a fight, in the real main scene: twelve in formation
## behind it, through its own jump point or a gate. It goes in bow first and never turns round to brake on the way, which would swing
## their places to the far side of the mouth. The same ones with 1 and 6 threads.

const FIGHTERS: int = 12
## At most this many of them may miss it.
const MISSED: int = 1
## Where it starts for the gate, in the gate's frame.
const BEFORE_GATE := Vector3(300.0, 200.0, -2800.0)

var _threads_backup: Variant


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")
	await super.before_each()


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)


# A strike carrier with twelve fighters out and a hostile near.
func _with_fighters_out(at_gate: bool) -> CapitalShip:
	var label: String = "CORSAIR"
	var k: int = 0
	while CarrierComplement.launch_count(label, 0, 6, 18) != FIGHTERS:
		k += 1
		label = "CORSAIR %d" % k
	var cap: CapitalShip = _capital(STRIKE, label, 3000.0, 1500.0)
	if at_gate:
		var gate: Jumpgate = main.gates.gate()
		cap.global_transform = Transform3D(Basis.looking_at(gate.global_basis.z, gate.global_basis.y), gate.global_transform * BEFORE_GATE)
		cap.jump_drive.recharge_s = 1.0e6
		cap.jump_drive.fire(SimClock.now())
	await _ticks(5)
	var complement: CarrierComplement = CarrierComplement.of(cap)
	_bandit(cap)
	await _fly(20.0, func() -> bool: return complement.launched_now > 0)
	await _fly(240.0, func() -> bool:
		return complement.out_count() == complement.launched_now and cap.pads.busy_count() == 0 and cap.pads.rules.queued_count() == 0)
	assert_eq(complement.out_count(), FIGHTERS)
	return cap


# How it goes: `{via, through, left, bow}`, `bow` the least its bow lay along its way from when it was sent until it was at the mouth.
func _leaves(at_gate: bool) -> Dictionary:
	var cap: CapitalShip = await _with_fighters_out(at_gate)
	var bow: Array[float] = [1.0]
	var watch: Callable = func() -> void:
		var v: Vector3 = cap.linear_velocity - main.world.rest_velocity()
		if brains.withdrawing_via(cap) != &"" and cap.visible and v.length() > 5.0 and not VortexTransits.of(main.world).is_passing(cap):
			bow[0] = minf(bow[0], v.normalized().dot(-cap.global_basis.z))
	get_tree().physics_frame.connect(watch)
	var out: Dictionary = await _send_out(cap, null)
	get_tree().physics_frame.disconnect(watch)
	out["via"] = brains.withdrawing_via(cap)
	out["bow"] = bow[0]
	gut.p("%s: %s" % ["gate" if at_gate else "own point", out])
	return out


func test_twelve_fighters_follow_it_through_its_own_point() -> void:
	var out: Dictionary = await _leaves(false)
	assert_eq(out["via"], CapitalWithdraw.VIA_OWN_POINT)
	assert_gt(float(out["bow"]), 0.9, "it goes in bow first")
	assert_eq(int(out["through"]) + int(out["left"]), FIGHTERS)
	assert_lte(int(out["left"]), MISSED)
	assert_push_error_count(0)


func test_twelve_fighters_follow_it_through_a_gate() -> void:
	var out: Dictionary = await _leaves(true)
	assert_eq(out["via"], CapitalWithdraw.VIA_GATE)
	assert_eq(int(out["through"]) + int(out["left"]), FIGHTERS)
	assert_lte(int(out["left"]), MISSED)
	assert_push_error_count(0)


func test_as_many_follow_it_with_one_thread_and_with_six() -> void:
	var seen: Array[Dictionary] = []
	for threads: int in [1, 6]:
		Settings.set_value(&"perf_threads", threads)
		if not seen.is_empty():
			main.free()
			await super.before_each()
		seen.append(await _leaves(false))
	assert_eq(seen[1], seen[0])
