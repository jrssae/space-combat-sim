class_name EngineAudio
extends RefCounted
## The ships' engine voices on the audio side: which ships are heard, the looping nodes at their nozzles, and each frame's
## gains. `EngineVoices` decides and shapes; this class owns the nodes and the id tables that go with it, so the director
## only forwards. A ship's id and a voice's id index parallel arrays and never move apart.

## How often the ships heard are re-ranked, s.
const REALLOCATE_S: float = 0.25

## Engine-voice work of the last frame: voices stepped and applied, and their ships checked and read.
var frame_work: int = 0
## The nearest ships in earshot, from the native core; null outside the tree.
var sim_of: Callable = Callable()
## The listener's position, World-local.
var listener_at: Callable = Callable()

var _voices := EngineVoices.new()
var _ships: Array[Combatant] = []  # by EngineVoices ship id
var _ids: Dictionary = {}  # Ship instance id -> EngineVoices ship id
var _nodes: Array[AudioStreamPlayer3D] = []  # by voice id
var _node_at_retro := PackedByteArray()  # where each pod node sits now
var _node_level_db := PackedFloat32Array()  # the mix level of each node's sound
var _rerank_in_s: float = 0.0
var _rank_work: int = 0


## Sets the most voices granted at once; the next frame re-ranks.
func set_cap(value: int) -> void:
	_voices.cap = value
	_rerank_in_s = 0.0


func granted() -> int:
	return _voices.active.size()


func sounding() -> int:
	var n: int = 0
	for v: int in _voices.active:
		n += 1 if _nodes[v].playing else 0
	return n


func voices_of(ship: Ship) -> int:
	var id: int = int(_ids.get(ship.get_instance_id(), -1))
	var n: int = 0
	for v: int in _voices.active:
		n += 1 if _voices.voice_ship[v] == id else 0
	return n


func ship_count() -> int:
	return _voices.ship_count()


func allocate_work() -> int:
	return _rank_work


## Builds a ship's voice nodes at its nozzles, from the voices `EngineVoices` made for its layout. `loops` holds the looping
## streams by sound name; the ship must be ready.
func add_voices(combatant: Combatant, is_player: bool, loops: Dictionary, bus: StringName) -> void:
	var layout: ThrusterLayout = combatant.ship.get_layout()
	if not loops.has(&"main_burst") or layout == null or not layout.valid or _ids.has(combatant.ship.get_instance_id()):
		return
	var id: int = _voices.add_ship(layout, is_player)
	_ships.append(combatant)
	_ids[combatant.ship.get_instance_id()] = id
	var pods: int = 0
	var clusters: int = 0
	for v: int in _voices.voices_of(id):
		var is_pod: bool = _voices.voice_kind[v] == EngineVoices.Kind.POD
		var node := AudioStreamPlayer3D.new()
		node.name = ("EnginePod%d" % pods) if is_pod else ("EngineRcs%d" % clusters)
		pods += 1 if is_pod else 0
		clusters += 0 if is_pod else 1
		node.stream = loops.get(&"main_burst" if is_pod else &"rcs_burst")
		node.bus = bus
		node.unit_size = SoundMix.UNIT_SIZE_M[&"pod" if is_pod else &"rcs"]
		node.max_distance = EngineVoices.AUDIBLE_RANGE_M
		node.position = _voices.voice_position[v]
		combatant.ship.add_child(node)
		_nodes.append(node)
		_node_at_retro.append(0)
		_node_level_db.append(SoundMix.level_db(StringName(node.stream.resource_name)) if node.stream != null else 0.0)
	_rerank_in_s = 0.0


## Takes `combatant`'s voices away for good: playing ones stop and are freed, and the ship is never heard again.
func remove_ship(combatant: Combatant) -> void:
	var id: int = _id_of(combatant)
	if id < 0:
		return
	var voices: PackedInt32Array = _voices.voices_of(id)
	_voices.remove_ship(id)
	for v: int in voices:
		var node: AudioStreamPlayer3D = _nodes[v]
		if is_instance_valid(node):
			node.stop()
			node.queue_free()
		_nodes[v] = null
	for key: int in _ids.keys():
		if _ids[key] == id:
			_ids.erase(key)
	_ships[id] = null


## Re-ranks which ships are heard: the player's first, then the nearest in range, as the native core lists them.
func reallocate(player: Combatant) -> void:
	_rerank_in_s = REALLOCATE_S
	var player_id: int = _id_of(player)
	_voices.begin_allocation(player_id >= 0 and _in_play(_ships[player_id]))
	var work: int = 1 if player_id >= 0 else 0
	var sim: SimCore = sim_of.call() if sim_of.is_valid() else null
	if sim != null and _voices.budget_left() > 0:
		var near: Array = sim.ships_near(listener_at.call(), EngineVoices.AUDIBLE_RANGE_M)
		for body_id: int in near[0] as PackedInt64Array:
			work += 1
			var id: int = int(_ids.get(body_id, -1))
			# The rows are the tick's, so a ship that was parked or freed since is still listed: its node says.
			if id >= 0 and id != player_id and _in_play(_ships[id]):
				_voices.offer(id)
				if _voices.budget_left() <= 0:
					break
	_voices.finish_allocation()
	_rank_work = work
	for v: int in _voices.revoked:
		var node: AudioStreamPlayer3D = _nodes[v]
		if is_instance_valid(node) and node.playing:
			node.stop()


## Moves the granted voices on by a frame: linear in voices, whatever the number of ships.
func update(delta: float, player: Combatant) -> void:
	var work: int = 0
	var all_in_play: bool = true
	for id: int in _voices.voiced_ships:
		work += 1
		all_in_play = all_in_play and _in_play(_ships[id])
	_rerank_in_s -= delta
	if _rerank_in_s <= 0.0 or not all_in_play:
		reallocate(player)  # a ship that left play is dropped at once
	for id: int in _voices.voiced_ships:
		work += 1
		_voices.set_output(id, _ships[id].ship.get_flight_output())
	_voices.step(delta)
	work += _voices.step_work
	for v: int in _voices.active:
		work += 1
		_apply(v)
	frame_work = work


## Stops every node and drops its stream, so none keeps a stream alive past the scene at quit.
func stop_all() -> void:
	for node: AudioStreamPlayer3D in _nodes:
		if is_instance_valid(node):
			node.stop()
			node.stream = null


# A ship's id in `EngineVoices`, or -1 when it has none (never watched, or unwatched).
func _id_of(combatant: Combatant) -> int:
	if combatant == null:
		return -1
	if is_instance_valid(combatant.ship):
		return int(_ids.get(combatant.ship.get_instance_id(), -1))
	return _ships.find(combatant)


static func _in_play(combatant: Combatant) -> bool:
	return combatant != null and is_instance_valid(combatant.ship) and combatant.ship.is_visible_in_tree() and combatant.ship.can_process()


# Gives a voice's node its gain (and a jet its brightness, a pod its nozzle), starting or stopping it on the way.
func _apply(v: int) -> void:
	var node: AudioStreamPlayer3D = _nodes[v]
	var gain: float = _voices.gain[v]
	if gain <= 0.0:
		if node.playing:
			node.stop()
		return
	if _voices.voice_kind[v] == EngineVoices.Kind.POD:
		node.volume_db = _node_level_db[v] + linear_to_db(gain)
		if _voices.at_retro[v] != _node_at_retro[v]:
			_node_at_retro[v] = _voices.at_retro[v]
			node.position = _voices.voice_retro_position[v] if _voices.at_retro[v] == 1 else _voices.voice_position[v]
			node.reset_physics_interpolation()
	else:
		node.volume_db = _node_level_db[v] + linear_to_db(gain)
		node.pitch_scale = EngineVoices.rcs_pitch(_voices.rcs_level[_voices.voice_ship[v]])
	if not node.playing and node.stream != null:
		node.play(EngineVoices.start_offset(v, node.stream.get_length()))
