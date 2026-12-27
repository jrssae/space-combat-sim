extends TestSteps
## The core's one table of how its factions regard each other, in the main scene: a changed relation reaches it with the next refresh,
## both ways round, and the turrets, the locks and the fights go on with the one they hold until their own step takes the new one.

const MINBARI: StringName = &"minbari"
const NIAL: StringName = &"minbari_nial"
const FAR_OFF := Vector3(60_000.0, 40_000.0, 0.0)
const APART_M: float = 2000.0

var main: Main
var sim: SimCore


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	_relate(Factions.Relation.NEUTRAL)
	sim = SimCore.for_tree(get_tree())
	for i: int in 2:
		main.ships.prepare([NIAL, &"starfury_ally"][i], 1)
		var c: Combatant = main.ships.acquire("Ship %d" % i, main.world.to_universe(FAR_OFF + Vector3(APART_M * i, 0.0, 0.0)), Basis.IDENTITY,
				main.world.rest_velocity(), IdleBrain.new(), [NIAL, &"starfury_ally"][i])
		c.damageable.invulnerable = true
	await _ticks(2)


func after_each() -> void:
	Factions.apply_overrides([] as Array[Dictionary])
	ContactScan.invalidate()


func _relate(relation: Factions.Relation) -> void:
	Factions.apply_overrides([{"a": MINBARI, "b": Factions.EARTH_ALLIANCE, "relation": relation}] as Array[Dictionary])


# Whether each of the two has an enemy beside it, as the core answers now.
func _foes() -> Array[bool]:
	var out: Array[bool] = []
	for side: StringName in [MINBARI, Factions.EARTH_ALLIANCE]:
		out.append(bool(sim.core.foe_near((sim.core.factions() as Array).find(side), FAR_OFF, APART_M * 2.0)))
	return out


func test_a_changed_relation_counts_from_the_readers_next_step() -> void:
	sim.turrets.refresh_relations()
	assert_eq(_foes(), [false, false] as Array[bool], "neutral to each other")
	_relate(Factions.Relation.HOSTILE)
	assert_eq(_foes(), [false, false] as Array[bool], "nobody has built the table again")
	sim.refresh_relations()
	assert_eq(_foes(), [false, false] as Array[bool], "another reader's step has, and the turrets still hold theirs")
	sim.turrets.refresh_relations()
	assert_eq(_foes(), [true, true] as Array[bool], "enemies, both ways round")
	_relate(Factions.Relation.FRIENDLY)
	sim.turrets.refresh_relations()
	assert_eq(_foes(), [false, false] as Array[bool], "friends")


func test_a_table_that_is_not_square_is_refused() -> void:
	_relate(Factions.Relation.HOSTILE)
	sim.turrets.refresh_relations()
	assert_false(bool(sim.core.set_relations(3, PackedByteArray([0, 1]))))
	assert_engine_error("set_relations: 2 entries for 3 factions")
	sim.core.turrets_take_relations()
	assert_eq(_foes(), [true, true] as Array[bool], "the one before stays")
