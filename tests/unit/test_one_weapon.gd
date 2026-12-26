extends GutTest
## A weapon whose mounts are the muzzles of one gun (`one_weapon` in `loadouts.json`, the Xill's rim) reads as one weapon
## everywhere: the kind a pilot picks, its marker, the cross on the damage wireframe and the row of the ship's status. Its
## muzzles keep their own hit points.

const NAME: String = "MAIN WEAPON"
const MUZZLES: int = 5


func _damage() -> CapitalDamage:
	var sections := CapitalSections.new()
	sections.by_name["battery"] = {"name": "battery", "kind": "structure", "hull_share": 1.0, "piece": "hull",
			"aabb_min": [-50.0, -50.0, -50.0], "aabb_max": [50.0, 50.0, 50.0]}
	var weapons: Array = []
	for i: int in MUZZLES:
		var at: Vector3 = Vector3(0.0, -40.0, 30.0).rotated(Vector3.UP, TAU * float(i) / float(MUZZLES))
		weapons.append({"name": "cannon_%d" % i, "section": "battery", "kind": "turret", "weapon": "vree_antimatter", "position": [at.x, at.y, at.z]})
	return CapitalDamage.build(sections, {"weapons": weapons}, 6000.0)


func _entry(d: CapitalDamage, from: Vector3 = Vector3.ZERO) -> Dictionary:
	return CapitalSubsystems.find(CapitalSubsystems.list(d, from), CapitalSubsystems.TURRETS)


func test_only_the_xills_cannons_are_muzzles_of_one_gun() -> void:
	assert_eq(CapitalData.one_weapon("vree_antimatter"), NAME)
	assert_eq(CapitalData.one_weapon("ea_plasma_heavy"), "")
	assert_eq(CapitalData.one_weapon("no_such_weapon"), "")


func test_a_pilot_picks_one_weapon_marked_at_its_nearest_muzzle() -> void:
	var d: CapitalDamage = _damage()
	var entry: Dictionary = _entry(d, Vector3(0.0, -40.0, 500.0))
	assert_eq([entry["name"], entry["label"], entry["live"], entry["total"]], [NAME, NAME, 1, 1])
	assert_eq(entry["part"], "mount:cannon_0")
	assert_eq(entry["point"], d.mounts["cannon_0"].position, "a hit where the marker sits lands on it")
	assert_eq(CapitalSubsystems.part_label(entry), "", "its muzzles are not named")
	assert_eq(CapitalSubsystems.state_text(entry), "INTACT 100%")


func test_it_wears_down_muzzle_by_muzzle_and_is_lost_with_the_last() -> void:
	var d: CapitalDamage = _damage()
	d.hit_mount("cannon_0", d.mounts["cannon_0"].hp)
	var entry: Dictionary = _entry(d, Vector3(0.0, -40.0, 500.0))
	assert_eq(CapitalSubsystems.state_text(entry), "DAMAGED 80%")
	assert_ne(entry["part"], "mount:cannon_0", "aimed at one that stands")
	for i: int in range(1, MUZZLES):
		d.hit_mount("cannon_%d" % i, d.mounts["cannon_%d" % i].hp)
	entry = _entry(d)
	assert_eq([entry["works"], entry["live"], entry["total"], entry["part"]], [false, 0, 1, ""])
	assert_eq(CapitalSubsystems.state_text(entry), "DESTROYED 0%")


func test_the_wireframe_has_one_cross_for_it_in_the_middle() -> void:
	var d: CapitalDamage = _damage()
	var wire: WireDamage = WireDamage.for_capital(d)
	assert_eq(wire.marks.size(), 1)
	assert_almost_eq(wire.marks[0]["point"] as Vector3, Vector3(0.0, -40.0, 0.0), Vector3.ONE * 0.01)
	d.hit_mount("cannon_0", d.mounts["cannon_0"].hp)
	assert_almost_eq(WireDamage.capital_severities(d)[1], 0.2, 0.001, "its color follows all its hit points")


func test_its_status_row_says_whether_it_is_engaged() -> void:
	var counted: PackedInt64Array = [5, 4, 4, 0, 0, 0]
	var at_will: Dictionary = CapitalStatus.rows(counted, TurretOrders.Order.AT_WILL, false, MineLayers.NONE_LAID, [], {}, true, {}, {}, NAME)[0]
	assert_eq([at_will["label"], at_will["state"]], [NAME, "AT WILL   ENGAGED"])
	assert_almost_eq(float(at_will["share"]), 0.8, 0.001, "the bar: its muzzles that work")
	var on_target: Dictionary = CapitalStatus.rows(counted, TurretOrders.Order.MY_TARGET, true, MineLayers.NONE_LAID, [], {}, true, {}, {}, NAME)[0]
	assert_eq(on_target["state"], "ON MY TARGET   NOT BEARING")
