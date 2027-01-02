class_name AutopilotAbort
extends Node
## The one rule for leaving an autopilot (M8-T32, maintainer 2026-11-19): while the gate jump lines up and runs in, or docking
## approaches and flies the lane, holding X (pad X, Tab, Mouse 4) for `hold_s` (data) aborts it: the shots stop, the cinematic
## cuts, the ship keeps its velocity and the controls come back. Past the point of no return (the gate's from 1 s before the mouth, Q154:
## the abort ends with its prompt; the docking ship through the inner doors) the prompt and the bar go away and nothing aborts. Main's child: `Main` asks `offered`
## before sampling X, sets the hold time from it, and calls `take` with the tick's UI command.
##
## Console: command and provider `autopilot`.

const NODE_NAME: String = "AutopilotAbort"
const PATH: String = "res://data/controls/autopilot_abort.json"
const DEFAULT_HOLD_S: float = 1.0
const GATE: StringName = &"gate"
const DOCK: StringName = &"dock"
## A capital's way into its own jump point.
const JUMP_POINT: StringName = &"jump_point"
const SHIP_DOCK: StringName = &"ship_dock"
## The player's cargo visit at Babylon 5's cargo bay, at any stage (M10-T101, Q127).
const CARGO: StringName = &"cargo"
## Not an abort but the same hold: the player's craft, mated on a ship's docking collar, leaves it (M10-T53).
const UNDOCK: StringName = &"undock"
## The construction tender's way to a hull it can mend and its hold on it (`TenderGrapple`): the hold starts the one, ends it, and lets go.
const GRAPPLE: StringName = &"grapple"
const APPROACH: StringName = &"approach"
const RELEASE: StringName = &"release"
## A capital ship's way to her repair berth and her rest there (`RepairAutopilot`): the hold starts it, aborts it, and takes the helm back.
const BERTH: StringName = &"berth"
const BERTH_WAY: StringName = &"berth_way"
const BERTH_HOLD: StringName = &"berth_hold"
const ACTIONS: Array[StringName] = [&"status", &"abort"]
## What the prompt asks for, after the buttons to hold.
const LABEL: String = "ABORT"
const LABELS: Dictionary[StringName, String] = {UNDOCK: "UNDOCK", GRAPPLE: "AUTOPILOT TO THE HULL", RELEASE: "RELEASE",
		BERTH: "AUTOPILOT TO THE BERTH", BERTH_HOLD: "RELEASE"}

## The scene that knows the player.
var services: GameServices = null
## Autopilots aborted so far, and the last one's kind ("" for none).
var aborts: int = 0
var last: StringName = &""

var _prompt: SkipPrompt = null
static var _hold_s: float = -1.0  # the data's hold time once read


## How long X is held to abort, s (data, read once: `Main` asks every tick an abort is on offer).
static func hold_s() -> float:
	if _hold_s < 0.0:
		var parsed: Variant = JsonFile.read_if_any(PATH)
		var value: Variant = (parsed as Dictionary).get("hold_s") if parsed is Dictionary else null
		_hold_s = float(value) if (value is float or value is int) and float(value) > 0.0 else DEFAULT_HOLD_S
	return _hold_s


## The prompt for the buttons `buttons` (`GameServices.control_mark`); `kind` is what the hold does.
static func prompt_text(buttons: String, kind: StringName = &"") -> String:
	return "HOLD %s: %s" % [buttons, LABELS.get(kind, LABEL)]


func _ready() -> void:
	_prompt = SkipPrompt.new()
	_prompt.below_ack = true  # under the autopilot's lines, never over them (M10-T100)
	add_child(_prompt)
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## Which autopilot may be aborted now: `GATE`, `JUMP_POINT`, `DOCK`, `CARGO`, or &"" (none flies the ship, or it is past its point of no return).
func offered() -> StringName:
	if services == null or not services.player_alive:
		return &""
	if services.gates != null and services.gates.abort_offered():
		return GATE
	if services.own_ship != null and services.own_ship.jump.abort_offered():
		return JUMP_POINT
	if services.docking != null and services.docking.abort_offered():
		return DOCK
	if services.cargo_bay != null and services.cargo_bay.abort_offered():
		return CARGO
	if services.ship_docks != null and services.ship_docks.abort_offered():
		return SHIP_DOCK  # docking at a ship's collar, until it is mated (M10-T53)
	if services.ship_docks != null and services.ship_docks.undock_offered():
		return UNDOCK
	if services.repairs != null and services.repairs.autopilot.offered() != &"":
		return services.repairs.autopilot.offered()
	return services.welder.grapple.offered() if services.welder != null else &""


## This tick's X (sampled while `offered`): the prompt and its bar shown, and a completed hold aborts. Returns whether it did.
func take(ui: UiCommand, was_offered: StringName) -> bool:
	if _prompt != null:
		_prompt.text = prompt_text(services.control_mark(InputAdapter.AUTOTRACK), offered()) if offered() != &"" else ""
		_prompt.progress = ui.interact_progress if not _prompt.text.is_empty() else 0.0
	if not ui.interact or was_offered == &"":
		return false
	return abort().is_empty()


## The prompt on screen now in words ("" for none), for tests and the console.
func prompt_line() -> String:
	return ControlSymbols.plain(_prompt.text) if _prompt != null else ""


## Where the prompt was drawn last (tests: it stays clear of the HUD's lines).
func prompt_frame() -> HudFrame:
	return _prompt.frame if _prompt != null else null


## How far the abort's hold has run, 0..1 (its bar).
func progress() -> float:
	return _prompt.progress if _prompt != null else 0.0


## Aborts the autopilot flying the ship now. "" or why not.
func abort() -> String:
	var kind: StringName = offered()
	var why: String = "no autopilot to abort (or past its point of no return)"
	match kind:
		GATE:
			why = services.gates.abort()
		JUMP_POINT:
			why = services.own_ship.jump.abort()
		DOCK:
			why = services.docking.abort()
		SHIP_DOCK:
			why = services.ship_docks.abort()
		CARGO:
			why = services.cargo_bay.abort()
		UNDOCK:
			why = services.ship_docks.undock_player()
		GRAPPLE, APPROACH, RELEASE:
			why = services.welder.grapple.take_hold()
		BERTH, BERTH_WAY, BERTH_HOLD:
			why = services.repairs.autopilot.take_hold()
	if why.is_empty():
		if kind != GRAPPLE and kind != BERTH:
			aborts += 1
			last = kind
		if _prompt != null:
			_prompt.text = ""
			_prompt.progress = 0.0
	return why


func _register_console() -> void:
	DebugConsole.registry.register_provider(&"autopilot", ConsoleVars.new({
		&"offered": {"get": func() -> String: return String(offered()) if offered() != &"" else "none",
				"doc": "Which autopilot a hold of X aborts now: gate, jump_point (a capital into its own), dock, cargo (a cargo visit, any stage), ship_dock, undock (mated on a ship's collar: the hold leaves it), grapple (the tender near a hull it can mend: the hold starts its autopilot), approach (that autopilot), release (grappled: the hold lets go), berth (a capital near her repair berth: the hold starts its autopilot), berth_way (that autopilot), berth_hold (held still there: the hold gives the helm back), or none (none flies, or it is past its point of no return)"},
		&"hold_s": {"get": hold_s, "unit": "s", "doc": "How long X is held to abort (data/controls/autopilot_abort.json)"},
		&"prompt": {"get": prompt_line, "doc": "The abort prompt on screen"},
		&"progress": {"get": progress, "doc": "How far the abort's hold has run, 0..1 (the bar)"},
		&"aborts": {"get": func() -> int: return aborts, "doc": "Autopilots aborted so far"},
		&"last": {"get": func() -> String: return String(last) if last != &"" else "none", "doc": "The last autopilot aborted"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"autopilot",
			"The autopilots (M8-T32): status (which one a hold of X aborts now), abort (as a completed hold: the gate jump or the docking, until its point of no return; a cargo visit at any stage)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status")] as Array[ConsoleArg]), _cmd_autopilot, self)


func _cmd_autopilot(args: Dictionary) -> ConsoleResult:
	if StringName(args[&"action"]) == &"abort":
		var why: String = abort()
		return ConsoleResult.failure(why) if not why.is_empty() else ConsoleResult.line("%s autopilot aborted" % last)
	var kind: StringName = offered()
	return ConsoleResult.line("abort offered: %s (hold %.1f s)" % [String(kind) if kind != &"" else "none", hold_s()])
