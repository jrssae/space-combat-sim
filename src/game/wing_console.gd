class_name WingConsole
extends RefCounted
## The player's wing on the console (§16.4): provider `wing` (`name`, `order`, `formation`, `members`, `last_ack`, `flights`)
## and `wing [order|formation|replenish] [value]`. Registered with the director as the owner, so its exit unregisters them.

const WHAT_CHOICES: Array[StringName] = [&"order", &"formation", &"replenish"]
## The orders in key order (1-4, then 7 and 8: the hold-fire orders), as the console lists them.
const ORDERS_BY_KEY: Array[AiContext.Order] = [AiContext.Order.ATTACK_MY_TARGET, AiContext.Order.FORM_ON_ME,
		AiContext.Order.ENGAGE_AT_WILL, AiContext.Order.COVER_ME, AiContext.Order.FORM_HOLD_FIRE, AiContext.Order.HOLD_POSITION]


## Registers the `wing` provider and command for `director`'s player wing.
static func register(director: WingDirector) -> void:
	DebugConsole.registry.register_provider(&"wing", ConsoleVars.new({
		&"name": {"get": func() -> String: return _player_wing_name(director), "doc": "The player's wing"},
		&"order": {"get": func() -> String: return _console_order(director),
				"doc": "Its order: attack (my target), form (on me), engage (at will), cover (me), form_hold (form up, hold fire) or hold (hold position, hold fire)"},
		&"formation": {"get": func() -> String: return _console_formation(director), "doc": "Its formation: finger_four, wedge or line_abreast"},
		&"members": {"get": func() -> PackedStringArray: return _console_members(director), "doc": "Each member: callsign, hull %, behaviour (state)"},
		&"last_ack": {"get": func() -> String: return director.last_ack, "doc": "The latest acknowledgement line"},
		&"flights": {"get": func() -> PackedStringArray: return _console_flights(director), "doc": "The flights of the player's squadron (M8-T19): number, lead, wingmen"},
	}), director)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"wing",
			"Order the player's wing (wing order attack|form|engage|cover|form_hold|hold: the last two are form up and hold fire, and hold position and hold fire), change its formation (wing formation finger_four|wedge|line_abreast) or launch replacements for its empty slots from the pool (wing replenish); alone, show the wing",
			[ConsoleArg.enum_optional(&"what", WHAT_CHOICES), ConsoleArg.string_optional(&"value").with_suggestions(
				func() -> PackedStringArray: return _value_words())]),
			func(args: Dictionary) -> ConsoleResult: return _run(director, args), director)


static func _player_wing_name(director: WingDirector) -> String:
	var wing: Wing = director.player_wing()
	return wing.name if wing != null else ""


static func _console_order(director: WingDirector) -> String:
	var wing: Wing = director.player_wing()
	return String(AiContext.order_word(wing.order)) if wing != null else ""


static func _console_formation(director: WingDirector) -> String:
	var wing: Wing = director.player_wing()
	return String(wing.formation.shape_name()) if wing != null else ""


static func _console_flights(director: WingDirector) -> PackedStringArray:
	var out := PackedStringArray()
	var own: Wing = director.player_wing()
	for wing: Wing in (director.flights_of(own.name) if own != null else [] as Array[Wing]):
		var names := PackedStringArray()
		for member: Combatant in wing.members():
			names.append(member.display_name)
		out.append("%d: %s + %s" % [wing.flight, wing.leader.display_name if wing.leader != null else "no lead",
				", ".join(names) if not names.is_empty() else "none"])
	return out


static func _console_members(director: WingDirector) -> PackedStringArray:
	var out := PackedStringArray()
	for row: Dictionary in director.roster():
		out.append("%s %d%% %s (%s)" % [row["callsign"], roundi(float(row["hull"]) * 100.0), row["behaviour"], row["state"]])
	return out


# The order words in key order.
static func _order_words() -> PackedStringArray:
	var out := PackedStringArray()
	for order: AiContext.Order in ORDERS_BY_KEY:
		out.append(String(AiContext.order_word(order)))
	return out


static func _value_words() -> PackedStringArray:
	var out: PackedStringArray = _order_words()
	out.append_array(PackedStringArray(Formation.NAMES))
	return out


static func _run(director: WingDirector, args: Dictionary) -> ConsoleResult:
	var wing: Wing = director.player_wing()
	if wing == null:
		return ConsoleResult.failure("you fly alone: only a Starfury or a Thunderbolt in a wing leads one" if director.player_flies_alone
				else "there is no wing in this scenario")
	var what: Variant = args.get(&"what")
	var value: Variant = args.get(&"value")
	if what == null:
		var names := PackedStringArray()
		for member: Combatant in wing.members():
			names.append(member.display_name)
		return ConsoleResult.line("%s: order %s, formation %s, members %s" % [wing.name, AiContext.order_word(wing.order),
				wing.formation.shape_name(), ", ".join(names) if not names.is_empty() else "none"])
	if StringName(what) == &"replenish":
		if value != null:
			return ConsoleResult.failure("wing replenish takes no value, got '%s'" % value)
		return _replenish(director, wing)
	if StringName(what) == &"order":
		var words: PackedStringArray = _order_words()
		if value == null:
			return ConsoleResult.line("%s order: %s" % [wing.name, AiContext.order_word(wing.order)])
		var order: int = AiContext.order_from_word(String(value))
		if order < 0:
			return ConsoleResult.failure("wing order expects one of %s, got '%s'%s" % ["|".join(words), value,
					ConsoleFormat.did_you_mean(String(value), words)])
		var result: Dictionary = director.give_order(order as AiContext.Order, wing)
		return ConsoleResult.line(result["line"]) if bool(result["ok"]) else ConsoleResult.failure(result["line"])
	var shapes := PackedStringArray(Formation.NAMES)
	if value == null:
		return ConsoleResult.line("%s formation: %s" % [wing.name, wing.formation.shape_name()])
	var shape: int = Formation.shape_from_name(String(value))
	if shape < 0:
		return ConsoleResult.failure("wing formation expects one of %s, got '%s'%s" % ["|".join(shapes), value,
				ConsoleFormat.did_you_mean(String(value), shapes)])
	var before: StringName = wing.formation.shape_name()
	director.set_formation(shape as Formation.Shape, wing)
	return ConsoleResult.line("%s formation: %s -> %s" % [wing.name, before, wing.formation.shape_name()])


static func _replenish(director: WingDirector, wing: Wing) -> ConsoleResult:
	director.refresh(wing)  # a wingman shot down a moment ago leaves its slot first
	if wing.empty_slots().is_empty():
		return ConsoleResult.line("%s: no empty slot" % wing.name)
	var launched: Array[Combatant] = director.replenish(wing)
	if launched.is_empty():
		var tree: SceneTree = director.get_tree() if director.is_inside_tree() else null
		return ConsoleResult.failure("%s: nothing launched (%s)" % [wing.name, WingReplenish.why_not(wing, director.pool,
				director.world, director.is_inside_tree(), tree != null and tree.paused)])
	var names := PackedStringArray()
	for member: Combatant in launched:
		names.append(member.display_name)
	return ConsoleResult.line("%s: launched %s (%.0f m astern)" % [wing.name, ", ".join(names), WingReplenish.REPLENISH_DISTANCE_M])
