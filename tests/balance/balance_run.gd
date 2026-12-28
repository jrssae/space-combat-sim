extends SceneTree
## Starts `BalanceFightRunner` (a `-s` script cannot name autoloads, so it is loaded once the tree runs).


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var script := load("res://tests/balance/balance_fight_runner.gd") as GDScript
	if script == null or not script.can_instantiate():
		push_error("the balance runner does not compile")
		quit(1)
		return
	root.add_child(script.new() as Node)
