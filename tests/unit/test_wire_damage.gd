extends GutTest
## The HUD's damage wireframes' zones, pure: a fighter's lines by `DamageZones`, a capital's by section with its weapon
## mounts as marks by kind (the targeting kinds), Babylon 5's by section box, a hull with no zones as one; the severities and colours;
## and the fixed view's framing.

const SECTIONS: Array = [["bow", "hull", 0.3], ["reactor", "reactor", 0.4], ["stern", "hull", 0.3]]


func _capital() -> CapitalDamage:
	var entries: Dictionary = {}
	for i: int in SECTIONS.size():
		var row: Array = SECTIONS[i]
		entries[row[0]] = {"name": row[0], "kind": row[1], "hull_share": row[2], "piece": "hull",
				"aabb_min": [-20.0, -20.0, 100.0 * i], "aabb_max": [20.0, 20.0, 100.0 * i + 100.0]}
	var hardpoints: Dictionary = {"weapons": [
		{"name": "a", "section": "bow", "kind": "turret", "weapon": "ea_pulse_medium", "position": [0.0, 20.0, 30.0]},
		{"name": "dome", "section": "stern", "kind": "interceptor", "position": [0.0, 20.0, 250.0]},
		{"name": "beam", "section": "reactor", "kind": "beam", "weapon": "ea_sweep_beam", "position": [20.0, 0.0, 150.0]},
		{"name": "pod", "section": "stern", "kind": "missile", "position": [0.0, -20.0, 260.0]},
	]}
	return CapitalDamage.from_entries(entries, hardpoints, 10000.0)


func test_a_fighter_colours_its_lines_by_the_zone_a_hit_there_is_booked_to() -> void:
	var wire: WireDamage = WireDamage.for_layout(DamageZones.Layout.X_FIGHTER)
	assert_eq(wire.zone_count, 5)
	assert_eq(wire.zone_of(Vector3(0.0, 0.0, -3.0)), DamageZones.CABIN)
	assert_eq(wire.zone_of(Vector3(5.0, 2.0, 0.0)), DamageZones.UPPER_RIGHT)
	assert_eq(wire.zone_of(Vector3(-5.0, -2.0, 0.0)), DamageZones.LOWER_LEFT)
	var delta: WireDamage = WireDamage.for_layout(DamageZones.Layout.DELTA)
	assert_eq(delta.zone_count, 3)
	assert_eq(delta.zone_of(Vector3(-4.0, 0.0, 0.0)), DamageZones.DELTA_LEFT)
	var plain: WireDamage = WireDamage.for_layout(DamageZones.Layout.NONE)
	assert_eq(plain.zone_count, 1, "a hull with no zones is one")
	assert_eq(plain.zone_of(Vector3(50.0, 0.0, 0.0)), 0)
	assert_true(plain.marks.is_empty())


func test_split_puts_each_line_in_the_zone_of_its_middle() -> void:
	var wire: WireDamage = WireDamage.for_layout(DamageZones.Layout.X_FIGHTER)
	var lines := PackedVector3Array([Vector3(0, 0, -4), Vector3(0, 0, -2), Vector3(4, 2, 0), Vector3(6, 2, 0),
			Vector3(-1, 0, 0), Vector3(-7, 0, 0)])
	var split: Dictionary = wire.split(lines)
	assert_eq(split.keys().size(), 3)
	assert_eq((split[DamageZones.CABIN] as ArrayMesh).surface_get_array_len(0), 2)
	assert_true(split.has(DamageZones.UPPER_RIGHT))
	assert_true(split.has(DamageZones.UPPER_LEFT), "a line's middle at x -4, y 0 is on an upper arm")
	var moved: Dictionary = wire.split(PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, 1)]),
			Transform3D(Basis.IDENTITY, Vector3(5.0, -1.0, 0.0)))
	assert_eq(moved.keys(), [DamageZones.LOWER_RIGHT], "the part's place in the hull counts")


func test_a_capital_colours_by_section_and_marks_its_weapons_by_kind() -> void:
	var damage: CapitalDamage = _capital()
	var wire: WireDamage = WireDamage.for_capital(damage)
	assert_eq(wire.zone_count, SECTIONS.size() + WireDamage.MOUNT_KINDS.size())
	assert_eq(wire.zone_of(Vector3(0.0, 0.0, 50.0)), 0, "bow")
	assert_eq(wire.zone_of(Vector3(0.0, 0.0, 150.0)), 1, "reactor")
	assert_eq(wire.zone_of(Vector3(0.0, 90.0, 280.0)), 2, "outside every box: the nearest, the stern")
	var turrets: int = SECTIONS.size() + WireDamage.MOUNT_KINDS.find(CapitalSubsystems.TURRETS)
	var beams: int = SECTIONS.size() + WireDamage.MOUNT_KINDS.find(CapitalSubsystems.BEAMS)
	var missiles: int = SECTIONS.size() + WireDamage.MOUNT_KINDS.find(CapitalSubsystems.MISSILES)
	assert_eq(wire.marks.size(), 4)
	assert_eq(Array(wire.mark_zones()), [turrets, beams, missiles], "an interceptor is a turret")
	assert_eq(wire.mark_lines(turrets, 1.0).size(), 12, "two marks, three lines each")
	var fresh: PackedFloat32Array = WireDamage.capital_severities(damage)
	assert_eq(fresh.size(), wire.zone_count)
	for s: float in fresh:
		assert_eq(s, 0.0, "untouched")
	damage.hit_part("reactor", 0.5 * damage.sections["reactor"].max_hp)
	damage.hit_part("mount:a", 1.0e9)
	var hurt: PackedFloat32Array = WireDamage.capital_severities(damage)
	assert_almost_eq(hurt[1], 0.5, 0.01, "the reactor at half")
	assert_eq(hurt[0], 0.0, "the bow untouched")
	assert_almost_eq(hurt[turrets], 0.5, 0.01, "one of two turrets lost")
	assert_eq(hurt[beams], 0.0)
	var colors: PackedColorArray = WireDamage.colors(hurt)
	assert_eq(colors[0], Factions.HUD_LINE_COLOR)
	assert_eq(colors[1], HudLayout.damage_color(hurt[1]))
	assert_ne(colors[1], colors[0])


func test_a_section_that_heals_swings_to_an_unhurt_color_and_back() -> void:
	var damage: CapitalDamage = _capital()
	damage.hit_part("bow", damage.sections["bow"].max_hp * 0.9)
	damage.sections["bow"].healing_until = 5.5
	assert_eq(WireDamage.capital_healing(damage, 5.0), PackedInt32Array([0]))
	assert_eq(WireDamage.capital_healing(damage, 5.6), PackedInt32Array(), "it has stopped")
	var still: PackedColorArray = WireDamage.colors(WireDamage.capital_severities(damage))
	var seen: Dictionary[Color, bool] = {}
	for i: int in 30:
		var now: PackedColorArray = WireDamage.pulsed(still, PackedInt32Array([0]), WireDamage.PULSE_S * float(i) / 30.0)
		seen[now[0]] = true
		assert_eq(now.slice(1), still.slice(1), "only that section")
	assert_true(seen.has(still[0]) and seen.has(Factions.HUD_LINE_COLOR), "from its damage color to an unhurt one's")
	assert_between(seen.size(), 3, WireDamage.PULSE_STEPS, "in few steps: each one draws the hull again")


func test_babylon_5_colours_by_the_nearest_section_box() -> void:
	var boxes: Array[Dictionary] = [{"zone": 0, "aabb": AABB(Vector3(-100, -100, -4000), Vector3(200, 500, 1300))},
			{"zone": 1, "aabb": AABB(Vector3(-350, -350, -1650), Vector3(700, 700, 2430))}]
	var wire: WireDamage = WireDamage.for_sections(boxes)
	assert_eq(wire.zone_count, 2)
	assert_eq(wire.zone_of(Vector3(0.0, 0.0, -3000.0)), 0)
	assert_eq(wire.zone_of(Vector3(0.0, 0.0, 0.0)), 1)
	assert_eq(wire.zone_of(Vector3(0.0, 0.0, 5000.0)), 1, "past the stern: the nearest box")
	assert_eq(WireDamage.for_sections([] as Array[Dictionary]).zone_count, 1)


func test_the_fixed_view_holds_the_box_from_in_front_and_above() -> void:
	var bounds := AABB(Vector3(-25.7, -14.7, -137.2), Vector3(51.3, 31.3, 258.5))
	var yaw: float = deg_to_rad(WireFraming.FIXED_YAW_DEG)
	var e: float = deg_to_rad(WireFraming.FIXED_ELEVATION_DEG)
	assert_gt(WireFraming.FIXED_ELEVATION_DEG, 0.0, "from above")
	assert_gt((Basis(Vector3.UP, yaw) * Vector3.FORWARD).z, 0.5, "the bow turned toward the camera on +Z")
	for aspect: float in [1.0, 4.0 / 3.0, 0.6]:
		var height: float = WireFraming.fixed_view_height(bounds, yaw, aspect)
		for i: int in 8:
			var p: Vector3 = Basis(Vector3.UP, yaw) * (bounds.get_endpoint(i) - bounds.get_center())
			assert_lte(absf(p.y * cos(e) - p.z * sin(e)), height * 0.5 + 1e-3)
			assert_lte(absf(p.x), height * aspect * 0.5 + 1e-3)
		assert_lt(height, WireFraming.view_height(bounds, aspect, WireFraming.FIXED_ELEVATION_DEG) + 1e-3,
				"no room kept for a turn")


func test_the_painter_fits_the_drawing_into_its_panel_at_its_own_aspect() -> void:
	var fitted: Rect2 = HudPainter.wire_rect(Rect2(10.0, 20.0, 130.0, 78.0), Vector2(320.0, 240.0))
	assert_almost_eq(fitted.size.x / fitted.size.y, 4.0 / 3.0, 1e-4)
	assert_almost_eq(fitted.size.y, 78.0, 1e-4, "as tall as the panel")
	assert_almost_eq(fitted.get_center().x, 75.0, 1e-4, "centred")
