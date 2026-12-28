class_name EnemyObjective
extends Node
## The one objective of a fight that runs no mission script (a scenario's `enemy_objective`: the dogfight): its enemies, the
## nearest one the target menu's row, done once the last is gone. It ends nothing. Fills `ObjectiveSource`, as a mission or
## free flight's events do.

const ID: StringName = &"enemies"
const CHECK_S: float = 1.0

var services: GameServices = null
var text: String = ""
## Hidden until an enemy is in play, then active, then done for good.
var state: StringName = ObjectiveBook.HIDDEN

var _check_in_s: float = 0.0


static func create(p_services: GameServices, p_text: String) -> EnemyObjective:
	var made := EnemyObjective.new()
	made.name = "EnemyObjective"
	made.services = p_services
	made.text = p_text
	p_services.scene_root.add_child(made)
	return made


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	services.objectives.fill(snapshot, targets)
	DebugConsole.registry.register_provider(&"enemy_objective", ConsoleVars.new({
		&"state": {"get": func() -> String: return String(state), "doc": "hidden, active or done"},
		&"nearest": {"get": func() -> String: return _nearest(), "doc": "The enemy the target menu's row leads to"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	services.objectives.leave(snapshot)


func _nearest() -> String:
	var rows: Array[Dictionary] = targets()
	return str(rows[0]["label"]) if not rows.is_empty() else "none"


func _physics_process(delta: float) -> void:
	_check_in_s -= delta
	if _check_in_s > 0.0:
		return
	_check_in_s = CHECK_S
	check()


## Looked at once a second: active while any enemy is in play, done when none is left.
func check() -> void:
	if state == ObjectiveBook.DONE:
		return
	if not _enemies().is_empty():
		state = ObjectiveBook.ACTIVE
	elif state == ObjectiveBook.ACTIVE:
		state = ObjectiveBook.DONE


## As `ObjectiveBook.snapshot`.
func snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if state != ObjectiveBook.HIDDEN:
		out.append({"id": ID, "text": text, "primary": true, "state": state})
	return out


## The nearest enemy's row, or none.
func targets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if state != ObjectiveBook.ACTIVE or services.ship == null:
		return out
	var own: Vector3 = services.ship.global_position
	var nearest: Combatant = null
	var best_at := Vector3.ZERO
	for foe: Combatant in _enemies():
		var at: Vector3 = TierDirector.flying_position(foe.ship)
		if nearest == null or own.distance_squared_to(at) < own.distance_squared_to(best_at):
			nearest = foe
			best_at = at
	if nearest != null:
		out.append({"text": text, "label": nearest.targetable.display_name, "target_id": nearest.targetable.get_instance_id(),
				"point": null, "position": best_at})
	return out


# The ships in play that are hostile to the player.
func _enemies() -> Array[Combatant]:
	var own: StringName = services.player_faction
	return services.ships.alive().filter(func(c: Combatant) -> bool:
		return c != services.combatant and c.ship != null and not c.damageable.hull.destroyed \
				and Factions.is_hostile(own, c.targetable.faction_seen_by(own)))
