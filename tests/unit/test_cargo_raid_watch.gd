extends GutTest
## When raiders hold up the station's cargo pods (M10-T101, Q134, `CargoRaidWatch`): only while a hostile has the bay, a pod or a
## freighter being worked within its own weapons' reach, and they resume 10 s after the last one has none.


static func _gun(speed_mps: float, life_s: float) -> WeaponSpec:
	var w := WeaponSpec.new()
	w.muzzle_speed_mps = speed_mps
	w.lifetime_s = life_s
	return w


func test_a_ships_reach_is_its_farthest_weapon() -> void:
	assert_almost_eq(CargoRaidWatch.reach_of([_gun(350.0, 4.0)] as Array[WeaponSpec], [] as Array[WeaponSpec]), 1400.0, 1e-3,
			"a raider's plasma gun: its bolt's flight")
	var lance := WeaponSpec.new()
	lance.beam_kind = WeaponSpec.BEAM_PULSED
	lance.beam_range_m = 6000.0
	assert_almost_eq(CargoRaidWatch.reach_of([lance] as Array[WeaponSpec], [] as Array[WeaponSpec]), 6000.0, 1e-3, "a lance's beam")
	var turret: WeaponSpec = _gun(1800.0, 2.556)
	turret.turret_range_m = 4000.0
	assert_almost_eq(CargoRaidWatch.reach_of([_gun(350.0, 4.0)] as Array[WeaponSpec], [turret] as Array[WeaponSpec]), 4000.0,
			1e-3, "a turret's range, the farther")
	assert_eq(CargoRaidWatch.reach_of([] as Array[WeaponSpec], [] as Array[WeaponSpec]), 0.0, "unarmed: no reach")


func test_only_points_within_reach_are_threatened() -> void:
	var points := PackedVector3Array([Vector3.ZERO, Vector3(0.0, 0.0, 1200.0)])
	assert_true(CargoRaidWatch.threatens(Vector3(0.0, 0.0, 2500.0), 1400.0, points), "1.3 km from the second point")
	assert_false(CargoRaidWatch.threatens(Vector3(0.0, 0.0, 2700.0), 1400.0, points), "beyond its reach of both")


func test_held_while_noted_and_resumes_10_s_after_the_last() -> void:
	var watch := CargoRaidWatch.new()
	assert_false(watch.held(0.0), "quiet to begin with")
	for t: int in 30:
		watch.note(float(t))
		assert_true(watch.held(float(t)), "held while a raider is in reach")
	assert_true(watch.held(29.0 + CargoRaidWatch.RESUME_S - 0.1), "still held just short of the wait")
	assert_false(watch.held(29.0 + CargoRaidWatch.RESUME_S), "resumes %.0f s after the last" % CargoRaidWatch.RESUME_S)
	assert_eq(CargoRaidWatch.RESUME_S, 10.0)
	watch.note(100.0)
	watch.clear()
	assert_false(watch.held(100.0), "cleared")
