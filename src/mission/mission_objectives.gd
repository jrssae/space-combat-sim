class_name MissionObjectives
extends RefCounted
## The objective verbs of `MissionApi` and the journal of every change in the objectives' states. The API applies the result
## rules after each change, since only it can end the mission.

var _book: ObjectiveBook
var _world: MissionWorld
var _journal: PackedStringArray
# Whether the mission has ended (a bound method, so the API can still be freed).
var _ended: Callable


func _init(book: ObjectiveBook, world: MissionWorld, journal: PackedStringArray, ended: Callable) -> void:
	_book = book
	_world = world
	_journal = journal
	_ended = ended


## Shows objective `id`: a declared one, or a new one when `text` is given. Returns whether it shows.
func add(id: StringName, text: String, primary: bool) -> bool:
	if _ended.call():
		return false
	if not _book.has(id) and (text.is_empty() or not _book.add(id, text, primary)):
		push_error("Mission: objective_add: no objective '%s' declared (give a text to add one)" % id)
		return false
	if not _book.activate(id, _world):
		push_error("Mission: objective_add: %s" % _book.error)
		return false
	_journal.append("objective_add %s" % id)
	return true


## Completes (`done`) or fails objective `id`. Returns whether it did.
func finish(id: StringName, done: bool) -> bool:
	if _ended.call():
		return false
	if not (_book.complete(id) if done else _book.fail(id)):
		push_error("Mission: objective_%s: %s" % ["complete" if done else "fail", _book.error])
		return false
	_journal.append("objective_%s %s" % ["complete" if done else "fail", id])
	return true


## Changes what objective `id` leads to (`ObjectiveBook.set_subject`). Returns whether it did.
func lead(id: StringName, names: PackedStringArray) -> bool:
	if _ended.call():
		return false
	if not _book.set_subject(id, names):
		push_error("Mission: objective_subject: %s" % _book.error)
		return false
	_journal.append("objective_subject %s %s" % [id, ", ".join(names)])
	return true


## Evaluates the objectives' triggers on the snapshot and notes each objective whose state changed.
func evaluate() -> void:
	for id: StringName in _book.evaluate(_world):
		_journal.append("objective %s %s" % [id, _book.state_of(id)])
		print("[mission] objective %s %s" % [id, _book.state_of(id)])
