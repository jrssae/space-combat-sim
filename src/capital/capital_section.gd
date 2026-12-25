class_name CapitalSection
extends RefCounted
## One damage section of a capital ship (M10-T08, D12.5): its share of the hull's points, its state and the subsystems it holds
## (weapon mounts, bays, engines), which are lost with it. `CapitalDamage` moves it from state to state; its points and
## state are a copy of the damage store's (M10-T75, Q94), and writing them writes the store. The bridge and the
## reactor are subsystems in their own right (M10-T65, Q72): a hit on them takes their points in full and half as much off the
## hull. Pure.

enum State {
	INTACT,  ## never hit
	DAMAGED,  ## hit, points left
	DISABLED,  ## at 0: what it holds is lost
	DESTROYED,  ## blown up (a magazine, fuel or reactor section at 0)
}

const REACTOR: String = "reactor"
const MAGAZINE: String = "magazine"
const FUEL: String = "fuel"
const BRIDGE: String = "bridge"
const ENGINE: String = "engine"
const HANGAR: String = "hangar"
## The kinds that blow up when lost.
const EXPLOSIVE_KINDS: Array[String] = [REACTOR, MAGAZINE, FUEL]
## The kinds that are a subsystem themselves, not hull (Q72).
const SUBSYSTEM_KINDS: Array[String] = [BRIDGE, REACTOR]

## A section that healed counts as healing for this long, s: over the next step of it (`CapitalRecovery.STEP_S`).
const HEALING_SHOWN_S: float = 0.75

var name: String = ""
var kind: String = ""
## The body it sits on (`hull`, or a rotating piece).
var piece: String = CapitalSections.HULL
var max_hp: float = 1.0
var hp: float = 1.0:
	set(value):
		hp = value
		if ledger >= 0 and not DamageStore.quiet:
			DamageStore.store.capital_set(ledger, DamageStore.SEC_HP, 0, slot, value)
var state: State = State.INTACT:
	set(value):
		state = value
		if ledger >= 0 and not DamageStore.quiet:
			DamageStore.store.capital_set(ledger, DamageStore.SEC_STATE, 0, slot, float(value))
## The sim time until which it counts as healing (0: it is not).
var healing_until: float = 0.0
## The hardpoints it holds, by list (names).
var mounts := PackedStringArray()
var bays := PackedStringArray()
var engines := PackedStringArray()
## Its box in the body frame with the rotating pieces at rest (the manifest's `aabb_min`, `aabb_max`).
var box := AABB()
## Its ledger's handle in the damage store and its place there (M10-T75, Q94): -1 until `CapitalDamage` registers it.
var ledger: int = -1
var slot: int = -1


## Whether what it holds is gone (disabled or destroyed).
func lost() -> bool:
	return state == State.DISABLED or state == State.DESTROYED


func explosive() -> bool:
	return EXPLOSIVE_KINDS.has(kind)


## Whether a hit here is a hit on a subsystem (the bridge, the reactor) rather than on the hull.
func is_subsystem() -> bool:
	return SUBSYSTEM_KINDS.has(kind)


## Points left, 0 to 1.
func fraction() -> float:
	return clampf(hp / max_hp, 0.0, 1.0) if max_hp > 0.0 else 0.0


## How far `p` (body frame at rest) is from its box, 0 inside.
func distance_to(p: Vector3) -> float:
	var nearest: Vector3 = p.clamp(box.position, box.end)
	return p.distance_to(nearest)


## Whole again (a heal, a pool re-use).
func restore() -> void:
	hp = max_hp
	state = State.INTACT
	healing_until = 0.0


static func state_name(s: State) -> String:
	return String(State.find_key(s)).to_lower()
