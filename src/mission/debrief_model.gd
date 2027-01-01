class_name DebriefModel
extends RefCounted
## What the debrief says (architecture §18, D56, AC9), built from the result of a finished mission: success or failure and why,
## every objective and its state, the mission time (sim time), the player's kills and assists, the wing losses, and the shots
## fired and hit. Pure: `DebriefPage` draws it, the `debrief` console provider reads `summary()`.
##
## The result is `MissionApi.result` (`success`, `reason`, `scenario_id`, `title`, `objectives` as `ObjectiveBook.snapshot()`,
## `time_s`) plus the player's counters, which `DebriefRecorder` adds (`kills`, `assists`, `wing_losses`, `shots_fired`,
## `shots_hit`). A key the result lacks reads as 0 or empty.

const HEADLINE_SUCCESS: String = "MISSION COMPLETE"
const HEADLINE_FAILURE: String = "MISSION FAILED"
## Babylon 5 destroyed: all its screen says, in a mission and in free flight.
const HEADLINE_STATION_LOST: String = "BABYLON 5 DESTROYED"
const TEXT_STATION_LOST: String = "The station is gone. Of the quarter of a million humans and aliens, you are one of the few survivors."
## How `MissionApi` words a failure caused by a primary objective; the id after it becomes the objective's text.
const OBJECTIVE_FAILED_PREFIX: String = "objective failed: "

## The mission core's own reasons, in the words a player reads. Any other reason shows as the mission wrote it.
const REASONS: Dictionary[String, String] = {
	"player destroyed": "Your ship was destroyed",
	GameFlow.STATION_LOST_REASON: "The station was destroyed",
	"every primary objective done": "Every main objective done",
}
const STATE_TEXTS: Dictionary = {&"done": "done", &"failed": "failed", &"active": "not finished", &"hidden": "not reached"}

var success: bool = false
## The run ended with Babylon 5: its screen tells of that alone.
var station_lost: bool = false
## Whether it was a mission, with a list to go back to; free flight is flown again.
var in_mission: bool = true
var reason: String = ""
var scenario_id: StringName = &""
var title: String = ""
## One row per objective, in the order the mission declared them: `{id, text, primary, state, state_text}`.
var objectives: Array[Dictionary] = []
var time_s: float = 0.0
var kills: int = 0
var assists: int = 0
var wing_losses: int = 0
var shots_fired: int = 0
var shots_hit: int = 0
## Lines the mission added (`MissionApi.debrief_line`), shown as the debrief's notes.
var extra_lines: PackedStringArray = PackedStringArray()
## What a lost mission's checkpoint restarts from ("the raid's start"), or "" when it left none.
var checkpoint_label: String = ""


## The model for `result`, or null for an empty one (nothing ended, so there is nothing to debrief).
static func from_result(result: Dictionary) -> DebriefModel:
	if result.is_empty():
		return null
	var model := DebriefModel.new()
	model.success = bool(result.get("success", false))
	model.station_lost = result.has(GameFlow.STATION_LOST)
	model.in_mission = not model.station_lost or result.has("scenario_id")
	model.reason = str(result.get("reason", ""))
	model.scenario_id = StringName(str(result.get("scenario_id", "")))
	model.title = str(result.get("title", ""))
	model.time_s = float(result.get("time_s", 0.0))
	model.kills = int(result.get("kills", 0))
	model.assists = int(result.get("assists", 0))
	model.wing_losses = int(result.get("wing_losses", 0))
	model.shots_fired = int(result.get("shots_fired", 0))
	model.shots_hit = int(result.get("shots_hit", 0))
	model.extra_lines = PackedStringArray(result.get("debrief_lines", PackedStringArray()))
	if GameFlow.has_checkpoint(result):
		var label: String = str((result["checkpoint"] as Dictionary).get("label", ""))
		model.checkpoint_label = label if not label.is_empty() else "the checkpoint"
	for raw: Variant in result.get("objectives", []):
		var entry: Dictionary = raw as Dictionary
		var state := StringName(str(entry.get("state", &"hidden")))
		var text: String = str(entry.get("text", ""))
		model.objectives.append({"id": StringName(str(entry.get("id", ""))), "text": text if not text.is_empty() else str(entry.get("id", "")),
				"primary": bool(entry.get("primary", true)), "state": state, "state_text": STATE_TEXTS.get(state, str(state))})
	return model


func headline() -> String:
	return HEADLINE_STATION_LOST if station_lost else HEADLINE_SUCCESS if success else HEADLINE_FAILURE


## Why the mission ended, in player words, a failed objective by its text; "" when it gave no reason.
func reason_text() -> String:
	var text: String = reason.strip_edges()
	if REASONS.has(text):
		return REASONS[text]
	if text.begins_with(OBJECTIVE_FAILED_PREFIX):
		var id: String = text.substr(OBJECTIVE_FAILED_PREFIX.length())
		for row: Dictionary in objectives:
			if str(row["id"]) == id:
				text = OBJECTIVE_FAILED_PREFIX + str(row["text"])
				break
	return text.substr(0, 1).to_upper() + text.substr(1)


## Hits over shots, 0 to 1; 0 with no shots.
func accuracy() -> float:
	return clampf(float(shots_hit) / float(shots_fired), 0.0, 1.0) if shots_fired > 0 else 0.0


func accuracy_text() -> String:
	return "%d%%" % roundi(accuracy() * 100.0) if shots_fired > 0 else "no shots fired"


## Minutes and seconds (`4:12`), with hours past the hour; whole seconds, rounded down.
static func format_time(seconds: float) -> String:
	var total: int = maxi(floori(seconds), 0)
	var hours: int = total / 3600
	var minutes: int = (total % 3600) / 60
	var secs: int = total % 60
	return "%d:%02d:%02d" % [hours, minutes, secs] if hours > 0 else "%d:%02d" % [minutes, secs]


## The results table, a name and its value a row.
func results() -> Array[PackedStringArray]:
	var out: Array[PackedStringArray] = [
		PackedStringArray(["Time", format_time(time_s)]),
		PackedStringArray(["Kills", str(kills)]),
		PackedStringArray(["Assists", str(assists)]),
		PackedStringArray(["Wing losses", str(wing_losses)]),
	]
	out.append(PackedStringArray(["Accuracy", accuracy_text()] if shots_fired > 0 else ["Shots fired", "0"]))
	return out


## The counts behind the accuracy, for the line under the table; "" with no shot fired.
func shots_text() -> String:
	return "%d of %d shots hit" % [mini(shots_hit, shots_fired), shots_fired] if shots_fired > 0 else ""


## What stands under an objective: its state and whether it was optional.
static func state_line(row: Dictionary) -> String:
	var text: String = String(row["state_text"]) if row["primary"] else "%s, optional" % row["state_text"]
	return text.left(1).to_upper() + text.substr(1)


## The debrief's choices, first to last, named for where they go. The first has the focus: after a success the mission list, after
## a loss another try, from the checkpoint when the mission left one.
func options() -> Array[Dictionary]:
	if success:
		return [{"id": &"mission_list", "text": "Mission list"}, {"id": &"retry", "text": "Play again"},
				{"id": &"front_end", "text": "Main menu"}]
	if not in_mission:
		return [{"id": &"retry", "text": "Fly again"}, {"id": &"front_end", "text": "Main menu"}]
	var out: Array[Dictionary] = []
	if not checkpoint_label.is_empty():
		out.append({"id": &"checkpoint", "text": "Restart from %s" % checkpoint_label})
	out.append({"id": &"retry", "text": "Restart mission" if checkpoint_label.is_empty() else "Restart whole mission"})
	out.append({"id": &"mission_list", "text": "Mission list"})
	return out


## One value per key, for the console's `debrief` provider.
func summary() -> Dictionary:
	var states := PackedStringArray()
	for row: Dictionary in objectives:
		states.append("%s %s" % [row["id"], row["state"]])
	return {"result": "success" if success else "failure", "reason": reason, "time": format_time(time_s), "kills": kills,
			"assists": assists, "wing_losses": wing_losses, "shots_fired": shots_fired, "shots_hit": shots_hit,
			"accuracy": accuracy_text(), "objectives": ", ".join(states),
			"options": ", ".join(PackedStringArray(options().map(func(o: Dictionary) -> String: return String(o["id"])))),
			"notes": " | ".join(extra_lines)}
