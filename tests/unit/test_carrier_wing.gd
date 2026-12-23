extends GutTest
## A carrier's wing (`CarrierWing`): who leads it, how it closes up after a loss, and the fighter that goes home on its own. Its
## `Wing` carries the mark that keeps it from being taken for the player's own.


func _fighter(callsign: String) -> Combatant:
	var c := Combatant.new()
	c.display_name = callsign
	return c


func _wing(count: int) -> CarrierWing:
	var w := CarrierWing.new(0, "Delta")
	for k: int in count:
		w.join(k + 1, _fighter("Delta %d" % (k + 1)))
	return w


func _names(w: CarrierWing) -> Array:
	return w.flying().map(func(c: Combatant) -> String: return c.display_name)


func test_the_first_out_leads_and_the_rest_take_slots() -> void:
	var w: CarrierWing = _wing(8)
	assert_eq(w.wing.leader.display_name, "Delta 1")
	assert_eq(w.wing.size, 7)
	assert_eq(w.flying().size(), 8)
	var seen := PackedVector3Array()
	for c: Combatant in w.flying():
		var at: Vector3 = w.place_of(c, Vector3(400.0, 0.0, 0.0))
		assert_false(seen.has(at), "a place of its own")
		seen.append(at)
	assert_eq(seen[0], Vector3(400.0, 0.0, 0.0), "the leader on the wing's own place")


func test_a_lost_lead_is_replaced_and_the_wing_closes_up() -> void:
	var w: CarrierWing = _wing(4)
	w.dirty = false
	w.leave(1)
	assert_eq(w.wing.leader.display_name, "Delta 2", "the lowest slot leads on")
	assert_true(w.dirty, "its pilots are due their orders again")
	assert_eq(w.crew.size(), 3)
	assert_eq(w.wing.slot_of(w.wing.members()[0]), 1, "no hole behind the new lead")
	for key: int in [2, 3, 4]:
		w.leave(key)
	assert_null(w.wing.leader)
	assert_eq(w.wing.size, 0, "an empty wing starts afresh")


func test_a_hurt_fighter_leaves_the_formation_but_stays_the_wings() -> void:
	var w: CarrierWing = _wing(3)
	w.leave(2, true)
	assert_eq(_names(w), ["Delta 1", "Delta 3"])
	assert_eq(w.crew.size(), 3, "it is still out")
	assert_true(bool(w.crew[2]["home"]))
	w.leave(2)
	assert_eq(w.crew.size(), 2, "home")
	assert_eq(_names(w), ["Delta 1", "Delta 3"])


func test_a_wing_told_to_attack_flies_beside_the_ship_until_it_has_a_target() -> void:
	var w: CarrierWing = _wing(2)
	w.order = CarrierWing.Order.ATTACK
	assert_true(w.on_the_ship())
	w.target_id = 7
	assert_false(w.on_the_ship())
	w.waiting = true
	assert_true(w.on_the_ship(), "its target out of reach, it waits there")
	w.waiting = false
	w.order = CarrierWing.Order.AT_WILL
	assert_false(w.on_the_ship())


func test_a_carriers_wing_is_never_the_players() -> void:
	var director: WingDirector = autofree(WingDirector.new())
	var player: Combatant = _fighter("PLAYER")
	player.is_player = true
	var w: CarrierWing = _wing(2)
	assert_true(w.wing.of_carrier)
	w.wing.leader = player
	director.wings.append(w.wing)
	director.player_flies_alone = true
	assert_null(director.player_wing(), "whoever leads it")


func test_an_orders_word() -> void:
	for k: int in CarrierWing.WORDS.size():
		assert_eq(CarrierWing.order_from(String(CarrierWing.WORDS[k]).to_upper()), k)
	assert_eq(CarrierWing.order_from("hold"), -1)
