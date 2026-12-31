class_name TutorialSteps
extends MissionTestCase
## Test fixture for the tutorial mission's test files (M8 D79): the helpers that drive and read the tutorial on top of
## `MissionTestCase`.

const SCENARIO_ID: StringName = &"tutorial"
const FrontEndScene: PackedScene = preload("res://src/frontend/front_end.tscn")
const Script_: GDScript = preload("res://data/missions/tutorial.gd")


# --- helpers -----------------------------------------------------------------------------------------------------------


# The tutorial on its usual seed; `checkpoint` as a debrief's restart hands it over.
func _fly(seed_value: int = 5, checkpoint: Dictionary = {}) -> void:
	await fly(SCENARIO_ID, seed_value, null, checkpoint)


func _ship(ship_name: String) -> Combatant:
	return main.mission.stage._actors.get(MissionWorld.key(ship_name)) as Combatant


func _grading() -> TutorialRules:
	return TutorialRules.load_file()["rules"]


# The names of the AI Starfuries in play, sorted.
func _starfuries() -> Array:
	var names: Array = main.ships.alive(ShipPool.ALLY_TYPE).map(func(c: Combatant) -> String: return c.display_name)
	names.sort()
	return names


func _check_open(id: StringName) -> bool:
	return api().checks.is_active() and api().checks.current != null and api().checks.current.id == id


# Waits until check `id` is open and has taken its first look: an order given in its first tick would be its baseline.
func _await_check(id: StringName, max_ticks: int) -> void:
	await wait_for("the %s check" % id, func() -> bool: return _check_open(id), max_ticks)
	await _ticks(5)


func _local(at: Vector3) -> Vector3:
	return main.world.universe_to_local(UniversePos.new(at.x, at.y, at.z, main.world.origin.system_id))


func _put_player(at: Vector3) -> void:
	main.mission.stage.place("player", UniversePos.new(at.x, at.y, at.z, main.world.origin.system_id))


# The line the comms panel shows now, &"" for none.
func _line() -> StringName:
	return api().dialog.current.id if api().dialog.current != null else &""


# Whether the script has said `line_id` (the journal's `say` entries; a check's own hint is not one of them).
func _said(line_id: StringName) -> bool:
	return Array(api().journal).has("say %s" % line_id)


# The player's speed against the station's rest, m/s.
func _speed() -> float:
	return (main.ship.linear_velocity - main.world.rest_velocity()).length()


# One press of `action` on the stand-in pad, as the pilot's thumb would give it.
func _press(action: StringName) -> void:
	source.hold(action, 1.0, true)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


# The pilot touches the stand-in pad, or the keyboard, without flying anything.
func _use(keyboard: bool) -> void:
	source.hold(InputAdapter.TOGGLE_OVERLAY, 0.01, keyboard)
	source.release(InputAdapter.TOGGLE_OVERLAY)


# Where the scenario's point `at` (metres from its origin) is in the scene now.
func _distance_to(at: Vector3) -> float:
	return main.ship.global_position.distance_to(_local(at))
