class_name CapitalJets
extends CapitalPlumes
## The small maneuvering jets of a big ship whose drive makes no plume of its own (a gravity drive): a short plume at each of its
## hardpoints' `jets[]` (`position`, `thrust`, `exhaust`, `radius_m`, `throat`) while the ship turns the way that jet pushes it. They show
## the turn and add no thrust: the flight step's torque is the ship's as before. Drawn as the engines' plumes are, one draw call a ship
## and none while no jet burns.
##
## - **A jet's level** is the torque the flight step asks for now, on the axes that jet can turn the ship about, each against the jet
##   with the longest arm on it. So the jets of one side burn for a yaw and the low ones for a pitch, never all at once.
## - **A jet is out** when its section is lost, the ship is disabled, or the drive has no power. Coasting, they are dark.

const JETS_NAME: StringName = &"CapitalJets"
## A jet's tail against an engine's of the same nozzle.
const LENGTH_SHARE: float = 0.7
## A turn asked for under this share of the ship's full torque lights no jet: the helm's small corrections.
const LEAST_TURN: float = 0.06

var _turns := PackedVector3Array()  # per jet: what a full burn does on each axis, -1 to 1
var _sections := PackedStringArray()
var _asked := Vector3.ZERO


## Gives `p_ship` its jets, when its hardpoints have any.
static func add_to(p_ship: CapitalShip) -> void:
	var jets: Variant = p_ship.hardpoints().get("jets")
	if p_ship.spec.dark_drive or not (jets is Array) or (jets as Array).is_empty():
		return
	var made := CapitalJets.new()
	made.name = JETS_NAME
	made.ship = p_ship
	made.instanced = true
	made.glow_color = p_ship.spec.engine_glow_color
	p_ship.add_child(made)


## The jets of `p_ship`, or null.
static func jets_of(p_ship: Node3D) -> CapitalJets:
	return p_ship.get_node_or_null(NodePath(JETS_NAME)) as CapitalJets


## What a full burn of each of `jets` does about the ship's axes at `center` (its center of mass): the share of the longest arm any
## of them has on that axis, with the turn's sign. Pure.
static func turns_of(jets: Array, center: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var most := Vector3.ZERO
	for jet: Dictionary in jets:
		var arm: Vector3 = (_vec3(jet["position"]) - center).cross(_vec3(jet["thrust"]).normalized())
		most = most.max(arm.abs())
		out.append(arm)
	for i: int in out.size():
		for axis: int in 3:
			out[i][axis] = out[i][axis] / most[axis] if most[axis] > 0.001 else 0.0
	return out


## The level of a jet that turns the ship by `turn` (one of `turns_of`) while `asked` of the ship's torque is wanted, -1 to 1 an axis. Pure.
static func level_for(turn: Vector3, asked: Vector3) -> float:
	var sum: float = 0.0
	for axis: int in 3:
		if absf(asked[axis]) >= LEAST_TURN:
			sum += turn[axis] * asked[axis]
	return clampf(sum, 0.0, 1.0)


func _ready() -> void:
	var jets: Array = ship.hardpoints()["jets"]
	for jet: Dictionary in jets:
		_add_engine(jet, ship.spec)
		_sections.append(str(jet.get("section", "")))
		# An engine's instance, its tail shorter and no light kept while it is out.
		var at: int = (_names.size() - 1) * STRIDE
		for column: int in [1, 5, 9]:
			_buffer[at + column] *= LENGTH_SHARE
		_buffer[at + 13] /= LENGTH_SHARE
		_buffer[at + 14] = 0.0
	_turns = turns_of(jets, ship.layout.center_of_mass)
	ship.section_changed.connect(func(_section: String, _state: int) -> void: _settled = false)  # one of them may be out now
	multimesh = _empty_multimesh(_names.size())
	material_override = PlumeMeshes.capital_material(glow_color)
	_upload()


## Moves every jet `delta` seconds toward the turn the ship's flight step makes now.
func advance(delta: float) -> void:
	if _flight == null:
		_flight = CapitalFlight.of(ship.world)
	var row: int = _flight.row_of(ship) if _flight != null else -1
	var asked: Vector3 = _flight.out_vectors[row * FlightBatch.OUT_VECTORS + FlightBatch.Out.RCS_TORQUE_LEVEL] if row >= 0 else Vector3.ZERO
	if _settled and asked == _asked and _fitted == ship.flight_spec:
		return
	_asked = asked
	_fitted = ship.flight_spec
	_settled = true
	var power: float = ship.drive.fitted_power
	for i: int in _levels.size():
		var target: float = power * level_for(_turns[i], asked) if ship.damage.section_stands(_sections[i]) else 0.0
		_levels[i] = ThrusterGlowLevels.smooth(_levels[i], target, delta, smoothing_s)
		if absf(_levels[i] - target) <= SETTLE_LEVEL:
			_levels[i] = target
		else:
			_settled = false
		_apply(i)
	_upload()


static func _vec3(raw: Array) -> Vector3:
	return Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
