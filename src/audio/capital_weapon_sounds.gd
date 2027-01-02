class_name CapitalWeaponSounds
extends RefCounted
## The capitals' beams, missiles, torpedoes and mines, heard as each hull names them (`HullSounds`, `sounds.guns`; `none` is silent):
## - a **beam** (`CapitalBeams.events`) at its emitter from its start to its end, going along with its ship. One that outlasts its
##   sound repeats the sound's middle, unless the sound is a short shot (`REPEAT_LEAST_S`), which is heard once; one that goes off early fades out, and a sound that is in its last moments rings to its end.
## - a **missile or torpedo** as it leaves its cell (`CapitalGuns.missile_launched`), a **mine** as it leaves its ship
##   (`MineLayers.dropped`), those of one salvo as one sound.
## - the **charging** of a gun that takes all its ship's power (`main_gun_charge`), from the press of the trigger to the shot; a press too short
##   for a shot fades it out. Without a pilot it begins as far in as the press would have taken.
## - a **gun**'s shot (`CapitalGuns.shot_fired`), the guns of one weapon that fire together as one sound. A ship's next shot of that weapon
##   fades the last one out, but of the player's own ship `OWN_RING` ring out side by side, so that the shots of a burst are heard whole.
##
## They play on the `AudioDirector`'s pooled voices, only within earshot (the player's own ship's always), and a ship is one voice a weapon. All together hold at most
## `VOICES`: when those are taken one that matters more (`SoundRanks.rank_of`) takes the least important one's, and the player's own ship always gets one and never loses it. No
## other sound steals a voice they hold, or a beam would be cut off by the first volley of a big fight.

const VOICES: int = 5
## Shots of a raining battery, or of guns that fire as fast as `RAPID_S`, this close together are one sound, s.
const CLUMP_S: float = 0.09
## Guns with a shorter interval than this fire too fast for a sound each once they fall out of step, s.
const RAPID_S: float = 0.3
## Shots of one ship and weapon this close together, a volley's, are one sound, s.
const VOLLEY_S: float = 0.01
## How many shots of one weapon ring at once on the player's own ship: a burst's.
const OWN_RING: int = 3
## Launches of one ship and weapon this close together are one sound, s.
const SALVO_S: float = 0.09
## A beam that goes off early fades out this fast; with less than `RING_S` of its sound left it rings to the end instead.
const FADE_S: float = 0.12
const RING_S: float = 0.7
## A beam still on at `REPEAT_AT` of its sound goes back to `REPEAT_FROM` of it.
const REPEAT_AT: float = 0.75
const REPEAT_FROM: float = 0.3
## A shorter sound is never repeated: a fraction of a second over and over is a buzz.
const REPEAT_LEAST_S: float = 1.0


## One sound that plays: its voice, whose it is, and where on the ship it sits.
class Held:
	extends RefCounted
	var voice: AudioStreamPlayer3D = null
	var stream: AudioStream = null
	var owner: int = 0
	var ship_id: int = 0
	var local: Vector3 = Vector3.ZERO
	var rides: bool = false  # a beam's: it goes along with its ship
	var on: bool = false  # its beam is on
	var own: bool = false  # the player's own ship's
	var rank: float = 0.0  # lower matters more


var _audio: AudioDirector = null
var _held: Array[Held] = []
var _charging: Dictionary[int, bool] = {}  # the ships whose main gun's charge is heard
var _rains: Dictionary[String, bool] = {}  # by weapon: its shots are heard in clumps
var _last_shot: Dictionary[int, float] = {}  # by ship and weapon: when its last shot was heard
var _ring: Dictionary[int, int] = {}  # by weapon of the player's own ship: which of its voices the next shot takes
var _last_launch: Dictionary[int, float] = {}  # by voice owner: when its last launch was heard


func _init(audio: AudioDirector) -> void:
	_audio = audio


func connect_beams(beams: CapitalBeams) -> void:
	if beams != null and not beams.events.started.is_connected(_on_beam_started):
		beams.events.started.connect(_on_beam_started)
		beams.events.ended.connect(_on_beam_ended)
		beams.main_gun_charging.connect(_on_main_gun_charging)


func connect_guns(guns: CapitalGuns) -> void:
	if guns != null and not guns.missile_launched.is_connected(_on_launched):
		guns.missile_launched.connect(_on_launched)
		guns.shot_fired.connect(_on_shot)
		guns.pulse_fired.connect(_on_pulse)
		guns.pulse_met.connect(func(at: Vector3, _color: Color, weapon: String, ship_id: int) -> void: _on_pulse(at, weapon, ship_id))


func connect_mines(layers: MineLayers) -> void:
	if layers != null and not layers.dropped.is_connected(_on_launched):
		layers.dropped.connect(_on_launched)


## Sounds held now (console, tests).
func count() -> int:
	return _held.size()


## Once a frame: lets go of the sounds that ended, and moves the beams' along with their ships. Its work is one unit a held voice.
func update() -> void:
	for id: int in _charging.keys():
		var gun: MainGun = MainGun.of(_ship(id))
		if gun == null or gun.build_up <= 0.0:
			_charging.erase(id)
			if gun == null or not gun.out:  # called off; the sound of a shot fired has come to its end
				_audio.voices.fade_out(owner_of(id, HullSounds.MAIN_GUN_SLOT), FADE_S)
	for i: int in range(_held.size() - 1, -1, -1):
		var held: Held = _held[i]
		if not _plays(held):
			_held.remove_at(i)
			continue
		if not held.rides:
			continue
		var ship: CapitalShip = _ship(held.ship_id)
		if ship != null:
			held.voice.global_position = ship.global_transform * held.local
			held.voice.reset_physics_interpolation()
		var length_s: float = held.stream.get_length()
		if held.on and length_s >= REPEAT_LEAST_S and held.voice.get_playback_position() >= REPEAT_AT * length_s:
			held.voice.play(REPEAT_FROM * length_s)


## One shot of `ship_id`'s guns; `owner`'s last one fades out (0: nobody's).
func shot(sound: StringName, at: Vector3, volume_db: float, pitch: float, ship_id: int, owner: int) -> void:
	_audio.play_shot(sound, at, volume_db, pitch, owner, ship_id)


func _on_shot(at: Vector3, weapon: String, ship_id: int) -> void:
	var sound: StringName = HullSounds.gun(_hull_of(ship_id), weapon)
	if sound == &"" or _in_a_clump(weapon, ship_id):
		return
	var owner: int = gun_owner(ship_id, weapon)
	if _audio.is_own(_ship(ship_id)):
		_ring[owner] = (_ring.get(owner, 0) + 1) % OWN_RING
		owner = gun_owner(ship_id, weapon, _ring[owner])
	shot(sound, at, GunSounds.volume_db(sound), GunSounds.jitter(), ship_id, owner)


## The voice owner of `ship_id`'s guns of `weapon`, `ring` which of its voices.
static func gun_owner(ship_id: int, weapon: String, ring: int = 0) -> int:
	return hash([ship_id, weapon, ring])


# Whether a shot falls together with one of its ship's and weapon's already heard: a volley, or a clump of a raining battery
# (`WeaponSpec.uneven_clumps`) or of rapid guns, is one sound.
func _in_a_clump(weapon: String, ship_id: int) -> bool:
	if not _rains.has(weapon):
		var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(weapon))
		_rains[weapon] = spec != null and (spec.uneven_clumps > 0 or spec.shot_interval_s < RAPID_S)
	var owner: int = gun_owner(ship_id, weapon)
	var now: float = SimClock.now()
	if absf(now - float(_last_shot.get(owner, -INF))) < (CLUMP_S if _rains[weapon] else VOLLEY_S):
		return true
	_last_shot[owner] = now
	return false


func _on_pulse(at: Vector3, weapon: String, ship_id: int) -> void:
	var kind: StationGrid.Kind = StationGrid.Kind.INTERCEPTOR
	var sound: StringName = HullSounds.interceptor(_hull_of(ship_id), weapon, StationGrid.SOUND_NAME[kind])
	if sound != &"":
		shot(sound, at, StationGrid.SOUND_DB[kind], StationGrid.SOUND_PITCH[kind] * GunSounds.jitter(), ship_id, 0)


# The catalogue type of the capital `ship_id`, &"" when it is gone or not a capital.
static func _hull_of(ship_id: int) -> StringName:
	var ship: CapitalShip = _ship(ship_id)
	return ship.type_id if ship != null else &""


## The voice owner of `ship_id`'s sounds of `weapon`, apart from its guns' (`gun_owner`).
static func owner_of(ship_id: int, weapon: String) -> int:
	return hash([ship_id, weapon])


func _on_beam_started(at: Vector3, weapon: String, ship_id: int, stays: bool) -> void:
	_start(at, weapon, ship_id, true, stays)


func _on_beam_ended(weapon: String, ship_id: int) -> void:
	var owner: int = owner_of(ship_id, weapon)
	for held: Held in _held:
		if held.owner == owner and _plays(held):
			held.on = false
			if held.stream.get_length() - held.voice.get_playback_position() > RING_S:
				_audio.voices.fade_out(owner, FADE_S)


# `ship`'s big gun starts to build up to its shot, `left_s` away. The sound leads into the shot, so it ends with it.
func _on_main_gun_charging(ship: CapitalShip, left_s: float) -> void:
	var sound: StringName = HullSounds.sound(ship.type_id, HullSounds.MAIN_GUN_SLOT, &"")
	var id: int = ship.get_instance_id()
	if not _play(sound, MainGun.of(ship).meeting_point(), HullSounds.MAIN_GUN_SLOT, id, true, false):
		return
	_charging[id] = true
	var voice: AudioStreamPlayer3D = _held[-1].voice
	voice.pitch_scale = 1.0  # as long as it is recorded
	if voice.playing and _audio.length_of(sound) > left_s + FADE_S:
		voice.seek(_audio.length_of(sound) - left_s)


func _on_launched(at: Vector3, weapon: String, ship_id: int) -> void:
	var owner: int = owner_of(ship_id, weapon)
	var now: float = SimClock.now()
	if absf(now - float(_last_launch.get(owner, -INF))) < SALVO_S:
		return
	if _start(at, weapon, ship_id, false, false):
		_last_launch[owner] = now


# Plays what `ship_id`'s hull names for `weapon` at `at`; whether it did.
func _start(at: Vector3, weapon: String, ship_id: int, rides: bool, on: bool) -> bool:
	var ship: CapitalShip = _ship(ship_id)
	return ship != null and _play(HullSounds.gun(ship.type_id, weapon), at, weapon, ship_id, rides, on)


# Plays `sound` as `ship_id`'s for `weapon` at `at`; whether it did.
func _play(sound: StringName, at: Vector3, weapon: String, ship_id: int, rides: bool, on: bool) -> bool:
	if not _audio.has_sound(sound):
		return false
	var ship: CapitalShip = _ship(ship_id)
	var held := Held.new()
	held.owner = owner_of(ship_id, weapon)
	held.own = _audio.is_own(ship)
	held.rank = _audio.ranks.rank_of(at, ship_id)
	if _audio.hears(at) and not _make_room(held):
		_audio.shots_culled += 1
		return false
	held.voice = _audio.play_shot(sound, at, GunSounds.volume_db(sound, weapon), GunSounds.jitter(), held.owner, ship_id)
	if held.voice == null:
		return false
	_audio.voices.keep(held.voice)
	held.stream = held.voice.stream
	held.ship_id = ship_id
	held.local = ship.to_local(at)
	held.rides = rides
	held.on = on
	_held.append(held)
	return true


# Whether there is a voice for `held`: the least important other sound gives way to one that matters more, never the player's own ship's.
func _make_room(held: Held) -> bool:
	var others: Array[Held] = _held.filter(func(h: Held) -> bool: return _plays(h) and h.owner != held.owner)
	_held = others.duplicate()  # its own last sound is faded by the new one
	if others.size() < VOICES:
		return true
	var least: Held = null
	for other: Held in others:
		if not other.own and (least == null or other.rank > least.rank):
			least = other
	if least == null or not held.own and least.rank <= held.rank:
		return false
	_audio.voices.fade_out(least.owner, FADE_S)
	_held.erase(least)
	return true


# Whether `held`'s voice still plays its sound (another sound may have it by now).
func _plays(held: Held) -> bool:
	return held.voice.playing and held.voice.stream == held.stream and _audio.voices.is_kept(held.voice)


static func _ship(id: int) -> CapitalShip:
	return instance_from_id(id) as CapitalShip if is_instance_id_valid(id) else null
