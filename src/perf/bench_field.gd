class_name BenchField
extends Node3D
## The bench battle's rocks and mines: `World/BenchField`, an identity container the runner fills when a battle or typical run
## starts. The rocks are the game's generated ones, built as a belt is; the mines are a placed field that lays a spent mine
## again while the run is on, so their count holds. Both stay in play after the run until the next one.

const NODE_NAME: StringName = &"BenchField"

var world: WorldFrame = null

var _rocks: AsteroidBelt = null
var _mines: MineField = null


## The field under `p_world`, made on first ask.
static func attach(p_world: WorldFrame) -> BenchField:
	var found := p_world.get_node_or_null(NodePath(NODE_NAME)) as BenchField
	if found != null:
		return found
	var made := BenchField.new()
	made.name = NODE_NAME
	made.world = p_world
	p_world.add_child(made)
	return made


## The rocks: `rows` (`offset` m from `anchor`, `radius` m bounding, `shape`, `basis`), in this world's physics space.
func add_asteroids(rows: Array[Dictionary], anchor: UniversePos) -> AsteroidBelt:
	remove_asteroids()
	_rocks = AsteroidBelt.new()
	_rocks.name = "Asteroids"
	world.spawn(_rocks, anchor, Basis.IDENTITY, self)
	_rocks.add_to_group(WorldFrame.ANCHORED_GROUP)
	_rocks.build_rocks(rows, world.get_world_3d().space, world)
	world.rebased.connect(_rocks.on_rebased)
	world.drifted.connect(_rocks.on_rebased)
	return _rocks


func remove_asteroids() -> void:
	if _rocks != null and is_instance_valid(_rocks):
		if world.rebased.is_connected(_rocks.on_rebased):
			world.rebased.disconnect(_rocks.on_rebased)
			world.drifted.disconnect(_rocks.on_rebased)
		_rocks.free_bodies()
		remove_child(_rocks)
		_rocks.queue_free()
	_rocks = null


## The mines: `rows` (`offset` m from `anchor`, `faction` the layer's).
func add_mines(rows: Array[Dictionary], anchor: UniversePos) -> MineField:
	remove_mines()
	_mines = MineField.spawn_in(world, anchor, true, self)
	_mines.relays = true
	_mines.build(rows)
	return _mines


func remove_mines() -> void:
	if _mines != null and is_instance_valid(_mines):
		remove_child(_mines)  # its rows leave `StaticRows` as it leaves the tree
		_mines.queue_free()
	_mines = null


## The mine field, or null without one.
func mines() -> MineField:
	return _mines if _mines != null and is_instance_valid(_mines) else null


## Rocks in play (each one to three collision spheres).
func asteroid_count() -> int:
	return _rocks.rock_count if _rocks != null and is_instance_valid(_rocks) else 0


## Takes the rocks and the mines out of play, the ones the capitals laid too.
func clear() -> void:
	remove_asteroids()
	remove_mines()
	for laid: MineField in _laid():
		laid.clear()


## The run is over and its battle flies on: a mine that goes off now stays gone, and each side's mines join its game faction
## (`game_factions`, bench faction -> game faction), the ones its capitals laid too.
func keep_after_run(game_factions: Dictionary) -> void:
	if mines() != null:
		_mines.relays = false
		_mines.change_factions(game_factions)
	for laid: MineField in _laid():
		laid.change_factions(game_factions)


# The fields this world's capitals lay their mines into, once one has.
func _laid() -> Array[MineField]:
	var out: Array[MineField] = []
	for laid: MineField in MineField.fields:
		if is_instance_valid(laid) and laid.world == world and not laid.placed:
			out.append(laid)
	return out
