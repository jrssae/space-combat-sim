extends GutTest
## The shield ahead of a Vorlon ship (`BowShield`): it stops its share of a bolt or beam from ahead while the ship keeps firing, nothing
## from the side, nothing of a ram or a blast, and nothing once the guns have been quiet; a pilot's stands while its beams are switched
## on. While it stands the beams' batch leaves the hull's hits to GDScript and the hull does not heal.

const HULL: float = 400.0
const DT: float = 1.0 / 60.0


class StubCannon:
	extends PulseCannon
	var switched: bool = false
	var on: bool = false
	var holds: bool = false

	func switches_beams() -> bool:
		return switched

	func beams_on() -> bool:
		return on

	func holds_gather() -> bool:
		return holds


var body: Node3D
var hull: Damageable
var cannon: StubCannon
var shield: BowShield


func before_each() -> void:
	body = Node3D.new()
	add_child_autofree(body)
	cannon = StubCannon.new()
	body.add_child(cannon)
	cannon.set_physics_process(false)
	hull = Damageable.new()
	body.add_child(hull)
	hull.setup([] as Array[Dictionary], HULL, &"vorlons")
	shield = BowShield.join("vorlon_fighter", hull, cannon)


# A shot of 100 points from `toward` (the ship's nose is -Z); the points it took.
func _shot(toward: Vector3, cause: StringName = HitInfo.CAUSE_BOLT) -> float:
	var info := HitInfo.new(body.get_instance_id(), 0, Factions.RAIDERS, 100.0, Vector3.ZERO, toward.normalized(), 1000.0, cause)
	hull.apply_hit(info)
	assert_almost_eq(info.damage + info.shielded, 100.0, 1e-6, "what the shield stopped and what got through")
	return info.applied


func test_only_a_named_craft_has_one() -> void:
	assert_not_null(shield)
	assert_same(hull.bow_shield, shield)
	assert_null(BowShield.join("starfury_aurora", Damageable.of(body), cannon))
	assert_between(shield.share, 0.2, 0.8, "a Starfury still hurts it from ahead")
	assert_gt(shield.hold_s, WeaponSpec.of_weapon(&"vorlon_fighter_lance").shot_interval_s, "it holds from one shot to the next")


func test_it_takes_its_share_of_the_guns_from_ahead_while_the_ship_fires() -> void:
	assert_eq(_shot(Vector3.FORWARD), 100.0, "down before the first shot")
	cannon.shot_fired.emit(0, Vector3.ZERO)
	var through: float = 100.0 * (1.0 - shield.share)
	assert_almost_eq(_shot(Vector3.FORWARD), through, 1e-6)
	assert_almost_eq(_shot(Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(44.0)), HitInfo.CAUSE_BEAM), through, 1e-6, "a beam 44 degrees off the nose")
	assert_eq(_shot(Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(46.0))), 100.0, "head-on shots only")
	hull.restore()
	cannon.shot_fired.emit(0, Vector3.ZERO)
	assert_eq([_shot(Vector3.RIGHT), _shot(Vector3.BACK)], [100.0, 100.0], "from the side and from behind")
	assert_almost_eq(shield.stopped, 200.0 * shield.share, 1e-6)
	hull.restore()
	assert_false(shield.is_up(), "a hull made whole again starts without it")


func test_a_ram_and_a_blast_get_through_and_it_falls_after_the_last_shot() -> void:
	cannon.shot_fired.emit(0, Vector3.ZERO)
	assert_eq(_shot(Vector3.FORWARD, HitInfo.CAUSE_RAM), 100.0)
	assert_eq(_shot(Vector3.FORWARD, HitInfo.CAUSE_BLAST), 100.0)
	SimClock.advance(shield.hold_s + DT)
	assert_false(shield.is_up())
	assert_eq(_shot(Vector3.FORWARD), 100.0)


## Every craft and ship with one has it that narrow.
func test_each_covers_forty_five_degrees() -> void:
	for asset: String in ["vorlon_fighter", "vorlon_destroyer", "vorlon_heavy_cruiser"]:
		assert_eq(BowShield.of_asset(asset)["half_angle_deg"], 45.0, asset)


func test_a_pilots_stands_while_the_beams_are_held_up_without_a_shot() -> void:
	cannon.switched = true
	cannon.holds = true
	cannon.gather_held.emit()
	assert_true(shield.is_up())
	assert_almost_eq(_shot(Vector3.FORWARD), 100.0 * (1.0 - shield.share), 1e-6)
	assert_eq(int(DamageStore.store.target_state(hull.get_instance_id())[7]) & 16, 16, "the landing knows")
	cannon.holds = false
	assert_false(shield.is_up())
	assert_eq(_shot(Vector3.FORWARD), 100.0)


func test_a_pilots_stands_while_its_beams_are_on() -> void:
	cannon.switched = true
	cannon.on = true
	assert_true(shield.is_up())
	cannon.shot_fired.emit(0, Vector3.ZERO)
	cannon.on = false
	assert_false(shield.is_up(), "switched off, it falls at once")
	assert_eq(_shot(Vector3.FORWARD), 100.0)


func test_the_batch_leaves_the_hits_to_it_and_the_hull_does_not_heal_meanwhile() -> void:
	var store: Object = DamageStore.store
	assert_eq(int(store.target_state(hull.get_instance_id())[7]) & 16, 0)
	store.hull_set_healing(hull.hull.id, 0.01, 0.0, 1.0, 0.0)
	hull.hull.apply(200.0)
	cannon.shot_fired.emit(0, Vector3.ZERO)
	assert_eq(int(store.target_state(hull.get_instance_id())[7]) & 16, 16, "the landing knows")
	for k: int in 6:
		store.capital_heal_step(0.5)
	assert_eq(hull.hull.hp, 200.0)
	SimClock.advance(shield.hold_s + DT)
	_shot(Vector3.RIGHT)
	assert_eq(int(store.target_state(hull.get_instance_id())[7]) & 16, 0, "and that it fell")
