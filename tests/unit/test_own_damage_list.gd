extends "res://tests/unit/hud_text_case.gd"
## The lines beside the own ship's wireframe: what they say of a capital's parts and sections, a fighter's zones and a small craft's drive
## and turrets, and where they stand, in the chase view and on the cockpit's screen, at every text size.


func after_each() -> void:
	HudText.scale = 1.0


func _said(lines: Array[Dictionary]) -> Array:
	return lines.map(func(line: Dictionary) -> String: return ("%s %s" % [line["label"], line["state"]]).strip_edges())


func _omega() -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "Ours", Vector3.ZERO)
	add_child_autofree(cap)
	return cap


func test_a_whole_ship_has_no_lines() -> void:
	assert_eq(OwnDamageList.of_capital(_omega().damage), [] as Array[Dictionary])
	assert_eq(OwnDamageList.of_craft(DamageZones.Layout.X_FIGHTER, PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0])), [] as Array[Dictionary])
	assert_eq(OwnDamageList.of_craft(DamageZones.Layout.NONE, PackedFloat32Array()), [] as Array[Dictionary])


func test_a_capitals_lines_name_its_lost_and_hurt_parts_worst_first() -> void:
	var cap: CapitalShip = _omega()
	var weapons := FlownWeapons.new(cap)
	var guns: PackedStringArray = []
	var turret: String = ""
	for name: String in cap.damage.mounts:
		if weapons.label_of(name) == "GUNS":
			guns.append(name)
		elif cap.damage.mounts[name].kind == "turret" and turret.is_empty():
			turret = name
	assert_eq(guns.size(), 2)
	for name: String in guns:
		cap.damage.hit_mount(name, 1.0e6)
	cap.damage.hit_mount(turret, 1.0e6)
	var bridge: CapitalSection = cap.damage.sections["bridge"]
	cap.damage.hit_part("bridge", 0.5 * bridge.max_hp)
	var said: Array = _said(OwnDamageList.of_capital(cap.damage, weapons))
	assert_eq(said[0], "GUNS LOST")
	assert_eq(said[1], "BRIDGE 50%")
	assert_true(said.any(func(line: String) -> bool: return line.begins_with("TURRETS ") and line.contains("/")), "one turret is gone: %s" % [said])
	assert_false(said.any(func(line: String) -> bool: return line.begins_with("BEAMS")), "nothing of what is whole")


func test_a_fighters_lines_are_its_zones_and_a_small_crafts_its_drive_and_turrets() -> void:
	assert_eq(_said(OwnDamageList.of_craft(DamageZones.Layout.X_FIGHTER, PackedFloat32Array([0.25, 0.0, 1.0, 0.0, 0.5]))),
			["UPPER RIGHT LOST", "LOWER RIGHT 50%", "CABIN 75%"])
	assert_eq(_said(OwnDamageList.of_craft(DamageZones.Layout.DELTA, PackedFloat32Array([0.0, 0.5, 0.0]))), ["LEFT WING 50%"])
	var parts := CraftParts.new()
	parts.engine_max = 100.0
	parts.engine_hp = 0.0
	parts.gun_max = 10.0
	parts.gun_hp = PackedFloat64Array([10.0, 0.0])
	assert_eq(_said(OwnDamageList.of_craft(DamageZones.Layout.NONE, PackedFloat32Array(), parts)), ["DRIVE LOST", "TURRETS 1/2"])


func test_a_sections_side_is_written_out() -> void:
	assert_eq(OwnDamageList.section_label("wing_r"), "WING RIGHT")
	assert_eq(OwnDamageList.section_label("engine_top"), "ENGINE TOP")


func test_a_label_too_long_for_its_room_has_a_shorter_one() -> void:
	assert_eq(OwnDamageList.short_of("INTERCEPTORS"), "INTERC.")
	assert_eq(OwnDamageList.short_of("OUTER POD RIGHT"), "OUTER POD R")
	assert_eq(OwnDamageList.short_of("BRIDGE"), "BRIDGE")


func test_what_finds_no_room_is_counted() -> void:
	var lines: Array[Dictionary] = _own_damage()
	assert_eq(OwnDamageList.shown(lines, 20).size(), lines.size())
	var some: Array[Dictionary] = OwnDamageList.shown(lines, 4)
	assert_eq(_said(some), ["LAUNCH BAYS LOST", "INTERCEPTORS 10/12", "SPINES RIGHT LOST", "+%d MORE" % (lines.size() - 3)])
	assert_eq(OwnDamageList.shown(lines, 0).size(), 0)


# Right of the wireframe, as high as it is, over the hull bar and on the plate; with the screens, between the wireframe and the drift sphere.
func test_the_lines_stand_right_beside_the_wireframe_at_every_text_size() -> void:
	for scale: float in [0.75, 1.0, 1.25, 1.5]:
		HudText.scale = scale
		for view: Vector2 in VIEWS:
			for cockpit: bool in [false, true]:
				var input: HudInput = _hud_input(view, cockpit)
				input.own_wire = PlaceholderTexture2D.new()
				var frame: HudFrame = HudLayout.compute(input)
				var surface: HudSurface = frame.screens[&"left"] if cockpit else frame
				var what: String = "%s, cockpit %s, text %.2f" % [view, cockpit, scale]
				var seen: int = 0
				for box: Dictionary in await _painted(frame, surface):
					var label: String = str(box["text"])
					if not (label in ["LAUNCH BAYS", "BAYS", "INTERCEPTORS", "INTERC."] or label.ends_with(" MORE")):
						continue
					seen += 1
					var rect: Rect2 = box["rect"]
					assert_between(rect.position.x, surface.own_silhouette_rect.end.x, surface.own_silhouette_rect.end.x + 14.0 * surface.scale, "beside it: " + what)
					assert_true(surface.own_damage_rect.grow(1.0).encloses(rect), "%s in its room: %s" % [label, what])
				assert_eq(seen, 3, "the worst two and how many more: " + what)
				if cockpit:
					assert_lt(surface.own_damage_rect.end.x, surface.drift_centre.x - surface.drift_radius_px, what)
				else:
					assert_true(surface.plates[0].encloses(surface.own_damage_rect), "on the plate: " + what)
					assert_lt(surface.own_damage_rect.end.y, surface.hull_rect.position.y, what)
