extends GutTest
## Whether a hull goes through a jumpgate (`GateFit`): the pure rule on made-up hulls, and every capital's own room in the gate's
## mouth, whose arms and lamps all stand outside it.

const FLYABLE: Array[StringName] = [&"raider_strike_carrier", &"ea_omega", &"ea_nova", &"ea_hyperion", &"ea_warlock", &"ea_asimov", &"ea_mining_transport", &"ea_earthforce_one",
	&"centauri_vorchan", &"centauri_vorchan_ii", &"centauri_primus", &"centauri_primus_driver", &"brakiri_avioki", &"isa_whitestar", &"narn_gquan", &"drakh_raider",
	&"drazi_sunhawk", &"drazi_stormfalcon", &"drazi_warbird", &"vorlon_destroyer", &"vree_xill", &"vorlon_heavy_cruiser",
	&"varn_exile"]
## The player flies these too, and no gate takes them: they stand taller than its mouth and leave by their own points.
const TOO_TALL: Array[StringName] = [&"minbari_sharlin", &"ea_explorer", &"isa_victory"]
## And these leave by neither: they fade.
const NO_GATES: Array[StringName] = [&"shadow_battlecrab", &"shadow_battlecrab_1500", &"shadow_battlecrab_2000", &"shadow_scout"]
## And this one is too big for any gate and opens its own points.
const OWN_POINTS_ONLY: Array[StringName] = [&"drakh_carrier"]

var gate: Jumpgate = null
var mouth: VortexFit = null


func before_all() -> void:
	gate = Jumpgate.create("G")
	add_child(gate)
	mouth = gate.fit


func after_all() -> void:
	gate.free()


# A hull `half` wide and high about `center`.
static func _box(half: Vector2, center: Vector2 = Vector2.ZERO, uses_gates: bool = true) -> GateFit:
	return GateFit.of_points(PackedVector2Array([center - half, center + half, center + Vector2(half.x, -half.y),
			center + Vector2(-half.x, half.y)]), uses_gates)


func test_a_hull_passes_with_the_margin_all_round_and_not_without() -> void:
	var low: float = mouth.semi_axes().y
	assert_eq(_box(Vector2(1.0, low - GateFit.MARGIN_M - 2.0)).refusal(mouth), "")
	assert_eq(_box(Vector2(1.0, low - GateFit.MARGIN_M + 2.0)).refusal(mouth), GateFit.TOO_LARGE, "it passes, with too little to spare")
	assert_almost_eq(_box(Vector2(1.0, low - 100.0)).room_m(mouth), 100.0, 1.0)
	assert_lt(_box(Vector2(1.0, low + 100.0)).room_m(mouth), -99.0)


func test_a_square_hull_meets_the_rim_with_its_corners() -> void:
	var half := Vector2(900.0, 560.0)
	assert_lt(half.x, mouth.semi_axes().x - GateFit.MARGIN_M, "narrower than the mouth")
	assert_lt(half.y, mouth.semi_axes().y - GateFit.MARGIN_M, "and lower")
	assert_eq(_box(half).refusal(mouth), GateFit.TOO_LARGE)


func test_a_hull_is_measured_about_its_middle_not_its_origin() -> void:
	var fit: GateFit = _box(Vector2(200.0, 600.0), Vector2(30.0, -250.0))
	assert_eq(fit.middle, Vector3(30.0, -250.0, 0.0))
	assert_eq(fit.refusal(mouth), "", "flown about its origin it would meet the rim")


func test_a_hull_whose_data_rules_gates_out_is_refused_whatever_its_size() -> void:
	assert_eq(_box(Vector2(10.0, 10.0), Vector2.ZERO, false).refusal(mouth), GateFit.NO_GATES)
	assert_false(CapitalData.uses_gates(&"drakh_carrier"))
	for type: StringName in FLYABLE:
		assert_true(CapitalData.uses_gates(type), "%s" % type)


func test_every_capital_the_player_flies_fits() -> void:
	var types: Array = FreeFlightShips.types().filter(func(t: StringName) -> bool: return ShipCatalog.is_capital(t))
	for type: StringName in types:
		assert_has(FLYABLE + TOO_TALL + NO_GATES + OWN_POINTS_ONLY, type)
	for type: StringName in FLYABLE:
		var ship: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "T", Vector3.ZERO)
		add_child_autofree(ship)
		var fit: GateFit = GateFit.of_capital(ship)
		gut.p("%s: %.0f m to spare" % [type, fit.room_m(mouth)])
		assert_eq(fit.refusal(mouth), "", "%s" % type)
		assert_gt(fit.room_m(mouth), GateFit.MARGIN_M, "%s" % type)


func test_a_hull_taller_than_the_mouth_is_refused_and_has_its_own_jump_point() -> void:
	for type: StringName in TOO_TALL:
		var ship: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "T", Vector3.ZERO)
		add_child_autofree(ship)
		assert_eq(GateFit.of_capital(ship).refusal(mouth), GateFit.TOO_LARGE, "%s" % type)
		assert_true(ship.spec.can_open_jump_point, "%s" % type)


func test_a_hull_that_fades_takes_no_gate_and_opens_no_point() -> void:
	for type: StringName in NO_GATES:
		var ship: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "T", Vector3.ZERO)
		add_child_autofree(ship)
		assert_eq(GateFit.of_capital(ship).refusal(mouth), GateFit.NO_GATES, "%s" % type)
		assert_false(ship.can_open_jump_point(), "%s" % type)


## The Drakh carrier is ruled out by its data, its size aside.
func test_the_drakh_carrier_uses_no_gate() -> void:
	var ship: CapitalShip = CapitalShip.create(&"drakh_carrier", &"drakh", "T", Vector3.ZERO)
	if ship == null:
		pass_test("not generated here")
		return
	add_child_autofree(ship)
	assert_eq(GateFit.of_capital(ship).refusal(mouth), GateFit.NO_GATES)


## Nothing of the gate stands inside its mouth's rim: what clears the rim clears the arms, their fins and the lamps.
func test_the_arms_and_lamps_stand_outside_the_rim() -> void:
	var checked: int = 0
	var points := PackedVector3Array()
	for child: Node in gate.collision_body.get_children():
		if child is CollisionShape3D:
			for p: Vector3 in GateFit.corners(child as CollisionShape3D):
				points.append(p)
	for lamp: Dictionary in Jumpgate._shared_data["lights"]:
		points.append(JsonFile.vec3(lamp["position"], Vector3.ZERO))
	points.append_array(gate._tips(Jumpgate._shared_data))
	var axes: Vector2 = gate.fit.semi_axes() - Vector2.ONE * 5.0
	for p: Vector3 in points:
		checked += 1
		assert_gt((Vector2(p.x, p.y) / axes).length(), 1.0, "%s" % p)
	assert_gt(checked, 50)
