class_name CapitalDrives
extends RefCounted
## The capitals' main drives, heard as each hull names its `engine.main` (`HullSounds`; `none` is silent): one looping voice a ship, in the
## middle of its engines, as loud as they push.
##
## - **Who is heard:** the player's own ship first, then whom the player fights, then the nearest within earshot (`SoundReach`), at most `voices` of them (`voices_for`): they come out
##   of `engine_voice_cap`, so capitals add no voices to the mix. Ranked every `RERANK_S` over the ships that name a drive only; a frame
##   touches the granted voices alone.
## - **How loud:** the thrust its flight step gives, ahead or back, at the power its drive has, over the glow it keeps when it coasts
##   (`engine_idle_glow`): what its plumes show. It swells and dies away slowly, and its pitch rises a little with it. A hull with braking
##   engines of its own (`RetroEngines`) brakes as loud as those push, of its mains' full thrust, and another's voice goes over to them;
##   the player's own stays with the mains, for its chase camera stands far astern.
## - A ship made of several (`JoinedPieces`) has its pieces' sound while it is parted: the old one fades out, then the new one comes in.
## - A ship that loses its voice, or is gone, fades out before the voice goes to the next one.

const RERANK_S: float = 0.25
## One capital's voice for this many engine voices, and the most.
const CAP_PER_VOICE: int = 6
const MOST_VOICES: int = 4
## Thrust below this is the helm's settling: silent.
const GATE: float = 0.05
const SILENT: float = 0.001
const ATTACK_TAU_S: float = 0.5
const RELEASE_TAU_S: float = 0.9
const REVOKED_TAU_S: float = 0.15
## The pitch at no thrust; 1 at full.
const LOW_PITCH: float = 0.85


## One voice: the ship it belongs to (0: free) and its level now.
class Slot:
	extends RefCounted
	var node: AudioStreamPlayer3D = null
	var ship_id: int = 0
	var sound: StringName = &""
	var local: Vector3 = Vector3.ZERO  # the middle of its engines, on the ship
	var level: float = 0.0
	var granted: bool = false


## Capitals heard at most, from the setting.
var voices: int = MOST_VOICES
## Ships the last re-rank looked at, and voices the last frame touched (tests, console).
var rank_work: int = 0
var frame_work: int = 0

var _audio: AudioDirector = null
var _ships: Dictionary[int, StringName] = {}  # the ships that name a drive -> its sound
var _slots: Array[Slot] = []
var _rerank_in_s: float = 0.0
## Several other capitals' drives share their loudness.
var crowd := SoundCrowd.new()


func _init(audio: AudioDirector) -> void:
	_audio = audio


## How many capitals are heard under an engine voice cap of `cap`.
static func voices_for(cap: int) -> int:
	return clampi(floori(float(cap) / CAP_PER_VOICE), 1, MOST_VOICES)


## Hears `ship`'s drive from now on, when its hull names one.
func watch(ship: CapitalShip) -> void:
	var sound: StringName = _sound_of(ship)
	if sound != &"" and _audio.has_sound(sound):
		_ships[ship.get_instance_id()] = sound
		_rerank_in_s = 0.0


## Voices granted now.
func granted() -> int:
	var n: int = 0
	for slot: Slot in _slots:
		n += 1 if slot.granted else 0
	return n


## The level the drive of `ship` plays at now, 0 to 1; 0 when it has no voice (tests).
func level_of(ship: CapitalShip) -> float:
	for slot: Slot in _slots:
		if slot.ship_id == ship.get_instance_id():
			return slot.level
	return 0.0


func update(delta: float) -> void:
	frame_work = 0
	if _ships.is_empty() and _slots.is_empty():
		return
	_rerank_in_s -= delta
	if _rerank_in_s <= 0.0:
		_rerank()
	for slot: Slot in _slots:
		if slot.ship_id != 0:
			frame_work += 1
			_step(slot, delta)
			if not _audio.ranks.is_own_id(slot.ship_id):
				crowd.hear(slot.level * SoundReach.gain(_audio.ear.distance_to(slot.node.global_position)))
	crowd.step(delta)


## Stops every voice and drops its stream, so none keeps a stream alive past the scene at quit.
func stop_all() -> void:
	for slot: Slot in _slots:
		if is_instance_valid(slot.node):
			slot.node.stop()
			slot.node.stream = null


## What the engines of `ship` push now, 0 to 1.
static func thrust_of(ship: CapitalShip) -> float:
	var flight: CapitalFlight = CapitalFlight.of(ship.world)
	var row: int = flight.row_of(ship) if flight != null else -1
	if row < 0:
		return 0.0
	var at: int = row * FlightBatch.OUT_SCALARS
	var out: PackedFloat64Array = flight.out_scalars
	var ahead: float = 0.5 * (out[at + FlightBatch.OutScalar.R_MAIN] + out[at + FlightBatch.OutScalar.L_MAIN])
	var back: float = 0.5 * (out[at + FlightBatch.OutScalar.R_RETRO] + out[at + FlightBatch.OutScalar.L_RETRO])
	if not RetroEngines.of(ship.hardpoints()).is_empty():
		back *= ship.spec.pod_retro_thrust / ship.spec.pod_main_thrust
	var idle: float = ship.spec.engine_idle_glow
	return ship.drive.fitted_power * (idle + (1.0 - idle) * clampf(maxf(ahead, back), 0.0, 1.0))


## The middle of `ship`'s engines, each counted by the area of its mouth (body frame); `braking`, of its braking engines, if it has any.
static func middle_of(ship: CapitalShip, braking: bool = false) -> Vector3:
	var sum := Vector3.ZERO
	var weight: float = 0.0
	var retros: Array = RetroEngines.of(ship.hardpoints()) if braking else []
	for engine: Dictionary in retros if not retros.is_empty() else CapitalPlumes.engines_of(ship):
		var at: Array = engine["position"]
		var radius: float = float(engine.get("radius_m", 1.0))
		sum += Vector3(float(at[0]), float(at[1]), float(at[2])) * radius * radius
		weight += radius * radius
	return sum / weight if weight > 0.0 else Vector3.ZERO


# Grants the voices anew: the player's own ship, then the nearest in range. A free voice goes to a ship that has none yet.
func _rerank() -> void:
	_rerank_in_s = RERANK_S
	rank_work = _ships.size()
	var found: Array[Array] = []  # [rank, ship id]
	for id: int in _ships.keys():
		var ship := instance_from_id(id) as CapitalShip if is_instance_id_valid(id) else null
		if ship == null:
			_ships.erase(id)
			continue
		if not _in_play(ship):
			continue
		_ships[id] = _sound_of(ship)
		if _audio.is_own(ship) or SoundReach.is_heard(_audio.ear.distance_to(ship.global_position, ship.damageable.bounding_radius)):
			found.append([_audio.ranks.rank_of(ship.global_position, id), id])
	found.sort()
	var chosen: Array[int] = []
	for entry: Array in found.slice(0, voices):
		chosen.append(entry[1])
	for slot: Slot in _slots:
		slot.granted = slot.ship_id != 0 and chosen.has(slot.ship_id) and slot.sound == _ships[slot.ship_id]
		chosen.erase(slot.ship_id)
	for id: int in chosen:
		var slot: Slot = _free_slot()
		if slot != null:
			_give(slot, instance_from_id(id) as CapitalShip)


func _give(slot: Slot, ship: CapitalShip) -> void:
	slot.ship_id = ship.get_instance_id()
	slot.sound = _ships[slot.ship_id]
	slot.local = middle_of(ship)
	slot.level = 0.0
	slot.granted = true
	slot.node.stream = _audio.loop_of(slot.sound)
	slot.node.bus = AudioDirector.BUS if _audio.is_own(ship) else AudioBuses.WORLD


# A voice no ship has, null while all are taken or still fade.
func _free_slot() -> Slot:
	for slot: Slot in _slots:
		if slot.ship_id == 0:
			return slot
	if _slots.size() >= voices:
		return null
	var made := Slot.new()
	made.node = SoundReach.voice(_audio, "CapitalDrive%d" % _slots.size(), AudioDirector.BUS)
	made.node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # placed every frame
	made.node.add_to_group(WorldFrame.SHIFTABLE_GROUP)
	_slots.append(made)
	return made


func _step(slot: Slot, delta: float) -> void:
	var ship := instance_from_id(slot.ship_id) as CapitalShip if is_instance_id_valid(slot.ship_id) else null
	var plays: bool = slot.granted and ship != null and _in_play(ship)
	var target: float = thrust_of(ship) if plays else 0.0
	target = target if target >= GATE else 0.0
	slot.level = EngineVoices.step_level(slot.level, target, delta, ATTACK_TAU_S, RELEASE_TAU_S if plays else REVOKED_TAU_S)
	if ship != null and ship.is_inside_tree():
		if plays and target > 0.0 and not _audio.is_own(ship) and not RetroEngines.of(ship.hardpoints()).is_empty():
			slot.local = slot.local.lerp(middle_of(ship, _brakes(ship)), 1.0 - exp(-delta / ATTACK_TAU_S))
		slot.node.global_position = ship.global_transform * slot.local
	if target == 0.0 and slot.level < SILENT:
		slot.level = 0.0
		slot.node.stop()
		if not plays:
			slot.ship_id = 0
			slot.granted = false
		return
	var at: Vector3 = slot.node.global_position
	var size_m: float = ship.damageable.bounding_radius if ship != null else 0.0
	SoundReach.set_level(slot.node, SoundMix.level_db(slot.sound) + SoundReach.to_db(slot.level) + (0.0 if _audio.ranks.is_own_id(slot.ship_id)
			else crowd.level_db), _audio.ear.distance_to(at, size_m), _audio.ear.camera_distance_to(at), SoundMix.UNIT_SIZE_M[&"capital_drive"])
	slot.node.pitch_scale = lerpf(LOW_PITCH, 1.0, slot.level)
	if not slot.node.playing and slot.node.stream != null:
		slot.node.play(EngineVoices.start_offset(slot.ship_id % 1000, slot.node.stream.get_length()))


# Whether `ship` pushes harder back than ahead now.
static func _brakes(ship: CapitalShip) -> bool:
	var flight: CapitalFlight = CapitalFlight.of(ship.world)
	var row: int = flight.row_of(ship) if flight != null else -1
	var at: int = row * FlightBatch.OUT_SCALARS
	return row >= 0 and flight.out_scalars[at + FlightBatch.OutScalar.R_RETRO] + flight.out_scalars[at + FlightBatch.OutScalar.L_RETRO] \
			> flight.out_scalars[at + FlightBatch.OutScalar.R_MAIN] + flight.out_scalars[at + FlightBatch.OutScalar.L_MAIN]


# What `ship`'s drive sounds like now.
static func _sound_of(ship: CapitalShip) -> StringName:
	var pieces := WarshipRacks.of(ship) as JoinedPieces
	return HullSounds.engine(pieces.heard_as() if pieces != null else ship.type_id, "main", &"")


static func _in_play(ship: CapitalShip) -> bool:
	return ship.is_inside_tree() and ship.is_visible_in_tree() and ship.can_process() and not ship.is_tier_parked()
