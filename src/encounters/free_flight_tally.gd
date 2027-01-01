class_name FreeFlightTally
extends Node
## What the player has done in this free flight, for the pause menu: enemies he destroyed, ships he saved and towed home, the objectives
## done and failed, and his own losses. It lasts through a change or a loss of his ship.
##
## `FreeFlightEvents`' child. Console: provider `free_tally`.

const PROVIDER: StringName = &"free_tally"

var services: GameServices = null
var kills: int = 0
var saved: int = 0
var done: int = 0
var failed: int = 0
var losses: int = 0
var towed_home: int = 0


static func create(p_services: GameServices, events: FreeFlightEvents, objectives: FreeFlightObjectives) -> FreeFlightTally:
	var made := FreeFlightTally.new()
	made.name = "FreeFlightTally"
	made.services = p_services
	objectives.settled.connect(made._on_settled)
	events.add_child(made)
	return made


func _ready() -> void:
	services.director.ship_destroyed.connect(func(lost: Combatant, info: HitInfo) -> void: _on_destroyed(lost.targetable, info))
	services.director.capital_destroyed.connect(func(lost: CapitalBody, info: HitInfo) -> void: _on_destroyed(lost.targetable, info))
	services.player_died.connect(func() -> void: losses += 1)
	if services.stopped_ships != null:
		services.stopped_ships.brought_home.connect(func(_ship: Targetable, _takes_in: bool) -> void: towed_home += 1)
	if services.pause_menu != null:
		services.pause_menu.tally_source = lines
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"kills": {"get": func() -> int: return kills, "doc": "Enemy ships the player destroyed in this flight"},
		&"saved": {"get": func() -> int: return saved, "doc": "Ships in need that came through with his help"},
		&"done": {"get": func() -> int: return done, "doc": "Objectives done"},
		&"failed": {"get": func() -> int: return failed, "doc": "Objectives failed"},
		&"towed_home": {"get": func() -> int: return towed_home, "doc": "Ships without a crew he mended and towed to Babylon 5"},
		&"losses": {"get": func() -> int: return losses, "doc": "Ships he lost"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## The pause menu's lines.
func lines() -> PackedStringArray:
	var out := PackedStringArray(["Kills: %d" % kills, "Ships saved: %d" % saved, "Objectives: %d done, %d failed" % [done, failed], "Ships lost: %d" % losses])
	if towed_home > 0:
		out.insert(2, "Ships towed home: %d" % towed_home)
	return out


func _on_destroyed(marker: Targetable, info: HitInfo) -> void:
	if info != null and marker != null and info.shooter_id != 0 and info.shooter_id == services.ship.flown_body().get_instance_id() \
			and Factions.is_hostile(services.player_faction, marker.faction):
		kills += 1


func _on_settled(objective: EventObjective, state: StringName) -> void:
	if state != ObjectiveBook.DONE:
		failed += 1
		return
	done += 1
	# By its id: a ship that has docked is safe, and no longer in play.
	var marker := instance_from_id(objective.target_id) as Targetable if is_instance_id_valid(objective.target_id) else null
	if objective.needs_him and marker != null and not marker.station:
		saved += 1
