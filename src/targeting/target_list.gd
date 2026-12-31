class_name TargetList
extends RefCounted
## The target menu's "more" list (architecture §18.19, Q176), pure: every contact under its group's header (a group's
## `category` is its section, `TargetCategories.sections`), groups in the
## first ring's order and empty ones left out, nearest first in each. One entry is highlighted; headers are never. Moves wrap
## (`ListWrap`, Q177); the window of `window` lines scrolls to keep the highlight, and its group's header when it is the
## group's first entry, in view.
##
## An entry row is a ring slot (`{label, sub, color, source, payload}`) with `class` and `category` added; a header row is
## `{header: true, category, label, count, color}`.

## Lines the window shows; the view sets it from its height.
var window: int = 20
## The first line in view.
var first: int = 0
var rows: Array[Dictionary] = []

var _entries: PackedInt32Array = PackedInt32Array()  # the row of each entry, in order
var _at: int = -1


## `groups` are `{category, label, color, count, entries}` in order; a group with no entries is left out.
func build(groups: Array[Dictionary]) -> void:
	rows = []
	_entries = PackedInt32Array()
	for group: Dictionary in groups:
		var entries: Array = group.get("entries", [])
		if entries.is_empty():
			continue
		rows.append({"header": true, "category": group["category"], "label": group["label"], "color": group["color"],
				"count": int(group.get("count", entries.size()))})
		for entry: Dictionary in entries:
			var row: Dictionary = entry.duplicate()
			row["category"] = group["category"]
			_entries.append(rows.size())
			rows.append(row)
	first = 0
	_at = 0 if not _entries.is_empty() else -1
	_scroll()


func entry_count() -> int:
	return _entries.size()


## The highlighted entry's place among the entries (0 the first), -1 when there are none.
func highlight() -> int:
	return _at


## The highlighted entry's line, -1 when there is none.
func highlighted_row() -> int:
	return _entries[_at] if _at >= 0 else -1


func highlighted() -> Dictionary:
	return rows[_entries[_at]] if _at >= 0 else {}


## The entries in order.
func entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: int in _entries:
		out.append(rows[row])
	return out


func set_highlight(index: int) -> bool:
	if index < 0 or index >= _entries.size():
		return false
	_at = index
	_scroll()
	return true


## `delta` entries down (up when negative), wrapping at the ends.
func step(delta: int) -> void:
	if delta != 0 and _at >= 0:
		set_highlight(ListWrap.move(_at, delta, _entries.size()))


## `notches` of the mouse wheel (+ toward the user, down), an entry each, stopping at the ends.
func roll(notches: int) -> void:
	if notches != 0 and _at >= 0:
		set_highlight(clampi(_at + notches, 0, _entries.size() - 1))


## A window's worth of entries down (+1) or up (-1): to the end first, round on the next.
func page(dir: int) -> void:
	step(signi(dir) * page_rows())


func page_rows() -> int:
	return maxi(window - 2, 1)


## The first entry of the next group (+1) or the one before (-1), wrapping round the groups.
func jump_group(dir: int) -> void:
	if _at < 0 or dir == 0:
		return
	var starts: PackedInt32Array = _group_starts()
	var own: int = 0
	for g: int in starts.size():
		if starts[g] <= _at:
			own = g
	set_highlight(starts[posmod(own + signi(dir), starts.size())])


## Opens on `category`'s group, at its first entry whose `source` is none of `shown` (what its ring showed), else its first.
func open_at(category: int, shown: Array) -> void:
	var found: int = -1
	for i: int in _entries.size():
		var row: Dictionary = rows[_entries[i]]
		if int(row["category"]) != category:
			continue
		if found < 0:
			found = i
		var listed: bool = false
		for source: Variant in shown:
			listed = listed or is_same(source, row.get("source"))
		if not listed:
			found = i
			break
	set_highlight(found if found >= 0 else 0)


# The entry index each group starts at.
func _group_starts() -> PackedInt32Array:
	var out := PackedInt32Array()
	var last: int = -1
	for i: int in _entries.size():
		var category: int = int(rows[_entries[i]]["category"])
		if category != last:
			out.append(i)
			last = category
	return out


func _scroll() -> void:
	if _at < 0:
		first = 0
		return
	var row: int = _entries[_at]
	var top: int = row - 1 if row > 0 and bool(rows[row - 1].get("header", false)) else row
	first = ListWrap.scroll_to(first, top, row, window, rows.size())
