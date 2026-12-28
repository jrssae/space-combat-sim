extends GutTest
## The blast model's numbers (M10-T09, D12.6, Q18, Q53): T03's curve pinned, the push and its cap, the energy the far flashes
## read, the table's rows by source, class and section kind, a pooled hull's death by role and cargo, how large each blast is drawn
## and how far it hurts (one number), three checks on the table, and a hull's nearest point to a blast. Pure.

const STARFURY_HULL: float = 300.0
const OMEGA_HULL: float = 30000.0


func before_each() -> void:
	BlastTable.reload()


func test_the_curve_is_one_at_the_centre_and_eases_to_nothing_at_the_radius() -> void:
	assert_eq(BlastSpec.falloff(0.0, 100.0), 1.0)
	assert_almost_eq(BlastSpec.falloff(50.0, 100.0), 0.5625, 1e-12, "(1 - 0.25)^2")
	assert_almost_eq(BlastSpec.falloff(80.0, 100.0), 0.1296, 1e-12, "(1 - 0.64)^2")
	assert_eq(BlastSpec.falloff(100.0, 100.0), 0.0, "nothing at the radius")
	assert_eq(BlastSpec.falloff(150.0, 100.0), 0.0, "nor beyond")
	assert_eq(BlastSpec.falloff(-3.0, 100.0), 1.0, "a centre inside the hull is at distance 0")
	assert_eq(BlastSpec.falloff(10.0, 0.0), 0.0, "no radius, no blast")
	assert_eq(BlastSpec.falloff(NAN, 100.0), 0.0)
	assert_lt(BlastSpec.falloff(99.0, 100.0), 4.1e-4, "smooth at the rim: nothing jumps there")
	var last: float = 2.0
	for d: int in range(0, 101, 5):
		var f: float = BlastSpec.falloff(float(d), 100.0)
		assert_lt(f, last, "falls all the way out (%d m)" % d)
		last = f


func test_a_blast_is_at_full_strength_as_far_as_the_skin_of_the_hull_that_blew() -> void:
	assert_eq(BlastSpec.falloff(20.0, 60.0, 20.0), 1.0, "at the skin")
	assert_almost_eq(BlastSpec.falloff(40.0, 60.0, 20.0), 0.5625, 1e-12, "half of the way from the skin to the edge")
	assert_eq(BlastSpec.falloff(60.0, 60.0, 20.0), 0.0)
	var starfury: BlastSpec = BlastTable.hull_death("starfury_aurora", 9.3)
	assert_eq(starfury.damage_at(9.3), 60.0, "a smaller reach takes nothing from it beside the ship")
	assert_eq(BlastTable.hull_death("vorlon_fighter", 26.0).core_m, 25.0, "a hull larger than its fireball: the core ends at its edge")


func test_damage_push_and_energy_follow_the_row() -> void:
	var b: BlastSpec = BlastSpec.make(&"test", 60.0, 100.0, 2000.0)
	assert_eq(b.damage_at(0.0), 60.0)
	assert_almost_eq(b.damage_at(50.0), 33.75, 1e-9)
	assert_eq(b.damage_at(120.0), 0.0)
	# A 10 x 4 x 12 m box: faces 40, 48, 120, mean 69.33 m^2; 48 t.
	var area: float = BlastSpec.mean_face_area(Vector3(10.0, 4.0, 12.0))
	assert_almost_eq(area, 208.0 / 3.0, 1e-9)
	assert_almost_eq(b.push_at(50.0, area, 48000.0), 2000.0 * 0.5625 * area / 48000.0, 1e-9)
	assert_eq(b.push_at(0.0, 1.0e6, 1.0), BlastSpec.PUSH_CAP_MPS, "capped")
	assert_eq(b.push_at(10.0, area, 0.0), 0.0, "no mass, no push")
	assert_eq(b.energy_j(), 60.0 * 5.0e6, "the flashes' energy: 5e6 J a point at the centre")
	var cargo: BlastSpec = b.scaled(1.5, 1.25, 2.0)
	assert_eq([cargo.d0, cargo.fireball_m, cargo.radius_m, cargo.impulse], [90.0, 125.0, 125.0, 4000.0])


func test_no_blast_hurts_more_than_a_fifth_past_its_fireball() -> void:
	for name: String in BlastTable.names():
		var b: BlastSpec = BlastTable.spec(StringName(name))
		assert_gt(b.fireball_m, 0.0, name)
		assert_almost_eq(b.drawn_radius_m() * ExplosionPool.FIREBALL_FINAL_SCALE, b.fireball_m, 1e-3, "%s is drawn as large as its number" % name)
		assert_between(b.radius_m / b.fireball_m, 1.0, 1.2 + 1e-9, "%s hurts as far as its fireball or a little farther" % name)


func test_the_sizes_of_the_last_fireballs() -> void:
	for asset: String in ["raider_fighter", "starfury_aurora", "ea_thunderbolt", "minbari_nial"]:
		var b: BlastSpec = BlastTable.hull_death(asset, 10.0)
		assert_eq(b.fireball_m, 25.0, "%s: a fighter's fireball" % asset)
		assert_almost_eq(b.radius_m, 30.0, 1e-9, "%s: and its reach" % asset)
	var omega_size := Vector3(272.46, 619.58, 1714.3)
	var row: BlastSpec = BlastTable.capital_death(&"ea_omega", &"destroyer", Factions.EARTH_ALLIANCE, "reactor")
	var omega: BlastSpec = BlastTable.sized_for(row, "reactor", omega_size, Vector3(200.0, 200.0, 300.0))
	assert_almost_eq(omega.fireball_m, 857.15, 0.01, "half the ship's length")
	assert_almost_eq(omega.radius_m, 1028.58, 0.01, "and a fifth farther")
	assert_eq(omega.damage_at(100.0), 4500.0, "as strong as ever at its skin")
	var small: BlastSpec = BlastTable.sized_for(BlastTable.section(&"capital", "structure"), "structure", omega_size, Vector3(20.0, 20.0, 20.0))
	assert_almost_eq(small.fireball_m, 57.6, 1e-9, "a small section keeps its row's fireball")
	var large: BlastSpec = BlastTable.sized_for(BlastTable.section(&"capital", "structure"), "structure", omega_size, Vector3(200.0, 100.0, 200.0))
	assert_almost_eq(large.fireball_m, 0.72 * 150.0, 1e-9, "a large one's is its own size")


func test_every_ships_last_fireball_is_half_its_longest_side_and_none_is_larger_than_the_stations() -> void:
	var most: BlastSpec = BlastTable.station_death()
	assert_eq(most.fireball_m, 1050.0, "Babylon 5's own")
	assert_almost_eq(most.radius_m, 1260.0, 1e-6)
	var capped := PackedStringArray()
	for type: StringName in ShipCatalog.data().ids():
		var asset: String = ShipCatalog.entry_text(type, "asset")
		var role: String = ShipCatalog.entry_text(type, "role")
		var dims: Dictionary = MeshAssets.read_manifest(asset).get("dimensions_m", {})
		if dims.is_empty():
			pending("%s has no generated asset" % type)
			continue
		var size := Vector3(float(dims["span"]), float(dims["height"]), float(dims["length"]))
		var longest: float = size[size.max_axis_index()]
		var last: BlastSpec = BlastTable.hull_death(asset, 10.0)
		if role in ["capital", "station", "platform"]:
			var row: BlastSpec = BlastTable.capital_death(type, StringName(ShipCatalog.entry_text(type, "capital_class")), ShipCatalog.faction_for(type), "reactor")
			last = BlastTable.sized_for(row, "reactor", size, 0.2 * size)
		var want: float = 25.0 if role == "fighter" else minf(0.5 * longest, most.fireball_m)
		assert_almost_eq(last.fireball_m, want, 0.01 * want, "%s, %.0f m at its longest" % [type, longest])
		assert_almost_eq(last.radius_m, 1.2 * last.fireball_m, 1e-3, "%s hurts a fifth farther" % type)
		if 0.5 * longest > most.fireball_m:
			capped.append(String(type))
	assert_true(capped.has("drakh_carrier") and capped.has("ea_explorer"), "held to the station's: %s" % ", ".join(capped))
	var huge: BlastSpec = BlastTable.sized_for(BlastTable.spec(&"capital_structure"), "structure", Vector3.ONE * 9000.0, Vector3.ONE * 3000.0)
	assert_eq(huge.fireball_m, most.fireball_m, "and so is a section's")


func test_a_starfurys_far_flash_lasts_as_long_as_before() -> void:
	var starfury: BlastSpec = BlastTable.hull_death("starfury_aurora")
	var before: float = 0.4 + 0.0001 * pow(48000.0 * 1.0e5, 1.0 / 3.0)  # M4-T23: 1e5 J a kilogram of its 48 t
	assert_almost_eq(ExplosionLod.flash_s(starfury.energy_j()), before, 1e-6, "T09 fitted the flash constant to it")


func test_the_table_holds_t03s_rows() -> void:
	var rows: Dictionary = {
		&"raider_death": [40.0, 30.0, 1500.0], &"fighter_death": [60.0, 30.0, 2000.0],
		&"heavy_fighter_death": [78.0, 30.0, 2000.0], &"small_craft_death": [100.0, 36.0, 2500.0],
		&"civilian_death": [400.0, 120.0, 3000.0], &"missile": [20.0, 20.0, 500.0], &"torpedo": [100.0, 60.0, 1500.0],
		&"mine_prox": [300.0, 120.0, 2000.0], &"mine_energy": [250.0, 300.0, 4000.0],
		&"cruiser_magazine": [900.0, 69.12, 6000.0], &"cruiser_fuel": [600.0, 86.4, 6000.0],
		&"cruiser_reactor": [1800.0, 180.0, 6000.0], &"capital_magazine": [1800.0, 103.68, 1.0e4],
		&"capital_fuel": [1200.0, 138.24, 1.0e4], &"capital_reactor": [4500.0, 1028.58, 1.0e4],
		&"dreadnought_magazine": [2400.0, 138.24, 1.2e4], &"dreadnought_fuel": [1800.0, 172.8, 1.2e4],
		&"dreadnought_reactor": [7500.0, 1260.0, 1.2e4], &"ancients_reactor": [9000.0, 518.4, 1.2e4],
	}
	for name: StringName in rows:
		var b: BlastSpec = BlastTable.spec(name)
		assert_not_null(b, "%s is in the table" % name)
		if b != null:
			assert_eq([b.d0, snappedf(b.radius_m, 0.001), b.impulse], rows[name], String(name))
			assert_eq(b.push_cap_mps, 50.0)
	assert_null(BlastTable.spec(&"capital_bridge"), "a bridge does not blow")
	assert_null(BlastTable.spec(&"nothing"))
	assert_true(BlastTable.names().has("capital_reactor") and BlastTable.names().has("missile"), "the console's choices")


func test_a_capitals_class_comes_from_its_side_its_loadout_or_its_catalogue_class() -> void:
	assert_eq(BlastTable.capital_class(&"ea_omega", &"destroyer", Factions.EARTH_ALLIANCE), &"capital", "the loadouts' class")
	assert_eq(BlastTable.capital_class(&"capital_test_cruiser", &"cruiser", Factions.EARTH_ALLIANCE), &"cruiser")
	assert_eq(BlastTable.capital_class(&"", &"carrier", Factions.RAIDERS), &"capital", "a carrier the loadouts do not list")
	assert_eq(BlastTable.capital_class(&"", &"strike_carrier", Factions.RAIDERS), &"cruiser")
	assert_eq(BlastTable.capital_class(&"", &"cruiser", Factions.RAIDERS), &"cruiser")
	assert_eq(BlastTable.capital_class(&"", &"unheard_of", Factions.RAIDERS), &"capital", "the default")
	assert_eq(BlastTable.capital_class(&"ea_omega", &"destroyer", &"shadows"), &"ancients", "the ancients' own row")
	var omega_magazine: BlastSpec = BlastTable.capital_death(&"ea_omega", &"destroyer", Factions.EARTH_ALLIANCE, "magazine")
	assert_eq(omega_magazine.source, &"capital_magazine")
	assert_eq(BlastTable.capital_death(&"ea_omega", &"destroyer", Factions.EARTH_ALLIANCE, "bridge").source, &"capital_reactor",
			"a kind that does not blow: the reactor's")


func test_a_capitals_blast_scales_with_its_size_and_its_power() -> void:
	var omega: BlastSpec = BlastTable.capital_death(&"ea_omega", &"destroyer", Factions.EARTH_ALLIANCE, "reactor")
	assert_eq([omega.d0, omega.fireball_m], [4500.0, 857.15], "the class row is its reference hull's own blast")
	var test_cruiser: BlastSpec = BlastTable.capital_death(&"capital_test_cruiser", &"cruiser", Factions.EARTH_ALLIANCE, "reactor")
	assert_eq([test_cruiser.d0, test_cruiser.fireball_m], [1800.0, 150.0])
	var carrier: BlastSpec = BlastTable.capital_death(&"raider_strike_carrier", &"strike_carrier", Factions.RAIDERS, "reactor")
	assert_lt(carrier.d0, test_cruiser.d0 * 0.5, "a strike carrier is smaller than the test cruiser")
	assert_eq(carrier.source, &"cruiser_reactor")
	var hyperion: BlastSpec = BlastTable.capital_death(&"ea_hyperion", &"destroyer", Factions.EARTH_ALLIANCE, "reactor")
	var nova: BlastSpec = BlastTable.capital_death(&"ea_nova", &"dreadnought", Factions.EARTH_ALLIANCE, "reactor")
	assert_lt(hyperion.d0, omega.d0, "smaller and weaker than an Omega")
	assert_gt(nova.d0, 3.0 * hyperion.d0, "a Nova blows far harder than a Hyperion")
	assert_gt(nova.impulse, hyperion.impulse)
	# Same power (0.71), a bigger hull: a bigger blast; same class, more power and hull: bigger still.
	assert_gt(BlastTable.hull_scale("narn_gquan", &"capital"), BlastTable.hull_scale("ea_hyperion", &"capital"))
	assert_gt(BlastTable.hull_scale("ea_warlock", &"dreadnought"), BlastTable.hull_scale("ea_nova", &"dreadnought"))
	assert_eq(BlastTable.hull_scale("no_such_hull", &"capital"), 1.0)
	assert_almost_eq(BlastTable.hull_scale("varn_exile", &"capital"), pow(40000.0 / 30000.0, 2.0), 1e-6, "of three ships in one, the one with the reactor")
	assert_eq(BlastTable.capital_death(&"ea_omega", &"destroyer", &"shadows", "reactor").d0, 9000.0, "the ancients' row is not scaled")


func test_a_pooled_hulls_death_is_sized_by_its_role_and_its_cargo() -> void:
	assert_eq(BlastTable.hull_death("raider_fighter").source, &"raider_death")
	assert_eq(BlastTable.hull_death("starfury_aurora").source, &"fighter_death")
	assert_eq(BlastTable.hull_death("ea_shuttle").source, &"small_craft_death", "the loadouts call it a small craft")
	assert_eq(BlastTable.hull_death("saturn_3_freighter").source, &"civilian_death", "the catalogue's role")
	var tanker: BlastSpec = BlastTable.hull_death("saturn_4_tanker")
	assert_eq(tanker.source, &"civilian_death+fuel", "a tanker carries fuel")
	assert_eq([tanker.d0, tanker.impulse], [600.0, 3750.0])
	assert_eq(BlastTable.spec(&"civilian_death").d0, 400.0, "the shared row is untouched")
	assert_eq(BlastTable.hull_death("no_such_hull").source, &"fighter_death", "the default")


func test_three_checks_hold_on_the_table() -> void:
	var starfury: BlastSpec = BlastTable.hull_death("starfury_aurora", 9.3)
	assert_almost_eq(starfury.damage_at(20.0) / STARFURY_HULL, 0.11, 0.005, "a Starfury's death takes 11 % from a wingman 20 m away")
	assert_eq(starfury.damage_at(30.0), 0.0, "and nothing from one 30 m away")
	var reactor: BlastSpec = BlastTable.spec(&"capital_reactor")
	assert_gt(reactor.damage_at(850.0), STARFURY_HULL, "a capital's reactor kills a fighter inside its fireball")
	assert_lt(reactor.damage_at(950.0), STARFURY_HULL, "but not much farther")
	assert_almost_eq(reactor.damage_at(500.0) / OMEGA_HULL, 0.0875, 0.005, "and takes 9 % from a capital 500 m away")


func test_a_hit_volumes_nearest_point_to_a_blast() -> void:
	var box: HitShape = HitShape.make_box(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 5.0)), Vector3(4.0, 2.0, 10.0))
	assert_eq(box.nearest_point(Vector3(10.0, 0.0, 5.0)), Vector3(2.0, 0.0, 5.0))
	assert_eq(box.nearest_point(Vector3(1.0, 0.5, 6.0)), Vector3(1.0, 0.5, 6.0), "inside: the point itself")
	assert_eq(box.nearest_point(Vector3(10.0, 10.0, 30.0)), Vector3(2.0, 1.0, 10.0), "a corner")
	var capsule: HitShape = HitShape.make_capsule(Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO), 1.0, 6.0)
	# Laid along z by the turn: its axis runs from z -2 to 2, radius 1.
	assert_true(capsule.nearest_point(Vector3(0.0, 0.0, 10.0)).is_equal_approx(Vector3(0.0, 0.0, 3.0)), "past its end cap")
	assert_true(capsule.nearest_point(Vector3(5.0, 0.0, 1.0)).is_equal_approx(Vector3(1.0, 0.0, 1.0)), "off its side")
