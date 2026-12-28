class_name CapitalLights
extends RefCounted
## A capital's outside lights: the switch (`on`, a pilot's to turn: lights off is how a ship hides), and their dying when the ship is
## disabled. Everything that glows on the hull, its turning sections, guns, doors, marks, and far meshes follows both (`LightsOut`), and
## the lights at its masts and its open bays' halls. Engines, weapons, and flashes are not lights of this kind.
##
## - A bay in use keeps its hall lit: one with a door is lit behind it anyway, and an open one (the Omega's) is lit while a craft
##   goes through its mouth (`set_bay_in_use`).
## - A disabled ship's lights stay out whatever the switch says; whole again, it shows what the switch says by then.
## - Craft it has out or on its cradles go dark and light up with it.
## All of it happens when something changes, never per frame.

## Whether the outside lights are switched on.
var on: bool = true:
	set = set_on
## The dimming glow of a disabled ship, or one short of power (`MainGun`), on materials of its own; null for a whole one.
var hulk: CapitalHulkLights = null

var _ship: CapitalShip = null
var _level: float = 1.0  # the power for its lamps, 0 to 1
var _in_use: Dictionary = {}  # the open bays (no door) a craft is passing


static func make(ship: CapitalShip) -> CapitalLights:
	var out := CapitalLights.new()
	out._ship = ship
	return out


func set_on(p_on: bool) -> void:
	if p_on == on:
		return
	on = p_on
	_dress()
	for craft: Ship in _craft():
		craft.running_lights = on
	TierDirector.relight(_ship)


## The share of their strength the hull's lights burn at now, 0 to 1.
func level() -> float:
	return (power() if _ship.hulk_stages.is_live() else _ship.hulk_stages.lights_level()) if on else 0.0


## The power for them, 0 to 1: less than all of it while the ship is short of power, whatever the switch says.
func power() -> float:
	return _level


## The ship is disabled or short of power: its glow gets materials of its own, to die on (`fade`).
func start_dying() -> void:
	if hulk == null:
		hulk = CapitalHulkLights.collect(_roots())


## A disabled ship's lights at `share` of their strength.
func fade(share: float) -> void:
	if hulk != null:
		hulk.apply(share)
	_level = share
	_shine()


## Whole again: its lights as the switch has them.
func come_back() -> void:
	if hulk != null:
		hulk.release()
		hulk = null
	_level = 1.0
	_dress()


## A craft is on its way through open bay `bay` (one with no door), or no more.
func set_bay_in_use(bay: String, used: bool) -> void:
	if used == _in_use.has(bay) or _ship.bay_doors.has(bay):
		return
	if used:
		_in_use[bay] = true
	else:
		_in_use.erase(bay)
	if not on:
		_dress()


## Whether its open bays' halls are lit, as far as the switch goes.
func halls_lit() -> bool:
	return on or not _in_use.is_empty()


# Every glowing surface as the switch has it. A disabled ship's are its own copies until it is whole again.
func _dress() -> void:
	_shine()
	if _ship.pads != null:
		LightsOut.dress_all(_ship.pads, on)  # the fighters on its cradles
	if hulk != null:
		return
	var apart: Array[Node] = []
	for piece: RenderPiece in _pieces():
		piece.lights_out = not on
		apart.append_array(piece.interior_nodes())
		var fittings := piece.get_node_or_null(^"Fittings") as HangarFittings
		if fittings != null:
			apart.append_array(fittings.inner_nodes())
	for root: Node in _roots():
		LightsOut.dress_all(root, on, apart)
	for hall: Node in apart:  # behind a door nobody sees in, and an open door means a bay in use
		LightsOut.dress_all(hall, halls_lit() or not _ship.bay_doors.is_empty())


# The lamps that are no surface: the masts' and the halls'.
func _shine() -> void:
	for tips: CapitalTipLights in _tips():
		tips.set_dark(not on)
		tips.set_level(_level)
	if _ship.bay_lamps != null:
		_ship.bay_lamps.set_level(_level, halls_lit())
	for door: Variant in _ship.bay_doors.values():
		(door as BayDoorNode).set_power(_level)


# The lights at the tips on its hull and on its turning pieces.
func _tips() -> Array[CapitalTipLights]:
	var out: Array[CapitalTipLights] = [_ship.tip_lights]
	for rotor: CapitalRotor in _ship.rotors:
		out.append(rotor.tip_lights)
	return out.filter(func(tips: CapitalTipLights) -> bool: return tips != null)


func _roots() -> Array[Node]:
	var out: Array[Node] = [_ship.hull_piece]
	for rotor: CapitalRotor in _ship.rotors:
		out.append(rotor.visual_pivot)
	return out.filter(func(root: Node) -> bool: return root != null)


func _pieces() -> Array[RenderPiece]:
	var out: Array[RenderPiece] = []
	for root: Node in _roots():
		if root is RenderPiece:
			out.append(root as RenderPiece)
		for child: Node in root.get_children():
			if child is RenderPiece:
				out.append(child as RenderPiece)
	return out


# Its own craft in play: those its hangar has out, and its cradles' fighters.
func _craft() -> Array[Ship]:
	var out: Array[Ship] = []
	for entry: Dictionary in _ship.hangar.craft_out() if _ship.hangar != null else ([] as Array[Dictionary]):
		if is_instance_valid(entry["ship"]):
			out.append(entry["ship"] as Ship)
	var complement: CarrierComplement = CarrierComplement.of(_ship)
	if complement != null:
		out.append_array(complement.craft())
	return out
