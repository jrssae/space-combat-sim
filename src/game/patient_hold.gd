class_name PatientHold
extends RefCounted
## Has one damaged ship that the computer flies lie still while a tender is near it (`TenderWelder`), and gives it back to its pilot when
## the tender leaves, the ship is whole or a fight comes near. One that cannot move only drifts, held or not. While the tender's autopilot
## goes to it or its grapple holds it, it lies still in a fight and once whole too, until the tender lets go. With nobody left aboard her, the tender's pilot flies her on her own
## engines while the grapple holds (`TenderGrapple.lead`): that is the tow. A ship under someone else's orders (docking, a jump) is left alone.

## The ship that lies still now, or null.
var ship: Node3D = null

var _craft: Combatant = null
var _orders: Array = []  # a capital's helm orders from before, and the ones given here
var _given: Array = []


## `patient` is `[body, how far its hull is]`, or [] for none; `enemies` where the tender's enemies are, World frame; `grappling`: the
## tender's autopilot or grapple has it; `lead`: the pilot's command for a ship in tow, null for none.
func step(patient: Array, enemies: PackedVector3Array, services: GameServices, grappling: bool = false, lead: FlightCommand = null) -> void:
	if ship != null and not _stays(patient, enemies, grappling):
		release()
	if ship == null and not patient.is_empty() and float(patient[1]) <= WeldWork.rule("wait_m") \
			and (grappling or not _in_fight(patient[0], enemies)):
		_take(patient[0], services)
	if ship != null:
		_tow(lead)
	if _craft != null and lead == null:
		var still := FlightCommand.new()
		still.brake = true
		_craft.apply_commands(still, CombatCommand.new())


## The ship is its pilot's again.
func release() -> void:
	if is_instance_valid(ship):
		_tow(null)
	if _craft != null and is_instance_valid(_craft.driver) and is_instance_valid(_craft.ship):
		_craft.apply_commands(FlightCommand.new(), CombatCommand.new())
		_craft.driver.in_passage = false
	elif ship is CapitalShip and is_instance_valid(ship) and (ship as CapitalShip).helm_orders == _given:  # nobody sent it elsewhere since
		if _orders.is_empty():
			(ship as CapitalShip).release_helm()
		else:
			(ship as CapitalShip).set_course.callv(_orders)
	ship = null
	_craft = null


# Hands her drive to the tender's pilot, or back with `lead` null.
func _tow(lead: FlightCommand) -> void:
	StoppedShips.set_towed(ship, lead != null)
	if ship is CapitalShip:
		(ship as CapitalShip).drive.set_towed(lead, (ship as CapitalShip).damage)
	elif _craft != null and _craft.parts != null:
		_craft.parts.led = lead != null
		if lead != null:
			_craft.apply_commands(lead, CombatCommand.new())


func _stays(patient: Array, enemies: PackedVector3Array, grappling: bool) -> bool:
	return is_instance_valid(ship) and ship.is_inside_tree() and not patient.is_empty() and patient[0] == ship \
			and float(patient[1]) <= WeldWork.rule("wait_release_m") and (grappling or not _in_fight(ship, enemies)) \
			and (_craft == null or is_instance_valid(_craft.driver) and _craft.driver.in_passage)


func _take(body: Node3D, services: GameServices) -> void:
	var cap := body as CapitalShip
	if cap != null:
		if cap.pilot != null or cap.stands_open():
			return
		_orders = cap.helm_orders.duplicate()
		cap.set_course(Vector3.ZERO, cap.world.rest_velocity() if cap.world != null else Vector3.ZERO)
		_given = cap.helm_orders.duplicate()
		ship = cap
		return
	var c: Combatant = services.ships.combatant_of(body)
	if c == null or c.is_player or c.driver == null or c.driver.brain == null or c.driver.in_passage:
		return
	c.driver.in_passage = true
	_craft = c
	ship = body


static func _in_fight(body: Node3D, enemies: PackedVector3Array) -> bool:
	if body is CapitalShip and (body as CapitalShip).fight.is_on():
		return true
	var near_sq: float = WeldWork.rule("fight_m") ** 2
	for enemy: Vector3 in enemies:
		if enemy.distance_squared_to(body.global_position) <= near_sq:
			return true
	return false
