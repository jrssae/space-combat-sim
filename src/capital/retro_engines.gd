class_name RetroEngines
extends RefCounted
## The braking engines a reaction hull's model has: the hardpoints' `retros[]`, each with its `position`, `exhaust`, `share` of the
## braking thrust, mouth (`throat`) and the `section` that carries it. Pure but for `follow`.
##
## - Each side's braking nozzles push from the middle of its own retros, in place of the stand-ins at the mains (`CapitalPropulsion.layout`).
##   With unequal retros left on the two sides, both push from the middle of them all: that is where the whole thrust acts.
## - A retro is no target of its own: it is lost with its section, and the hull brakes with the share of those left. Main engines lost cost
##   no braking; the reactor's power weakens it as it does every engine.
## - They lie off the hull's middle, so their thrust would turn it. The flight step works that turn out from the nozzles' places and lets
##   the thrusters hold against it in the same tick, as with any other engine off the middle.

const KEY: String = "retros"


## The retros `hardpoints` names, empty for a hull with stand-ins.
static func of(hardpoints: Dictionary) -> Array:
	var retros: Variant = hardpoints.get(KEY)
	return retros if retros is Array else []


## Where each side's braking nozzles push from: `{"right": {position, exhaust}, "left": ...}`, empty with no retros.
static func places(hardpoints: Dictionary) -> Dictionary:
	var retros: Array = of(hardpoints)
	if retros.is_empty():
		return {}
	var right: Array = retros.filter(func(r: Dictionary) -> bool: return float(r["position"][0]) > 0.0)
	var left: Array = retros.filter(func(r: Dictionary) -> bool: return float(r["position"][0]) < 0.0)
	if right.size() + left.size() < retros.size() or not is_equal_approx(_share(right), _share(left)):
		var middle: Dictionary = _middle(retros)
		return {"right": middle, "left": middle}
	return {"right": _middle(right), "left": _middle(left)}


## `hardpoints` with only the retros whose sections stand on the ship `damage` is of; itself for a hull with stand-ins.
static func standing(hardpoints: Dictionary, damage: CapitalDamage) -> Dictionary:
	var retros: Array = of(hardpoints)
	if retros.is_empty():
		return hardpoints
	var out: Dictionary = hardpoints.duplicate()
	out[KEY] = retros.filter(func(r: Dictionary) -> bool: return stands(r, damage))
	return out


## Whether `retro`'s section is there and not destroyed.
static func stands(retro: Dictionary, damage: CapitalDamage) -> bool:
	var section: CapitalSection = damage.any_section(str(retro.get("section", "")))
	return section == null or (damage.sections.has(section.name) and not section.lost())


## The share of the braking thrust `left` still has of what `built` gives (two sets of hardpoints).
static func share_left(built: Dictionary, left: Dictionary) -> float:
	var whole: float = _share(of(built))
	return _share(of(left)) / whole if whole > 0.0 else 0.0


## What `retro` pushes at full braking on a hull flying `spec` as built, against one of its main engines.
static func against_a_main(retro: Dictionary, hardpoints: Dictionary, spec: ShipSpec) -> float:
	var mains: Variant = hardpoints.get("engines")
	if not (mains is Array) or spec.pod_main_thrust <= 0.0:
		return 0.0
	return spec.pod_retro_thrust / spec.pod_main_thrust * float((mains as Array).size()) * float(retro.get("share", 1.0)) / maxf(_share(of(hardpoints)), 1e-6)


## Has `refit` fit `ship`'s drive anew whenever it changes: as its damage says (an engine, the reactor), and when a section that holds a
## retro is lost, which its damage knows nothing of.
static func follow(ship: CapitalShip, refit: Callable) -> void:
	ship.damage.drive_changed.connect(refit)
	var sections := PackedStringArray()
	for retro: Dictionary in of(ship.hardpoints()):
		sections.append(str(retro.get("section", "")))
	if sections.is_empty():
		return
	ship.damage.section_changed.connect(func(section: String, _state: int) -> void:
		if sections.has(section) and ship.damage.any_section(section).lost():
			ship.damage.drive_changed.emit())


static func _share(retros: Array) -> float:
	return retros.reduce(func(sum: float, r: Dictionary) -> float: return sum + float(r.get("share", 1.0)), 0.0)


# The place and direction `retros` push from together, each counted by its share.
static func _middle(retros: Array) -> Dictionary:
	var at := Vector3.ZERO
	var out := Vector3.ZERO
	for retro: Dictionary in retros:
		at += JsonFile.vec3(retro["position"]) * float(retro.get("share", 1.0))
		out += JsonFile.vec3(retro["exhaust"]) * float(retro.get("share", 1.0))
	at /= maxf(_share(retros), 1e-6)
	out = out.normalized()
	return {"position": [at.x, at.y, at.z], "exhaust": [out.x, out.y, out.z]}
