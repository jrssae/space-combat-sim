class_name BackArrow
extends RefCounted
## The arrow before the word on a Back button. The menu's font has no arrow of its own, and a system font's would differ from one
## computer to the next, so it is drawn: white, then tinted as the button's text is.

const DRAWN_PX: int = 64
const SHAPE: String = """<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path d="M21 12H4M11 5l-7 7 7 7"
 fill="none" stroke="#ffffff" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>"""

static var _texture: Texture2D = null


## Puts the arrow before `button`'s text, as tall as the text and in its colors in every state.
static func put_on(button: Button) -> void:
	button.icon = texture()
	button.theme_changed.connect(_fit.bind(button))
	_fit(button)
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var text_color := StringName("font_color" if state == "normal" else "font_%s_color" % state)
		button.add_theme_color_override(StringName("icon_%s_color" % state), button.get_theme_color(text_color))


static func texture() -> Texture2D:
	if _texture == null:
		var image := Image.new()
		if image.load_svg_from_string(SHAPE, float(DRAWN_PX) / 24.0) == OK:
			_texture = ImageTexture.create_from_image(image)
	return _texture


# As large as the button's text, in the size it has now.
static func _fit(button: Button) -> void:
	var px: int = button.get_theme_font_size(&"font_size")
	if button.get_theme_constant(&"icon_max_width") != px:
		button.add_theme_constant_override(&"icon_max_width", px)
