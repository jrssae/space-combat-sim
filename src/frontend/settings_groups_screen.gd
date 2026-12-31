class_name SettingsGroupsScreen
extends ChoiceListScreen
## The Settings list (M5-T45): the five groups of `SettingsSchema.GROUPS`, each opening a `SettingsScreen` for its
## categories; the Controls page also links to the two mapping pages (`ControlsScreen`).
## Both the start screen and the pause menu push this page, so they offer the same five.


func _init() -> void:
	var entries: Array[Dictionary] = []
	for group: Dictionary in SettingsSchema.GROUPS:
		entries.append({"id": group["id"], "text": group["title"],
				"info": ObjectivesModel.briefing(String(group["title"]), String(group["help"]), "SETTINGS")})
	setup("Settings", entries)
	add_back_option()
	chosen.connect(_on_chosen)


## The diagram stands here for a controller that is connected.
func wants_pad() -> bool:
	var joypads: Node = get_node_or_null(^"/root/Joypads")
	return joypads != null and not (joypads.get(&"report") as JoypadReport).pads().is_empty()


func _on_chosen(id: StringName) -> void:
	push_requested.emit(MenuScreens.settings_screen(id))
