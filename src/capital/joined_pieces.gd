class_name JoinedPieces
extends WarshipRacks
## A ship made of several: the exiles' warship, whose lower two parts are warships of their own that ride joined to the upper one
## (`joined` cradles of its hardpoints). They leave it and come back as a carrier's warships leave their racks (`WarshipRacks`), but joined
## they are the ship: its hull, its guns, its drives. What it is without them is `PartedHull`'s, the ships they are `PieceHulls`'.
##
## - **Damage** goes with each piece both ways: its sections, its guns and its drives as they are, and the hull points it has left
##   (`PieceShares`). Parting and joining heal nothing. A piece that is destroyed or disabled stays gone until the whole ship is repaired.
## - **The captain** parts the ship once in a fight, against `parts_against` warships or one off its bow by `flank_deg`, with more than
##   `parts_above` of its hull. After the fight, and before the ship leaves, they join again.
## - **Orders**: the pieces out are a wing with a carrier wing's orders, and the recall joins them again.
## - **A jump**: only the upper one opens a point. In a fight there is no time to join, and the others follow it through as guests.
## - **The upper one lost**, the others fight on, each a ship of its own that joins nobody again.
## - A piece with no drive left, or whose own bridge is gone, cannot leave.

const LETTERS: PackedStringArray = ["B", "C", "D", "E"]
## One relieved nobody: a lost piece has no other to go in its place.
const NO_RELIEF_S: float = 1e9
## Under this share of its points a piece would be a hulk by itself, and stays.
const LEAST_SHARE: float = 0.15

## A ship leaving a fight waits this long at most for those out to come within so far of it, m, and to its own velocity, m/s.
const CLOSE_UP_S: float = 25.0
const CLOSE_M: float = 1600.0
const CLOSE_MPS: float = 40.0

## The captain's rule.
var parts_against: int = 2
var parts_above: float = 0.4
var flank_deg: float = 60.0

var parted: PartedHull = null

var _raw: Array = []
var _parts: PieceHulls = null
var _parted_once: bool = false  # in this fight
var _begun: bool = false
# As they last joined: the points of what stays and of each piece, and each section's (`_worth`).
var _points := PackedFloat64Array()
var _then: Dictionary[String, float] = {}


## A piece called home while it follows the ship through its point flies on after it.
class Flights extends RackFlights:
	var following: bool = false

	func call_home(hull: CapitalShip) -> bool:
		return not following and super.call_home(hull)


func _set_up(raw: Array) -> void:
	_raw = raw
	super._set_up(raw)
	var types: Array[StringName] = []
	for entry: Dictionary in raw:
		types.append(StringName(str(entry["craft"])))
	var options: Dictionary = HangarRules.options(_ship.type_id)
	parts_against = int(options.get("parts_against", parts_against))
	parts_above = float(options.get("parts_above", parts_above))
	flank_deg = float(options.get("flank_deg", flank_deg))
	relief_s = NO_RELIEF_S
	parted = PartedHull.new(_ship, raw)
	_parts = PieceHulls.new(_ship, types, LETTERS, _on_lost)
	_hulls = _parts
	_flights = Flights.new(_ship, cradles, Vector3.ZERO)
	_flights.launch_m = float(options["clear_m"])
	_flights.room = 0.0
	_flights.released.connect(_on_released)
	_flights.docked.connect(_on_docked)
	restock()


## They are part of the hull, whatever its hangars hold: joined, but for those that are out.
func restock() -> void:
	if parted == null:
		return
	for index: int in cradles.count():
		if cradles.states[index] == CarrierCradles.State.FREE:
			cradles.set_state(index, CarrierCradles.State.DOCKED)


func empty() -> void:
	pass


func prepare() -> void:
	if _ready_hulls:
		return
	super.prepare()
	parted.prepare()


# The ship's ledger, whole: made with the first look at it, when the ship is built.
func _begin() -> void:
	if _begun:
		return
	_begun = true
	parted.begin()
	_points.append(parted.rest_points())
	for index: int in cradles.count():
		_points.append(parted.points_of(index))
	_note_sections()


func _ready() -> void:
	super._ready()
	_begin()


# --- counts ---------------------------------------------------------------------------------------------------------------


func is_whole() -> bool:
	return aboard() == cradles.count()


## The type whose drive the ship is heard with: its own while it is whole, then its pieces', for what is left is a ship like them.
func heard_as() -> StringName:
	return _ship.type_id if is_whole() else StringName(str((_raw[0] as Dictionary)["craft"]))


## The pieces that are not part of the ship now: out or lost.
func gone() -> PackedInt32Array:
	var out := PackedInt32Array()
	for index: int in cradles.count():
		if cradles.states[index] != CarrierCradles.State.DOCKED:
			out.append(index)
	return out


## Those that fly nowhere else either.
func gone_for_good() -> PackedInt32Array:
	var out := PackedInt32Array()
	for index: int in cradles.count():
		if cradles.states[index] == CarrierCradles.State.LOST:
			out.append(index)
	return out


## Whether the piece may leave: something drives it, its own bridge stands, and it has hull left to fight on.
func can_leave(index: int) -> bool:
	if cradles.states[index] != CarrierCradles.State.DOCKED or not _stands(parted.sections[index]) or not _stands(parted.rest_sections()):
		return false
	var points: PackedFloat64Array = _settled()
	return points[index + 1] > LEAST_SHARE * parted.points_of(index) and points[0] > LEAST_SHARE * parted.rest_points()


# Whether these sections make a ship: with a drive that works, and with a bridge that stands if they have one.
func _stands(sections: PackedStringArray) -> bool:
	var damage: CapitalDamage = _ship.damage
	var bridges: int = 0
	var standing: int = 0
	for section: String in sections:
		if damage.sections[section].kind == CapitalSection.BRIDGE:
			bridges += 1
			standing += 0 if damage.sections[section].lost() else 1
	var driven: bool = Array(damage.live_engines()).any(func(engine: String) -> bool: return sections.has(damage.engine_sections[engine]))
	return driven and (bridges == 0 or standing > 0)


## The hull points left of the whole ship's, 0 to 1, wherever its pieces are.
func strength() -> float:
	var points: float = _ship.damageable.hull.hp
	for hull: CapitalShip in _flights.ships():
		points += hull.damageable.hull.hp
	return points / parted.whole_points()


## How many may leave now.
func leavers() -> int:
	var n: int = 0
	for index: int in cradles.count():
		n += 1 if can_leave(index) else 0
	return n


func describe() -> String:
	return "%s; %d joined, %d out (%s), %d coming back, %d parted, %d joined again, %d lost" % ["whole" if is_whole() else "parted", aboard(),
			out_count(), CarrierWing.WORDS[order], homeward_count(), sent, recoveries, lost]


func callsign(_index: int = 0) -> String:
	return "Lower ships"


func states() -> Array[Dictionary]:
	var now: Array[Dictionary] = super.states()
	for wing: Dictionary in now:
		wing["joined"] = true
	return now


# --- parting --------------------------------------------------------------------------------------------------------------


func launch(count: int = -1, index: int = ALL) -> int:
	if jumping and not stop.holds(_ship, jumping):
		return 0  # the point the pilot turned back from stands open still: they stay joined for it
	var able: int = leavers() - _waiting
	return super.launch(mini(count, able) if count >= 0 else able, index) if able > 0 else 0


func _launch_next() -> void:
	var index: int = -1
	for k: int in cradles.count():
		if can_leave(k):
			index = k
			break
	if index < 0 or not has_power():
		_waiting = 0
		return
	var at: Transform3D = _ship.global_transform.orthonormalized() * cradles.docked_transform(index, Vector3.ZERO)
	var hull: CapitalShip = _parts.bring_in_piece(index, at, _ship.linear_velocity)
	if hull == null:
		_waiting = 0
		return
	_settle()
	_hand_over(index, hull)
	_waiting -= 1
	_since_launch_s = 0.0
	sent += 1
	_parted_once = true
	cradles.set_state(index, CarrierCradles.State.BUSY)
	_refit()
	_flights.launch(hull, index)


# The piece's sections, guns, drives and hull points are what they were on the ship.
func _hand_over(index: int, hull: CapitalShip) -> void:
	_copy(_ship.damage, hull.damage, parted.sections[index])
	hull.damageable.hull.hp = _points[index + 1]
	hull.damage.hull_hp = _points[index + 1]
	hull._refit_drive()
	for table: Node in [CapitalBeams.of(hull.get_parent()), CapitalGuns.of(hull.get_parent())]:
		if table != null:
			(table as CapitalWeapons).refresh(hull)
	_carry_reloads(_ship, hull)


func _on_docked(hull: CapitalShip, wing: int) -> void:
	var index: int = _parts.index_of(hull)
	cradles.set_state(index, CarrierCradles.State.BUSY)  # not part of the ship yet: what hit the ship is shared out first
	_settle()
	_points[index + 1] = hull.damageable.hull.hp
	_copy(hull.damage, _ship.damage, parted.sections[index])
	_carry_reloads(hull, _ship)
	cradles.set_state(index, CarrierCradles.State.DOCKED)
	_refit()
	super._on_docked(hull, wing)


# A gun that goes over with a piece is as far through its reload there: parting and joining give no free shot.
static func _carry_reloads(from: CapitalShip, to: CapitalShip) -> void:
	var guns: CapitalGuns = CapitalGuns.of(from.get_parent())
	if guns != null:
		guns.keep_reloads(to, guns.reload_times(from))


# The sections and what they hold, away from either or not: a piece carries its damage out and back.
static func _copy(from: CapitalDamage, to: CapitalDamage, sections: PackedStringArray) -> void:
	for name: String in sections:
		var had: CapitalSection = from.any_section(name)
		var has: CapitalSection = to.any_section(name)
		has.hp = had.hp / had.max_hp * has.max_hp
		has.state = had.state
		for mount: String in had.mounts:
			to.any_mount(mount).hp = from.any_mount(mount).hp
			to.any_mount(mount).alive = from.any_mount(mount).alive
		for engine: String in had.engines:
			to.any_engine(engine).hp = from.any_engine(engine).hp
			to.any_engine(engine).alive = from.any_engine(engine).alive


# The ship is what its cradles say it is, with the points of those that are part of it.
func _refit() -> void:
	parted.fit(gone(), gone_for_good())
	var points: float = _points[0]
	for index: int in cradles.count():
		points += _points[index + 1] if cradles.states[index] == CarrierCradles.State.DOCKED else 0.0
	_ship.damageable.hull.hp = points
	_ship.damage.hull_hp = points
	_note_sections()


func _note_sections() -> void:
	for own: PackedStringArray in [parted.rest_sections()] + parted.sections:
		for name: String in own:
			_then[name] = _worth(name)


# What section `name` and the guns and drives on it have left, in points of the hull: a subsystem's count for half there.
func _worth(name: String) -> float:
	var section: CapitalSection = _ship.damage.any_section(name)
	var share: float = CapitalData.section_rule("subsystem_hull_share")
	var out: float = section.hp * (share if section.is_subsystem() else 1.0)
	for mount: String in section.mounts:
		out += share * _ship.damage.any_mount(mount).hp
	for engine: String in section.engines:
		out += share * _ship.damage.any_engine(engine).hp
	return out


# What each has left of the ship's hull points now, 0 for one that is not part of it.
func _settled() -> PackedFloat64Array:
	var had := PackedFloat64Array()
	var most := PackedFloat64Array()
	var weights := PackedFloat64Array()
	var total: float = 0.0
	for k: int in _points.size():
		var here: bool = k == 0 or cradles.states[k - 1] == CarrierCradles.State.DOCKED
		had.append(_points[k] if here else 0.0)
		most.append(0.0 if not here else parted.rest_points() if k == 0 else parted.points_of(k - 1))
		total += had[k]
	var change: float = _ship.damageable.hull.hp - total
	for k: int in _points.size():
		var took: float = 0.0
		for name: String in parted.rest_sections() if k == 0 else parted.sections[k - 1]:
			took += maxf((_worth(name) - _then[name]) * signf(change), 0.0)
		weights.append(took)
	return PieceShares.settled(had, most, weights, change)


func _settle() -> void:
	var now: PackedFloat64Array = _settled()
	for k: int in _points.size():
		if k == 0 or cradles.states[k - 1] == CarrierCradles.State.DOCKED:
			_points[k] = now[k]
	_note_sections()


# --- the fight ------------------------------------------------------------------------------------------------------------


func _decide(passed_s: float) -> void:
	if threat == Vector2i.ZERO and _calm_for_s >= calm_s:
		_parted_once = false
	if out_count() + _waiting == 0:
		_fought = _parted_once or not wants_to_part()
	super._decide(passed_s)
	if jumping and threat != Vector2i.ZERO and out_count() > 0 and not _following() and _may_follow():
		follow_out()


## Whether the captain has them part: against several warships, or against one that has come round to where the bow guns do not bear,
## and while there is hull enough for it.
func wants_to_part() -> bool:
	if _ship.damageable.hull.fraction() <= parts_above or not is_whole():
		return false
	var reach: float = CapitalData.table("capital_brain").get("launch_m", 15000.0)
	var against: int = 0
	var into: Transform3D = _ship.global_transform.affine_inverse()
	for other: Node3D in _hostiles():
		var at: Vector3 = into * other.global_position
		if at.length() > reach:
			continue
		against += 1
		if at.angle_to(Vector3.FORWARD) > deg_to_rad(flank_deg):
			return true
	return against >= parts_against


# The hostile warships and stations that can fight, as the ship sees them.
func _hostiles() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for node: Node in get_tree().get_nodes_in_group(CapitalShip.GROUP) + get_tree().get_nodes_in_group(Station.GROUP):
		var marker := node.get_node_or_null(^"Targetable") as Targetable
		var ship := node as CapitalShip
		if marker == null or node == _ship or not Factions.is_hostile(_ship.faction, marker.faction_seen_by(_ship.faction)) \
				or ship != null and (ship.is_hulk() or not FleetGroup.is_in_play(ship) or not CapitalOrderSet.is_armed(ship.hardpoints())):
			continue
		out.append(node as Node3D)
	return out


# --- losses ---------------------------------------------------------------------------------------------------------------


func _on_lost(hull: CapitalShip) -> void:
	var index: int = _parts.index_of(hull)
	if index < 0 or _flights.stage_of(hull) < 0:
		return
	super._on_lost(hull)
	_settle()
	cradles.lose(index)
	_points[index + 1] = 0.0
	_refit()


## The whole ship is repaired: the lost pieces are there again, joined, and those out are repaired with it.
func _on_restored() -> void:
	if not _begun:
		return
	super._on_restored()
	restock()
	lost = 0
	_points[0] = parted.rest_points()
	for index: int in cradles.count():
		_points[index + 1] = parted.points_of(index)
	for hull: CapitalShip in _flights.ships():
		hull.damageable.restore()
	_refit()


func _on_section_changed(_section: String, _state_now: int) -> void:
	_waiting = mini(_waiting, leavers())


# --- a jump ---------------------------------------------------------------------------------------------------------------


## Called home, they join if there is time for it. With hostiles near the ship waits only until they are close to it, or `CLOSE_UP_S`; then,
## as when they took too long in peace, they follow it through its point.
func ready_to_jump() -> bool:
	if out_count() == 0 or _following():
		return true
	if super.ready_to_jump() or threat != Vector2i.ZERO and _may_follow():
		follow_out()
	return _following()


func _may_follow() -> bool:
	return _waited_s >= CLOSE_UP_S or _flights.ships().all(func(hull: CapitalShip) -> bool:
		return hull.global_position.distance_to(_ship.global_position) <= CLOSE_M \
				and (hull.linear_velocity - _ship.linear_velocity).length() <= CLOSE_MPS)


func _following() -> bool:
	return (_flights as Flights).following


func has_racks() -> bool:
	return not _following() and super.has_racks()  # nobody waits for those that follow


## Those out go through the ship's point after it, guests of its jump.
func follow_out() -> void:
	if _following():
		return
	(_flights as Flights).following = true
	var guests: Array[CapitalShip] = []
	for hull: CapitalShip in _flights.ships():
		_flights.turn_back(hull)
		if _flights.stage_of(hull) == RackFlights.Stage.OUT:
			_charge(hull, false)
			guests.append(hull)
	var brains: CapitalBrains = CapitalBrains.of(WorldFrame.of(_ship))
	if brains != null:
		brains.calls.bring(_ship, guests)


## The ship stays after all, or is out on the other side with them. Out, a piece screens the ship when it is to defend it.
func _command(hull: CapitalShip) -> void:
	if not jumping and _following():
		(_flights as Flights).following = false
		for other: CapitalShip in _flights.ships():
			JumpCalls.tell(other, false)
	if _following():
		return
	if order == Order.RECALL or jumping:
		_flights.call_home(hull)
		return
	if order == Order.FORM_UP:
		_flights.form_up(hull)
		return
	_flights.turn_back(hull)
	if _flights.stage_of(hull) != RackFlights.Stage.OUT:
		return
	var marker: Targetable = wings.list[0].target()
	_charge(hull, order == Order.DEFEND or (order == Order.ATTACK and marker == null))
	hull.surfaces.core.capital_set_orders(hull.get_instance_id(), marker.get_parent().get_instance_id() if marker != null else 0, 0, marker != null, false)


## Its pieces screen it or fight as they were told, whoever is near.
func _on_calm_changed() -> void:
	pass


func _call_idle() -> void:
	pass


## They join again before the jump if there is time.
func come_along() -> void:
	if order != Order.RECALL:
		recall()


func along() -> Vector2i:
	return Vector2i(0, awaited(_ship))


## Joined again at once: the ship is taken out of the scene.
func take_in_all() -> void:
	for hull: CapitalShip in _flights.ships():
		take_in(hull)
