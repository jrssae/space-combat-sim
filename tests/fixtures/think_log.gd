class_name ThinkLog
extends RefCounted
## The thinks of a parity test's pilots in a form worth storing: per pilot, how many thinks each behaviour had in control and
## a digest of every `BLOCK` thinks, so a difference names the pilot and the second it began in.

const BLOCK: int = 40

var _pilots: Dictionary = {}
var _open: Dictionary = {}


## Adds one think of pilot `index`, as `[label, value]` fields; `current` is the behaviour in control.
func add(index: int, think: Array, current: String) -> void:
	var key: String = "pilot_%d" % index
	if not _pilots.has(key):
		_pilots[key] = {"in_control": {}, "blocks": []}
		_open[key] = []
	var counts: Dictionary = _pilots[key]["in_control"]
	counts[current] = int(counts.get(current, 0)) + 1
	(_open[key] as Array).append(_unsigned_zero(ParityFixture.encode(think)))
	if (_open[key] as Array).size() == BLOCK:
		_close(key)


## What the fixture stores: `{pilot: {in_control: {behaviour: thinks}, blocks: [digest, ...]}}`.
func value() -> Dictionary:
	for key: String in _open:
		if not (_open[key] as Array).is_empty():
			_close(key)
	return _pilots


## Where `mine` first parts from `theirs` (both stored forms), "" when they are the same.
static func difference(mine: Dictionary, theirs: Dictionary) -> String:
	if mine.keys().size() != theirs.keys().size():
		return "%d pilots against %d" % [mine.size(), theirs.size()]
	for key: String in mine:
		if not theirs.has(key):
			return "%s is not in the recording" % key
		var a: Array = mine[key]["blocks"]
		var b: Array = theirs[key]["blocks"]
		for i: int in maxi(a.size(), b.size()):
			if i >= a.size() or i >= b.size() or a[i] != b[i]:
				return "%s from think %d on; in control %s against %s" % [key, i * BLOCK, mine[key]["in_control"], theirs[key]["in_control"]]
		if mine[key]["in_control"] != theirs[key]["in_control"]:
			return "%s: in control %s against %s" % [key, mine[key]["in_control"], theirs[key]["in_control"]]
	return ""


func _close(key: String) -> void:
	(_pilots[key]["blocks"] as Array).append(ParityFixture.digest(_open[key]))
	_open[key] = []


# A zero has no sign that matters to a command, but it has one in the stored text.
static func _unsigned_zero(value: Variant) -> Variant:
	if value is float:
		return 0.0 if value == 0.0 else value
	if value is Array:
		return (value as Array).map(func(item: Variant) -> Variant: return _unsigned_zero(item))
	return value
