extends GutTest
## The traffic control (docs/research/traffic-control-design.md): requests by group, a lone ship a group of one,
## kept in the order asked; a cancel takes a ship out of its group; the gate's holding row (1.5 km out, 1.3 km off the axis,
## 300 m apart); a gate asks its control for every departure and arrival, and nothing in `src/` asks the gate itself; a group
## gathered over a tick joins one ticket; the console reads it all.


class _Counting:
	extends TrafficRules
	var steps: int = 0
	var asked_kinds: Array[StringName] = []
	var let_go_count: int = 0

	func step(_control: TrafficControl) -> void:
		steps += 1

	func asked(_control: TrafficControl, ticket: TrafficTicket) -> void:
		asked_kinds.append(ticket.kind)

	func let_go(_control: TrafficControl, _entry: Dictionary) -> void:
		let_go_count += 1


func _ships(n: int) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for i: int in n:
		var ship := Node3D.new()
		ship.name = "Ship%d" % i
		add_child_autofree(ship)
		out.append(ship)
	return out


func test_requests_keep_their_group_and_order() -> void:
	var rules := _Counting.new()
	var control := TrafficControl.new(rules, "test")
	add_child_autofree(control)
	var ships: Array[Node3D] = _ships(4)
	var lone: TrafficTicket = control.ask_departure([ships[0]] as Array[Node3D], Callable())
	var group: TrafficTicket = control.ask_departure([ships[1], ships[2], ships[3]] as Array[Node3D], Callable(),
			{"swallow_s": 1.2, "per_ship": [{}, {"lane": Vector2(70.0, 0.0)}]}, "wing")
	assert_eq(control.tickets, [lone, group] as Array[TrafficTicket], "in the order asked")
	assert_eq(group.entries.size(), 3, "one entry per ship")
	assert_eq(group.entries[0]["body"], ships[1], "the leader first")
	assert_eq(group.entries[1]["lane"], Vector2(70.0, 0.0), "each ship's own extras")
	assert_eq(float(group.entries[2]["swallow_s"]), 1.2, "the group's extras on every ship")
	assert_eq(control.departures().size(), 4)
	assert_eq(control.ticket_of(ships[2]), group)
	assert_eq(rules.asked_kinds, [TrafficTicket.DEPART, TrafficTicket.DEPART] as Array[StringName])
	control.cancel(ships[2])
	assert_eq(group.entries.size(), 2, "a cancelled ship leaves its group")
	assert_eq(rules.let_go_count, 1, "the place lets go of it")
	control.cancel(ships[0])
	assert_false(control.tickets.has(lone), "an emptied ticket is done")
	assert_eq(control.aborted, 1)
	# Asking again moves a ship out of its old request.
	control.ask_departure([ships[1]] as Array[Node3D], Callable())
	assert_eq(group.entries.size(), 1, "out of its old group")
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_gt(rules.steps, 0, "the rules step every physics tick")


func test_a_ship_split_off_its_group_is_the_last_asked() -> void:
	var control := TrafficControl.new(_Counting.new(), "test")
	add_child_autofree(control)
	var ships: Array[Node3D] = _ships(4)
	var group: TrafficTicket = control.ask_departure([ships[0], ships[1]] as Array[Node3D], Callable(), {}, "wing")
	var lone: TrafficTicket = control.ask_departure([ships[2]] as Array[Node3D], Callable())
	var entry: Dictionary = control.entry_of(ships[1])
	var own: TrafficTicket = control.split(entry)
	assert_eq(control.tickets, [group, lone, own] as Array[TrafficTicket])
	assert_eq(group.entries.size(), 1)
	assert_eq(control.ticket_of(ships[1]), own)
	assert_eq(own.leader, ships[1])
	assert_true(is_same(control.entry_of(ships[1]), entry), "its request goes on with all it holds")


func test_arrivals_hold_their_placers() -> void:
	var control := TrafficControl.new(_Counting.new(), "test")
	add_child_autofree(control)
	control.ask_arrival(func() -> void: pass)
	control.ask_arrival(func() -> void: pass, true)
	assert_eq(control.pending_arrivals(), 2)
	assert_eq(control.arrivals().size(), 2)
	assert_true(control.arrivals()[1].wins, "the player's return wins")


func test_the_holding_row_lies_beside_the_approach() -> void:
	assert_eq(GateTraffic.hold_point(1.0, 0), Vector3(1300.0, 0.0, -1500.0), "1.5 km in front, 1.3 km off the axis")
	assert_eq(GateTraffic.hold_point(-1.0, 2), Vector3(-1300.0, 0.0, -2100.0), "on its own side, 300 m apart")


func test_a_gate_asks_its_control_for_every_ship() -> void:
	var gate: Jumpgate = Jumpgate.create("JUMPGATE")
	add_child_autofree(gate)
	await get_tree().physics_frame
	assert_not_null(gate.traffic, "every gate has its traffic control")
	assert_true(gate.traffic.rules is GateTraffic)
	var ship: Node3D = _ships(1)[0]
	ship.global_position = gate.global_transform * Vector3(0.0, 0.0, -20000.0)
	gate.traffic.ask_departure([ship] as Array[Node3D], func(_s: Node3D) -> void: pass)
	assert_eq(gate.departing(), 1, "a departure is a group of one")
	assert_eq(gate.traffic.ticket_of(ship).entries.size(), 1)
	gate.cancel_departure(ship)
	assert_eq(gate.departing(), 0)
	gate.traffic.ask_arrival(func() -> void: pass)
	assert_eq(gate.pending_arrivals(), 1, "an arrival is asked of the control too")
	var lines: PackedStringArray = gate.traffic.describe()
	assert_true(lines[0].begins_with("JUMPGATE"), "the console names the place: %s" % lines[0])


func test_a_ship_lost_in_line_is_dropped_before_anything_asks_where_it_is() -> void:
	var gate: Jumpgate = Jumpgate.create("JUMPGATE")
	add_child_autofree(gate)
	await get_tree().physics_frame
	var ships: Array[Node3D] = []
	for i: int in 3:
		var ship := RigidBody3D.new()
		add_child_autofree(ship)
		ship.global_position = gate.global_transform * Vector3(80.0 * i, 0.0, -900.0)
		ships.append(ship)
	gate.traffic.ask_departure([ships[0], ships[1]] as Array[Node3D], func(_s: Node3D) -> void: pass, {}, "wing")
	gate.traffic.ask_departure([ships[2]] as Array[Node3D], func(_s: Node3D) -> void: pass)
	await wait_physics_frames(3)
	var line: GateLine = (gate.traffic.rules as GateTraffic).line
	assert_true(line.has_way(gate.traffic.entry_of(ships[0])), "the first group has the way")
	assert_eq(gate.departing(), 3)
	ships[0].free()
	ships[2].free()
	assert_false(line.helm_running())
	await wait_physics_frames(3)
	assert_eq(gate.departing(), 1, "both lost ones are out of the line")
	assert_not_null(gate.traffic.ticket_of(ships[1]), "and the one left goes on")


func test_no_caller_hands_a_ship_to_the_gate_but_its_traffic_control() -> void:
	# Every gate user asks the gate's traffic control: the gate has no way in of its own, and only its rules hand a ship to
	# its mouth.
	var offenders: PackedStringArray = []
	for path: String in _scripts_under("res://src"):
		var lines: PackedStringArray = FileAccess.get_file_as_string(path).split("\n")
		for i: int in lines.size():
			var code: String = lines[i].get_slice("#", 0)
			var hands: bool = code.contains("send_departure(") or code.contains("request_arrival(")
			if code.contains(".through_mouth(") and not path.ends_with("/gate_traffic.gd"):
				hands = true
			if hands:
				offenders.append("%s:%d" % [path, i + 1])
	assert_eq(offenders, PackedStringArray(), "only the traffic control hands ships to a gate")


func test_a_group_whose_leader_is_lost_has_another_until_one_went_through() -> void:
	var control := TrafficControl.new(_Counting.new(), "test")
	add_child_autofree(control)
	var ships: Array[Node3D] = _ships(4)
	var ticket: TrafficTicket = control.ask_departure(ships, Callable(), {}, "group")
	control.cancel(ships[2])
	assert_eq(ticket.leader, ships[0], "one of the others left")
	control.cancel(ships[0])
	assert_eq(ticket.leader, ships[1], "the next one leads")
	ticket.through_s = 5.0  # it went through: the opening is held from then for the rest
	control.drop_entry(ticket.entry_of(ships[1]))
	assert_eq(ticket.leader, ships[1])
	assert_eq(ticket.entries.size(), 1)


func test_a_group_asked_over_a_tick_joins_one_ticket() -> void:
	var control := TrafficControl.new(_Counting.new(), "test")
	add_child_autofree(control)
	var ships: Array[Node3D] = _ships(3)
	var ticket: TrafficTicket = control.ask_departure([ships[0]] as Array[Node3D], Callable(), {}, "group")
	control.join(ticket, [ships[1], ships[2]] as Array[Node3D], Callable(), {"per_ship": [{"lane": Vector2(70.0, 0.0)}]})
	assert_eq(ticket.entries.size(), 3, "the later ships join the same group")
	assert_eq(ticket.leader, ships[0], "its first ship leads it")
	assert_eq(ticket.entries[1]["lane"], Vector2(70.0, 0.0))
	assert_eq(control.tickets.size(), 1)
	var arrival: TrafficTicket = control.ask_arrivals([func() -> void: pass, func() -> void: pass] as Array[Callable])
	control.join_arrival(arrival, [func() -> void: pass] as Array[Callable])
	assert_eq(arrival.placers.size(), 3, "a group's arrival: every ship out of one opening")
	assert_eq(control.arrivals().size(), 1)


# Every GDScript file under `dir`, recursively.
func _scripts_under(dir: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for file: String in DirAccess.get_files_at(dir):
		if file.ends_with(".gd"):
			out.append(dir.path_join(file))
	for sub: String in DirAccess.get_directories_at(dir):
		out.append_array(_scripts_under(dir.path_join(sub)))
	return out


func test_a_capital_lost_in_line_leaves_nothing_behind() -> void:
	var rules := GateTraffic.new(Jumpgate.new())
	autofree(rules.gate)
	var lost := CapitalShip.new()
	var here: CapitalShip = autofree(CapitalShip.new())
	for ship: CapitalShip in [lost, here]:
		rules._rooms[ship] = HullRoom.new(ship)
	var entry: Dictionary = {"body": lost}
	lost.free()
	rules.let_go(null, entry)
	assert_eq(rules._rooms.size(), 1, "the lost ship's room goes with it")
	rules.let_go(null, {"body": here})
	assert_eq(rules._rooms.size(), 0, "as that of a ship let go does")
