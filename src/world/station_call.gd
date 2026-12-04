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
## cargo vessel sets out loaded, as its hull is built, and one left empty shows its hull without its cargo blocks.

enum Kind { DOCKING_BAY, CARGO_BAY, STANDOFF }
const KIND_NAMES: Array[String] = ["docking_bay", "cargo_bay", "standoff"]
## Cargo vessels the catalogue does not send to the cargo bay (the traffic's freighters are only the Saturns), Q124.
const EXTRA_CARGO_TYPES: Array[StringName] = [&"brakiri_bokmai"]
## The ship's meta key for its cargo state.
const LOADED_META: StringName = &"cargo_loaded"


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


## Sets `ship`'s cargo state alone, for a caller whose cargo pods draw the look themselves (the traffic's freighters).
static func record_loaded(ship: Node, loaded: bool) -> void:
	if ship != null and is_instance_valid(ship):
		ship.set_meta(LOADED_META, loaded)
