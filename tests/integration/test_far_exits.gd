extends WithdrawCase
## A capital leaves by its own jump point however far from the player it is, in the real main scene: at 15 and 40 km its body is parked
## in the low-attention tier while its row flies on, and as it wants out it is a real body again until it is through. A strike carrier and
## an Omega with fighters out, and a White Star. It is through while its drive holds the point, its fighters follow, and it is the same
## with 1 and 6 threads.

const WHITE_STAR: StringName = &"isa_whitestar"
const FAR_M: Array[float] = [15000.0, 40000.0]
const CRUISE_MPS: float = 40.0

var _threads_backup: Variant


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")
	await super.before_each()


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)


# `cap`'s fighters out and away from it, as many as its first launch has.
func _launch(cap: CapitalShip) -> int:
	var complement: CarrierComplement = CarrierComplement.of(cap)
	if complement != null:
		await _fly(20.0, func() -> bool: return complement.launched_now > 0)
		await _fly(240.0, func() -> bool:
			return complement.out_count() == complement.launched_now and cap.pads.busy_count() == 0 and cap.pads.rules.queued_count() == 0)
		return complement.out_count()
	if cap.hangar == null or cap.hangar.fighters_aboard() == 0:
		return 0
	cap.hangar.auto = false
	cap.hangar.prepare_pool()
	await _ticks(3)
	cap.hangar.launch_wing(0)
	await _fly(120.0, func() -> bool: return not cap.hangar.is_launching())
	cap.hangar.auto = true
	return cap.hangar.out_count()


# How a `type` `far_m` from the player leaves: `{out, through, left, via, lost, held_s, off_m}`, `held_s` how long its point was open until
# it was through, `off_m` how far ahead of it the point opened.
func _leaves(type: StringName, far_m: float) -> Dictionary:
	var cap: CapitalShip = _capital(type, "FAR %s" % type, far_m, 1500.0)
	await _ticks(5)
	_bandit(cap)
	var n: int = await _launch(cap)
	cap.set_course(Vector3.ZERO, main.world.rest_velocity() - cap.global_basis.z * CRUISE_MPS)
	cap.tier_exempt = false
	cap.tier_held = false
	await _fly(20.0)
	assert_true(cap.is_tier_parked(), "%s is a far row at %.0f km" % [type, far_m / 1000.0])
	var seen: Dictionary = {"held_s": -1.0, "off_m": -1.0}
	var watch: Callable = func() -> void:
		if brains.withdrawing_via(cap) != CapitalWithdraw.VIA_OWN_POINT:
			return
		for point: JumpVortex in brains._jump_pool().points():
			if point.is_active() and point.opener == cap and cap.visible:
				if float(seen["off_m"]) < 0.0:
					seen["off_m"] = roundf(TierDirector.flying_position(cap).distance_to(point.true_frame().origin))
				seen["held_s"] = snappedf(point.age_s - point.timing.open_at_s, 0.1)
	get_tree().physics_frame.connect(watch)
	var out: Dictionary = await _send_out(cap, null)
	get_tree().physics_frame.disconnect(watch)
	out.merge(seen)
	out.merge({"out": n, "via": brains.withdrawing_via(cap), "lost": brains.exits_lost})
	gut.p("%s at %.0f km: %s" % [type, far_m / 1000.0, out])
	assert_eq(out["via"], CapitalWithdraw.VIA_OWN_POINT)
	assert_eq(out["lost"], 0, "through the first point it opened")
	assert_almost_eq(float(out["off_m"]), JumpRun.mouth_m(cap), 60.0, "its point opens ahead of it, not where its body was parked")
	assert_between(float(out["held_s"]), 0.0, JumpRun.hold_most_s(cap), "through while its drive holds the point")
	assert_eq(int(out["through"]) + int(out["left"]), n)
	assert_eq(int(out["left"]), 0, "its fighters come along")
	return out


func _at_every_distance(type: StringName) -> void:
	for far_m: float in FAR_M:
		var seen: Array[Dictionary] = []
		for threads: int in [1, 6]:
			Settings.set_value(&"perf_threads", threads)
			if main == null or not is_instance_valid(main):
				await super.before_each()
			seen.append(await _leaves(type, far_m))
			main.free()
		assert_eq(seen[1], seen[0], "the same with 1 and 6 threads")
	assert_push_error_count(0)


func test_a_strike_carrier_leaves_with_its_fighters_at_any_distance() -> void:
	await _at_every_distance(STRIKE)


func test_an_omega_leaves_with_its_fighters_at_any_distance() -> void:
	await _at_every_distance(OMEGA)


func test_a_white_star_leaves_at_any_distance() -> void:
	await _at_every_distance(WHITE_STAR)
