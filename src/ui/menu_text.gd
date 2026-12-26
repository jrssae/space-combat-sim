class_name MenuText
extends RefCounted
## The menus' type size: the `menu_text_size` setting is the body text's, and every other menu text keeps its distance from it.
## The sizes live in the menus' one theme, so a change shows at once on every menu page. The HUD has its own sizes.

const SETTING: StringName = &"menu_text_size"
const THEME_PATH: String = "res://src/frontend/theme.tres"
## How much larger (or smaller) than the body text each label variation of the theme is.
const STEPS: Dictionary[StringName, int] = {
	&"Title": 12, &"Instruction": 6, &"Headline": 2, &"Heading": -4, &"Small": -4, &"Detail": -6}


## Puts the setting's size into the theme, now and on every change. Whatever shows menu text calls it as it is built.
static func follow() -> void:
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)
	apply(body_px())


## The body text's size now, px.
static func body_px() -> int:
	return int(Settings.get_value(SETTING))


## Sizes the menus' theme for body text of `px`.
static func apply(px: int) -> void:
	var theme := load(THEME_PATH) as Theme
	if theme.default_font_size == px:
		return
	theme.default_font_size = px
	for variation: StringName in STEPS:
		theme.set_font_size(&"font_size", variation, px + STEPS[variation])


## A theme of type sizes alone for body text of `px`, for a box that cannot hold the menus' own.
static func sizes(px: int) -> Theme:
	var out := Theme.new()
	out.set_font_size(&"font_size", &"Label", px)
	for variation: StringName in STEPS:
		out.set_font_size(&"font_size", variation, px + STEPS[variation])
	return out


static func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key == SETTING:
		apply(body_px())
