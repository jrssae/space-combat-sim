class_name AiPilotCase
extends GutTest
## The shared setup of the AiPilot tests: a profile with every behaviour weighted, a capability, and builders for a
## perception, a contact and a tick of the pilot, so a test needs no ship and no physics. The thinks are the native brain's,
## on the rows of a hand-built perception (`NativeThink`).

const DT: float = 1.0 / 60.0

var profile: AiProfile
## The host this test's pilots think in.
var native: NativeThink


func before_each() -> void:
	native = NativeThink.new()
	profile = _profile({&"attack": 1.0, &"evade": 1.0, &"retreat": 1.0, &"idle": 1.0})


func _profile(weights: Dictionary) -> AiProfile:
	var pr := AiProfile.new()
	for key: Variant in weights:
		pr.weights[StringName(key)] = float(weights[key])
	pr.tactics = load(BrainFactory.DEFAULT_TACTICS_PATH) as RaiderTactics
	pr.retreat_below = 0.25
	pr.cruise_mps = 100.0
	pr.slashing = false  # these tests read the standard gun run's states (the slashing pass has its own)
	return pr


func _capability() -> ShipCapability:
	var cap := ShipCapability.new()
	cap.a_main = 30.0
	cap.a_retro = 15.0
	cap.a_rcs = Vector2(10.0, 10.0)
	cap.rate_max_rad = Vector3(1.0, 1.0, 1.5)
	return cap


## A perception of a ship at the origin, nose -Z, at rest, with these contacts.
func _p(contacts: Array[Contact] = [], hull: float = 1.0) -> Perception:
	var p := Perception.new()
	p.faction = Factions.EARTH_ALLIANCE
	p.capability = _capability()
	p.muzzle_speed_mps = 1000.0
	p.hull_fraction = hull
	p.contacts = contacts
	p.self_id = 1
	return p


func _contact(id: int, contact_name: String, relation: Factions.Relation, at: Vector3, forward: Vector3 = Vector3.FORWARD,
		velocity: Vector3 = Vector3.ZERO, target_id: int = -1, hull: float = 1.0) -> Contact:
	var c := Contact.new()
	c.id = id
	c.name = contact_name
	c.relation = relation
	c.faction = Factions.RAIDERS if relation == Factions.Relation.HOSTILE else Factions.EARTH_ALLIANCE
	c.position = at
	c.velocity = velocity
	c.forward = forward.normalized()
	c.bounding_radius = 8.0
	c.is_ship = true
	c.hull_fraction = hull
	c.target_id = target_id
	return c


func _tick(pilot: AiPilot, p: Perception, seconds: float = DT) -> PilotCommand:
	var cmd: PilotCommand = null
	for i: int in maxi(1, roundi(seconds / DT)):
		p.now_s += DT  # sim time runs: a new threat counts after the pilot's reaction time
		cmd = _think(pilot, p)
	return cmd


## One think of `pilot` on `p` as it stands.
func _think(pilot: AiPilot, p: Perception, dt: float = DT) -> PilotCommand:
	return native.think(pilot, p, dt)


## A pilot that has only these behaviours.
func _pilot_of(behaviours: Array[AiBehaviour], seed_value: int = 1) -> AiPilot:
	return AiPilot.new(profile, seed_value, behaviours)


## `pilot`'s evade behaviour as its last think left it (read afresh every time: a held one keeps what it was read with).
func _evasion(pilot: AiPilot) -> BehaviourEvade:
	return pilot.behaviour(&"evade") as BehaviourEvade


## What a pilot with only the behaviour `id` scores it, unweighted, after `seconds` of `p` (by default past the time a
## regular pilot takes to notice a threat).
func _raw_score(id: StringName, p: Perception, seconds: float = 0.5) -> float:
	var pilot := _pilot_of([AiBehaviour.new(id)])
	_tick(pilot, p, seconds)
	return pilot.raw_score_of(id)
