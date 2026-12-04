class_name StationCall
extends RefCounted
## How a hull calls at Babylon 5 (M10-T101, Q122, Q124). Pure, hull-driven:
##
## - **Cargo vessels** (the catalogue's `docking: cargo_bay` hulls, the Saturns, plus the Brakiri Bokmai) never dock: they park
##   beside the cargo bay and load or unload there, the autopilot backing them in and the cargo pods doing the work (`CargoBayHost`).
## - **Hulls that fit** the main docking bay (`DockingBayFit`) dock there.
## - **Every other oversize hull** (the Asimov) holds station in the area forward of the docking sphere (`StandoffArea`) and
##   sends shuttles of its faction to the docking bay.
##
## A ship's cargo state (loaded or empty) lives on the ship itself, for missions to read and set, and its look always shows it: a
## cargo vessel sets out loaded, as its hull is built, and one left empty shows its hull without its cargo blocks. Beside the flag
## the ship keeps which blocks are on it (Q131): an aborted visit keeps the blocks already moved, so a ship stays loaded until every
## block is off and empty until every block is on, and its look shows the blocks one by one.

enum Kind { DOCKING_BAY, CARGO_BAY, STANDOFF }
const KIND_NAMES: Array[String] = ["docking_bay", "cargo_bay", "standoff"]
## Cargo vessels the catalogue does not send to the cargo bay (the traffic's freighters are only the Saturns), Q124.
const EXTRA_CARGO_TYPES: Array[StringName] = [&"brakiri_bokmai"]
## The ship's meta keys for its cargo state and for the blocks on it.
const LOADED_META: StringName = &"cargo_loaded"
const BLOCKS_META: StringName = &"cargo_blocks"


## Whether a hull of `type` loads and unloads at the cargo bay.
static func is_cargo_vessel(type: StringName) -> bool:
	return ShipCatalog.entry_text(type, "docking") == "cargo_bay" or EXTRA_CARGO_TYPES.has(type)


## How a hull of `type` calls at the station.
static func kind_of(type: StringName) -> Kind:
	if is_cargo_vessel(type):
		return Kind.CARGO_BAY
	return Kind.DOCKING_BAY if DockingBayFit.fits(type) else Kind.STANDOFF


static func kind_name(type: StringName) -> String:
	return KIND_NAMES[kind_of(type)]


## Whether `ship` carries cargo now (`set_out` gives a new ship its hull's state).
static func is_loaded(ship: Node) -> bool:
	return ship != null and is_instance_valid(ship) and bool(ship.get_meta(LOADED_META, false))


## A new ship of `type` sets out with its hull's cargo: a cargo vessel loaded, as built; any other hull empty.
static func set_out(ship: Node, type: StringName) -> void:
	if is_cargo_vessel(type):
		set_loaded(ship, true)
	else:
		record_loaded(ship, false)


## Sets `ship`'s cargo state and its look to match: the mission hook, the console, and what a completed load or unload does.
static func set_loaded(ship: Node, loaded: bool) -> void:
	record_loaded(ship, loaded)
	if ship is Ship and is_instance_valid(ship):
		FreighterCargo.show_state(ship as Ship, loaded)


## Sets `ship`'s cargo state alone, every block on or off, for a caller whose cargo pods draw the look themselves (the traffic's
## freighters).
static func record_loaded(ship: Node, loaded: bool) -> void:
	if ship != null and is_instance_valid(ship):
		ship.set_meta(LOADED_META, loaded)
		# Every block on or off: the flag says which (a ship's hardpoints may not be read yet when it sets out).
		ship.remove_meta(BLOCKS_META)


## The names of the cargo blocks on `ship` now: those a part load or unload left, else all or none as its state says.
static func blocks_on(ship: Node) -> PackedStringArray:
	if ship == null or not is_instance_valid(ship):
		return PackedStringArray()
	if ship.has_meta(BLOCKS_META):
		return (ship.get_meta(BLOCKS_META) as PackedStringArray).duplicate()
	return FreighterCargo.cargo_names(ship) if is_loaded(ship) else PackedStringArray()


## How many cargo blocks `ship`'s hull carries when full.
static func blocks_total(ship: Node) -> int:
	return FreighterCargo.cargo_names(ship).size()


## Records the blocks on `ship` after part of a load or unload (an abort, Q131): the state turns loaded only once every block is
## on and empty only once none is; the look is the caller's.
static func record_blocks(ship: Node, on: PackedStringArray) -> void:
	if ship == null or not is_instance_valid(ship):
		return
	var all: PackedStringArray = FreighterCargo.cargo_names(ship)
	var kept := PackedStringArray()
	for block: String in all:
		if on.has(block):
			kept.append(block)
	if all.is_empty():
		return
	if kept.size() == all.size() or kept.is_empty():
		record_loaded(ship, not kept.is_empty())
	else:
		ship.set_meta(BLOCKS_META, kept)


## The blocks a visit moves now: a loaded ship unloads what is still on it, an empty one loads what is still off.
static func blocks_to_move(ship: Node) -> PackedStringArray:
	var on: PackedStringArray = blocks_on(ship)
	if is_loaded(ship):
		return on
	var off := PackedStringArray()
	for block: String in FreighterCargo.cargo_names(ship):
		if not on.has(block):
			off.append(block)
	return off


## Puts `ship`'s look to its recorded blocks.
static func show(ship: Node) -> void:
	if ship is Ship and is_instance_valid(ship):
		FreighterCargo.show_blocks(ship as Ship, blocks_on(ship))
