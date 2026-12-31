class_name LaunchConsole
extends RefCounted
## The Cobra-bay launches' console (architecture §6.4): command and provider `launch`, registered by the `LaunchDirector` that
## owns them.


static func register(director: LaunchDirector) -> void:
	DebugConsole.registry.register_provider(LaunchDirector.PROVIDER, ConsoleVars.new({
		&"active": {"get": func() -> int: return director.launches.size(), "type": TYPE_INT, "doc": "Launches running (M7-T08)"},
		&"player": {"get": func() -> bool: return director.locks_controls(), "type": TYPE_BOOL,
				"doc": "The player is on a rack or a rail, controls held until the hand-off"},
		&"fighters": {"get": director.describe, "doc": "Each launch's fighters: bay, wave, phase (staged, moving, racked, held, dropping, released)"},
		&"held": {"get": func() -> String: return _held_text(director), "doc": "Fighters holding under the spine (their arm in a blocked sector)"},
		&"handoff": {"get": func() -> String: return _handoff_text(director), "doc": "The player's last hand-off: bay, speed against the station, skipped or played"},
		&"start_bay": {"get": func() -> String: return director.start_bay, "doc": "The scenario's launch bay (player.launch_bay), or empty"},
		&"cut": {"get": director.camera.cut_text, "doc": "The player's last launch's camera cut: its seed and each phase's shot variant (a phase left out is missing)"},
		&"launches": {"get": func() -> int: return director.films.launch_count, "type": TYPE_INT, "doc": "Player launches this scenario run (seeds the cuts)"},
		&"squadron": {"get": func() -> String: return director.squadron.describe() if director.squadron != null else "none",
				"doc": "The squadron-launch cinematic (M8-T03): its stage and how many of the squadron are on their slots"},
	}), director)
	DebugConsole.registry.register_command(ConsoleCommand.new(LaunchDirector.PROVIDER,
			"Cobra-bay launches (M7-T08): launch <wing> <door> (the player and its wingmen), launch wing <wing> (twelve AI Starfuries in two waves; a wing the player leads takes them as its wingmen), launch wing all (every wing), launch squadron [wing] (the squadron-launch cinematic, M8-T03: the squadron's flights launch and form up filmed from outside, then the player), launch skip, launch status, launch cut (the last camera cut), launch seed <n|off> (pin the cuts' seed), launch preview <variant> (play one shot variant now, for look sheets), launch force <variant> (the next launch plays that variant in its phase and holds it to its end, for review sheets; M8-T30)",
			[ConsoleArg.string_optional(&"a", "status"), ConsoleArg.string_optional(&"b")]),
			func(args: Dictionary) -> ConsoleResult: return _run(director, args), director)


static func _held_text(director: LaunchDirector) -> String:
	var names := PackedStringArray()
	for launch: Dictionary in director.launches:
		for f: Dictionary in (launch["seq"] as LaunchSequence).fighters:
			if f["phase"] == LaunchSequence.Phase.HELD:
				names.append(String(f["id"]))
	return ", ".join(names) if not names.is_empty() else "none"


static func _handoff_text(director: LaunchDirector) -> String:
	var last_handoff: Dictionary = director.last_handoff
	if last_handoff.is_empty():
		return "none"
	var rest: Vector3 = director.services.world.rest_velocity() if director.services != null else Vector3.ZERO
	return "%s from %s at %.1f m/s against the station%s" % [last_handoff["id"], last_handoff["bay"],
			((last_handoff["velocity"] as Vector3) - rest).length(), " (skipped)" if bool(last_handoff["skipped"]) else ""]


static func _run(director: LaunchDirector, args: Dictionary) -> ConsoleResult:
	var a: String = str(args[&"a"]).to_lower()
	var b: String = str(args[&"b"]).to_lower() if args[&"b"] != null else ""
	if a == "status":
		return ConsoleResult.line(director.describe())
	if a == "cut":
		return ConsoleResult.line(director.camera.cut_text())
	if a == "force":
		var why_force: String = director.force_variant(StringName(str(args[&"b"]) if args[&"b"] != null else ""))
		return ConsoleResult.failure("launch force: %s" % why_force) if not why_force.is_empty() \
				else ConsoleResult.line("the next launch plays %s in its phase, held to its end" % args[&"b"])
	if a == "preview":
		return _preview(director, str(args[&"b"]) if args[&"b"] != null else "")
	if a == "seed":
		if b == "off":
			director.films.cut_seed = -1
			return ConsoleResult.line("launch cuts seeded per launch")
		if not b.is_valid_int() or int(b) < 0:
			return ConsoleResult.failure("launch seed <n|off>")
		director.films.cut_seed = int(b)
		return ConsoleResult.line("launch cuts seeded with %d" % director.films.cut_seed)
	if a == "skip":
		if director.player_launch().is_empty() and (director.squadron == null or not director.squadron.running()):
			return ConsoleResult.failure("launch skip: the player is not launching")
		director.skip()
		return ConsoleResult.line("launch skipped")
	if a == "squadron":
		var why_squadron: String = director.launch_squadron(b)
		if not why_squadron.is_empty():
			return ConsoleResult.failure("launch squadron: %s" % why_squadron)
		return ConsoleResult.line("squadron launching: %d Starfuries, then the player from cobra_bay_%s_%d" % [
				director.squadron.ships.size(), director.squadron.wing, director.squadron.door])
	if a == "wing" and b == "all":
		var outcome: Dictionary = director.launch_all_wings()
		var lines: PackedStringArray = outcome["lines"]
		return ConsoleResult.success(lines) if int(outcome["launched"]) > 0 \
				else ConsoleResult.failure("launch wing all: %s" % "; ".join(lines))
	if a == "wing":
		var why_wing: String = director.launch_wing(b)
		if not why_wing.is_empty():
			return ConsoleResult.failure("launch wing: %s" % why_wing)
		var joined: String = " as the player's wingmen" if director.wings.led_by_player(b.to_upper()) != null else ""
		return ConsoleResult.line("wing %s launching: %d Starfuries in two waves%s" % [b, director.last_launch_size(b), joined])
	if LaunchDirector.WINGS.has(a) and b.is_valid_int():
		var why: String = director.launch_player(a, int(b))
		return ConsoleResult.failure("launch: %s" % why) if not why.is_empty() \
				else ConsoleResult.line("launching from cobra_bay_%s_%s" % [a, b])
	return ConsoleResult.failure("launch <alpha|beta|delta|zeta> <1-6>, launch wing <wing|all>, launch squadron [wing], launch skip, launch status, launch cut, launch seed <n|off>")


# Plays one variant of the profile's pools on the player's launch now, as its phase would (for look sheets).
static func _preview(director: LaunchDirector, id: String) -> ConsoleResult:
	if director.camera.filmed.is_empty():
		return ConsoleResult.failure("launch preview: no player launch to film")
	var ids := PackedStringArray()
	for bag: LaunchCut in [director.films.cut, director.films.exterior_cut, director.films.squadron_cut]:
		if bag == null:
			continue
		for phase: Dictionary in bag.profile.phases:
			for variant: Dictionary in phase["variants"]:
				ids.append(String(variant["id"]))
				if String(variant["id"]) == id:
					director.camera.preview(variant, phase)
					return ConsoleResult.line("previewing %s (%s phase)" % [id, phase["phase"]])
	return ConsoleResult.failure("launch preview <%s>" % "|".join(ids))
