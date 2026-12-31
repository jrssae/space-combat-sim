extends GutTest
## ControlHelp (architecture §18.31): the mapping pages' groups, and each action's name and explanation.


func test_every_action_is_in_exactly_one_group() -> void:
	var seen: Dictionary[StringName, int] = {}
	for group: Dictionary in ControlHelp.GROUPS:
		for action: StringName in group["actions"]:
			seen[action] = seen.get(action, 0) + 1
	for action: StringName in InputAdapter.ACTIONS:
		assert_eq(seen.get(action, 0), 1, String(action))
	assert_eq(seen.size(), InputAdapter.ACTIONS.size(), "and nothing else is in one")


func test_the_groups_stand_in_the_order_a_pilot_meets_them() -> void:
	assert_eq(ControlHelp.GROUPS.map(func(group: Dictionary) -> String: return group["title"]),
			["Engines", "Turn and roll", "Strafe", "Weapons and targets", "Wing and comms", "View", "Game"])


func test_every_action_has_a_name_of_its_own_and_an_explanation() -> void:
	var names: Dictionary[String, StringName] = {}
	for action: StringName in InputAdapter.ACTIONS:
		assert_true(ControlHelp.TEXT.has(action), String(action))
		var title: String = ControlHelp.title_of(action)
		assert_false(names.has(title), "%s is the name of %s too" % [title, names.get(title, &"")])
		names[title] = action
		var text: String = ControlHelp.text_of(action)
		assert_true(text.ends_with("."), "a sentence: %s" % text)
		assert_between(text.length(), 12, 110, "short: %s" % text)
