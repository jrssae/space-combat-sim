class_name RaidWaves
extends RefCounted
## Whom a raid goes for and how strong it is (`EncounterDirector`). The pools file's `raid_size` gives the raiders (least and most) by
## the hull the player flies: a capital's own row (`ea_omega`), else the `capital` row; for any other hull a raid is as the plan drew it.
## The row of a hull raiders fear (`RaidFear`) is for a raid on Babylon 5 alone: no raid goes at him, and a lone ship meets the usual one.
##
## A player who changes, while a raid is on, to a hull that larger raids come for meets one of that size after all: the rest come
## once, as part of the same raid. The raid's carrier launches them from its free racks if it is still there with enough of them; else
## they come out of the jumpgate when it is near, or of a jump point.

const CAPITAL: StringName = &"capital"
## Ways the rest of a raid comes.
const BY_CARRIER: StringName = &"carrier"
const BY_GATE: StringName = &"gate"
const BY_POINT: StringName = &"point"

## Raiders by hull: {capital type or `CAPITAL`: Vector2i(least, most)}.
var sizes: Dictionary = {}

var placer: EncounterPlacer = null

var _director: EncounterDirector = null


func _init(director: EncounterDirector) -> void:
	_director = director


## The `raid_size` table of a pools file; a bad row is left out with a warning.
static func parse(raw: Variant, path: String) -> Dictionary:
	var out: Dictionary = {}
	if not raw is Dictionary:
		return out
	for key: Variant in raw:
		var row: Variant = raw[key]
		var hull := StringName(str(key))
		if (hull == CAPITAL or ShipCatalog.is_capital(hull)) and row is Array and (row as Array).size() == 2 \
				and int(row[0]) > 0 and int(row[1]) >= int(row[0]):
			out[hull] = Vector2i(int(row[0]), int(row[1]))
		else:
			push_warning("EncounterDirector: %s: raid_size.%s must be [least, most] of a capital's type or of capital" % [path, key])
	return out


## The least and most raiders that come by the hull the player flies now, for `station` or, with null, for a ship; ZERO when it has no size.
func span(station: Station) -> Vector2i:
	var seat := _director.services.ship as FlownCapital
	if seat == null or (station == null and _director.fear.flown() != null):
		return Vector2i.ZERO
	return sizes.get(seat.capital.type_id, sizes.get(CAPITAL, Vector2i.ZERO))


# The raiders raid `e` is to have by size `row`, never fewer than it was drawn with.
func _wanted(e: EncounterEvent, row: Vector2i) -> int:
	return maxi(e.count(), _director.plan.raid_count(e.index, row.x, row.y))


## Gives `e`, about to start, its size: by the player's hull, as far as raiders are free. One drawn for a `station` too far off goes for a
## ship, with a ship raid's number.
func fit(e: EncounterEvent, station: Station) -> void:
	if e.at_station and station == null:
		e.trim(mini(e.count(), _director.plan.raid_count(e.index)))
	var row: Vector2i = span(station)
	e.sized_for = row.x
	e.met_feared = _director.fear.flown() != null
	if row == Vector2i.ZERO:
		return
	var n: int = mini(_wanted(e, row), _director.services.ships.free_count(ShipPool.DEFAULT_TYPE))
	if n > e.count():
		_director.plan.fill_raid(e, n)


## The station raid `e` goes for, or null when it was not drawn for it or the player is too far from it to see.
func station_of(e: EncounterEvent) -> Station:
	var services: GameServices = _director.services
	if e.kind != &"raid" or not e.at_station or services.traffic == null:
		return null
	var s: Station = services.traffic.station()
	if s == null or s.global_position.distance_to(services.ship.global_position) > EncounterDirector.STATION_RAID_REACH_M:
		return null
	return s


## Brings the rest of raid `e`, which is on, when the player has changed to a hull that larger raids come for. Returns how they come, &"" for
## none (the hull has no larger size, the raid is big enough already, or no raider is free now).
func reinforce(e: EncounterEvent, station: Station, target: Combatant) -> StringName:
	var row: Vector2i = span(station)
	if e.kind != &"raid" or row.x <= e.sized_for:
		return &""
	var ships: ShipPool = _director.services.ships
	var more: int = mini(_wanted(e, row) - e.total(), mini(_director.cap() - _director.ships.in_play(), ships.free_count(ShipPool.DEFAULT_TYPE)))
	if more <= 0:
		return &""
	var wave: EncounterEvent = _director.plan.wave_of(e, more)
	e.sized_for = row.x
	e.waves_later += 1
	if _can_launch(e.carrier_run, mini(more, row.x - e.total())):
		e.sent_later += _launch(e.carrier_run, wave, station, target)
		return BY_CARRIER
	e.sent_later += more
	var types: Array[StringName] = []
	types.resize(more)
	types.fill(ShipPool.DEFAULT_TYPE)
	_director.send(wave, types, station, target)
	return BY_GATE if wave.by_gate else BY_POINT


# Whether the raid's carrier is still there, with free racks for `least` more and no thought of leaving.
func _can_launch(run: CarrierRun, least: int) -> bool:
	return run != null and CarrierJumps.attach(_director.services.world).runs().has(run) and is_instance_valid(run.carrier) \
			and not run.raid_ended and run.recalled_at_s < 0.0 \
			and run.state in [CarrierRun.State.ARRIVING, CarrierRun.State.HOLDING, CarrierRun.State.STANDOFF] \
			and run.carrier.pads != null and run.carrier.pads.has_power() and run.carrier.pads.free_count() >= maxi(least, 1)


# The wave's raiders take the carrier's free racks and are launched from them. Returns how many.
func _launch(run: CarrierRun, wave: EncounterEvent, station: Station, target: Combatant) -> int:
	var jumps: CarrierJumps = CarrierJumps.attach(_director.services.world)
	var carrier: CapitalBody = run.carrier
	var aboard: int = 0
	for k: int in mini(wave.count(), carrier.pads.free_count()):
		var c: Combatant = placer.place_at(wave, k, carrier, target_name(station, target))
		if c == null:
			break
		aboard += 1
		if run.state == CarrierRun.State.ARRIVING:
			jumps.bring_through(run, c.ship, carrier.linear_velocity)
		else:
			jumps.maneuvers.take_aboard(run, c.ship)
	if run.state == CarrierRun.State.STANDOFF:  # before that its first launch takes them all
		jumps.maneuvers.fighters_launched += carrier.pads.launch_all()
	return aboard


## What a raider sent at `station`, at civilian `target` or, with neither, at the player is told to go for.
func target_name(station: Station, target: Combatant) -> String:
	if station != null:
		return Station.DISPLAY_NAME
	return target.display_name if target != null else _director.services.combatant.display_name
