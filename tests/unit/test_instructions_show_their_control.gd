extends GutTest
## An instruction shows the pilot which control it means: the green line at the top draws it while a control check is open, so the voice
## need not say it. A line with no such check names the control itself, as `{action:...}`.
##
## `ASKS` is how a line asks for a control: a new way to ask goes in there.

const DIALOG_DIR: String = "res://data/dialog/"
## What a line says when it asks for a control, a regular expression, and the actions that do it.
const ASKS: Array[Array] = [
	["(?i)\\bbrake\\b", [&"brake"]],
	["(?i)\\b(weapons free|open fire)\\b", [&"fire"]],
	["(?i)\\bcomms menu\\b", [&"comms_menu"]],
	["(?i)\\b(target menu|same menu)\\b", [&"target_cycle", &"target_next"]],
	["\\bDock\\b", [&"autotrack"]],
	["(?i)\\bauto-track\\b", [&"autotrack"]],
	["(?i)\\bflight assist (on|off)\\b", [&"toggle_flight_assist"]],
	["(?i)\\bfree look\\b", [&"camera_look"]],
	["(?i)\\b(main pods|retros)\\b", [&"main_left", &"main_right", &"retro_left", &"retro_right"]],
]
## Lines that speak of a control and ask for nothing: what it is for, before the check that asks, or an order in the fight.
const TELLS: Dictionary[String, String] = {
	"instructor_objectives_intro": "what the menu has; the next line asks for it and names its control",
	"instructor_wing_intro": "what the menu is for; the next line asks for it and names its control",
	"instructor_raid": "free to shoot, no lesson; the guns' control was named at the drones",
}


# The lines of `file` that ask for a control without naming it, but for those said with a check in `shown`.
func _silent(file: String, shown: Array[StringName]) -> PackedStringArray:
	var out := PackedStringArray()
	for line: Dictionary in (JSON.parse_string(FileAccess.get_file_as_string(DIALOG_DIR + file)) as Dictionary).get("lines", []):
		if not shown.has(StringName(str(line["id"]))) and not _unnamed(line["text"]).is_empty():
			out.append(line["id"])
	return out


# What `text` asks for and does not name.
func _unnamed(text: String) -> PackedStringArray:
	var named: Array = []
	for actions: PackedStringArray in ControlText.placeholders(text):
		named.append_array(actions)
	var out := PackedStringArray()
	for ask: Array in ASKS:
		var said: RegExMatch = RegEx.create_from_string(ask[0]).search(ControlText.prose(text))
		if said != null and not (ask[1] as Array).any(func(action: StringName) -> bool: return named.has(String(action))):
			out.append(said.get_string())
	return out


# The lines the instructor says as a check opens.
func _with_a_check() -> Array[StringName]:
	var out: Array[StringName] = []
	var book: ControlCheckBook = ControlCheckBook.load_file()["book"]
	for id: StringName in book.ids():
		out.append(book.make(id).hint_line)
	return out


func test_the_green_line_shows_the_control_of_every_check() -> void:
	var saved: ControlProfile = ControlProfile.from_input_map("saved")
	ControlProfiles.store.default_profile().apply_to_input_map()
	var book: ControlCheckBook = ControlCheckBook.load_file()["book"]
	for id: StringName in book.ids():
		for device: InputSource.Device in [InputSource.Device.PAD, InputSource.Device.KEYS]:
			assert_string_contains(ControlSymbols.for_check(book.make(id), device), ControlSymbols.OPEN, String(id))
	saved.apply_to_input_map()


func test_a_line_with_no_green_line_names_the_control_it_asks_for() -> void:
	var shown: Array[StringName] = _with_a_check()
	for file: String in DirAccess.get_files_at(DIALOG_DIR):
		if file.ends_with(".json"):
			for id: String in _silent(file, shown):
				assert_true(TELLS.has(id), "%s: \"%s\" asks for a control that nothing shows: name it with {action:...}" % [file, id])
	assert_eq(TELLS.keys().filter(func(id: String) -> bool: return not _silent("tutorial.json", shown).has(id)), [], "still needed")


func test_the_rule_knows_an_unnamed_control() -> void:
	assert_eq(_unnamed("When it says brake, brake."), PackedStringArray(["brake"]))
	assert_eq(_unnamed("When it says brake, hold {action:brake}."), PackedStringArray())
	assert_eq(_unnamed("Hold {action:target_cycle,target_next} for the target menu."), PackedStringArray())
	assert_eq(_unnamed("Open the comms menu and tap {action:autotrack}."), PackedStringArray(["comms menu"]), "another control's name does not do")
	assert_eq(_unnamed("My grandmother brakes later than that. The main docking bay is on the axis."), PackedStringArray())
