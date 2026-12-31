class_name MissionTeaching
extends RefCounted
## Keeps the instructor's voice on the step the player is at. A line belongs to a step: a control check's hint, or a line said
## ahead of steps to come (`MissionApi.brief`). When the player has done that step before the line is out, the line is dropped,
## showing or waiting, and one of the mission's short remarks on it is said in its place (`MissionScript.ahead_lines`). A run of
## steps done ahead of the voice is one jump and gets one remark: the next one waits until a line has been heard to its end.
##
## Which remark comes is a hash of the run's seed and the count of remarks, never the one said last. Pure: `MissionWaits` owns
## it and ticks nothing here; the lines are `DialogQueue`'s.

## The remarks, by line id; none: lines are dropped without a word.
var remarks: Array[StringName] = []
var seed_value: int = 0
## The remarks said, in order.
var said: Array[StringName] = []

var _dialog: DialogQueue
# The tickets of the lines that belong to a check's step (check id -> tickets), and the step new lines belong to.
var _tickets: Dictionary = {}
var _owner: StringName = &""
# Whether the player is ahead of the voice and has been told so.
var _ahead: bool = false
var _remark_ticket: int = 0


func _init(dialog: DialogQueue) -> void:
	_dialog = dialog
	_dialog.finished.connect(_on_finished)


## Lines said from now on belong to check `id`'s step (a demo's line, said by the script while it is asked for); &"" for none.
func own(id: StringName) -> void:
	_owner = id


## Line `ticket` was queued: it belongs to check `id`'s step, or to the one `own` named.
func keep(ticket: int, id: StringName = &"") -> void:
	var step: StringName = id if id != &"" else _owner
	if step != &"":
		(_tickets.get_or_add(step, []) as Array).append(ticket)


## Check `id`'s step is done: its lines still showing or waiting are dropped. Returns whether there were any.
func drop(id: StringName) -> bool:
	var tickets: Array = _tickets.get(id, [])
	_tickets.erase(id)
	var any: bool = false
	for i: int in range(tickets.size() - 1, -1, -1):  # the waiting ones first, so none of them starts as the one before it is cut
		any = _dialog.cancel(tickets[i]) or any
	return any


## The player did a step ahead of the voice: the remark on it, or null when this jump has had its own.
func remark(book: DialogBook) -> DialogBook.Line:
	if _ahead or remarks.is_empty() or book == null:
		return null
	_ahead = true
	var last: int = remarks.find(said[-1]) if not said.is_empty() else -1
	var others: int = remarks.size() - (1 if last >= 0 and remarks.size() > 1 else 0)
	var pick: int = posmod(hash([seed_value, "ahead", said.size()]), others)
	if others < remarks.size() and pick >= last:
		pick += 1
	said.append(remarks[pick])
	return book.line(remarks[pick])


## The remark was queued as `ticket`.
func remarked(ticket: int) -> void:
	_remark_ticket = ticket


## The remark still waiting or showing is dropped (a skipped step).
func hush() -> void:
	_dialog.cancel(_remark_ticket)
	_ahead = false


# A line heard to its end: the voice has caught up with the player, so the next jump is a new one.
func _on_finished(ticket: int, _line: DialogBook.Line, cut: bool) -> void:
	if not cut and ticket != _remark_ticket:
		_ahead = false
