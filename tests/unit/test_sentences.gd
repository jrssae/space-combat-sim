extends GutTest
## A sentence starts with a capital, whatever is filled in where it starts: every line of the dialog files, the tour, the radio calls, and
## the menus' answers, with a control's names on both devices and every other word in lower case.

const PLACES: Array[String] = ["res://data/dialog", "res://data/tour", "res://data/encounters", "res://data/station", "res://data/standing_calls.json"]
## Keys whose text no player reads.
const NOT_SHOWN: Array[String] = ["id", "voice", "speaker", "name", "about"]


func test_a_piece_is_written_large_where_a_sentence_begins_and_nowhere_else() -> void:
	assert_eq(Sentences.piece("", "the gate"), "The gate")
	assert_eq(Sentences.piece("Hold here. ", "the gate"), "The gate")
	assert_eq(Sentences.piece("Ready?\n", "the gate"), "The gate")
	assert_eq(Sentences.piece("Hold, ", "the gate"), "the gate")
	assert_eq(Sentences.piece("Over to ", "the gate"), "the gate")
	assert_eq(Sentences.piece("Stop! ", ""), "")
	assert_eq(Sentences.fill("{a} is out. {b}, hold for {a}. {c}", {"a": "the gate", "{b}": "alpha 2"}),
			"The gate is out. Alpha 2, hold for the gate. {c}", "a place nobody fills stays")


func test_a_dialogs_filled_in_words_start_a_sentence_with_a_capital() -> void:
	var book := DialogBook.new()
	book.add_speakers({"speakers": [{"id": "s", "name": "S", "callsign": "S", "faction": "earth_alliance"}]}, "t")
	assert_eq(book.add_lines({"lines": [{"id": "x", "speaker": "s", "voice": "v", "text": "Stay close. {civilian} is slow."}]}, "t"), "")
	book.fill({"{civilian}": "the Mercy of Ceres"})
	assert_eq(book.line(&"x").text, "Stay close. The Mercy of Ceres is slow.")


func test_a_controls_name_starts_a_sentence_with_a_capital() -> void:
	for device: InputSource.Device in [InputSource.Device.PAD, InputSource.Device.KEYS]:
		var shown: String = ControlText.resolve("A bay docks you. {action:autotrack} does more.", device)
		assert_eq(_small_starts(shown), PackedStringArray(), shown)


func test_no_text_of_the_game_has_a_sentence_that_starts_small() -> void:
	ControlProfiles.store.default_profile().apply_to_input_map()
	var texts: Dictionary = _texts()
	assert_gt(texts.size(), 200, "the radio, the tour and the dialog")
	for text: String in texts:
		for device: InputSource.Device in [InputSource.Device.PAD, InputSource.Device.KEYS]:
			var shown: String = ControlText.resolve(MenuPath.resolve(text, MenuPath.SAID), device)
			var words: Dictionary = {}
			for found: RegExMatch in RegEx.create_from_string("\\{([^{}]+)\\}").search_all(shown):
				words[found.get_string(1)] = "the small word"
			shown = Sentences.fill(shown, words)
			assert_eq(_small_starts(shown), PackedStringArray(), "%s: %s" % [texts[text], shown])


# The small letters that start a sentence of `text`.
func _small_starts(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	for found: RegExMatch in RegEx.create_from_string("(?:^|[.!?]\\s+)([a-z]\\S*)").search_all(text):
		out.append(found.get_string(1))
	return out


# Every sentence of the data a player may read -> its file. A sentence ends with a stop; a name, an id or a word list does not.
func _texts() -> Dictionary:
	var out: Dictionary = {}
	for place: String in PLACES:
		var files := PackedStringArray([place]) if place.ends_with(".json") else DirAccess.get_files_at(place)
		for file: String in files:
			var path: String = file if file.begins_with("res://") else place.path_join(file)
			if path.ends_with(".json"):
				_collect(JSON.parse_string(FileAccess.get_file_as_string(path)), path, out)
	return out


func _collect(node: Variant, path: String, out: Dictionary) -> void:
	if node is Dictionary:
		for key: Variant in node:
			if not str(key).begins_with("_") and not NOT_SHOWN.has(str(key)):
				_collect(node[key], path, out)
	elif node is Array:
		for item: Variant in node:
			_collect(item, path, out)
	elif node is String and (node as String).contains(" ") and ".!?".contains((node as String)[-1]):
		out[node] = path


# A comma of the body font has its tail drawn, as a period has not.
func test_every_comma_of_a_drawn_line_gets_its_tail() -> void:
	var font: Font = GameFonts.body()
	var line: GameFonts.Line = GameFonts._laid_out(font, "The bay, 12, on the axis; dock.", 26)
	assert_eq(line.commas.size(), 3, "two commas and a semicolon, no period")
	assert_almost_eq(line.commas[0], font.get_string_size("The bay", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 26).x, 0.01)
	assert_gt(line.commas[1], line.commas[0])
	assert_almost_eq(line.width, GameFonts.line_width(font, "The bay, 12, on the axis; dock.", 26), 0.01)
	assert_eq(GameFonts._laid_out(GameFonts.title(), "A, B", 26).commas.size(), 0, "the title font's comma has a tail")
