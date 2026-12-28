class_name TrafficControlConsole
extends RefCounted
## The traffic control's console: command and provider `atc` (the station's
## traffic has `traffic`), registered by `TrafficCenter`.

const ACTIONS: Array[StringName] = [&"status", &"queue", &"ship", &"abort"]


static func register(center: TrafficCenter) -> void:
	DebugConsole.registry.register_provider(TrafficCenter.PROVIDER, ConsoleVars.new({
		&"places": {"get": func() -> int: return TrafficCenter.controls(center.get_tree()).size(), "type": TYPE_INT,
				"doc": "Guarded places with a traffic control: each jumpgate and docking bay (M10-T115)"},
		&"tickets": {"get": func() -> int: return _tickets(center), "type": TYPE_INT, "doc": "Requests waiting or under way"},
		&"orders": {"get": func() -> int: return center.orders, "type": TYPE_INT,
				"doc": "Ships flying a traffic order now (a hold or a lane run), as last sent to the native brains"},
		&"sends": {"get": func() -> int: return center.sends, "type": TYPE_INT, "doc": "Times the orders were sent"},
		&"gates": {"get": func() -> int: return center.arms.gates, "type": TYPE_INT, "doc": "Jumpgates whose arms the pilots steer round"},
		&"queue": {"get": func() -> String: return " | ".join(_lines(center)), "doc": "Every place's requests in order, each ship's instruction"},
	}), center)
	var rest := ConsoleArg.string_optional(&"name", "")
	rest.rest = true
	DebugConsole.registry.register_command(ConsoleCommand.new(TrafficCenter.PROVIDER,
			"The traffic control for gates and docking (M10-T115): status (a line per guarded place), queue (every request in the order asked and what each ship is told: hold, line_up, cleared, stay), ship <name> (what that ship is told), abort <ticket id> (call a request off)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status"), rest] as Array[ConsoleArg]),
			func(args: Dictionary) -> ConsoleResult: return _run(center, args), center)


static func _run(center: TrafficCenter, args: Dictionary) -> ConsoleResult:
	var arg: String = str(args[&"name"]).strip_edges()
	var all: Array[TrafficControl] = TrafficCenter.controls(center.get_tree())
	match StringName(args[&"action"]):
		&"queue":
			var lines: PackedStringArray = _lines(center)
			return ConsoleResult.line("\n".join(lines) if not lines.is_empty() else "no traffic control")
		&"ship":
			for control: TrafficControl in all:
				for entry: Dictionary in control.departures():
					var body: Node = entry.get("body") as Node if is_instance_valid(entry.get("body")) else null
					if is_instance_valid(body) and String(body.name) == arg:
						return ConsoleResult.line("%s at %s: %s" % [arg, control.label, String(entry.get("instruction", &"-"))])
			return ConsoleResult.failure("atc: no ship '%s' asked to pass anywhere" % arg)
		&"abort":
			for control: TrafficControl in all:
				for ticket: TrafficTicket in control.tickets.duplicate():
					if str(ticket.id) == arg:
						if ticket.entries.is_empty():  # an arrival: nobody placed yet
							control.tickets.erase(ticket)
							control.aborted += 1
						for entry: Dictionary in ticket.entries.duplicate():
							control.cancel(entry.get("body") as Node)
						return ConsoleResult.line("atc: request #%s called off" % arg)
			return ConsoleResult.failure("atc: no request #%s" % arg)
	var out: PackedStringArray = []
	for control: TrafficControl in all:
		out.append(control.describe()[0])
	return ConsoleResult.line("\n".join(out) if not out.is_empty() else "no traffic control")


static func _lines(center: TrafficCenter) -> PackedStringArray:
	var out := PackedStringArray()
	for control: TrafficControl in TrafficCenter.controls(center.get_tree()):
		out.append_array(control.describe())
	return out


static func _tickets(center: TrafficCenter) -> int:
	var n: int = 0
	for control: TrafficControl in TrafficCenter.controls(center.get_tree()):
		n += control.tickets.size()
	return n
