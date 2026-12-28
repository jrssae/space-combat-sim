extends GutTest
## The tickets of craft coming home to a carrier: each is looked for once, not every tick, and one freed on its way breaks nothing.


class _Counted:
	extends TrafficControl
	var looks: int = 0

	func ticket_of(ship: Node) -> TrafficTicket:
		looks += 1
		return super.ticket_of(ship)


var dock: CarrierDock = null
var control: _Counted = null
var craft: Array[Ship] = []


func before_each() -> void:
	dock = autofree(CarrierDock.new()) as CarrierDock
	dock.cradles = CarrierCradles.new()
	control = autofree(_Counted.new(dock.rules, "test")) as _Counted
	craft = []
	for k: int in 5:
		var ship := Ship.new()
		ship.name = "Craft%d" % k
		craft.append(ship)
		dock._held[ship.get_instance_id()] = {"ship": ship, "cradle": k, "returning": true, "flying": true}


func after_each() -> void:
	for k: int in craft.size():
		if is_instance_valid(craft[k]):
			craft[k].free()


func test_a_craft_coming_home_is_looked_for_once() -> void:
	for i: int in 60:
		dock.rules.step(control)
	assert_eq(control.tickets.size(), 5, "one ticket each")
	assert_eq(control.looks, 5, "one look each, however long it takes")
	assert_eq(StringName(control.entry_of(craft[2])["instruction"]), TrafficControl.HOLD)
	dock._held[craft[2].get_instance_id()]["cleared"] = true
	dock.rules.step(control)
	assert_eq(StringName(control.entry_of(craft[2])["instruction"]), TrafficControl.CLEARED)


func test_let_go_its_ticket_ends_and_called_again_it_has_a_new_one() -> void:
	dock.rules.step(control)
	var key: int = craft[1].get_instance_id()
	var first: TrafficTicket = control.ticket_of(craft[1])
	var hold: Dictionary = dock._held[key]
	dock._held.erase(key)
	dock.rules.step(control)
	assert_null(control.ticket_of(craft[1]), "let go")
	assert_eq(control.tickets.size(), 4)
	dock._held[key] = hold
	dock.rules.step(control)
	var second: TrafficTicket = control.ticket_of(craft[1])
	assert_not_null(second)
	assert_ne(second, first)


func test_a_craft_freed_on_its_way_breaks_nothing() -> void:
	dock.rules.step(control)
	craft[3].free()
	dock.rules.step(control)
	assert_eq(control.tickets.size(), 4, "its ticket is done, the others keep theirs")
	assert_eq(dock.held_ships().size(), 4)
	var ticket := TrafficTicket.new(TrafficTicket.IN, "x")
	var lost := Node3D.new()
	ticket.entries.append({"body": lost, "label": "LOST"})
	lost.free()
	assert_string_contains(ticket.describe(), "LOST")
