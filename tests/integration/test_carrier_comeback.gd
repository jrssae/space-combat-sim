extends WithdrawCase
## A carrier that withdrew comes back with the fighters that got away with it (`CarrierReturn`), in the real main scene: an Omega with
## its wing in formation behind it, one of them left behind, and a strike carrier with some on its cradles. As many are aboard as
## left with it, nobody twice, none leaves it in the funnel, and it launches them at the next threat.


# Repaired it comes back, and is out of its funnel. Nobody leaves it before.
func _comes_back(cap: CapitalShip) -> void:
	cap.jump_drive.charge()
	cap.damageable.restore()
	await _fly(5.0, func() -> bool: return cap.visible)
	assert_true(cap.visible, "it is back")
	var most: Array[int] = [0]
	await _fly(30.0, func() -> bool:
		most[0] = maxi(most[0], _out(cap))
		return not VortexTransits.of(main.world).is_passing(cap))
	assert_eq(most[0], 0, "none leaves it in its funnel")


func test_an_omega_brings_back_the_fighters_that_got_away_with_it_and_no_others() -> void:
	var cap: CapitalShip = _capital(OMEGA, "EAS OMEGA", 3000.0, 1500.0)
	var hangar: CapitalHangar = cap.hangar
	hangar.auto = false
	hangar.prepare_pool()
	await _ticks(3)
	var full: int = hangar.fighters_aboard()
	assert_gt(hangar.launch_wing(0), 0)
	await _fly(120.0, func() -> bool: return not hangar.is_launching())
	var out: int = hangar.out_count()
	assert_eq(hangar.fighters_aboard(), full - out)
	var bandit: Combatant = _bandit(cap)
	hangar.auto = true
	var fate: Dictionary = await _send_out(cap, hangar.craft_out()[0]["combatant"])
	gut.p("%d out of %d: %s, aboard %d" % [out, full, fate, hangar.fighters_aboard()])
	assert_eq(fate, {"through": out - 1, "left": 1}, "one was too far off")
	assert_eq(hangar.fighters_aboard(), full - 1, "the others are aboard")
	assert_eq(hangar.out_count(), 0)
	assert_eq(_in_play(ShipPool.ALLY_TYPE), 1, "only the stray still flies")
	main.ships.release(bandit)
	await _comes_back(cap)
	assert_eq([hangar.fighters_aboard(), hangar.out_count()], [full - 1, 0], "all of them, still aboard: nothing is near")
	bandit = _bandit(cap)
	await _fly(60.0, func() -> bool: return hangar.out_count() > 0)
	assert_gt(hangar.out_count(), 0, "a hostile near it: they launch again")
	await _fly(120.0, func() -> bool: return not hangar.is_launching())
	assert_eq(hangar.fighters_aboard() + hangar.out_count() + hangar.wing_losses, full - 1, "nobody twice")
	assert_eq(_in_play(ShipPool.ALLY_TYPE), hangar.out_count() + 1)
	assert_push_error_count(0)


func test_a_strike_carrier_has_its_fighters_on_its_cradles_again() -> void:
	var cap: CapitalShip = _capital(STRIKE, "CORSAIR", 3000.0, 1500.0)
	await _ticks(5)
	var complement: CarrierComplement = CarrierComplement.of(cap)
	assert_eq(cap.pads.docked_count(), 18)
	var bandit: Combatant = _bandit(cap)
	await _fly(20.0, func() -> bool: return complement.launched_now > 0)
	await _fly(240.0, func() -> bool:
		return complement.out_count() == complement.launched_now and cap.pads.busy_count() == 0 and cap.pads.rules.queued_count() == 0)
	var out: int = complement.out_count()
	assert_between(out, 6, 18)
	complement.craft_out()[0].damageable.kill()
	var clamped: int = cap.pads.docked_count()
	var fate: Dictionary = await _send_out(cap, null)
	gut.p("%d out of 18, one lost: %s" % [out, fate])
	assert_gte(int(fate["through"]), out - 2, "one was lost, and at most one more misses it")
	main.ships.release(bandit)
	assert_eq(_in_play(ShipPool.DEFAULT_TYPE), fate["left"], "those that made it are out of play")
	await _comes_back(cap)
	assert_eq([clamped + out, int(fate["through"]) + int(fate["left"])], [18, out - 1])
	assert_eq(cap.pads.docked_count(), clamped + int(fate["through"]), "those that stayed clamped and those that followed it")
	assert_eq(complement.out_count(), 0)
	bandit = _bandit(cap)
	await _fly(20.0, func() -> bool: return complement.launched_now > 0)
	assert_gt(complement.launched_now, 0, "a hostile near it: they launch again")
	assert_eq(cap.pads.docked_count() + complement.out_count(), clamped + int(fate["through"]), "nobody twice")
	assert_push_error_count(0)
