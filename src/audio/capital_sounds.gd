class_name CapitalSounds
extends RefCounted
## The capital ships' sounds but for their bolts: their weapons (`CapitalWeaponSounds`), their drives (`CapitalDrives`) and their
## events, each the hull's own choice (`HullSounds`; a slot at `none` is silent) and heard where it happens:
## - `launch`: a fighter or shuttle flies free of its bay or cradle (`CarrierDock.launched`, `WarshipRacks.launched`), at the craft, in the bay's mouth.
##   One that comes home (`docked`) is heard set down on the ship: the hull's `bay_doors`, a little lower.
## - `bay_doors`: a roll-up door starts to open or to shut (`BayDoorNode.moving`), at the door.
## - `breakup`: a section of a wreck blows (`CapitalWrecks.blast_set_off`), at the blast. The first section's blast is the
##   death's, so a hull that names a `death` sound plays that one there and this from the second section on.
## - `mass_driver`: the lamps' run (`charge`), the rock leaving (`shot`), the next one coming in (`load`) (`MassDrivers`), at the cradle.
##
## They play on the `AudioDirector`'s pooled voices as guns do: none is taken beyond earshot, the player's own ship's always, and a hangar's next launch or a
## door's next move fades its last out (`ShotTails`). A section's blast rings to its end. The events only answer signals, bound to
## the ship's id, so a ship that is gone is no error; a frame (`update`) touches the weapons' and drives' own voices alone.

## How much lower than a door's a craft set down on its ship sounds, and how close together several are one sound, s.
const HOME_PITCH: float = 0.8
const HOME_GAP_S: float = 0.5

var weapons: CapitalWeaponSounds = null
var drives: CapitalDrives = null

var _audio: AudioDirector = null
var _home_at: Dictionary[int, float] = {}  # by dock: when one that came home was last heard


func _init(audio: AudioDirector) -> void:
	_audio = audio
	weapons = CapitalWeaponSounds.new(audio)
	drives = CapitalDrives.new(audio)


func update(delta: float) -> void:
	weapons.update()
	drives.update(delta)


## Hears every capital `destruction` watches, those in play already too, and its World's wrecks.
func connect_to(destruction: DestructionDirector) -> void:
	if not destruction.capital_watched.is_connected(watch):
		destruction.capital_watched.connect(watch)
	if _audio.is_inside_tree():
		for node: Node in _audio.get_tree().get_nodes_in_group(CapitalShip.GROUP):
			watch(node as CapitalBody)
	var wrecks: CapitalWrecks = CapitalWrecks.of(destruction.world)
	if wrecks != null and not wrecks.blast_set_off.is_connected(_on_section_blast):
		wrecks.blast_set_off.connect(_on_section_blast)


## Hears `capital`'s drive, beams, mines, launches and bay doors from now on. Twice is harmless.
func watch(capital: CapitalBody) -> void:
	var ship := capital as CapitalShip
	if ship == null:
		return
	drives.watch(ship)
	weapons.connect_beams(CapitalBeams.of(ship.world))
	weapons.connect_mines(MineLayers.of(ship.world))
	var id: int = ship.get_instance_id()
	for dock: CarrierDock in [ship.hangar, ship.pads]:
		if dock != null and not dock.launched.is_connected(_on_launched):
			dock.launched.connect(_on_launched.bind(id, dock.get_instance_id()))
			dock.docked.connect(_on_home.bind(id, dock.get_instance_id()))
	var racks: WarshipRacks = WarshipRacks.of(ship)
	if racks != null and not racks.launched.is_connected(_on_launched):
		racks.launched.connect(_on_launched.bind(id, racks.get_instance_id()))
		racks.docked.connect(_on_home.bind(id, racks.get_instance_id()))
	var drivers: MassDrivers = MassDrivers.of(ship.world)
	if drivers != null and drivers.chase_began.get_connections().is_empty():
		drivers.chase_began.connect(_on_driver.bind("charge"))
		drivers.load_began.connect(_on_driver.bind("load"))
		drivers.fired.connect(func(thrower: CapitalShip, _rock: MassDriverRock) -> void: _on_driver(thrower, "shot"))
	for door: BayDoorNode in ship.bay_doors.values():
		if not door.moving.is_connected(_on_door_moving):
			door.moving.connect(_on_door_moving.bind(id, door.get_instance_id()))


func _on_launched(craft: Node3D, ship_id: int, dock_id: int) -> void:
	var sound: StringName = _sound_of(ship_id, "launch")
	if sound != &"":
		_audio.play_shot(sound, craft.global_position, 0.0, GunSounds.jitter(), dock_id, ship_id)


# A craft is aboard again. It is put away by now, so it is heard on the ship itself.
func _on_home(_craft: Node3D, ship_id: int, dock_id: int) -> void:
	var sound: StringName = _sound_of(ship_id, "bay_doors")
	if sound == &"" or absf(SimClock.now() - float(_home_at.get(dock_id, -INF))) < HOME_GAP_S:
		return
	_home_at[dock_id] = SimClock.now()
	var ship := instance_from_id(ship_id) as CapitalShip
	_audio.play_shot(sound, ship.global_position, 0.0, HOME_PITCH, hash([dock_id, "home"]), ship_id)


func _on_driver(ship: CapitalShip, part: String) -> void:
	var sound: StringName = HullSounds.driver(ship.type_id, part)
	if sound != &"":
		weapons.shot(sound, ship.global_transform * MassDrivers.of(ship.world).driver_of(ship).cradle, 0.0, 1.0, ship.get_instance_id(),
				ship.get_instance_id())


func _on_door_moving(_opening: bool, at: Vector3, ship_id: int, door_id: int) -> void:
	var sound: StringName = _sound_of(ship_id, "bay_doors")
	if sound != &"":
		_audio.play_shot(sound, at, 0.0, 1.0, door_id, ship_id)


func _on_section_blast(at: Vector3, _spec: BlastSpec, breakup: CapitalBreakup) -> void:
	var sound: StringName = HullSounds.sound(breakup.type_id, "breakup", &"")
	if sound == &"" or (breakup.blasts == 1 and HullSounds.sound(breakup.type_id, "death", &"") != &""):
		return
	_audio.play_shot(sound, at, 0.0, GunSounds.jitter())


# What the capital `ship_id` plays for `slot`, &"" for nothing or when it is gone.
static func _sound_of(ship_id: int, slot: String) -> StringName:
	var ship := instance_from_id(ship_id) as CapitalShip if is_instance_id_valid(ship_id) else null
	return HullSounds.sound(ship.type_id, slot, &"") if ship != null else &""
