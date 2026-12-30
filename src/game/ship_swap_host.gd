class_name ShipSwapHost
extends Node
## Changing the player's ship in flight (M10-T98, Q116; a capital, Q195: with no room for its hull where the old ship was it
## starts off Babylon 5's docking sphere): the pause menu's Change ship page in free flight, and the console's
## `changeship`. The new hull takes the old one's place, heading, velocity and spin with a full hull; the camera, HUD, targeting,
## flight reference, wing, sounds and console follow it, and AI ships that had the old one targeted turn on the new one once
## the game runs again. The wing follows only into a Starfury or a Thunderbolt (Q120): any other hull leaves it to its first
## wingman, and a wing hull later takes it back. A hull never appears on top of a ship: the player's wing is sent home first,
## and past any other ship the new hull starts at the nearest place with room. The choice is kept in the `free_flight_ship` setting and
## in the run's request, so respawns and Restart fly it too. A livery comes with the choice (`FreeFlightLivery`): the ship is
## painted in it, on the hull already flying in place, and on a Starfury or a Thunderbolt a livery of another wing takes the
## player to that wing, or to none (`WingChange`).
##
## Console: command `changeship`, provider `ship_choice`.

const NODE_NAME: String = "ShipSwapHost"

var services: GameServices = null
## Whether this run offers a change of ship (`offered_in`).
var offered: bool = false
## Ships changed in this run, and how the last ask went ("ok", or why it was refused; "none" before any).
var swaps: int = 0
var last_result: String = "none"

# AI ships that had the old hull targeted, turned on the new one at the next running tick, and the player's own target.
var _hunters: Array[Combatant] = []
var _player_target: int = 0


## A change of ship is offered in free flight only: never in a mission or the sandbox scenes.
static func offered_in(scenario_id: StringName, has_mission: bool) -> bool:
	return scenario_id == &"free_flight" and not has_mission


func _ready() -> void:
	DebugConsole.registry.register_command(ConsoleCommand.new(&"changeship",
			"Change the player's ship in place in free flight, as the pause menu's Change ship does; `<ship> [livery]` with a livery, `open [ship]` shows that page, `status` the choice",
			[ConsoleArg.string_optional(&"what", "status"), ConsoleArg.string_optional(&"detail", "")]), _cmd_change_ship, self)
	DebugConsole.registry.register_provider(&"ship_choice", ConsoleVars.new({
		&"offered": {"get": func() -> bool: return offered, "doc": "This run offers a change of ship (free flight only)"},
		&"flying": {"get": func() -> String: return String(services.player_type()), "doc": "The hull the player flies now"},
		&"chosen": {"get": func() -> String: return String(FreeFlightShips.chosen()),
				"doc": "The free-flight ship the setting names, resolved (an unknown one is the Starfury)"},
		&"choices": {"get": func() -> String: return ", ".join(PackedStringArray(FreeFlightShips.types())),
				"doc": "The ships the Free flight page and Change ship step through"},
		&"livery": {"get": func() -> String: return FreeFlightLivery.chosen(services.player_type()),
				"doc": "The livery picked for the hull flying (a Starfury's or Thunderbolt's is its wing), empty for one with no choice"},
		&"liveries": {"get": func() -> String: return ", ".join(FreeFlightLivery.choices(services.player_type())),
				"doc": "The liveries the hull flying can wear, empty for one with no choice"},
		&"swaps": {"get": func() -> int: return swaps, "doc": "Ships changed in this run"},
		&"last": {"get": func() -> String: return last_result, "doc": "How the last change went: ok, or why it was refused"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## The ship the player flies while a change is offered, else &"" (the pause menu's `ship_source`).
func offered_type() -> StringName:
	return services.player_type() if offered else &""


## Why `type` cannot be flown now, or "".
func refusal(type: StringName) -> String:
	if not offered:
		return "ships are changed in free flight only"
	if not FreeFlightShips.has(type):
		return "no ship '%s' to choose (%s)" % [type, ", ".join(PackedStringArray(FreeFlightShips.types()))]
	if ShipCatalog.is_capital(type) and not FlownCapital.is_built(type):
		return "the %s is not generated (scripts/gen_assets.sh, then import)" % FreeFlightShips.display_name(type)
	if not services.player_alive:
		return "your ship is down; change it after the respawn"
	if services.controls_locked():
		return "not while an autopilot or a launch has the controls"
	return ""


## Keeps `type` and its `livery` ("" for the one kept before) as the choice, swaps the hull in when it is not the one flying, and
## paints it. Returns "" or why not (the pause menu's `ship_taken`).
func swap_to(type: StringName, livery: String = "") -> String:
	var problem: String = refusal(type)
	if problem.is_empty() and not livery.is_empty() and not FreeFlightLivery.choices(type).has(livery):
		problem = "no livery '%s' for the %s (%s)" % [livery, FreeFlightShips.display_name(type),
				", ".join(FreeFlightLivery.choices(type)) if not FreeFlightLivery.choices(type).is_empty() else "it has one only"]
	last_result = problem if not problem.is_empty() else "ok"
	if not problem.is_empty():
		return problem
	# The pause menu asks while the game stands still, and a paused tree's ships all read as out of play: the wing would drop every
	# member and the new hull's turrets would bind switched off. So the change itself is made in a running game, between two ticks.
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	_change(type, livery)
	get_tree().paused = was_paused
	return ""


func _change(type: StringName, livery: String) -> void:
	var was_unaffiliated: bool = FreeFlightLivery.unaffiliated(services.player_type())
	Settings.change(FreeFlightShips.SETTING, String(type))
	FreeFlightLivery.store(type, livery)
	_keep_in_request(type)
	var old: Combatant = services.combatant
	var was_alone: bool = services.wings.player_flies_alone
	if type != services.player_type():
		_swap(type)
		swaps += 1
	elif not FreeFlightLivery.chosen(type).is_empty():
		services.ship.set_livery(FreeFlightLivery.paint(type, FreeFlightLivery.chosen(type)))
	WingChange.follow(services, old, services.combatant, was_alone, was_unaffiliated)


func _physics_process(_delta: float) -> void:
	if (_hunters.is_empty() and _player_target == 0) or get_tree().paused:
		return
	_retarget()


func _swap(type: StringName) -> void:
	var old: Combatant = services.combatant
	var old_ship: Ship = old.ship
	var world: WorldFrame = services.world
	var pose: Transform3D = world.global_transform.affine_inverse() * old_ship.global_transform
	var velocity: Vector3 = old_ship.linear_velocity
	var spin: Vector3 = old_ship.angular_velocity
	var assist: bool = old_ship.assist_on
	var lights: bool = old_ship.running_lights
	_player_target = old_ship.targeting.selected_id()
	_hunters = _hunters_of(old.targetable.get_instance_id())
	# A jump point of the old hull's may still fold round it: its close leaves the new one alone too.
	var points: Array[Node] = get_tree().get_nodes_in_group(JumpVortex.GROUP).filter(func(p: JumpVortex) -> bool: return p.spares(_hull(old_ship)))
	# The old hull leaves first, so its console providers and its row in the flight batch are free for the new one.
	services.audio.unwatch_ship(old)
	old_ship.get_parent().remove_child(old_ship)
	old_ship.queue_free()
	var entry: HullEntry = HullEntry.of_type(type)
	var place: Dictionary = _place(entry, world.global_transform * pose, world.global_transform.basis * velocity)
	pose = world.global_transform.affine_inverse() * (place["pose"] as Transform3D)
	velocity = world.global_transform.basis.inverse() * (place["velocity"] as Vector3)
	if bool(place["outside"]):
		spin = Vector3.ZERO
	var next: Combatant = services.build_player(type)
	world.spawn(next.ship, world.to_universe(pose.origin), pose.basis)
	next.ship.linear_velocity = velocity
	next.ship.angular_velocity = spin
	for point: JumpVortex in points:
		point.let_off(_hull(next.ship))
	next.ship.assist_on = assist
	next.ship.running_lights = lights
	services.adopt_player(next, type)
	services.debris.prepare(type)
	_follow(old, next)
	if bool(place["moved"]):
		services.camera_rig.snap_chase()


# Where the new hull comes into play and how fast (`{pose, velocity, moved, outside}`, engine frame), starting from where the
# old one was. A wing it would touch there is sent home first; with another ship there it starts at the nearest place with room.
func _place(entry: HullEntry, pose: Transform3D, velocity: Vector3) -> Dictionary:
	var capital: bool = ShipCatalog.is_capital(entry.type)
	var space: PhysicsDirectSpaceState3D = services.world.get_world_3d().direct_space_state
	var open: Callable = func(at: Transform3D) -> bool:
		return not capital or FlownCapital.room_at(space, at, entry.half)
	var moved: bool = false
	var outside: bool = false
	var docking: DockingDirector = services.docking
	if not open.call(pose) and docking != null and docking.lane.ready_plan().is_empty():
		# The station is where its hull would be: it starts off the docking sphere.
		pose = docking.station().global_transform * docking.outside_pose(entry.half.length())
		velocity = services.world.global_transform.basis * services.world.anchored_velocity()
		moved = true
		outside = true
	WingChange.make_way(services, entry, pose, velocity)
	var others: Array[Combatant] = services.ships.alive().filter(func(c: Combatant) -> bool:
		return c.ship != null and c.ship.is_inside_tree() and not c.is_player and not c.ship.inside_station \
				and not c.ship.is_tier_parked() and not c.ship.has_meta(CarrierDock.DOCKED_META))
	if not entry.touched(pose, velocity, others).is_empty():
		pose = entry.nearest_room(pose, velocity, others, open)
		moved = true
	return {"pose": pose, "velocity": velocity, "moved": moved, "outside": outside}


# The body in space of a ship the player flies: the capital, where there is one.
static func _hull(ship: Ship) -> Node:
	return (ship as FlownCapital).capital if ship is FlownCapital else ship


# Everything that holds the player's ship turns to the new one.
func _follow(old: Combatant, next: Combatant) -> void:
	var ship: Ship = next.ship
	services.ships.player = ship
	services.director.player = next
	services.director.watch(next)
	services.waves.player = next
	services.audio.follow_player(next)
	services.audio.watch_ship(next)
	services.hud.screens = ship.cockpit_screens
	services.follow_ship_with_camera()
	services.world.focus = ship
	services.flight_reference.ship = ship
	ship.reset_physics_interpolation()


# The AI ships in play whose target is the hull with this `Targetable` id.
func _hunters_of(target_id: int) -> Array[Combatant]:
	var out: Array[Combatant] = []
	for c: Combatant in services.ships.alive():
		if c.ship != null and c.ship.targeting != null and c.ship.targeting.selected_id() == target_id:
			out.append(c)
	return out


# The old hull's hunters take the new one, and the player keeps the target it had.
func _retarget() -> void:
	var player_id: int = services.combatant.targetable.get_instance_id()
	for c: Combatant in _hunters:
		if c.ship == null or not is_instance_valid(c.ship) or not services.ships.alive().has(c):
			continue
		ContactScan.note_selection(c.ship)
		if not c.ship.targeting.select_id(player_id) and c.driver != null:
			c.driver.retarget_now()  # its nearest-hostile pick runs at its next think, as after a respawn
	_hunters.clear()
	if _player_target != 0 and _player_target != TargetingSystem.NO_TARGET:
		services.ship.targeting.select_id(_player_target)
	_player_target = 0


# A Restart from the pause menu plays the run's request again: it flies the new ship too.
func _keep_in_request(type: StringName) -> void:
	var game: Node = get_node_or_null(^"/root/Game")
	var flow: GameFlow = game.get(&"flow") as GameFlow if game != null else null
	if flow != null and StringName(str(flow.request.get("kind", ""))) == &"free_flight":
		flow.request["ship"] = type


func _cmd_change_ship(args: Dictionary) -> ConsoleResult:
	var what := String(args[&"what"])
	match what:
		"status":
			return ConsoleResult.line("flying %s; free-flight choice %s; ships: %s%s" % [services.player_type(), FreeFlightShips.chosen(),
					", ".join(PackedStringArray(FreeFlightShips.types())), "" if offered else " (not offered: free flight only)"])
		"open":
			if not offered:
				return ConsoleResult.failure(refusal(&""))
			services.pause_menu.open()
			if services.pause_menu.open_ship_change(StringName(args[&"detail"])) == null:
				return ConsoleResult.failure("the Change ship page did not open")
			return ConsoleResult.line("Change ship page open")
	var problem: String = swap_to(StringName(what), String(args[&"detail"]))
	if not problem.is_empty():
		return ConsoleResult.failure(problem)
	var livery: String = FreeFlightLivery.display_name(services.player_type(), FreeFlightLivery.chosen(services.player_type()))
	return ConsoleResult.line("flying the %s%s" % [FreeFlightShips.display_name(services.player_type()),
			", %s" % livery if not livery.is_empty() else ""])
