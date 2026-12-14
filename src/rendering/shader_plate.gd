class_name ShaderPlate
extends RefCounted
## The screen a player sees while the shaders are built: what the game is doing and how far it is, and, once the bar has been up
## for a while, that it is needed only once. A short build shows no explanation, which nobody could read in time.
##
## It looks like the loading screen but is drawn straight to the renderer, on a canvas of its own over everything else: the
## build runs inside one frame of the game, where no Control can redraw. Nothing is shown until whoever runs the build presents
## a frame.

const TITLE: String = "BUILDING SHADERS"
const WHY: String = "This is needed only once and takes some time.\nFuture launches are much faster."
const STARTING: String = "Starting ..."
const CLOSING: String = "Closing after the current shader ..."
## The bar has been up this long, ms, before `WHY` joins it.
const WHY_AFTER_MS: int = 2000
## Above the console (100) and every other layer.
const LAYER: int = 127
const WIDTH: float = 640.0
const BAR_HEIGHT: float = 28.0

const _BACKDROP := Color(0.02, 0.03, 0.04)
const _TITLE_COLOR := Color(0.7, 1.0, 0.78)
const _TEXT_COLOR := Color(0.55, 1.0, 0.65)
const _DIM_COLOR := Color(0.55, 1.0, 0.65, 0.75)
const _BAR_COLOR := Color(0.55, 1.0, 0.6, 0.75)
const _BAR_EDGE := Color(0.55, 1.0, 0.6, 0.5)
const _TITLE_PX: int = 34
const _TEXT_PX: int = 22

## The clock, replaced by the tests.
var clock_ms: Callable = Time.get_ticks_msec

var _viewport: Viewport = null
var _open_since_ms: int = 0
var _fraction: float = 0.0
var _status: String = ""
var _explained: bool = false  # the last drawing had `WHY`
var _canvas: RID = RID()
var _item: RID = RID()


func is_open() -> bool:
	return _viewport != null


## The line under the bar: how far the build is.
static func status(done: float) -> String:
	return "%d %%" % floori(clampf(done, 0.0, 1.0) * 100.0)


## Whether the bar has been up long enough for the explanation.
func explains() -> bool:
	return is_open() and int(clock_ms.call()) - _open_since_ms >= WHY_AFTER_MS


## Draws the explanation once it is due, with the bar where it was. True when it did: a frame has to show it.
func add_explanation() -> bool:
	if _explained or not explains():
		return false
	draw(_viewport, _fraction, _status)
	return true


## Changes the line under the bar, where the bar is.
func say(line: String) -> void:
	draw(_viewport, _fraction, line)


## Covers `viewport`, with the bar at `fraction` (0 to 1) and `line` under it.
func draw(viewport: Viewport, fraction: float, line: String) -> void:
	if _viewport == null:
		_open(viewport)
	_fraction = fraction
	_status = line
	_explained = explains()
	var size: Vector2 = viewport.get_visible_rect().size
	var left: float = (size.x - WIDTH) * 0.5
	var y: float = size.y * 0.5 - 70.0
	RenderingServer.canvas_item_clear(_item)
	RenderingServer.canvas_item_add_rect(_item, Rect2(Vector2.ZERO, size), _BACKDROP)
	_line(GameFonts.title(), TITLE, Vector2(left, y), _TITLE_PX, _TITLE_COLOR)
	var bar := Rect2(left, y + 28.0, WIDTH, BAR_HEIGHT)
	RenderingServer.canvas_item_add_rect(_item, bar, _BAR_EDGE)
	RenderingServer.canvas_item_add_rect(_item, bar.grow(-1.0), _BACKDROP)
	var inside: Rect2 = bar.grow(-3.0)
	inside.size.x *= clampf(fraction, 0.0, 1.0)
	RenderingServer.canvas_item_add_rect(_item, inside, _BAR_COLOR)
	_line(GameFonts.body(), line, Vector2(left, bar.end.y + 34.0), _TEXT_PX, _TEXT_COLOR)
	if not _explained:
		return
	var at := Vector2(left, bar.end.y + 88.0)
	for text: String in WHY.split("\n"):
		_line(GameFonts.body(), text, at, _TEXT_PX, _DIM_COLOR)
		at.y += 30.0


func close() -> void:
	if _viewport == null:
		return
	RenderingServer.viewport_remove_canvas(_viewport.get_viewport_rid(), _canvas)
	RenderingServer.free_rid(_item)
	RenderingServer.free_rid(_canvas)
	_viewport = null


func _open(viewport: Viewport) -> void:
	_viewport = viewport
	_open_since_ms = int(clock_ms.call())
	_canvas = RenderingServer.canvas_create()
	_item = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(_item, _canvas)
	RenderingServer.viewport_attach_canvas(viewport.get_viewport_rid(), _canvas)
	RenderingServer.viewport_set_canvas_stacking(viewport.get_viewport_rid(), _canvas, LAYER, 0)


func _line(font: Font, text: String, at: Vector2, px: int, color: Color) -> void:
	font.draw_string(_item, at, text, HORIZONTAL_ALIGNMENT_CENTER, WIDTH, px, color)
