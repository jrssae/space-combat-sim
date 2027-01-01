class_name CapitalRetros
extends CapitalPlumes
## The braking engines a big ship's model has (`RetroEngines`), burning: a plume as wide and high as each mouth and the light inside it,
## drawn as the main engines' are, in the same color. One draw call a ship, and none while it does not brake.
##
## - **A retro's level** is the braking thrust the flight step gives on its side (on both, where they all push as one), at the drive's
##   power, times what it pushes against a main engine: a weaker one is shorter and dimmer than a main at full thrust.
## - It is dark when its section is lost, and while the ship coasts.

const RETROS_NAME: StringName = &"CapitalRetros"

var _retros: Array = []
var _against_a_main := PackedFloat64Array()
var _push_as_one: bool = false  # both sides of the flight step brake from the middle of them all, as with both engines on one side


## Gives `p_ship` its retros' plumes, when its hardpoints name any.
static func add_to(p_ship: CapitalShip) -> void:
	if p_ship.spec.dark_drive or not p_ship.spec.main_plumes or RetroEngines.of(p_ship.hardpoints()).is_empty():
		return
	var made := CapitalRetros.new()
	made.name = RETROS_NAME
	made.ship = p_ship
	made.instanced = true
	made.glow_color = p_ship.spec.engine_glow_color
	p_ship.add_child(made)


## The retros' plumes of `p_ship`, or null.
static func retros_of(p_ship: Node3D) -> CapitalRetros:
	return p_ship.get_node_or_null(NodePath(RETROS_NAME)) as CapitalRetros


func _ready() -> void:
	_retros = RetroEngines.of(ship.hardpoints())
	for retro: Dictionary in _retros:
		_add_engine(retro, ship.spec)
		_against_a_main.append(minf(RetroEngines.against_a_main(retro, ship.hardpoints(), ship.spec), 1.0))
		_buffer[_buffer.size() - 2] = 0.0  # no light kept as it coasts
	multimesh = _empty_multimesh(_names.size())
	material_override = PlumeMeshes.capital_material(glow_color, ship.spec.engine_heart_white)
	_upload()


## Moves every retro `delta` seconds toward the braking thrust the ship's flight step gives now.
func advance(delta: float) -> void:
	if _fitted != ship.flight_spec or _flight == null:
		_fitted = ship.flight_spec
		_flight = CapitalFlight.of(ship.world)
		_power = ship.drive.fitted_power
		var places: Dictionary = RetroEngines.places(RetroEngines.standing(ship.hardpoints(), ship.damage))
		_push_as_one = places.get("right") == places.get("left")
		_settled = false
	var row: int = _flight.row_of(ship) if _flight != null else -1
	var at: int = row * FlightBatch.OUT_SCALARS
	var right: float = clampf(_flight.out_scalars[at + FlightBatch.OutScalar.R_RETRO], 0.0, 1.0) if row >= 0 else 0.0
	var left: float = clampf(_flight.out_scalars[at + FlightBatch.OutScalar.L_RETRO], 0.0, 1.0) if row >= 0 else 0.0
	if _settled and right == _right and left == _left:
		return
	_right = right
	_left = left
	_settled = true
	for i: int in _levels.size():
		var x: float = _bases[i].origin.x
		var asked: float = 0.5 * (right + left) if _push_as_one or x == 0.0 else right if x > 0.0 else left
		var target: float = _power * asked * _against_a_main[i] if RetroEngines.stands(_retros[i], ship.damage) else 0.0
		_levels[i] = ThrusterGlowLevels.smooth(_levels[i], target, delta, smoothing_s)
		if absf(_levels[i] - target) <= SETTLE_LEVEL:
			_levels[i] = target
		else:
			_settled = false
		_apply(i)
	_nozzle_lights.shine(_levels)
	_upload()
