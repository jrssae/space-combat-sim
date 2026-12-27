extends GutTest
## The speakers made at run time (`CommsOrders`): a body that flies again under another name or side speaks as what it is now, and what
## it said before stays said by the ship it was then.

const EA: StringName = Factions.EARTH_ALLIANCE

var orders: CommsOrders


func before_each() -> void:
	orders = CommsOrders.new()
	add_child_autofree(orders)
	orders.set_physics_process(false)
	orders._setup_comms()


func _speaks(as_name: String, faction: StringName) -> void:
	orders._ensure_speaker(&"ship_1", as_name, as_name.to_upper(), faction)
	orders._say(&"line", &"ship_1", "I am %s" % as_name)


# Who the panel shows for each line in turn: [text, callsign, faction].
func _shown() -> Array:
	var out: Array = []
	for i: int in 200:
		orders.queue.tick(0.1)
		if orders.queue.current == null:
			continue
		var by: DialogBook.Speaker = orders._panel._speaker()
		var now: Array = [orders.queue.current.text, orders._panel.callsign(), by.faction]
		if out.is_empty() or out[-1] != now:
			out.append(now)
	return out


func test_a_ship_renamed_speaks_under_its_new_name_and_a_line_that_waits_keeps_the_old_one() -> void:
	_speaks("Aurora", EA)
	_speaks("Borealis", EA)
	_speaks("Borealis", &"narn")
	assert_eq(_shown(), [["I am Aurora", "AURORA", EA], ["I am Borealis", "BOREALIS", EA], ["I am Borealis", "BOREALIS", &"narn"]])
	assert_eq(orders._book.speaker_ids().count(&"ship_1"), 1)


func test_the_same_ship_keeps_its_speaker() -> void:
	_speaks("Aurora", EA)
	var first: DialogBook.Speaker = orders._book.speaker(&"ship_1")
	_speaks("Aurora", EA)
	assert_same(orders._book.speaker(&"ship_1"), first)
