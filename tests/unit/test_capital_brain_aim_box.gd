extends GutTest
## Where a capital's brain aims on a section (maintainer, 2026-11-29, M10-T68): the box round its largest collision volume, not
## the section's own box, whose centre can be open space (the Omega's fuel section is two tanks with a gap between them).


func _box(at: Vector3, half: Vector3) -> HitShape:
	var v := HitShape.new()
	v.kind = HitShape.Kind.BOX
	v.half_extents = half
	v.transform = Transform3D(Basis.IDENTITY, at)
	return v


func _capsule(at: Vector3, radius: float, half_segment: float) -> HitShape:
	var v := HitShape.new()
	v.kind = HitShape.Kind.CAPSULE
	v.radius = radius
	v.half_segment = half_segment
	v.transform = Transform3D(Basis.IDENTITY, at)
	return v


func _sections(entries: Array[Dictionary]) -> CapitalSections:
	var out := CapitalSections.new()
	out.pieces = entries
	out.valid = true
	return out


func test_two_tanks_aim_at_the_bigger_one_not_the_gap_between() -> void:
	var tanks: Array[HitShape] = [_box(Vector3(-18.0, -90.0, 0.0), Vector3(10.0, 30.0, 50.0)),
			_box(Vector3(18.0, -90.0, 0.0), Vector3(11.0, 30.0, 50.0))]
	var sections := _sections([{"name": "fuel", "piece": "hull", "hit_volumes": tanks}])
	var fallback := AABB(Vector3(-29.0, -120.0, -50.0), Vector3(58.0, 60.0, 100.0))
	var aim: AABB = CapitalBrainSpec.largest_volume_box(sections, "fuel", fallback)
	assert_almost_eq(aim.get_center(), Vector3(18.0, -90.0, 0.0), Vector3.ONE * 0.001, "the bigger tank's centre")
	assert_almost_eq(aim.size, Vector3(22.0, 60.0, 100.0), Vector3.ONE * 0.001, "and its size")
	assert_almost_eq(fallback.get_center().x, 0.0, 0.001, "where the section's own box would aim: the gap")


func test_a_capsule_counts_by_its_own_volume() -> void:
	var volumes: Array[HitShape] = [_box(Vector3(0.0, 0.0, 0.0), Vector3(5.0, 5.0, 5.0)), _capsule(Vector3(0.0, 0.0, 40.0), 6.0, 20.0)]
	var sections := _sections([{"name": "spine", "piece": "hull", "hit_volumes": volumes}])
	var aim: AABB = CapitalBrainSpec.largest_volume_box(sections, "spine", AABB())
	assert_almost_eq(aim.get_center(), Vector3(0.0, 0.0, 40.0), Vector3.ONE * 0.001, "the capsule is the larger")
	assert_almost_eq(aim.size, Vector3(12.0, 52.0, 12.0), Vector3.ONE * 0.001, "its box: the radius round the axis and both ends")


func test_a_rotating_piece_is_moved_by_its_pivot() -> void:
	var volumes: Array[HitShape] = [_box(Vector3(0.0, 24.0, 0.0), Vector3(48.0, 24.0, 163.0))]
	var sections := _sections([{"name": "drum_hub", "piece": "drum", "hit_volumes": volumes}])
	var aim: AABB = CapitalBrainSpec.largest_volume_box(sections, "drum_hub", AABB(), {"drum": Vector3(0.0, 2.6, -74.2)})
	assert_almost_eq(aim.get_center(), Vector3(0.0, 26.6, -74.2), Vector3.ONE * 0.001, "in the hull's frame at rest")


func test_a_section_without_volumes_keeps_its_box() -> void:
	var fallback := AABB(Vector3(1.0, 2.0, 3.0), Vector3(4.0, 5.0, 6.0))
	assert_eq(CapitalBrainSpec.largest_volume_box(_sections([]), "bow", fallback), fallback, "no collision for it")
	assert_eq(CapitalBrainSpec.largest_volume_box(null, "bow", fallback), fallback, "no sections at all")
