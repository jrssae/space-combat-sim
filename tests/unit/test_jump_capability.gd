extends GutTest
## Who may open a jump point (M6-T23, `JumpCapability`): no designed fighter or civilian hull can (M10-T19's strike carrier can),
## a capital can; a point holds within twice its opener's length by default (or its type's own range, or past its
## hull's own anchor), and collapses when its opener is gone, destroyed, disabled or out of range, or a short hold after the
## opener went through its own ring. A collapse goes straight to the closing flash.

const SHIPS_DIR: String = "res://assets/ships/"


## Designed capital hulls that may open points (M10-T19: the raiders' strike carrier, the maintainer's Q25; M10-T07: the test
## cruiser, Q51; M10-T21: the Omega, Q49; M10-T22: the Hyperion; the Vorchan II, Q185; the Avioki, Q187; the Primus, Q49; the Sharlin, Q222; the White Star, Q226; the G'Quan, Q225; the Stormfalcon; the Drakh carrier, Q67; the Warlock and the Vorlon transport, Q49).
## The Nova, the Asimov and the Vorchan use gates (Q171, Q185).
const JUMP_CAPABLE: PackedStringArray = ["raider_strike_carrier.tres", "capital_test_cruiser.tres", "ea_omega.tres",
		"ea_hyperion.tres", "centauri_vorchan_ii.tres", "centauri_primus.tres", "centauri_primus_driver.tres", "brakiri_avioki.tres",
		"minbari_sharlin.tres", "isa_whitestar.tres", "narn_gquan.tres", "ea_explorer.tres", "drazi_stormfalcon.tres", "isa_victory.tres", "drakh_carrier.tres", "ea_warlock.tres",
		"vorlon_destroyer.tres", "vorlon_heavy_cruiser.tres", "varn_exile.tres"]


func test_no_designed_fighter_or_civilian_hull_can_open_a_jump_point() -> void:
	var specs: int = 0
	for file: String in DirAccess.get_files_at(SHIPS_DIR):
		if not file.ends_with(".tres"):
			continue
		var spec := load(SHIPS_DIR + file) as ShipSpec
		if spec == null:
			continue
		if file in JUMP_CAPABLE:
			assert_true(spec.can_open_jump_point, "%s opens its own points" % file)
			continue
		specs += 1
		assert_false(spec.can_open_jump_point, "%s cannot open a jump point" % file)
		assert_eq(spec.jump_hold_range_m, 0.0, "%s gives no hold range of its own" % file)
	assert_gte(specs, 12, "the Starfuries, the raider and the nine civilian hulls")


func test_a_capital_holds_within_twice_its_length_or_past_its_anchor() -> void:
	for cls: StringName in BoxCapital.CLASSES:
		var cap: BoxCapital = BoxCapital.create(cls, Factions.RAIDERS, "TEST", Vector3.ZERO)
		assert_true(JumpCapability.can_open(cap), "a %s opens points" % cls)
		var anchor_m: float = (cap.jump_anchor["position"] as Vector3).length() if not cap.jump_anchor.is_empty() else 0.0
		var wanted_m: float = maxf(2.0 * cap.length_m(), anchor_m + cap.length_m())
		assert_almost_eq(JumpCapability.hold_range_of(cap), wanted_m, 1e-3, "%s: 2 x its length, or a length past its anchor" % cls)
		assert_almost_eq(JumpCapability.length_of(cap), cap.length_m(), 1e-3)
		cap.free()
	assert_false(JumpCapability.can_open(null))
	assert_false(JumpCapability.can_open(autofree(Node3D.new()) as Node3D), "a plain node cannot")


func test_the_hold_range_is_twice_the_length_unless_the_type_gives_one() -> void:
	assert_eq(JumpCapability.hold_range_m(300.0), 600.0)
	assert_eq(JumpCapability.hold_range_m(1200.0), 2400.0)
	assert_eq(JumpCapability.hold_range_m(300.0, 450.0), 450.0, "the type's own value wins")
	assert_eq(JumpCapability.hold_range_m(-5.0), 0.0)
	assert_eq(JumpCapability.hold_range_m(112.0, 0.0, 308.0), 420.0, "a hull's own anchor and a length beyond it (M10-T19)")
	assert_eq(JumpCapability.hold_range_m(112.0, 0.0, 50.0), 224.0, "an anchor close in keeps the usual range")


func test_a_point_holds_until_its_opener_is_lost() -> void:
	var holds: StringName = JumpCapability.HOLDS
	assert_eq(JumpCapability.verdict(true, false, false, 599.0, 600.0), holds, "within range")
	assert_eq(JumpCapability.verdict(true, false, false, 600.0, 600.0), holds, "at the range")
	assert_eq(JumpCapability.verdict(true, false, false, 601.0, 600.0), JumpCapability.OUT_OF_RANGE)
	assert_eq(JumpCapability.verdict(true, true, false, 10.0, 600.0), JumpCapability.DESTROYED)
	assert_eq(JumpCapability.verdict(true, false, true, 10.0, 600.0), JumpCapability.DISABLED)
	assert_eq(JumpCapability.verdict(false, false, false, 0.0, 600.0), JumpCapability.GONE)


func test_an_opener_gone_through_its_own_point_holds_it_a_moment_more() -> void:
	var hold: float = JumpCapability.OWN_DEPARTURE_HOLD_S
	assert_between(hold, 5.0, 10.0, "long enough for fighters trailing it")
	assert_eq(JumpCapability.verdict(false, false, false, 0.0, 600.0, 0.0), JumpCapability.HOLDS, "just through: gone, yet held")
	assert_eq(JumpCapability.verdict(false, false, false, 0.0, 600.0, hold - 0.01), JumpCapability.HOLDS)
	assert_eq(JumpCapability.verdict(false, false, false, 0.0, 600.0, hold), JumpCapability.OPENER_THROUGH)
	assert_eq(JumpCapability.verdict(true, false, false, 5000.0, 600.0, 1.0), JumpCapability.HOLDS,
			"its range no longer counts once it is through")


func test_a_drive_needs_its_recharge_after_a_jump() -> void:
	# M8-T08, D83: opening a point empties the drive; it opens no other until its class's recharge has passed.
	var drive := JumpDrive.new(240.0)
	assert_true(drive.is_ready(0.0), "charged until it jumps")
	assert_eq(drive.level(0.0), 1.0)
	drive.fire(100.0)
	assert_false(drive.is_ready(100.0))
	assert_almost_eq(drive.left_s(160.0), 180.0, 1e-6)
	assert_almost_eq(drive.level(160.0), 0.25, 1e-6)
	assert_false(drive.is_ready(339.9))
	assert_true(drive.is_ready(340.0), "ready once the recharge has passed")
	drive.fire(400.0)
	drive.charge()
	assert_true(drive.is_ready(400.0), "charged at once (a ship fresh from its pool, the console)")
	assert_true(JumpDrive.new().is_ready(0.0) and JumpDrive.new(-5.0).recharge_s == 0.0, "no recharge: always ready")


func test_a_ship_that_comes_in_with_its_drive_spent_waits_the_rest_of_the_recharge() -> void:
	var drive := JumpDrive.new(240.0)
	drive.spend(100.0, 75.0)
	assert_false(drive.is_ready(100.0))
	assert_almost_eq(drive.left_s(100.0), 75.0, 1e-3)
	assert_true(drive.is_ready(175.1), "ready when the time it came in with has passed")


func test_a_drive_pays_for_the_opening_and_drains_while_it_holds_the_point() -> void:
	var drive := JumpDrive.new(200.0)
	drive.fire(10.0, 40.0)
	assert_almost_eq(drive.level(10.0), 1.0 - JumpPassageRules.OPEN_COST, 1e-6, "the opening takes its part at once")
	assert_almost_eq(drive.level(30.0), 0.5 * (1.0 - JumpPassageRules.OPEN_COST), 1e-6, "half the hold, half of the rest")
	assert_almost_eq(drive.level(50.0), 0.0, 1e-6, "empty at the end of its hold")
	assert_almost_eq(drive.level(500.0), 0.0, 1e-6, "and no recharge while the point stands")
	assert_true(drive.is_holding())
	assert_false(drive.is_ready(500.0))
	drive.close(500.0)
	assert_almost_eq(drive.left_s(500.0), 200.0, 1e-6, "from empty, the whole recharge")
	assert_true(drive.is_ready(700.0))
	drive.fire(1000.0, 40.0)
	drive.close(1010.0)
	assert_almost_eq(drive.level(1010.0), 0.3, 1e-6, "closed early it keeps what is left")
	assert_almost_eq(drive.left_s(1010.0), 140.0, 1e-6)
	drive.close(1100.0)
	assert_almost_eq(drive.level(1080.0), 0.65, 1e-6, "closing twice changes nothing")
	assert_true(drive.is_ready(1150.1))


func test_a_capital_has_its_classes_drive() -> void:
	for cls: StringName in BoxCapital.CLASSES:
		var cap: BoxCapital = BoxCapital.create(cls, Factions.RAIDERS, "TEST", Vector3.ZERO)
		assert_eq(JumpCapability.drive_of(cap), cap.jump_drive)
		assert_almost_eq(cap.jump_drive.recharge_s, CapitalData.jump_recharge_s(cls), 1e-6, "%s: its class's recharge" % cls)
		assert_true(JumpCapability.drive_ready(cap, 0.0), "%s: charged as built" % cls)
		cap.jump_drive.fire(10.0)
		assert_false(JumpCapability.drive_ready(cap, 11.0))
		assert_almost_eq(JumpCapability.recharge_left_s(cap, 11.0), cap.jump_drive.recharge_s - 1.0, 1e-6)
		cap.free()
	var plain := autofree(Node3D.new()) as Node3D
	assert_null(JumpCapability.drive_of(plain), "a ship with no drive")
	assert_true(JumpCapability.drive_ready(plain, 0.0), "has nothing to wait on")
	assert_eq(JumpCapability.recharge_left_s(null, 0.0), 0.0)


func test_a_collapse_goes_straight_to_the_closing_flash() -> void:
	var timing := VortexTiming.new()
	var at: float = timing.open_at_s + 1.0
	assert_eq(timing.phase(at), VortexTiming.Phase.OPEN)
	timing.collapse_now(at)
	assert_true(timing.collapsed)
	assert_eq(timing.phase(at), VortexTiming.Phase.END_FLASH, "no fold: the flash at once")
	assert_almost_eq(timing.flash(at), 1.0, 1e-4, "at its peak")
	assert_eq(timing.growth(at), 0.0, "the funnel gone")
	assert_false(timing.is_open(at))
	timing.extend(at, 10.0)
	assert_almost_eq(timing.done_at_s(), at + VortexTiming.END_FLASH_S, 1e-4, "nothing keeps it open")
	assert_eq(timing.phase(at + VortexTiming.END_FLASH_S), VortexTiming.Phase.CLOSED)
	var early := VortexTiming.new()
	early.collapse_now(0.4)
	assert_eq(early.phase(0.4), VortexTiming.Phase.END_FLASH, "even in its opening flash")
	early.reset()
	assert_false(early.collapsed, "a new opening starts whole")
	assert_eq(early.phase(0.4), VortexTiming.Phase.FLASH)
