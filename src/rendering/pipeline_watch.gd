class_name PipelineWatch
extends Node
## Watches for shader pipelines compiled in play and the hitches they cause (M9-T22, AC18): the measuring tool behind the
## shader warm-up. Main adds one and starts it again when its build is done, after the warm-up when there is one.
##
## Console (§6.4): provider `pipelines`, command `pipelines [reset]`.

var tally: PipelineTally = PipelineTally.new()
## What the counting started from: `load` (the end of Main's build), `warm_up` (the end of the warm-up after it) or `reset`.
var since: StringName = &"load"

var _frame_at_us: int = 0


func _ready() -> void:
	tally.start(PipelineTally.read_monitors())
	_frame_at_us = Time.get_ticks_usec()
	DebugConsole.registry.register_provider(&"pipelines", ConsoleVars.new({
		&"since": {"get": func() -> String: return String(since),
				"doc": "When counting started: load (the flight scene built), warm_up (the warm-up after it) or reset (the command)"},
		&"compiled": {"get": tally.total, "doc": "Shader pipelines compiled since then, every source"},
		&"surface": {"get": func() -> int: return tally.compiled(&"surface"), "doc": "Of them, compiled as a surface was first drawn"},
		&"specialization": {"get": func() -> int: return tally.compiled(&"specialization"),
				"doc": "Of them, specialisations compiled in the background"},
		&"draw": {"get": func() -> int: return tally.compiled(&"draw"), "doc": "Of them, compiled while drawing (a stall)"},
		&"mesh": {"get": func() -> int: return tally.compiled(&"mesh"), "doc": "Of them, compiled as a mesh loaded"},
		&"canvas": {"get": func() -> int: return tally.compiled(&"canvas"), "doc": "Of them, 2D (HUD) pipelines"},
		&"frames": {"get": func() -> int: return tally.frames, "doc": "Frames counted"},
		&"first_ms": {"get": func() -> float: return tally.first_ms, "unit": "ms", "doc": "The first frame counted"},
		&"worst_ms": {"get": func() -> float: return tally.worst_ms, "unit": "ms", "doc": "The longest frame after the first"},
		&"worst_frame": {"get": func() -> int: return tally.worst_frame, "doc": "Which frame that was (1 = the one after the first)"},
		&"hitches": {"get": func() -> int: return tally.hitch_count,
				"doc": "Frames after the first over %d ms" % int(PipelineTally.HITCH_MS)},
		&"hitch_list": {"get": tally.hitches_text, "doc": "The longest hitches, frame:ms:+pipelines compiled in it"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"pipelines",
			"Pipelines compiled and the worst frame since play began (M9-T22); reset counts from now",
			[ConsoleArg.enum_optional(&"action", [&"status", &"reset"] as Array[StringName], &"status")]), _cmd_pipelines, self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


# Wall-clock frame times, a profiling readout only: `delta` is capped by the physics step limit, so it hides the hitch.
func _process(_delta: float) -> void:
	var now_us: int = Time.get_ticks_usec()
	tally.sample(PipelineTally.read_monitors(), (now_us - _frame_at_us) / 1000.0)
	_frame_at_us = now_us


## Counts again from now: `why` says what began.
func restart(why: StringName) -> void:
	since = why
	tally.start(PipelineTally.read_monitors())
	_frame_at_us = Time.get_ticks_usec()


## One line for scripts: what was compiled and the worst frame since counting began.
func summary() -> String:
	return "pipelines since %s: %d compiled (surface %d, specialization %d, draw %d, mesh %d, canvas %d); %d frames, first %.1f ms, worst %.1f ms (frame %d), %d over %d ms: %s" % [
			since, tally.total(), tally.compiled(&"surface"), tally.compiled(&"specialization"), tally.compiled(&"draw"),
			tally.compiled(&"mesh"), tally.compiled(&"canvas"), tally.frames, tally.first_ms, tally.worst_ms, tally.worst_frame,
			tally.hitch_count, int(PipelineTally.HITCH_MS), tally.hitches_text()]


func _cmd_pipelines(args: Dictionary) -> ConsoleResult:
	if StringName(args[&"action"]) == &"reset":
		restart(&"reset")
		return ConsoleResult.line("pipelines: counting from now")
	return ConsoleResult.line(summary())
