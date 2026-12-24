class_name CapitalRotorRows
extends RefCounted
## The turning pieces of the capital ships (`CapitalRotor`: drums, and guns that turn) as the native core holds them
## (`native/src/rotors.rs`): the one place their turn is worked out, near the player and in the low-attention tier alike. A ship's
## pieces join with its surfaces; once a tick the core works out every piece in play in one call and the bodies are put where it
## says, here on the main thread.


## Gives `core` the pieces of the ship whose body is `body_id`, in order, as they are now.
static func register(core: Object, body_id: int, rotors: Array[CapitalRotor]) -> void:
	if rotors.is_empty():
		return
	var bodies := PackedInt64Array()
	var hulls := PackedInt64Array()
	var numbers := PackedFloat64Array()
	for rotor: CapitalRotor in rotors:
		bodies.append(rotor.get_instance_id())
		hulls.append(rotor.hull.get_instance_id())
		var p: Vector3 = rotor.pivot
		var a: Vector3 = rotor.axis
		numbers.append_array([p.x, p.y, p.z, a.x, a.y, a.z, rotor.spin_rad_s, rotor.reach_m, rotor.angle,
				float(rotor.moving), float(rotor.is_folded())])
	core.capital_set_rotors(body_id, bodies, hulls, numbers)
	for i: int in rotors.size():
		rotors[i].hand_stand(core, body_id, i)


## Takes the turns the core has for the ship's pieces back into them (it turned them on while the ship was in the tier).
static func take_turns(core: Object, body_id: int, rotors: Array[CapitalRotor]) -> void:
	if core == null or not is_instance_valid(core) or rotors.is_empty():
		return
	var turns: PackedFloat64Array = core.capital_rotor_turns(body_id)
	for i: int in mini(turns.size(), rotors.size()):
		rotors[i].angle = turns[i]


## One tick of the pieces of `ships`, before Jolt's step: turned on by `delta` and put where their hulls will be after it.
static func turn_on(core: Object, ships: Array[CapitalShip], delta: float) -> void:
	var turning: Array[CapitalShip] = []
	var bodies := PackedInt64Array()
	var motions := PackedVector3Array()
	var aims := PackedVector2Array()
	for ship: CapitalShip in ships:
		if ship.rotors.is_empty() or ship.surfaces.core != core:
			continue
		turning.append(ship)
		bodies.append(ship.get_instance_id())
		var at: Transform3D = ship.global_transform
		motions.append(at.basis.x)
		motions.append(at.basis.y)
		motions.append(at.basis.z)
		motions.append(at.origin)
		motions.append(ship.linear_velocity)
		motions.append(ship.angular_velocity)
		for pair: CapitalGunPair in ship.gun_pairs:
			aims.append(pair.aimed)
	if turning.is_empty():
		return
	var player: Combatant = AiPilotDriver.player
	var live: bool = player != null and is_instance_valid(player.ship) and player.damageable != null and player.damageable.is_active()
	var placed: Array = core.capital_turn_rotors(bodies, motions, aims, live, player.ship.global_position if live else Vector3.ZERO,
			float(Settings.get_value(&"ai_think_near_m")), delta)
	var turns: PackedFloat64Array = placed[0]
	var near: PackedByteArray = placed[1]
	var poses: PackedVector3Array = placed[2]
	var row: int = 0
	var p: int = 0
	for ship: CapitalShip in turning:
		for rotor: CapitalRotor in ship.rotors:
			rotor.take(turns[row], near[row] != 0, Transform3D(poses[p], poses[p + 1], poses[p + 2], poses[p + 3]))
			row += 1
			p += 4
