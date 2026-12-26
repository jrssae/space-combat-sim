extends GutTest
## `ShipLife`, the one rule of every hull bar: the least that is left of the hull's points and of each section whose loss ends the
## ship, with the part that sets it named; a hit on any other part moves it only by what the hull loses.

const HULL: float = 10000.0
# Sections in a row along z, each 100 m long: [kind, share of the hull].
const LAYOUT: Array = [["structure", 0.58], ["bridge", 0.02], ["magazine", 0.05], ["fuel", 0.1], ["reactor", 0.15], ["hangar", 0.1]]


func _ship() -> CapitalDamage:
	var sections := CapitalSections.new()
	for i: int in LAYOUT.size():
		var kind: String = LAYOUT[i][0]
		sections.by_name[kind] = {"name": kind, "kind": kind, "hull_share": LAYOUT[i][1], "piece": "hull",
				"aabb_min": [-20.0, -20.0, 100.0 * i], "aabb_max": [20.0, 20.0, 100.0 * i + 100.0]}
	return CapitalDamage.build(sections, {"weapons": [{"name": "gun", "section": "structure", "kind": "turret", "weapon": "ea_pulse_medium",
			"position": [0.0, 20.0, 50.0]}]}, HULL)


func _life(damage: CapitalDamage) -> ShipLife:
	return ShipLife.least(ShipLife.ways_of_ship(damage), damage.healable())


func test_a_whole_ship_is_whole_and_the_hull_has_the_bar() -> void:
	var life: ShipLife = _life(_ship())
	assert_eq([life.share, life.part, life.healable, ShipLife.word_of(life.part)], [1.0, "", 0.0, ""])


func test_shots_at_a_part_that_ends_the_ship_run_the_bar_down_with_it() -> void:
	for kind: String in ["bridge", "magazine", "fuel", "reactor"]:
		var damage: CapitalDamage = _ship()
		damage.hit_part(kind, 0.8 * damage.sections[kind].max_hp)
		var life: ShipLife = _life(damage)
		assert_gt(damage.hull_fraction(), 0.55, "%s: the hull alone would read as healthy" % kind)
		assert_almost_eq(life.share, 0.2, 1e-6, kind)
		assert_eq([life.part, ShipLife.word_of(life.part)], [kind, kind.to_upper()])
		damage.hit_part(kind, 0.8 * damage.sections[kind].max_hp)
		assert_false(damage.has_power(), "%s: the ship is lost with it" % kind)


func test_the_hull_has_the_bar_while_it_is_the_nearer_end() -> void:
	var damage: CapitalDamage = _ship()
	damage.hit_part("reactor", 0.1 * damage.sections["reactor"].max_hp)
	damage.hit_part("structure", 4000.0)
	var life: ShipLife = _life(damage)
	assert_almost_eq(life.share, damage.hull_fraction(), 1e-6)
	assert_eq(life.part, "")


func test_a_part_the_ship_outlives_moves_it_only_by_what_the_hull_loses() -> void:
	var damage: CapitalDamage = _ship()
	var lost: float = damage.hit_mount("gun", damage.mounts["gun"].max_hp)
	lost += damage.hit_part("hangar", 0.9 * damage.sections["hangar"].max_hp)
	assert_false(damage.mounts["gun"].alive)
	var life: ShipLife = _life(damage)
	assert_almost_eq(life.share, 1.0 - lost / HULL, 1e-6)
	assert_eq(life.part, "")


func test_what_heals_shows_as_far_as_the_part_that_sets_the_bar_comes_back() -> void:
	var ways: Array[ShipLife.Way] = [ShipLife.Way.new("", 800.0, 1000.0, 0.1), ShipLife.Way.new("reactor", 100.0, 400.0, 0.1, 0.5)]
	var life: ShipLife = ShipLife.least(ways, 50.0)
	assert_eq([life.share, life.part], [0.25, "reactor"])
	assert_almost_eq(life.healable, 0.25, 1e-6, "50 of the hull's points are 100 of the reactor's")
	assert_almost_eq(ShipLife.least(ways, 200.0).healable, 0.75, 1e-6, "all of both")


func test_a_ship_without_sections_reads_its_hull_and_a_bare_node_nothing() -> void:
	var owner_node := Node3D.new()
	add_child_autofree(owner_node)
	assert_null(ShipLife.of(owner_node))
	var hull := Damageable.new()
	hull.setup([] as Array[Dictionary], 100.0, &"neutral")
	owner_node.add_child(hull)
	hull.hull.apply(40.0)
	assert_almost_eq(ShipLife.of(owner_node).share, 0.6, 1e-6)


func test_a_station_reads_its_reactor_too() -> void:
	var sections := StationSections.new()
	for i: int in 3:
		sections.sections.append({"name": ["command", "cargo", "reactor"][i], "body": "frame",
				"aabb": AABB(Vector3(100.0 * i, -20.0, -20.0), Vector3(100.0, 40.0, 40.0))})
		sections.max_health.append(1000.0)
	sections.health = sections.max_health.duplicate()
	var damage: StationDamage = StationDamage.make(sections, null, {"command": "bridge", "reactor": "reactor"})
	damage.hit_section(2, 700.0)
	var life: ShipLife = ShipLife.least(ShipLife.ways_of_station(damage))
	assert_almost_eq(life.share, 0.3, 1e-6)
	assert_eq(life.part, "reactor")


func test_the_hud_names_the_part_beside_both_bars() -> void:
	var input := HudInput.new()
	input.hull_fraction = 0.2
	input.hull_part = "reactor"
	var target := TargetReadout.new()
	target.position = Vector3(0.0, 0.0, -3000.0)
	target.hull_fraction = 0.4
	target.hull_part = "bridge"
	input.target = target
	var frame: HudFrame = HudLayout.compute(input)
	assert_eq([frame.hull_word, frame.target_hull, frame.target_hull_word], ["REACTOR", 0.4, "BRIDGE"])
	input.target_unknown = true
	input.hull_part = ""
	frame = HudLayout.compute(input)
	assert_eq([frame.hull_word, frame.target_hull, frame.target_hull_word], ["", -1.0, ""], "nothing told of an unknown")
