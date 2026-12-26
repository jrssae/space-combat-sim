class_name BayBeamLane
extends Node
## Keeps a carrier's own beams and the traffic of its docking bay out of each other's way (the Sharlin's bay lies among its forward
## beams): while craft fly the straight lane before the mouth, or are about to, the beams whose line crosses it hold or go off
## (`beam_kernels::bay_lane`), and nobody leaves or enters until none has burned through it for a moment. Traffic goes first, so the
## beams never keep a craft waiting for longer than that. A child of the `CapitalHangar`, for a hull whose options (`carrier_launch`)
## give the lane's length, `beam_lane_m`; it lies before the hull's first bay, `beam_lane_wide_m` to each side of its middle.

const NODE_NAME: StringName = &"BeamLane"
## The lane stays shut to the beams this long after anyone last asked for it or flew in it, s.
const KEEP_S: float = 1.0
## It is safe once no beam has burned through it for this long, s.
const QUIET_S: float = 0.2

var _hangar: HangarBays = null
var _bay: String = ""
var _left_s: float = 0.0


## The lane's keeper for `hangar`, or null for a hull whose beams have nothing to do with its bays.
static func make(hangar: HangarBays) -> BayBeamLane:
	if float(hangar.options.get("beam_lane_m", 0.0)) <= 0.0:
		return null
	var made := BayBeamLane.new()
	made.name = NODE_NAME
	made._hangar = hangar
	made._bay = hangar.cradles.bays[0]
	made.set_physics_process(false)
	return made


## The lane of `ship`, `[from, to]` in its frame; empty when its beams need not know of one.
static func line_of(ship: CapitalShip, options: Dictionary) -> PackedVector3Array:
	for raw: Variant in ship.hardpoints().get("bays", []):
		var bay: Dictionary = raw
		if float(options["beam_lane_m"]) > 0.0 and bay.has("exit"):
			var mouth: Vector3 = BayBerths.middle_of_mouth(bay)
			return PackedVector3Array([mouth, mouth + BayBerths._vec(bay.get("forward"), Vector3.FORWARD).normalized() * float(options["beam_lane_m"])])
	return PackedVector3Array()


## Whether the lane is shut to the ship's beams now.
func is_shut() -> bool:
	return _left_s > 0.0


## Somebody wants to fly the lane now: the beams hold from here on. Whether it is safe yet.
func ask() -> bool:
	var beams: CapitalBeams = CapitalBeams.of(_hangar.ship.get_parent())
	if beams == null:
		return true
	beams.shut_bay_lane(_hangar.ship, true)
	set_physics_process(true)
	_left_s = KEEP_S
	return beams.bay_lane_quiet_s(_hangar.ship) >= QUIET_S


func _physics_process(delta: float) -> void:
	if _hangar.lane_in_use(_bay):
		_left_s = KEEP_S
		return
	_left_s -= delta
	if _left_s <= 0.0:
		_left_s = 0.0
		set_physics_process(false)
		var beams: CapitalBeams = CapitalBeams.of(_hangar.ship.get_parent())
		if beams != null:
			beams.shut_bay_lane(_hangar.ship, false)
