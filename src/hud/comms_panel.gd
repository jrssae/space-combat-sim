class_name CommsPanel
extends CanvasLayer
## The comms panel (architecture §18 D53, M5-T06): the line a mission is speaking, as a subtitle at the bottom of the window with
## the speaker's callsign above it in their faction's colour, in both camera views. `DialogQueue` decides what is showing; this
## node only draws it and plays the squelches that frame each line (`radio_open` as it starts, `radio_close` as it ends by
## itself; a cut line makes no close). `CommsLayout` places it. It sits on its own layer, above the HUD (40) and below the pause
## menu (60), so it neither fades with the chase view's HUD nor vanishes when the HUD is switched off: a cinematic hides the
## HUD and still needs its subtitles. The cockpit's right screen keeps the wing roster and the acknowledgements.
##
## Console: provider `dialog` (`showing`, `line`, `speaker`, `text`, `queued`, `remaining_s`, `lines_shown`).

const LAYER: int = 41
const PLATE_COLOR: Color = Color(0.0, 0.0, 0.0, 0.62)
const TEXT_COLOR: Color = Color(0.94, 0.98, 0.96)
## The squelches' variation on their `SoundMix` level (which already sits them under the menu sounds and a voice).
const SQUELCH_DB: float = 0.0
## Larger text gives way in steps of this much of its scale to keep a long line off the middle of the view.
const SHRINK_STEP: float = 0.05

var queue: DialogQueue = null
var book: DialogBook = null
var audio: AudioDirector = null
## The viewer whose view of a speaker's faction picks the callsign colour.
var viewer_faction: StringName = Factions.EARTH_ALLIANCE

## What the last draw put on screen (tests read it): the plate, the callsign and its colour, the text, and how many draws.
var drawn_plate: Rect2 = Rect2()
var drawn_callsign: String = ""
var drawn_color: Color = Color.WHITE
var drawn_text: String = ""
var draws: int = 0
## Lines started so far, and squelches played.
var lines_shown: int = 0
## Returns the `InputSource.Device` the pilot used last; unset, the pad. A line's `{action:...}` placeholders are drawn as its symbols.
var device_source: Callable = Callable()
## Returns the boxes (Array[Rect2], window pixels) of the text on the picture that a line must not cover.
var keep_clear: Callable = Callable()
## Returns whether the pilot looks out of the cabin (the plate then stands at the top of the view); unset, never.
var cockpit_source: Callable = Callable()

var _canvas: CommsCanvas = null
# The boxes the last draw kept clear of.
var _cleared: Array[Rect2] = []
var _in_cockpit: bool = false
var _drawn_scale: float = 1.0
# The text the last draw had, with its marks, and the pad it was drawn for.
var _drawn_marked: String = ""
var _drawn_layout: StringName = &""


## Gives the panel the queue to show, the book that names the speakers and the audio director for the squelches.
func bind(p_queue: DialogQueue, p_book: DialogBook, p_audio: AudioDirector) -> void:
	_unbind()
	queue = p_queue
	book = p_book
	audio = p_audio
	if queue != null:
		queue.started.connect(_on_started)
		queue.finished.connect(_on_finished)
	_redraw()


func _ready() -> void:
	layer = LAYER
	name = "CommsPanel"
	_canvas = CommsCanvas.new()
	_canvas.name = "CommsCanvas"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.panel = self
	add_child(_canvas)
	DebugConsole.registry.register_provider(&"dialog", ConsoleVars.new({
		&"showing": {"get": is_showing, "doc": "A comms line is on screen"},
		&"line": {"get": func() -> String: return String(queue.current.id) if is_showing() else "none", "doc": "The id of the line showing"},
		&"speaker": {"get": func() -> String: return callsign() if is_showing() else "none", "doc": "The callsign of who is speaking"},
		&"text": {"get": shown_text, "doc": "The subtitle showing, its controls named as bound now"},
		&"queued": {"get": func() -> int: return queue.queued_count() if queue != null else 0, "doc": "Lines waiting their turn"},
		&"remaining_s": {"get": func() -> float: return queue.remaining_s() if queue != null else 0.0, "unit": "s",
				"doc": "Time left on the line showing"},
		&"lines_shown": {"get": func() -> int: return lines_shown, "doc": "Lines started so far in this mission"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	_unbind()


## A line is on screen.
func is_showing() -> bool:
	return queue != null and queue.current != null


## The callsign of the speaker showing ("" when nothing shows or the book does not know them).
func callsign() -> String:
	var speaker: DialogBook.Speaker = _speaker()
	return speaker.callsign if speaker != null else ""


## Draws the plate on `canvas`: the callsign in the faction's colour over the wrapped line. Called from the canvas's `_draw`.
func paint(canvas: Control) -> void:
	if not is_showing():
		return
	_in_cockpit = _is_cockpit()
	var layout: CommsLayout = CommsLayout.compute(canvas.size, _in_cockpit)
	var font: Font = HudPainter.font()
	var text: String = _marked_text()
	var lines: SymbolText = SymbolText.of(font, text, layout.text_px, layout.text_width())
	_cleared = _boxes_to_clear()
	_drawn_scale = HudText.scale
	var plate: Rect2 = layout.plate(lines.size.y, _cleared)
	var most: float = HudText.scale
	while most > 1.0 and not layout.clears_the_middle(plate):
		most = maxf(most - SHRINK_STEP, 1.0)
		layout = CommsLayout.compute(canvas.size, _in_cockpit, most)
		lines = SymbolText.of(font, text, layout.text_px, layout.text_width())
		plate = layout.plate(lines.size.y, _cleared)
	var color: Color = _color()
	var name_text: String = callsign()
	canvas.draw_rect(plate, PLATE_COLOR, true)
	canvas.draw_rect(Rect2(plate.position, Vector2(maxf(3.0 * layout.scale, 2.0), plate.size.y)), color, true)
	var left: float = plate.position.x + layout.pad_px
	var callsign_at := Vector2(left, plate.position.y + layout.pad_px + float(layout.callsign_px))
	GameFonts.draw_shadowed(canvas, font, callsign_at, name_text, layout.callsign_px, color)
	lines.draw(canvas, Vector2(left, plate.position.y + layout.pad_px + float(layout.callsign_px) * CommsLayout.CALLSIGN_ROW), TEXT_COLOR)
	drawn_plate = plate
	drawn_callsign = name_text
	drawn_color = color
	drawn_text = ControlSymbols.plain(text)
	_drawn_marked = text
	_drawn_layout = PadLayout.active
	draws += 1


## The line as it reads now in words ("" with none): its controls named as the pilot's device binds them at this moment.
func shown_text() -> String:
	return ControlSymbols.plain(_marked_text())


# The line with its controls marked for their symbols: a rebind, another device and another pad show while the line is still up.
func _marked_text() -> String:
	if not is_showing():
		return ""
	var device: InputSource.Device = device_source.call() if device_source.is_valid() else InputSource.Device.PAD
	return ControlSymbols.resolve(queue.current.text, device)


func _process(_delta: float) -> void:
	if not is_showing():
		return
	if (queue.current.text.contains(ControlText.OPEN) and (_marked_text() != _drawn_marked or PadLayout.active != _drawn_layout)) or _boxes_to_clear() != _cleared or _is_cockpit() != _in_cockpit or HudText.scale != _drawn_scale:
		_redraw()


func _boxes_to_clear() -> Array[Rect2]:
	return keep_clear.call() if keep_clear.is_valid() else ([] as Array[Rect2])


func _is_cockpit() -> bool:
	return bool(cockpit_source.call()) if cockpit_source.is_valid() else false


## Shares what every panel of a flight reads of it: the pilot's device, the view and the text that stands on the picture.
func follow(services: GameServices) -> void:
	keep_clear = services.text_on_picture
	device_source = services.pilot_device
	cockpit_source = services.sees_the_cabin


## The plate as drawn last while a line shows, else an empty rect.
func plate_now() -> Rect2:
	return drawn_plate if is_showing() else Rect2()


func _unbind() -> void:
	if queue != null:
		if queue.started.is_connected(_on_started):
			queue.started.disconnect(_on_started)
		if queue.finished.is_connected(_on_finished):
			queue.finished.disconnect(_on_finished)


func _on_started(_ticket: int, _line: DialogBook.Line) -> void:
	lines_shown += 1
	_play(&"radio_open")
	_redraw()


func _on_finished(_ticket: int, _line: DialogBook.Line, cut: bool) -> void:
	if not cut:
		_play(&"radio_close")
	_redraw()


# Nothing plays while the scene is going (a line cut at quit would outlive the audio's own clean-up and leak its stream).
func _play(sound: StringName) -> void:
	if audio != null and is_instance_valid(audio) and audio.is_inside_tree() and is_inside_tree():
		audio.play_ui(sound, SQUELCH_DB)


func _redraw() -> void:
	if _canvas != null:
		_canvas.queue_redraw()


func _speaker() -> DialogBook.Speaker:
	if not is_showing() or book == null:
		return null
	return book.speaker_of(queue.current)


func _color() -> Color:
	var speaker: DialogBook.Speaker = _speaker()
	return CommsLayout.faction_color(speaker.faction, viewer_faction) if speaker != null else TEXT_COLOR


## The control the panel draws on, full window.
class CommsCanvas extends Control:
	var panel: CommsPanel = null

	func _draw() -> void:
		if panel != null:
			panel.paint(self)
