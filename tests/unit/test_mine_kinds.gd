extends GutTest
## The mine kinds' numbers (M10-T15, Q20, Q53; `data/capitals/mines.json`): T03's table (docs/assets-capital.md, "Mines"), the
## blast each goes off with, what the native rows are told, the battle laying of the one kind a hull lays, and the constants
## the native kernel mirrors.


func test_the_kinds_hold_t03s_numbers() -> void:
	assert_eq(MineKinds.NAMES, [&"mine_prox", &"mine_energy"] as Array[StringName])
	assert_eq(MineKinds.number(MineKinds.PROX, "trigger_m"), 60.0, "a proximity mine: 60 m from the hull's surface")
	assert_eq(MineKinds.number(MineKinds.ENERGY, "trigger_m"), 100.0, "an energy mine: 100 m, well inside its blast")
	assert_eq([MineKinds.number(MineKinds.ENERGY, "arm_s"), MineKinds.number(MineKinds.ENERGY, "fuse_s")], [5.0, 120.0],
			"it arms after 5 s and goes off by itself 2 minutes later")
	for k: int in MineKinds.NAMES.size():
		assert_false(bool(MineKinds.row(k)["capitals_only"]), "any hostile hull sets %s off" % MineKinds.NAMES[k])
	for k: int in MineKinds.NAMES.size():
		assert_eq(MineKinds.number(k, "radar_m"), 1000.0, "%s shows on the radar 1 km out" % MineKinds.NAMES[k])


func test_each_kind_goes_off_with_its_row_of_the_blast_table() -> void:
	var expected: Array = [[300.0, 120.0], [250.0, 300.0]]
	for k: int in MineKinds.NAMES.size():
		var blast: BlastSpec = MineKinds.blast(k)
		assert_not_null(blast, "%s has a blast" % MineKinds.NAMES[k])
		assert_eq([blast.d0, blast.radius_m], expected[k], "%s's blast is T03's" % MineKinds.NAMES[k])
	var spec: PackedFloat64Array = MineKinds.numbers(MineKinds.PROX)
	assert_eq(spec.size(), 8, "the numbers the rows take")
	assert_eq(MineKinds.numbers(MineKinds.ENERGY)[7], 450.0, "how far the ship that laid it must have been: one and a half blasts")
	assert_eq(spec[5], 120.0, "the blast radius is the table's, for the chain")


func test_only_the_battles_kind_has_laying_numbers() -> void:
	assert_true(MineKinds.laying(MineKinds.PROX).is_empty(), "a proximity mine is laid by data, never by a hull")
	var energy: PackedFloat64Array = MineKinds.laying(MineKinds.ENERGY)
	assert_eq([energy[0], energy[1], energy[2], energy[6], energy[8]], [0.0, 4000.0, 20.0, 20.0, 60.0],
			"dropped at 20 m/s, one every 20 s, for a warship within 4 km that passes within a minute")


func test_the_loadouts_name_the_hulls_that_lay_and_their_mine_weapons_exist() -> void:
	assert_eq(CapitalData.weapon_kind("narn_energy_mine"), "mine_energy")
	assert_eq(CapitalData.weapon_kind("ea_mine"), "mine_prox")
	assert_false((CapitalData.weapon_entry("narn_energy_mine") as Dictionary).has("speed_mps"), "it is dropped, not launched")


func test_a_hulls_mine_mounts_become_layers_by_the_kind_of_their_weapon() -> void:
	var hardpoints: Dictionary = {"weapons": [
			{"name": "turret", "kind": "turret", "weapon": "narn_light_pulse"},
			{"name": "mine_l", "kind": "mine", "weapon": "narn_energy_mine", "section": "bow", "position": [3.0, 0.0, -20.0], "forward": [0, 0, 1]},
			{"name": "drop", "kind": "mine", "weapon": "narn_energy_mine", "position": [0.0, -2.0, 30.0], "forward": [0, 0, 1]},
			{"name": "field_only", "kind": "mine", "weapon": "narn_mine"}]}
	var layers: Array[Dictionary] = MineLayers.of_hardpoints(hardpoints, &"test_hull")
	assert_eq(layers.size(), 2, "the energy mines; a proximity mine is never laid in battle")
	assert_eq([layers[0]["name"], layers[0]["kind"]], ["mine_l", MineKinds.ENERGY])
	assert_eq([layers[1]["name"], layers[1]["kind"]], ["drop", MineKinds.ENERGY])
	assert_eq(layers[1]["forward"], Vector3(0.0, 0.0, 1.0), "the way a mine leaves")


## An asset built before its hull lost a weapon still has that mount: the game sees none there.
func test_a_mount_whose_weapon_is_gone_from_the_loadouts_is_left_out() -> void:
	var hardpoints: Dictionary = {"weapons": [{"name": "gun", "kind": "turret", "weapon": "centauri_light_particle"},
			{"name": "mines", "kind": "mine", "weapon": "no_such_mine"}, {"name": "unassigned", "kind": "turret"}], "bays": []}
	CapitalData.drop_lost_weapons(hardpoints)
	assert_eq((hardpoints["weapons"] as Array).map(func(m: Dictionary) -> String: return m["name"]), ["gun", "unassigned"])
	var none: Dictionary = {}
	CapitalData.drop_lost_weapons(none)
	assert_eq(none, {})
