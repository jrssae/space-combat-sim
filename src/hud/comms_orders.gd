class_name CommsOrders
extends Node
## What the comms menu's orders to another ship or a station share (M8-T34's `StationCommands`, M10-T77's `CapitalOrders`):
## the one who takes them answers on the comms panel, the mission's when one runs, else the one all these nodes share; the answers are data
## (a `lines` table by key). Main's child; a subclass calls `_setup_comms` in its `_ready` and `super` in `_physics_process`.

var services: GameServices = null
## The answers by key, from the subclass's data file.
var lines: Dictionary = {}
## Orders carried out, and the last answer (for the console and tests).
var given: int = 0
var last_line: String = ""
## The answers when no mission runs: the flight's one queue, shown by one panel, so no two lines stand on each other. The first of these
## nodes makes and ticks it (`GameServices.radio`).
var queue: DialogQueue = DialogQueue.new()

var _book: DialogBook = DialogBook.new()
var _panel: CommsPanel = null


func _physics_process(delta: float) -> void:
	if services == null or services.radio == self:
		queue.tick(delta)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


# The speakers everyone knows and the panel, for when no mission runs: the flight's, made by whoever comes first.
func _setup_comms() -> void:
	if services != null:
		if is_instance_valid(services.radio):
			queue = services.radio.queue
			_book = services.radio._book
			_panel = services.radio._panel
			return
		services.radio = self
	var speakers: Dictionary = JsonFile.load_checked(DialogBook.SPEAKERS_PATH)
	if String(speakers["error"]).is_empty():
		_book.add_speakers(speakers["data"], DialogBook.SPEAKERS_PATH)
	_panel = CommsPanel.new()
	add_child(_panel)
	_panel.bind(queue, _book, services.audio if services != null else null)
	if services != null:
		_panel.follow(services)


## The radio line on the picture now (window pixels), an empty rect with none.
func plate_now() -> Rect2:
	return _panel.plate_now() if is_instance_valid(_panel) else Rect2()


# A data file's object, or {} with an error pushed.
static func _read_data(path: String, owner_name: String) -> Dictionary:
	var read: Dictionary = JsonFile.load_checked(path)
	if not String(read["error"]).is_empty() or not read["data"] is Dictionary:
		push_error("%s: %s" % [owner_name, read["error"]])
		return {}
	return read["data"]


# `on`/`off` set a toggle; anything else flips it from `now`.
static func _flip(arg: String, now: bool) -> bool:
	match arg.to_lower():
		"on":
			return true
		"off":
			return false
	return not now


func _text(key: String, fill: Dictionary = {}) -> String:
	return Sentences.fill(str(lines.get(key, key.to_upper())), fill)


# A speaker made at run time (a capital's captain) known to both books that may show its lines. One whose body flies under another
# name or side by now is replaced.
func _ensure_speaker(id: StringName, speaker_name: String, callsign: String, faction: StringName) -> void:
	var entry: Dictionary = {"speakers": [{"id": String(id), "name": speaker_name, "callsign": callsign, "faction": String(faction)}]}
	for book: DialogBook in _books():
		var known: DialogBook.Speaker = book.speaker(id)
		if known != null and known.name == speaker_name and known.callsign == callsign and known.faction == faction:
			continue
		book.forget_speaker(id)
		book.add_speakers(entry, "comms orders")


func _forget_speaker(id: StringName) -> void:
	for book: DialogBook in _books():
		book.forget_speaker(id)


# The books whose lines may be shown now, the mission's last.
func _books() -> Array[DialogBook]:
	var out: Array[DialogBook] = [_book]
	var api: MissionApi = services.mission.api if services != null and services.mission != null else null
	if api != null and api.dialog_book != null:
		out.append(api.dialog_book)
	return out


# One answer on the comms panel: the mission's when one runs (one panel, one queue), else the shared one.
func _say(line_id: StringName, speaker: StringName, text: String) -> void:
	last_line = text
	var line := DialogBook.Line.new(line_id, speaker, text)
	line.by = _books()[-1].speaker(speaker)  # the line may wait until its speaker is another ship
	var api: MissionApi = services.mission.api if services != null and services.mission != null else null
	if api != null:
		api.dialog.say(line)
	else:
		queue.say(line)
