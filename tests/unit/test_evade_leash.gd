extends GutTest
## The evasion's leash, in the native brain on hand-built perceptions: a wingman evading farther than `AiContext.leash_m`
## from its lead breaks toward the lead instead of on away, is let off only well inside, follows the wing's link when the
## lead is out of sight, and without a leash evades as it always did.

const DT: float = 1.0 / 60.0
const LEADER_ID: int = 2
const OWN_VELOCITY := Vector3(0.0, 0.0, -100.0)
const LEAD_VELOCITY := Vector3(0.0, 0.0, -80.0)

var _native: NativeThink


func before_each() -> void:
	_native = NativeThink.new()


func _contact(id: int, relation: Factions.Relation, at: Vector3, velocity: Vector3) -> Contact:
	var c := Contact.new()
	c.id = id
	c.name = "C%d" % id
	c.relation = relation
	c.faction = Factions.RAIDERS if relation == Factions.Relation.HOSTILE else Factions.EARTH_ALLIANCE
	c.position = at
	c.velocity = velocity
	c.forward = Vector3.FORWARD
	c.is_ship = true
	c.bounding_radius = 8.0
	return c


# A wingman of `LEADER_ID` on a `leash_m` leash that can only evade or idle.
func _wingman(leash_m: float) -> AiPilot:
	var pilot := AiPilot.new(AiProfile.new(), 11, [BehaviourEvade.new(), AiBehaviour.new(&"idle")])
	pilot.context.leader_id = LEADER_ID
	pilot.context.leash_m = leash_m
	return pilot


# A second at the origin flying -z, the lead `lead_off` away (null: out of sight), with a hostile 600 m astern and its nose
# on the pilot (`chased`); returns the last think's wish.
func _evade(pilot: AiPilot, lead_off: Variant, from_s: float = 0.0, chased: bool = true) -> Vector3:
	var contacts: Array[Contact] = []
	if chased:
		contacts.append(_contact(9, Factions.Relation.HOSTILE, Vector3(0.0, 0.0, 600.0), OWN_VELOCITY))
	if lead_off != null:
		contacts.append(_contact(LEADER_ID, Factions.Relation.FRIENDLY, lead_off as Vector3, LEAD_VELOCITY))
	var cap := ShipCapability.new()
	cap.a_main = 30.0
	cap.a_retro = 15.0
	cap.a_rcs = Vector2(10.0, 10.0)
	for k: int in 60:
		var p := Perception.new()
		p.faction = Factions.EARTH_ALLIANCE
		p.capability = cap
		p.velocity = OWN_VELOCITY
		p.now_s = from_s + float(k) * DT
		p.self_id = 1
		p.contacts = contacts
		_native.think(pilot, p, DT)
	assert_eq(pilot.current.id, &"evade" if chased else &"idle")
	return pilot.desired_velocity


# On the leash the wish rides on the lead's motion (-z 80) with 150 m/s toward it (-x) and a 100 m/s jink across the line of
# fire (in x and y); off it, on the course the evasion began on (-z 100) with only the jink.
func _assert_leashed(wish: Vector3, text: String) -> void:
	assert_lt(wish.x, -45.0, "toward its lead: " + text)
	assert_almost_eq(wish.z, LEAD_VELOCITY.z, 0.5, "riding on the lead's motion: " + text)


func _assert_free(wish: Vector3, course_z: float, text: String) -> void:
	assert_lte(absf(wish.x), 100.5, "only the jink: " + text)
	assert_almost_eq(wish.z, course_z, 0.5, "its course: " + text)


func test_past_the_leash_the_evasion_breaks_toward_the_lead() -> void:
	_assert_leashed(_evade(_wingman(2500.0), Vector3(-3000.0, 0.0, 0.0)), "3 km from its lead on a 2.5 km leash")


func test_without_a_leash_or_inside_it_the_evasion_is_as_it_was() -> void:
	var free: Vector3 = _evade(_wingman(0.0), Vector3(-3000.0, 0.0, 0.0))
	_assert_free(free, OWN_VELOCITY.z, "no leash")
	var inside: Vector3 = _evade(_wingman(2500.0), Vector3(-2000.0, 0.0, 0.0))
	_assert_free(inside, OWN_VELOCITY.z, "2 km out on a 2.5 km leash")
	assert_eq(inside, free, "the same seed jinks the same way with and without the leash")


func test_the_leash_lets_go_only_well_inside() -> void:
	var pilot := _wingman(2500.0)
	_assert_leashed(_evade(pilot, Vector3(-3000.0, 0.0, 0.0)), "3 km out")
	_assert_leashed(_evade(pilot, Vector3(-2000.0, 0.0, 0.0), 1.0), "not let off at the leash's edge")
	_assert_free(_evade(pilot, Vector3(-1000.0, 0.0, 0.0), 2.0), LEAD_VELOCITY.z, "let off under half the leash, on its lead's motion")


func test_a_lead_out_of_sight_is_followed_on_the_wings_link() -> void:
	var pilot := _wingman(2500.0)
	pilot.context.leader_link_position = UniversePos.new(-7000.0, 0.0, 0.0)
	pilot.context.leader_link_velocity = LEAD_VELOCITY
	_assert_leashed(_evade(pilot, null), "7 km from where the link puts its lead")
	_assert_free(_evade(_wingman(2500.0), null), OWN_VELOCITY.z, "no lead and no link: nothing to come back to")


func test_a_new_evasion_starts_off_the_leash() -> void:
	var pilot := _wingman(2500.0)
	_assert_leashed(_evade(pilot, Vector3(-3000.0, 0.0, 0.0)), "3 km out")
	_evade(pilot, Vector3(-2000.0, 0.0, 0.0), 1.0, false)
	_assert_free(_evade(pilot, Vector3(-2000.0, 0.0, 0.0), 2.0), OWN_VELOCITY.z, "a new evasion 2 km out")
