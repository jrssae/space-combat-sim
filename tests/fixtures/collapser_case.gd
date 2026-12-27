class_name CollapserCase
extends TestSteps
## The shared steps of the tests of the battlecrab's jump point collapser: a bare World with a generated battlecrab that stays where it is, a
## cruiser of the other side that opens its own point, and a watch on the ball, the hit and the collapse.

const CRAB: StringName = &"shadow_battlecrab"
const SPEED_UP: float = 4.0

var world: WorldFrame
var pool: JumpPointPool
var crab: CapitalShip
var enemy: BoxCapital
var collapser: JumpCollapser
## When things happened, s of the sim's time: "fired", "hit", "collapsed".
var at_s: Dictionary = {}


func before_each() -> void:
	ContactScan.invalidate()
	at_s = {}
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	pool = JumpPointPool.new()
	pool.world = world
	world.add_child(pool)
	pool.prepare(4)
	VortexTransits.attach(world)
	CarrierJumps.attach(world)
	collapser = JumpCollapser.attach(world)
	collapser.fired.connect(func(_ship: CapitalShip, _vortex: JumpVortex) -> void: _note("fired"))
	collapser.hit.connect(func(_vortex: JumpVortex) -> void: _note("hit"))
	collapser.collapsed.connect(func(_vortex: JumpVortex, _killed: int) -> void: _note("collapsed"))


func _note(what: String) -> void:
	at_s[what] = SimClock.now()


# A battlecrab at `at` that holds still, and an enemy cruiser at the origin with its nose along -Z.
func _scene(at: Vector3, enemy_side: StringName = Factions.EARTH_ALLIANCE) -> void:
	crab = CapitalShip.create(CRAB, &"shadows", "CRAB", Vector3.ZERO)
	assert_not_null(crab, "the battlecrab is generated (scripts/gen_assets.sh)")
	world.spawn(crab, world.to_universe(at), Basis.IDENTITY)
	crab.set_course(Vector3.ZERO, Vector3.ZERO)
	enemy = BoxCapital.create(&"cruiser", enemy_side, "CRUISER", Vector3.ZERO)
	world.spawn(enemy, world.to_universe(Vector3.ZERO), Basis.IDENTITY)


# The cruiser's own departure point, its mouth `ahead_m` before it.
func _open_point(ahead_m: float) -> JumpVortex:
	var xform := Transform3D(Basis.looking_at(Vector3.BACK, Vector3.UP), enemy.global_position + Vector3(0.0, 0.0, -ahead_m))
	var point: JumpVortex = pool.open_with(xform, VortexFit.new(150.0, 400.0), JumpVortex.Direction.DEPARTURE, JumpPointPool.BY_RULE, enemy)
	assert_not_null(point)
	point.hold_range_m = 1.0e6  # it does not drift out of range here
	return point


# Runs `seconds` of the sim's time, faster, or until `done`.
func _fly(seconds: float, done: Callable = Callable()) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	# Half a tick short: the clock is a sum of ticks, so a wait of whole ticks could end one sooner or later by its rounding.
	while SimClock.now() - t0 < seconds - 0.5 / 60.0 and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


func _until(what: String, most_s: float = 40.0) -> void:
	await _fly(most_s, func() -> bool: return at_s.has(what))


func _vein_glow() -> float:
	var most: float = 0.0
	for node: Node in crab.find_children("*", "MeshInstance3D", true, false):
		var level: Variant = (node as MeshInstance3D).get_instance_shader_parameter(ShadowSkinMaterial.VEIN_GLOW)
		most = maxf(most, float(level) if level != null else 0.0)
	return most
