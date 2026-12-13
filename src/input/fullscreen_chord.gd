extends Node
## Keeps Godot's fullscreen toggle (`ui_toggle_fullscreen`: Alt+Enter, Ctrl+Cmd+F) to itself. The engine toggles and then passes
## the key on, so a menu would accept it, and the flight controls, which poll keys, would read Enter or F as pressed.

const ACTION: StringName = &"ui_toggle_fullscreen"

# The chord keys not yet let go: physical key code -> key code.
var _held: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# `_input` runs from the last node of the tree back, so only the root's last child sees a key before anyone else.
	get_tree().root.child_entered_tree.connect(_on_root_child_entered)
	_move_last.call_deferred()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null:
		return
	if key.is_action_pressed(ACTION, true):
		_held[key.physical_keycode] = key.keycode
	elif not key.echo:
		_held.erase(key.physical_keycode)  # let go, or pressed again without the modifiers
		return
	if _held.has(key.physical_keycode):
		get_viewport().set_input_as_handled()


## True while the key a binding names is down as part of the chord, even once the modifiers are let go.
func takes(binding: InputEventKey) -> bool:
	if binding.physical_keycode != KEY_NONE:
		return _held.has(binding.physical_keycode)
	return _held.values().has(binding.keycode)


func _on_root_child_entered(node: Node) -> void:
	if node != self:
		_move_last.call_deferred()


func _move_last() -> void:
	get_tree().root.move_child(self, -1)
