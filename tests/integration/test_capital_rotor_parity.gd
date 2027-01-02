extends GutTest
## The turning pieces of real capitals (drums, and guns that turn) stand where the GDScript path stood them, before the core took
## the turn over: ten seconds at 60 Hz of hulls that fly and spin, a player who comes near and leaves, and a stretch in which the
## hull is shrunk in a jump vortex. The recording (`tests/fixtures/parity/capital_rotors.json`) was taken from that path, which is
## gone; recording again takes the core's own answers, so do it only on purpose.

const FILE: String = "capital_rotors"
const DELTA: float = 1.0 / 60.0
const TICKS: int = 600
const EVERY: int = 30
const TYPES: Array[StringName] = [&"ea_omega", &"ea_asimov", &"capital_test_cruiser", &"centauri_primus"]
## Pieces compared per ship, enough for a turret and its housing on each side.
const PIECES: int = 6
## The Omega's turrets had no bodies of their own when it was recorded: its drum alone.
const PIECES_OF: Dictionary[StringName, int] = {&"ea_omega": 1}
const NEAR_M: float = 2000.0
## Shrunk from the first of these ticks to the second.
const SHRUNK := Vector2i(300, 360)
const OUT_OF_THE_WAY := Vector3(0.0, 90000.0, 0.0)

var tw: TierWorld
var _saved: Dictionary = {}
var _near_backup: float = 2000.0


func before_each() -> void:
	_saved = TierWorld.save_settings()
	_near_backup = float(Settings.get_value(&"ai_think_near_m"))
	Factions.reset()
	TierWorld.set_tier(0.0)
	Settings.set_value(&"ai_think_near_m", NEAR_M)
	tw = TierWorld.new()
	tw.build(self, 0, 0)


func after_each() -> void:
	tw.free_world()
	TierWorld.restore_settings(_saved)
	Settings.set_value(&"ai_think_near_m", _near_backup)
	Factions.reset()


# Where the hull is and how it moves on tick `k`: smooth, and of plain arithmetic, so every machine makes the same.
static func _fly(ship: CapitalShip, k: int) -> void:
	var t: float = float(k) / float(TICKS)
	ship.global_transform = Transform3D(Basis(Quaternion(0.3 + t, -0.8 * t, 0.5 - t, 1.0 - 0.4 * t).normalized()),
			Vector3(120.0 + 900.0 * t, -40.0 * t, -300.0 - 2500.0 * t * t))
	ship.linear_velocity = Vector3(30.0, 5.0 - 10.0 * t, -80.0 * t)
	ship.angular_velocity = Vector3(0.02 * t, 0.05, -0.03 + 0.06 * t) if k % 100 != 0 else Vector3.ZERO


# One ship's run: its pieces' turn, whether each moves in Jolt, and every `EVERY`th tick where each stands.
func _run(type: StringName) -> Dictionary:
	var ship: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "EAS Agamemnon", Vector3.ZERO)
	assert_not_null(ship, "run scripts/gen_assets.sh, then import")
	if ship == null:
		return {}
	tw.world.spawn(ship, tw.world.to_universe(Vector3.ZERO))
	var pieces: Array[CapitalRotor] = ship.rotors.slice(0, PIECES_OF.get(type, PIECES))
	var turns: Array = []
	var moving := PackedInt32Array()
	var poses: Array = []
	for k: int in TICKS:
		_fly(ship, k)
		tw.player.ship.global_position = ship.global_position + Vector3(0.0, 1500.0 + 8.0 * absf(float(k - 250)), 0.0)
		for i: int in ship.gun_pairs.size():
			ship.gun_pairs[i].aimed = Vector2(0.01 * float(k) - 2.0 + 0.1 * float(i), 0.001 * float(k % 400))
		if k == SHRUNK.x or k == SHRUNK.y:
			for rotor: CapitalRotor in ship.rotors:
				rotor.shrink(0.5 if k == SHRUNK.x else 1.0)
		_step(ship)
		var mask: int = 0
		for i: int in pieces.size():
			mask |= int(pieces[i].moving) << i
		moving.append(mask)
		if k % EVERY == EVERY - 1:
			for rotor: CapitalRotor in pieces:
				var at: Transform3D = rotor.global_transform
				turns.append(rotor.angle)
				poses.append([at.basis.x, at.basis.y, at.basis.z, at.origin])
	ship.leave_play()
	ship.global_position = OUT_OF_THE_WAY
	ship.free()
	return {"turns": turns, "moving": moving, "poses": poses}


# One tick of the ship's turning pieces.
func _step(ship: CapitalShip) -> void:
	CapitalRotorRows.turn_on(tw.sim.core, [ship], DELTA)


func test_the_pieces_stand_where_the_old_path_stood_them() -> void:
	for type: StringName in TYPES:
		var ran: Dictionary = _run(type)
		if ran.is_empty():
			continue
		var want: Dictionary = await ParityFixture.expected(FILE, type, func() -> Dictionary: return ran)
		var got: Dictionary = ParityFixture.encode(ran)
		assert_eq(got["moving"], want["moving"], "%s: in Jolt on the same ticks" % type)
		assert_gt((want["poses"] as Array).size(), 0)
		assert_eq((got["poses"] as Array).size(), (want["poses"] as Array).size())
		assert_eq(got["turns"], want["turns"], "%s: the same turns" % type)
		var off: int = 0
		var worst: float = 0.0
		for i: int in (want["poses"] as Array).size():
			for c: int in 4:
				for a: int in 3:
					var by: float = absf(float(got["poses"][i][c][a]) - float(want["poses"][i][c][a]))
					off += int(by != 0.0)
					worst = maxf(worst, by)
		gut.p("%s: %d numbers off, the worst by %.9f" % [type, off, worst])
		assert_lt(worst, 1.2e-7, "%s: every pose the same, bar a last bit the C runtime's cosine rounded the other way" % type)
		assert_lt(off, (want["poses"] as Array).size(), "%s: and hardly ever that" % type)
