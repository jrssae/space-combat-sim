extends GutTest
## A side that stands apart from its people (`FactionTable.stand_apart`): the player's, once somebody has turned on him.

const EA: StringName = Factions.EARTH_ALLIANCE
const NARN: StringName = &"narn"
const CENTAURI: StringName = &"centauri"
const SIDE: StringName = &"player_side"

var table: FactionTable


func before_each() -> void:
	table = FactionTable.load_file(Factions.TABLE_PATH)["table"]


func test_a_new_side_stands_as_its_people_do() -> void:
	var before: int = table.revision
	assert_eq(table.stand_apart(SIDE, EA), "")
	assert_gt(table.revision, before, "the core's copies are built again")
	assert_eq(table.relation(SIDE, EA), Factions.Relation.FRIENDLY)
	for other: StringName in table.ids():
		if other != EA:
			assert_eq(table.relation(SIDE, other), table.relation(EA, other), other)
			assert_eq(table.relation(other, SIDE), table.relation(EA, other), other)
	assert_true(table.has(SIDE))
	assert_false(table.ids().has(SIDE), "no list of factions shows it")
	assert_eq(table.display_name(SIDE), "Earth Alliance")
	assert_eq(table.fighters(SIDE), table.fighters(EA))


func test_who_turns_on_it_leaves_its_people_alone() -> void:
	table.stand_apart(SIDE, EA)
	table.turn_on(NARN)
	assert_eq(table.relation(SIDE, NARN), Factions.Relation.HOSTILE)
	assert_eq(table.relation(NARN, SIDE), Factions.Relation.HOSTILE)
	assert_eq(table.relation(EA, NARN), Factions.Relation.NEUTRAL)
	assert_eq(table.relation(SIDE, CENTAURI), Factions.Relation.NEUTRAL)
	table.turn_on(EA)
	assert_eq(table.relation(SIDE, EA), Factions.Relation.HOSTILE, "its own people too")


func test_an_ally_is_the_sides_alone_and_a_foe_first() -> void:
	assert_ne(table.befriend(NARN), "", "nobody stands apart yet")
	table.stand_apart(SIDE, EA)
	var before: int = table.revision
	table.befriend(NARN)
	assert_gt(table.revision, before, "the core reads the table again")
	assert_eq(table.relation(SIDE, NARN), Factions.Relation.FRIENDLY)
	assert_eq(table.relation(NARN, SIDE), Factions.Relation.FRIENDLY)
	assert_eq(table.relation(EA, NARN), Factions.Relation.NEUTRAL)
	table.turn_on(NARN)
	assert_eq(table.relation(SIDE, NARN), Factions.Relation.HOSTILE)
	table.turn_on(NARN, false)
	table.befriend(NARN, false)
	assert_eq(table.relation(SIDE, NARN), Factions.Relation.NEUTRAL)


func test_it_ends_whole() -> void:
	table.stand_apart(SIDE, EA)
	table.turn_on(NARN)
	table.stand_together()
	assert_false(table.has(SIDE))
	assert_eq(table.relation(SIDE, NARN), Factions.Relation.NEUTRAL)
	assert_eq(table.people(SIDE), SIDE)


func test_what_cannot_stand_apart() -> void:
	assert_ne(table.stand_apart(NARN, EA), "")
	assert_ne(table.stand_apart(SIDE, &"nobody"), "")
	assert_ne(table.turn_on(NARN), "", "nobody stands apart yet")
