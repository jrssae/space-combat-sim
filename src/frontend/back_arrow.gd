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
	put_picture(button, texture())
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var text_color := StringName("font_color" if state == "normal" else "font_%s_color" % state)
		button.add_theme_color_override(StringName("icon_%s_color" % state), button.get_theme_color(text_color))


## Puts a white `picture` before `button`'s text, as tall as the text.
static func put_picture(button: Button, picture: Texture2D) -> void:
	button.icon = picture
	var fit: Callable = _fit.bind(button.get_instance_id())
	button.theme_changed.connect(fit, CONNECT_DEFERRED)  # at the signal itself the button still reads its old text size
	fit.call()


static func texture() -> Texture2D:
	if _texture == null:
		_texture = drawn(SHAPE)
	return _texture


## The SVG text `shape`, 24 units wide, as a texture.
static func drawn(shape: String) -> Texture2D:
	var image := Image.new()
	return ImageTexture.create_from_image(image) if image.load_svg_from_string(shape, float(DRAWN_PX) / 24.0) == OK else null


# As large as the button's text, in the size it has now.
static func _fit(id: int) -> void:
	var button: Button = instance_from_id(id) as Button
	if button == null:
		return
	var px: int = button.get_theme_font_size(&"font_size")
	if button.get_theme_constant(&"icon_max_width") != px:
		button.add_theme_constant_override(&"icon_max_width", px)
