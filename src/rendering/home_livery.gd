class_name HomeLivery
extends RefCounted
## A craft that belongs to a station or a ship wears its home's paint (M10-T97, Q125: the crew shuttle), as a Starfury wears its
## wing's: the band its hull's livery table gives that home and its own number from a seed, so two craft of one home differ. A home
## is a station's id (`babylon5`) or a capital's hull type (`ea_asimov`); the colours are the generator's
## (`tools/procgen/styles/ea_shuttle.py`, `SHUTTLE_HOMES`). Only a hull whose table is by home (`by_home`) is repainted: a Starfury
## launched from a carrier keeps its wing's. No home, or "none", is the table's plain livery (the shuttle's green and 03).

## A scenario's word for "no home" (M8-T06).
const NO_HOME: String = "none"
## Coprime with 99, so the slots of one seed never share a number.
const SLOT_STEP: int = 37


## Whether a hull's livery table (`MeshAssets.livery_section`) is by home.
static func by_home(section: Dictionary) -> bool:
	return bool(section.get("by_home", false))


## The number a craft of `seed_text` in slot `slot` wears, 1 to 99: the same every run.
static func number_for(seed_text: String, slot: int = 0) -> int:
	return 1 + (Livery.fnv1a(seed_text) + maxi(slot, 0) * SLOT_STEP) % 99


## The livery of a craft whose home is `home`, numbered from `seed_text` and `slot`; the plain one for no home.
static func livery_for(home: String, seed_text: String, slot: int, section: Dictionary) -> Livery:
	var key: String = home.strip_edges().to_lower()
	if key.is_empty() or key == NO_HOME:
		return Livery.for_wing("", 0, section)
	return Livery.for_wing(key, number_for(seed_text, slot), section)


## Paints `combatant` from its home `home` (seeded by `seed_text` and `slot`), with its faction's marking and engine colour over it.
## A hull whose table is not by home is left as it is.
static func paint(combatant: Combatant, home: String, seed_text: String, slot: int = 0) -> void:
	if combatant == null or combatant.ship == null or combatant.ship.spec == null:
		return
	var section: Dictionary = MeshAssets.livery_section(combatant.ship.spec.asset_id)
	if not by_home(section):
		return
	combatant.ship.set_livery(livery_for(home, seed_text, slot, section).with_faction(Factions.table(), combatant.faction, section))
