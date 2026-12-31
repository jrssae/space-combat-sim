class_name MenuPath
extends RefCounted
## Names menu entries in instructions, every level on the way, as the menus call them now. A line or a check's label writes
## `{target:JUMPGATE}` for that entry of the target menu (`NAVIGATION, then JUMPGATE`), `{objective:JUMPGATE}` for the entry that
## leads there among the objectives (`OBJECTIVES, then JUMPGATE`) and `{order:form}` for a wing order of the comms menu (`FORM ON
## ME`; the words are `AiContext.ORDER_WORDS`), and `{command:grid}` for one of Babylon 5's commands (`StationCommands.COMMANDS`), as
## that menu shows them while she is the target. An entry a ring has no room for is named with the MORE before it.
##
## Mission text writes no section's or entry's name itself, so the two cannot drift apart. Pure: who knows the menus hands in
## `path_of` (kind, name -> the levels; `GameServices.menu_path`). Without it an entry has only its own name.

const TARGET: String = "target"
const OBJECTIVE: String = "objective"
const ORDER: String = "order"
const COMMAND: String = "command"
## What stands between two levels when a line is said, and in a label.
const SAID: String = ", then "
const LABEL: String = " > "

static var _token: RegEx = RegEx.create_from_string("\\{(target|objective|order|command):([^}]+)\\}")


static func has_any(text: String) -> bool:
	return text.contains("{") and _token.search(text) != null


## `text` with every menu entry named in full, its levels joined by `between`.
static func resolve(text: String, between: String, path_of: Callable = Callable()) -> String:
	if not text.contains("{"):
		return text
	var out: String = ""
	var at: int = 0
	for found: RegExMatch in _token.search_all(text):
		var levels: PackedStringArray = path_of.call(found.get_string(1), found.get_string(2)) if path_of.is_valid() else PackedStringArray()
		if levels.is_empty():
			levels.append(own_name(found.get_string(1), found.get_string(2)))
		out += text.substr(at, found.get_start() - at)
		out += Sentences.piece(out, between.join(levels))
		at = found.get_end()
	return out + text.substr(at)


## The entries `text` names, in order: `{kind, name}`.
static func named(text: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for found: RegExMatch in _token.search_all(text):
		out.append({"kind": found.get_string(1), "name": found.get_string(2)})
	return out


## What the entry `name` of `kind` is called by itself.
static func own_name(kind: String, name: String) -> String:
	var payload: Variant = payload_of(kind, name)
	var path := PackedStringArray()
	if payload != null:
		path = CommsMenu.path_in(CommsMenu.wing_orders() if kind == ORDER else StationCommands.page(true, false, false), payload)
	return path[-1] if not path.is_empty() else name.to_upper()


## What the comms menu's entry `name` of `kind` carries, or null when it is no entry of that menu.
static func payload_of(kind: String, name: String) -> Variant:
	if kind == COMMAND:
		return StationCommands.PAYLOAD_PREFIX + name
	var order: int = AiContext.order_from_word(name) if kind == ORDER else -1
	return order if order >= 0 else null
