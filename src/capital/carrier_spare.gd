class_name CarrierSpare
extends RefCounted
## What a carrier that swings round does not touch: it turns through the craft coming home to it faster than they can get out of its way.
## Neither its hull, its turning parts included (`CapitalRotor`, bodies of their own), nor the craft in its dock's hands (launched, drawn
## in, on a lift), which go round with it, collide with them from then until they are docked or let go. Static, over the dock's holds
## (`CarrierDock._held`).


## The carrier `body` swings or is about to: neither its craft in hand nor its hull touch those that fly. Not only once it swings: by
## then the bow of a long hull has already swept through a craft at its mouth.
static func apart(held: Dictionary, body: RigidBody3D) -> void:
	var flying: Array[Dictionary] = []
	for entry: Dictionary in held.values():
		if not bool(entry["flying"]) or not is_instance_valid(entry["ship"]):
			continue
		flying.append(entry)
		if bool(entry["returning"]) and not entry.has("spared"):
			entry["spared"] = true
			(entry["ship"] as Ship).add_collision_exception_with(body)
			for rotor: CapitalRotor in (body as CapitalShip).rotors if body is CapitalShip else []:
				(entry.get_or_add("spared_from", []) as Array).append(rotor)
				(entry["ship"] as Ship).add_collision_exception_with(rotor)
	for carried: Dictionary in held.values():
		if bool(carried["flying"]) or not is_instance_valid(carried["ship"]):
			continue
		var spared: Array = carried.get_or_add("spared_from", [])
		for other: Dictionary in flying:
			if not spared.has(other["ship"]):
				spared.append(other["ship"])
				(carried["ship"] as Ship).add_collision_exception_with(other["ship"] as Ship)


## The hold `entry` of `ship` ends (it is out of `held` already): it and the dock's other craft touch again.
static func together(ship: Ship, entry: Dictionary, held: Dictionary) -> void:
	for other: Variant in entry.get("spared_from", []):
		if is_instance_valid(other):
			ship.remove_collision_exception_with(other as PhysicsBody3D)
	for carried: Dictionary in held.values():
		if (carried.get("spared_from", []) as Array).has(ship) and is_instance_valid(carried["ship"]):
			(carried["spared_from"] as Array).erase(ship)
			(carried["ship"] as Ship).remove_collision_exception_with(ship)
