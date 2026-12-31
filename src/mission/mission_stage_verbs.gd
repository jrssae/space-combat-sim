class_name MissionStageVerbs
extends RefCounted
## The world-changing verbs of `MissionApi` that do not wait: each is journaled and carried into the game by the stage
## (`MissionWorld.stage`); without one (tests) it lands in the `MissionWorld` snapshot only, or is just noted.

var _world: MissionWorld
var _journal: PackedStringArray
# Whether the mission has ended (a bound method, so the API can still be freed).
var _ended: Callable


func _init(world: MissionWorld, journal: PackedStringArray, ended: Callable) -> void:
	_world = world
	_journal = journal
	_ended = ended


## Takes a ship from its pool: a scenario spawn plus `arrival`, `via`, `carrier` and `invulnerable`
## (keys: `docs/missions/scenario-schema.md`). Returns the ship, or null (with an error when the pool is spent); a
## gate arrival returns null with no error, as the ship comes through once the vortex has opened.
func spawn(entry: Dictionary) -> Combatant:
	if _ended.call():
		return null
	var parsed: Variant = ScenarioLoader.parse_spawn(entry, "spawn", _world.system_id)
	if parsed is String:
		push_error("Mission: %s" % parsed)
		return null
	var spawn_entry: Dictionary = parsed
	var arrival: Variant = entry.get("arrival", "none")
	if not (arrival is String) or not MissionStage.ARRIVALS.has(StringName(arrival as String)):
		push_error("Mission: spawn.arrival must be one of %s, got %s" % [MissionStage.ARRIVALS, JSON.stringify(arrival)])
		return null
	spawn_entry["arrival"] = StringName(arrival as String)
	var via: Variant = entry.get("via", "")
	if not (via is String) or not MissionStage.VIAS.has(StringName(via as String)):
		push_error("Mission: spawn.via must be \"gate\" or \"carrier\", got %s" % JSON.stringify(via))
		return null
	spawn_entry["via"] = StringName(via as String)
	if spawn_entry["via"] == MissionStage.VIA_GATE:
		spawn_entry["arrival"] = &"gate"
	var carrier_why: String = CarrierTactics.problem(entry.get("carrier", {}), "spawn.carrier")
	if not carrier_why.is_empty():
		push_error("Mission: %s" % carrier_why)
		return null
	spawn_entry["carrier"] = entry.get("carrier", {})
	var invulnerable: Variant = entry.get("invulnerable", false)
	spawn_entry["invulnerable"] = invulnerable is bool and invulnerable as bool
	var placed: Combatant = null
	var ship_name: String = String(spawn_entry["name"])
	var stage: MissionStage = _world.stage
	if stage != null and spawn_entry["arrival"] == &"gate":
		ship_name = stage.spawn_through_gate(spawn_entry)
		if ship_name.is_empty():
			return null  # the stage said why
		_journal.append("spawn %s %s through the gate" % [ship_name, spawn_entry["type"]])
		return null  # in play once the vortex has opened; known by its name from then on
	if stage != null:
		placed = stage.spawn(spawn_entry)
		if placed == null:
			return null  # the stage said why
		ship_name = placed.display_name
		stage.refresh(_world, PackedStringArray([ship_name]))  # seen in play from now, even if lost before the next tick
	else:
		if ship_name.is_empty():
			push_error("Mission: spawn needs a name without a stage")
			return null
		_world.set_actor(ship_name, _anchor(spawn_entry).plus_local(spawn_entry["offset"]))
	_journal.append("spawn %s %s" % [ship_name, spawn_entry["type"]])
	return placed


## Sends the AI ship `ship_name` out through the scene's jumpgate: the orange vortex opens as it nears and it leaves play once
## through. False when it cannot go.
func depart(ship_name: String) -> bool:
	if _ended.call():
		return false
	if _world.stage != null and not _world.stage.depart(ship_name):
		return false
	_journal.append("depart %s through the gate" % ship_name)
	return true


## Sends `ship_name`'s pilot at `target_name` (an objective: it flies there from any broadcast range and attacks).
func send(ship_name: String, target_name: String) -> bool:
	if _ended.call():
		return false
	if _world.stage != null and not _world.stage.send(ship_name, target_name):
		return false
	_journal.append("send %s -> %s" % [ship_name, target_name])
	return true


## Sends the AI craft `craft_name` to dock at the ship `ship_name` (a liner's docking collars; "" the nearest ship that has
## them), at collar `port_name` ("" its nearest free one). The ship must hold station. False when it cannot.
func dock_at(craft_name: String, ship_name: String, port_name: String) -> bool:
	if _ended.call():
		return false
	if _world.stage != null and not _world.stage.dock_at(craft_name, ship_name, port_name):
		return false
	_journal.append("dock %s at %s" % [craft_name, ship_name if not ship_name.is_empty() else "the nearest ship"])
	return true


## Sends the craft `craft_name`, mated on a ship's collar, on its way again. False when it is not docked.
func undock(craft_name: String) -> bool:
	if _ended.call():
		return false
	if _world.stage != null and not _world.stage.undock(craft_name):
		return false
	_journal.append("undock %s" % craft_name)
	return true


## In a skipped step, releases the ships `names` at once, so the skip leaves no wave behind. Returns whether it did (the
## API then evaluates the objectives).
func transient(names: PackedStringArray, skipping: bool) -> bool:
	if _ended.call() or not skipping:
		return false
	var gone: TriggerDestroyed = TriggerSpec.destroyed(names)
	if _world.stage != null:
		_world.stage.refresh(_world, names)
	gone.make_true(_world)
	_journal.append("transient %s" % ", ".join(names))
	return true


## Sends the AI ship `ship_name` on along the scenario's route `route_name` (`MissionStage.fly_route`).
func fly_route(ship_name: String, route_name: String) -> bool:
	if _ended.call():
		return false
	if _world.stage != null and not _world.stage.fly_route(ship_name, route_name):
		return false
	_journal.append("fly_route %s %s" % [ship_name, route_name])
	return true


## From now on the AI ship `ship_name` returns to its route's end whenever something takes it away after it has flown it.
func hold_route_end(ship_name: String) -> bool:
	if _ended.call():
		return false
	if _world.stage != null and not _world.stage.hold_route_end(ship_name):
		return false
	_journal.append("hold_route_end %s" % ship_name)
	return true


## Puts the ship `ship_name` at `at` (metres from the scenario's origin), nose along `facing`, at rest: a cut between scenes,
## made as a cinematic ends or with the controls held. Played or skipped, the ship ends there.
func put(ship_name: String, at: Vector3, facing: Vector3) -> void:
	_journal.append("put %s at %s" % [ship_name, at])
	var stage: MissionStage = _world.stage
	_report("put", stage.put(ship_name, UniversePos.new(at.x, at.y, at.z, _world.system_id), facing) if stage != null else "")


## Takes the ships `names` out of play with no explosion and no kill credit (drones recalled when a drill is over). Do it
## where the player is not looking: they vanish.
func dismiss(names: Array) -> void:
	_journal.append("dismiss %s" % ", ".join(PackedStringArray(names)))
	if _world.stage != null:
		_world.stage.refresh(_world, PackedStringArray(names))
	for ship_name: Variant in names:
		_world.release(String(ship_name))


## Starts or stops the station's run of civilians between the jumpgate and the bays.
func traffic(on: bool) -> void:
	_journal.append("traffic %s" % ("on" if on else "off"))
	_report("traffic", _world.stage.traffic(on) if _world.stage != null else "")


## Launches `count` more Starfuries of the station's wing `wing` (the places not flown, at most). False when the arm cannot
## launch now (another launch of the wing is still running): the caller may ask again later.
func scramble(wing: String, count: int) -> bool:
	var why: String = _world.stage.scramble(wing, count) if _world.stage != null else ""
	_journal.append("scramble %s %d%s" % [wing, count, "" if why.is_empty() else " refused: %s" % why])
	return why.is_empty()


## Sends the AI ship `ship_name` along `points` (Vector3, metres from the scenario's origin) at `cruise_mps`; `paced`, it waits
## for the player as an instructor does.
func fly(ship_name: String, points: Array, cruise_mps: float, paced: bool) -> void:
	_journal.append("fly %s %d points" % [ship_name, points.size()])
	_report("fly", _world.stage.fly(ship_name, points, cruise_mps, paced) if _world.stage != null else "")


## The AI ship `ship_name` flies the demo `demo_name` (`Manoeuvres.NAMES`) where it is.
func demo(ship_name: String, demo_name: StringName) -> void:
	_journal.append("demo %s %s" % [ship_name, demo_name])
	_report("demo", _world.stage.fly(ship_name, [], Route.DEFAULT_CRUISE_MPS, false, demo_name) if _world.stage != null else "")


## Switches Babylon 5's defense grid on or off, unannounced.
func station_grid(on: bool) -> void:
	_journal.append("station_grid %s" % ("on" if on else "off"))
	if _world.stage != null:
		_report("station_grid", "" if _world.stage.facts.services.station_commands.set_grid(on) else "no station with a grid here")


## Gives the AI ship `ship_name` a pilot of `profile` (`AiProfile.PATHS`); "" gives it back the pilot it had.
func pilot(ship_name: String, profile: String) -> void:
	_journal.append("pilot %s %s" % [ship_name, profile if not profile.is_empty() else "own"])
	_report("pilot", _world.stage.pilot(ship_name, profile) if _world.stage != null else "")


## Puts the AI ship `ship_name` in the player's flight, where it takes the player's wing orders.
func join_flight(ship_name: String) -> void:
	_journal.append("join_flight %s" % ship_name)
	_report("join_flight", _world.stage.join_flight(ship_name, true) if _world.stage != null else "")


## Takes the AI ship `ship_name` out of the player's flight: its slot is free and it flies for itself again.
func leave_flight(ship_name: String) -> void:
	_journal.append("leave_flight %s" % ship_name)
	_report("leave_flight", _world.stage.join_flight(ship_name, false) if _world.stage != null else "")


## Where a step that was flown leaves these ships together (the player and its flight at the jumpgate): in a skipped step
## they are put at `at`, `spacing_m` apart, their velocity kept. Played, it does nothing: they flew there.
func gather(names: Array, at: UniversePos, spacing_m: float, skipping: bool) -> void:
	if at == null or not skipping or _ended.call():
		return
	_journal.append("gather %d at %s" % [names.size(), at])
	if _world.stage != null:
		_world.stage.refresh(_world, PackedStringArray(names))  # only a ship the snapshot knows alive is moved
	for i: int in names.size():
		_world.place(String(names[i]), at.plus_local(Vector3(spacing_m * i, 0.0, 0.0)))


## Sends `count` raiders at the station: they come out of the scene's jumpgate when it has one and go for the grid's mounts and
## whoever fires at them; `scramble` launches the station's wings named in `data/station/traffic.json` against them.
func raid_station(count: int, scramble: bool) -> void:
	if _ended.call():
		return
	_journal.append("raid_station %d" % count)
	if _world.stage == null:
		return
	var why: String = _world.stage.raid_station(count, scramble)
	if not why.is_empty():
		push_error("Mission: raid_station: %s" % why)


## Lays a minefield: `entry` is a `MineFieldPlan` entry (`faction`, `kind`, `pattern` and its numbers, `seed`) plus `anchor`
## ("origin", the scenario's, or "player", where the player is now) and `at` ([x, y, z] metres from the anchor, default 0). Its
## mines never hurt `faction`'s side and its friends. Returns whether it was laid.
func lay_minefield(entry: Dictionary) -> bool:
	if _ended.call():
		return false
	_journal.append("lay_minefield %s" % entry.get("id", entry.get("pattern", "")))
	if _world.stage == null:
		return true  # a pure script run: the field is only noted
	var why: String = _world.stage.lay_minefield(entry)
	if not why.is_empty():
		push_error("Mission: lay_minefield: %s" % why)
	return why.is_empty()


## Brings a whole fleet in: a line of the scenario's `fleets` plus `anchor` ("origin" or "player"). Whether it could.
func spawn_fleet(entry: Dictionary) -> bool:
	if _ended.call():
		return false
	_journal.append("spawn_fleet %s" % entry.get("fleet", ""))
	return _fleet_verb("spawn_fleet", func() -> String: return MissionFleets.spawn(_world.stage, entry))


## Sends a fleet away, by its file's id or name. Whether it goes.
func send_fleet_away(fleet_name: String) -> bool:
	if _ended.call():
		return false
	_journal.append("send_fleet_away %s" % fleet_name)
	return _fleet_verb("send_fleet_away", func() -> String: return MissionFleets.send_away(_world.stage, fleet_name))


func _fleet_verb(what: String, act: Callable) -> bool:
	if _world.stage == null:
		return true  # a pure script run: it is only noted
	var why: String = act.call()
	_report(what, why)
	return why.is_empty()


func _anchor(entry: Dictionary) -> UniversePos:
	var origin := UniversePos.new(0.0, 0.0, 0.0, _world.system_id)
	if StringName(entry["anchor"]) != &"player":
		return origin
	var player: UniversePos = _world.position_of("player")
	return player if player != null else origin


func _report(what: String, why: String) -> void:
	if not why.is_empty():
		push_error("Mission: %s: %s" % [what, why])
