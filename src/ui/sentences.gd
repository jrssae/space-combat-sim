class_name Sentences
extends RefCounted
## Words filled into a sentence at run time (a control's name, a ship, a distance, a menu's entry): the one place that writes the first
## letter of such a piece large where a sentence begins, whoever's text it is. Pure.

const ENDS: String = ".!?"

static var _place: RegEx = RegEx.create_from_string("\\{([^{}]+)\\}")


## `piece` as it stands after `before`: with a capital where that is empty or has just ended a sentence.
static func piece(before: String, piece_text: String) -> String:
	var written: String = before.strip_edges(false, true)
	if piece_text.is_empty() or not (written.is_empty() or ENDS.contains(written[-1])):
		return piece_text
	return piece_text[0].to_upper() + piece_text.substr(1)


## `text` with `fill` (`name` or `{name}` -> words) in its `{name}` places; a place `fill` does not know stays.
static func fill(text: String, words: Dictionary) -> String:
	if not text.contains("{"):
		return text
	var out: String = ""
	var at: int = 0
	for found: RegExMatch in _place.search_all(text):
		var value: Variant = words.get(found.get_string(1), words.get(found.get_string(), null))
		out += text.substr(at, found.get_start() - at)
		out += found.get_string() if value == null else piece(out, str(value))
		at = found.get_end()
	return out + text.substr(at)
