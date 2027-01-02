extends Node
## Keeps Godot's fullscreen toggle (`ui_toggle_fullscreen`: Alt+Enter, Ctrl+Cmd+F) to itself. The engine toggles and then passes
## the key on, so a menu would accept it, and the flight controls, which poll keys, would read Enter or F as pressed.

const ACTION: StringName = &"ui_toggle_fullscreen"

# The chord keys not yet let go: each key's `_id` -> (physical key code, key code). An injected event may carry no physical code.
var _held: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# `_input` runs from the last node of the tree back, so only the root's last child sees a key before anyone else.
	get_tree().root.child_entered_tree.connect(_on_root_child_entered)
	_move_last_soon()
	# The chord is followed here: an open popup gets the key before the root's `_input`, but not before this.
	get_tree().root.window_input.connect(_track)
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and _held.has(_id(key)):
		get_viewport().set_input_as_handled()


## True while the key a binding names is down as part of the chord, even once the modifiers are let go.
func takes(binding: InputEventKey) -> bool:
	var physical: bool = binding.physical_keycode != KEY_NONE
	var wanted: Key = _id(binding)
	for codes: Vector2i in _held.values():
		# A key that came with no physical code is matched by its key code, the closest there is.
		if (codes.x if physical and codes.x != KEY_NONE else codes.y) == wanted:
			return true
	return false


# Notes which keys belong to the chord, ahead of the engine's toggle and of every node's input.
func _track(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo:
		return
	# Matched as the engine matches it: extra modifiers allowed (Shift+Alt+Enter toggles too), never on an echo, and not at all
	# with the shortcut off.
	if key.is_action_pressed(ACTION) and get_tree().root.is_fullscreen_shortcut_enabled():
		_held[_id(key)] = Vector2i(key.physical_keycode, key.keycode)
	else:
		_held.erase(_id(key))  # let go, or pressed again without the modifiers


# What tells one key from another: the physical code, or the key code of an event that has none.
static func _id(key: InputEventKey) -> Key:
	return key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode


func _on_root_child_entered(node: Node) -> void:
	if node != self:
		_move_last_soon()


# At the next frame, not by a deferred call: waiting for a threaded load runs those early, while the root is still adding a child.
func _move_last_soon() -> void:
	if not get_tree().process_frame.is_connected(_move_last):
		get_tree().process_frame.connect(_move_last, CONNECT_ONE_SHOT)


func _move_last() -> void:
	get_tree().root.move_child(self, -1)


## The chord keys still held, by name ("" for none).
func held() -> String:
	var names := PackedStringArray()
	for codes: Vector2i in _held.values():
		names.append(OS.get_keycode_string(codes.y as Key))
	return ", ".join(names)


func _register_console() -> void:
	DebugConsole.registry.register_provider(&"fullscreen", ConsoleVars.new({
		&"held": {"get": held, "doc": "Keys of the fullscreen chord not yet let go"},
	}), self)
