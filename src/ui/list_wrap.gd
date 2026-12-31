class_name ListWrap
extends RefCounted
## How a highlight moves through a list (Q177): one row past the last returns to the first and one before the first to the last.
## A longer move (a page) stops at the end first and wraps on the next press, so a page never skips past the rows it lands
## between. The mouse wheel stops at both ends instead (`MenuScreen.at_end`, `wheel_steps`, `TargetList.roll`). Every list menu moves its highlight with it: the lists the game draws itself call `move`, and the menu pages walked by
## Godot's focus (`MenuScreen`) get the same steps through `link_focus`.


## The index `delta` rows from `index` in a list of `count`: wrapped at the ends as above; -1 for an empty list.
static func move(index: int, delta: int, count: int) -> int:
	if count <= 0:
		return -1
	var from: int = clampi(index, 0, count - 1)
	var to: int = from + delta
	if to >= count:
		return 0 if from == count - 1 else count - 1
	if to < 0:
		return count - 1 if from == 0 else 0
	return to


## The first row a window of `window` rows shows so that rows `top` to `bottom` (the highlight and what belongs with it, such as
## its group's header) are in view, moving the window as little as it can from `first`.
static func scroll_to(first: int, top: int, bottom: int, window: int, count: int) -> int:
	var shown: int = maxi(window, 1)
	var out: int = first
	if bottom >= out + shown:
		out = bottom - shown + 1
	if top < out:
		out = top
	return clampi(out, 0, maxi(count - shown, 0))


## Points each control's up and down focus neighbors at the rows `move` gives, so Godot's focus walk (D-pad, stick, arrow keys)
## steps `column` (top first) with the same wrap. `alike` maps more controls to a row's index: they leave as that row does
## (a settings page's bar of buttons is one row).
static func link_focus(column: Array[Control], alike: Dictionary = {}) -> void:
	var count: int = column.size()
	for i: int in count:
		_link(column[i], column[move(i, -1, count)], column[move(i, 1, count)])
	for control: Control in alike:
		var row: int = alike[control]
		_link(control, column[move(row, -1, count)], column[move(row, 1, count)])


static func _link(control: Control, above: Control, below: Control) -> void:
	control.focus_neighbor_top = control.get_path_to(above)
	control.focus_neighbor_bottom = control.get_path_to(below)
