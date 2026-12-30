class_name MenuScreens
extends RefCounted
## Where the front end and the pause menu get the pages they share (architecture §18, D57).

const SettingsScene: PackedScene = preload("res://src/frontend/settings_screen.tscn")
const ControlsScene: PackedScene = preload("res://src/frontend/controls_screen.tscn")


## The Settings list (M5-T45): the five groups, each opening its page. A new one each time.
static func settings() -> MenuScreen:
	return SettingsGroupsScreen.new()


## One settings page (M5-T03): a new one each time. `group` is an id of `SettingsSchema.GROUPS`; empty lists every setting.
static func settings_screen(group: StringName = &"") -> MenuScreen:
	var page: SettingsScreen = SettingsScene.instantiate() as SettingsScreen
	page.group = group
	return page


## The rows of a few settings, without the buttons of a page: a part of another page.
static func settings_part(keys: Array[StringName]) -> MenuScreen:
	var part: SettingsScreen = SettingsScene.instantiate() as SettingsScreen
	part.part_of = keys
	return part


## One mapping page (M5-T04): the controller's (`ControlsModel.PAD`) or the keyboard's and mouse's (`ControlsModel.KEYS`), a new
## one each time, so a page left open elsewhere is never shared.
static func mapping(device: StringName) -> MenuScreen:
	var page: ControlsScreen = ControlsScene.instantiate() as ControlsScreen
	page.device = device
	return page
