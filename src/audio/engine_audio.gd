class_name EngineAudio
extends RefCounted
## The ships' engine voices on the audio side: which ships are heard, the looping nodes at their nozzles, and each frame's
## gains. `EngineVoices` decides and shapes; this class owns the nodes and the id tables that go with it, so the director
## only forwards. A ship's id and a voice's id index parallel arrays and never move apart.

## How often the ships heard are re-ranked, s.
const REALLOCATE_S: float = 0.25
## A voice that is taken away fades out this fast, s.
const REVOKED_FADE_S: float = 0.12
## With the camera farther from the flown hull than this, the ships near the camera are looked for too.
const FAR_CAMERA_M: float = 1000.0

## Engine-voice work of the last frame: voices stepped and applied, and their ships checked and read.
var frame_work: int = 0
## The nearest ships in earshot, from the native core; null outside the tree.
var sim_of: Callable = Callable()
## Where the game is heard from, and whom the player fights.
var audio: AudioDirector = null
## The other ships' engines share their loudness.
var crowd := SoundCrowd.new()

var _voices := EngineVoices.new()
var _ships: Array[Combatant] = []  # by EngineVoices ship id
var _ids: Dictionary = {}  # Ship instance id -> EngineVoices ship id
var _nodes: Array[AudioStreamPlayer3D] = []  # by voice id
var _node_at_retro := PackedByteArray()  # where each pod node sits now
var _node_level_db := PackedFloat32Array()  # the mix level of each node's sound
var _rerank_in_s: float = 0.0
var _rank_work: int = 0
var _fading: Dictionary[int, float] = {}  # by voice id: how much is left of one that was taken away, 1 to 0
var _way_m := PackedFloat32Array()  # by EngineVoices ship id: how far it is, this frame
var _player_id: int = -1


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
	_way_m.append(0.0)
	_player_id = id if is_player else _player_id
	_ids[combatant.ship.get_instance_id()] = id
	var pods: int = 0
	var clusters: int = 0
	for v: int in _voices.voices_of(id):
		var is_pod: bool = _voices.voice_kind[v] == EngineVoices.Kind.POD
		var label: String = ("EnginePod%d" % pods) if is_pod else ("EngineRcs%d" % clusters)
		var node: AudioStreamPlayer3D = SoundReach.voice(combatant.ship, label, bus if is_player else AudioBuses.WORLD)
		pods += 1 if is_pod else 0
		clusters += 0 if is_pod else 1
		node.stream = loops.get(&"main_burst" if is_pod else &"rcs_burst")
		node.position = _voices.voice_position[v]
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


## Re-ranks which ships are heard: the player's first, then those the player fights, then the nearest in earshot, as the native core
## lists them around the flown ship and, when the camera stands far from it, around the camera.
func reallocate(player: Combatant) -> void:
	_rerank_in_s = REALLOCATE_S
	var player_id: int = _id_of(player)
	_voices.begin_allocation(player_id >= 0 and _in_play(_ships[player_id]))
	var work: int = 1 if player_id >= 0 else 0
	var sim: SimCore = sim_of.call() if sim_of.is_valid() else null
	if sim != null and _voices.budget_left() > 0:
		var listed := PackedInt64Array(audio.ranks.foes())
		listed.append_array(_near(sim))
		for body_id: int in listed:
			work += 1
			var id: int = int(_ids.get(body_id, -1))
			# The rows are the tick's, so a ship that was parked or freed since is still listed: its node says.
			if id >= 0 and id != player_id and _in_play(_ships[id]) \
					and SoundReach.is_heard(audio.ear.distance_to(_ships[id].ship.global_position)):
				_voices.offer(id)
				if _voices.budget_left() <= 0:
					break
	_voices.finish_allocation()
	_rank_work = work
	for v: int in _voices.revoked:
		var node: AudioStreamPlayer3D = _nodes[v]
		if is_instance_valid(node) and node.playing:
			if _in_play(_ships[_voices.voice_ship[v]]):
				_fading[v] = 1.0
			else:
				node.stop()


# The bodies of the ships in earshot, nearest first: two lists of the core's joined by distance when the camera is far off the ship.
func _near(sim: SimCore) -> PackedInt64Array:
	var ear: SoundEar = audio.ear
	var by_ship: Array = sim.ships_near(ear.center(), SoundReach.SILENT_M + ear.half_length_m())
	if not ear.has_camera or not ear.hears_ship or ear.ship_distance_to(ear.camera) < FAR_CAMERA_M:
		return by_ship[0]
	var by_camera: Array = sim.ships_near(ear.camera, SoundReach.SILENT_M)
	var out := PackedInt64Array()
	var at := Vector2i.ZERO
	while at.x < by_ship[0].size() or at.y < by_camera[0].size():
		if at.y >= by_camera[0].size() or at.x < by_ship[0].size() and by_ship[1][at.x] <= by_camera[1][at.y]:
			out.append(by_ship[0][at.x])
			at.x += 1
		else:
			out.append(by_camera[0][at.y])
			at.y += 1
	return out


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
	for id: int in _voices.voiced_ships:
		_way_m[id] = audio.ear.distance_to(_ships[id].ship.global_position)
		if id != _player_id:
			crowd.hear(_voices.pod_level[id] * SoundReach.gain(_way_m[id]))
	crowd.step(delta)
	_fade_out(delta)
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


# Lowers the voices that were taken away, and stops them.
func _fade_out(delta: float) -> void:
	for v: int in _fading.keys():
		var left: float = _fading[v] - delta / REVOKED_FADE_S
		var node: AudioStreamPlayer3D = _nodes[v]
		if left <= 0.0 or not is_instance_valid(node) or _voices.is_granted(v):
			_fading.erase(v)
			if is_instance_valid(node) and not _voices.is_granted(v):
				node.stop()
			continue
		node.volume_db += SoundReach.to_db(left) - SoundReach.to_db(_fading[v])
		_fading[v] = left


# Gives a voice's node its gain (and a jet its brightness, a pod its nozzle), starting or stopping it on the way.
func _apply(v: int) -> void:
	var node: AudioStreamPlayer3D = _nodes[v]
	var gain: float = _voices.gain[v]
	if gain <= 0.0:
		if node.playing:
			node.stop()
		return
	var is_pod: bool = _voices.voice_kind[v] == EngineVoices.Kind.POD
	var id: int = _voices.voice_ship[v]
	SoundReach.set_level(node, _node_level_db[v] + SoundReach.to_db(gain) + (0.0 if id == _player_id else crowd.level_db), _way_m[id],
			audio.ear.camera_distance_to(node.global_position), SoundMix.UNIT_SIZE_M[&"pod" if is_pod else &"rcs"])
	if is_pod:
		if _voices.at_retro[v] != _node_at_retro[v]:
			_node_at_retro[v] = _voices.at_retro[v]
			node.position = _voices.voice_retro_position[v] if _voices.at_retro[v] == 1 else _voices.voice_position[v]
			node.reset_physics_interpolation()
	else:
		node.pitch_scale = EngineVoices.rcs_pitch(_voices.rcs_level[_voices.voice_ship[v]])
	if not node.playing and node.stream != null:
		node.play(EngineVoices.start_offset(v, node.stream.get_length()))
