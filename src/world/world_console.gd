class_name WorldConsole
extends RefCounted
## The World's console (architecture §6.4): provider `world` and the commands `frame`, `rebase`, `boost` and `ride`,
## registered by the `WorldFrame` that owns them. `rebase` shifts the origin by hand; `rebases` and `rebase_us` watch the
## automatic one.

const FRAME_ACTIONS: PackedStringArray = ["status", "orbit", "drop", "rail", "off"]
## The body `frame orbit` circles and `frame drop` falls toward when none is named.
const DEFAULT_ORBIT_BODY: StringName = &"epsilon_iii"


static func register(world: WorldFrame) -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	registry.register_provider(&"world", ConsoleVars.new({
		&"origin": {"get": func() -> PackedFloat64Array: return _origin_array(world), "unit": "m", "doc": "Universe position of the local origin (64-bit)"},
		&"origin_velocity": {"get": func() -> PackedFloat64Array: return world.origin_velocity, "unit": "m/s",
				"doc": "Velocity of the local frame against its anchor; zero while it rides the anchor"},
		&"riding": {"get": world.riding, "doc": "Whether the frame rides its anchor (false after a velocity rebase, until it returns)"},
		&"auto_boost_speed_mps": {"get": func() -> float: return world.auto_boost_speed_mps, "unit": "m/s",
				"doc": "Automatic velocity rebase threshold; 0 = off. Back onto the anchor under half of it"},
		&"boosts": {"get": func() -> int: return world.boosts, "doc": "Velocity rebases so far, automatic and console"},
		&"boost_us": {"get": func() -> int: return world.last_boost_us, "unit": "us",
				"doc": "Cost of the last velocity rebase (profiling only, wall clock)"},
		&"anchor": {"get": world.anchor_text, "doc": "What the frame falls with: none, rail <place> or orbit <body>"},
		&"anchor_state": {"get": func() -> PackedFloat64Array: return _anchor_state_km(world), "unit": "km, m/s",
				"doc": "The anchor against the centre of the body it circles: position (km) then velocity (m/s), game axes"},
		&"gravity": {"get": func() -> bool: return world.gravity_active(),
				"doc": "Whether anything pulls near the local space this tick (the residual is read only then)"},
		&"anchor_pull": {"get": func() -> Vector3: return world.anchor.pull(), "unit": "m/s^2",
				"doc": "The pull at the anchor this tick, which the whole frame falls with"},
		&"rest_velocity": {"get": world.rest_velocity, "unit": "m/s",
				"doc": "The anchor's velocity in the local frame: what at rest means for the AI and for a ship with no reference (M6-T08)"},
		&"planet_impacts": {"get": func() -> int: return world.impact.destroyed if world.impact != null else 0,
				"doc": "Ships destroyed on a planet's surface or below its atmosphere's top so far (M6-T08)"},
		&"last_impact": {"get": func() -> String: return world.impact.last if world.impact != null else "",
				"doc": "The last ship destroyed on a planet, and the planet"},
		&"auto_rebase_distance_m": {"get": func() -> float: return world.auto_rebase_distance_m, "unit": "m",
				"doc": "Automatic rebase threshold; 0 = off (a bare World), 5 000 in the main scene"},
		&"rebases": {"get": func() -> int: return world.rebases, "doc": "Rebases so far, automatic and console"},
		&"rebase_us": {"get": func() -> int: return world.last_rebase_us, "unit": "us",
				"doc": "Cost of the last rebase (profiling only, wall clock)"},
		&"shiftables_in_play": {"get": world.shiftables_in_play,
				"doc": "Shiftable nodes a rebase walks: the group less what pools and the tier parked (M6-T21)"},
		&"rocks_live": {"get": func() -> int: return RockBodies.live_total,
				"doc": "Rocks that live as Jolt bodies now, near a ship; the rest are static rows only (M6-T21)"},
	}), world)
	registry.register_command(ConsoleCommand.new(&"frame",
			"The free-falling frame's anchor; orbit, drop and rail carry the player (and the frame) there while the station, the gate and every other world object stay where they are: status, orbit <altitude km> [body] [position] (the player on a circular orbit, the frame on a free-falling anchor there; default body epsilon_iii), drop <altitude km> [body] [position] (the player at rest that high over the body, epsilon_iii or the star epsilon, riding its rail, so it falls straight in; refused outside the body's zone), rail <place> (the player at rest beside a place, riding its rail: for babylon5, back at the start), off (no pull). Orbit and drop refuse an altitude at or inside the body's atmosphere; position: day (the default), night, dawn (where the orbit carries you into daylight), dusk (where it carries you into night) or degrees round the orbit from the sub-solar point in its direction of travel, the star where the sky draws it (scaled epoch); round the star only degrees, from +X",
			[ConsoleArg.enum_optional(&"action", FRAME_ACTIONS, &"status"),
			ConsoleArg.string_optional(&"value", null),
			ConsoleArg.string_optional(&"body", null),
			ConsoleArg.string_optional(&"where", null)] as Array[ConsoleArg]),
			func(args: Dictionary) -> ConsoleResult: return _frame(world, args), world)
	registry.register_command(ConsoleCommand.new(&"rebase",
			"Shift the local origin by an offset in metres (World.rebase); nothing moves in universe terms. With the automatic rebase on, the next one brings the player back",
			[ConsoleArg.vec3_required(&"offset", PackedStringArray(["dx", "dy", "dz"]))]),
			func(args: Dictionary) -> ConsoleResult: return _rebase(world, args), world)
	registry.register_command(ConsoleCommand.new(&"boost",
			"Velocity rebase by hand (World.boost): the frame gains this velocity in m/s and every local velocity loses it, at the end of the tick; nothing moves differently. With the automatic one on, it brings the frame back",
			[ConsoleArg.vec3_required(&"dv", PackedStringArray(["dvx", "dvy", "dvz"]))]),
			func(args: Dictionary) -> ConsoleResult: return _boost(world, args), world)
	registry.register_command(ConsoleCommand.new(&"ride",
			"Velocity rebase back onto the anchor (World.boost_to_anchor), at the end of the tick: the frame rides its anchor again",
			[] as Array[ConsoleArg]), func(args: Dictionary) -> ConsoleResult: return _ride(world, args), world)


static func _origin_array(world: WorldFrame) -> PackedFloat64Array:
	return PackedFloat64Array([world.origin.x, world.origin.y, world.origin.z])


static func _boost(world: WorldFrame, args: Dictionary) -> ConsoleResult:
	world.boost(args[&"dv"])
	return ConsoleResult.line("boost of %s m/s asked for; world.origin_velocity is %s m/s until the tick ends" % [
			world.rebases_state.boost_asked, ConsoleFormat.value(world.origin_velocity)])


static func _ride(world: WorldFrame, _args: Dictionary) -> ConsoleResult:
	world.boost_to_anchor()
	return ConsoleResult.line("back onto the anchor when the tick ends" if world.rebases_state.return_asked else "the frame rides its anchor")


static func _rebase(world: WorldFrame, args: Dictionary) -> ConsoleResult:
	world.rebase(args[&"offset"])
	return ConsoleResult.line(ConsoleFormat.key_value("world.origin", _origin_array(world), "m"))


static func _anchor_state_km(world: WorldFrame) -> PackedFloat64Array:
	var s: PackedFloat64Array = world.anchor_state()
	for i: int in mini(3, s.size()):
		s[i] /= 1000.0
	return s


# Reads `frame orbit`/`drop`'s optional body and position: the third word is the position when it is a position word or a
# number (no body is named either), else the body, with the position after it. Gives body, deg and word, or error.
static func _where_args(system: StarSystem, third: Variant, fourth: Variant) -> Dictionary:
	var body: StringName = DEFAULT_ORBIT_BODY
	var given: Variant = null
	if third != null and not is_nan(FrameTravel.position_deg(String(third))):
		if fourth != null:
			return {"error": "name the body before the position: <km> [body] [day|night|dawn|dusk|<deg>]"}
		given = third
	else:
		if third != null:
			body = StringName(String(third).to_lower())
		given = fourth
	var word: String = String(given).to_lower() if given != null else "day"
	var deg: float = FrameTravel.position_deg(word)
	if is_nan(deg):
		return {"error": "%s is not a position: day, night, dawn, dusk or an angle in degrees" % word}
	var keyword: bool = FrameTravel.POSITION_DEG.has(StringName(word))
	if system != null and body == system.star_id():
		if keyword and given != null:
			return {"error": "the star has no day side: give an angle round it from +X"}
		if keyword:
			deg = 0.0
	return {"body": body, "deg": deg, "word": word + ": " if keyword else ""}


static func _frame(world: WorldFrame, args: Dictionary) -> ConsoleResult:
	var action: StringName = args[&"action"]
	var value: Variant = args[&"value"]
	match action:
		&"orbit", &"drop":
			var altitude_km: float = float(value) if value != null and String(value).is_valid_float() else NAN
			var system: StarSystem = world.star_system if world.star_system != null else StarSystem.load_system(StarSystemHost.DEFAULT_SYSTEM)
			var place: Dictionary = _where_args(system, args[&"body"], args[&"where"])
			if place.has("error"):
				return ConsoleResult.failure("frame %s: %s" % [action, place["error"]])
			var body: StringName = place["body"]
			var around: float = place["deg"]
			var refused: String
			if action == &"orbit":
				refused = world.orbit_focus(system, body, altitude_km * 1000.0, around)
			else:
				refused = FrameTravel.drop_toward(world, system, body, altitude_km * 1000.0, around)
			if not refused.is_empty():
				return ConsoleResult.failure("frame %s: %s" % [action, refused])
			var side: String = "%s%s deg round from the sub-solar point" % [place["word"], ConsoleFormat.value(around)] \
					if body != system.star_id() else "%s deg round from +X" % ConsoleFormat.value(around)
			if action == &"orbit":
				return ConsoleResult.line("world.anchor = %s; circling %s km over %s (%s)" % [world.anchor_text(),
						ConsoleFormat.value(altitude_km), body, side])
			var here: Vector3 = world.focus.global_position if world.focus != null and is_instance_valid(world.focus) else Vector3.ZERO
			var pull: Vector3 = world.reference_body(here).get("pull", Vector3.ZERO)
			return ConsoleResult.line("world.anchor = %s; at rest %s km over %s (%s), falling in at %s m/s^2" % [world.anchor_text(),
					ConsoleFormat.value(altitude_km), body, side, ConsoleFormat.value(pull.length())])
		&"rail":
			var system: StarSystem = world.star_system if world.star_system != null else StarSystem.load_system(StarSystemHost.DEFAULT_SYSTEM)
			var refused: String = FrameTravel.rail_focus(world, system, StringName(value) if value != null else &"")
			if not refused.is_empty():
				return ConsoleResult.failure("frame rail: " + refused)
		&"off":
			world.clear_anchor()
	return ConsoleResult.line("world.anchor = %s; world.gravity = %s; world.anchor_pull = %s m/s^2" % [world.anchor_text(),
			world.gravity_active(), world.anchor.pull()])
