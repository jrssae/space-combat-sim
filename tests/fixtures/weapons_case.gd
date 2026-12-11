class_name WeaponsCase
extends TestSteps
## The shared rig of the weapon tests: a plain RigidBody3D standing in for the ship, Marker3D muzzles at the hardpoints
## fixture's positions, a hand-wired PulseCannon, and a controlled clock so rates and lifetimes are exact.

const FIXTURE: String = "res://tests/fixtures/hardpoints_nominal.json"
const DT: float = 1.0 / 60.0
const SPEED_MPS: float = 1000.0
const LIFETIME_S: float = 4.0
const MATERIAL_DIR: String = "res://assets/materials/"

var world: WorldFrame
var projectiles_node: Node3D
var body: RigidBody3D
var muzzle_nodes: Array[Node3D] = []
var muzzle_local: Array[Vector3] = []
var cannon: PulseCannon
var cmd: CombatCommand
var fired_muzzles: Array[int] = []
var fired_times: Array[float] = []

var _saved_clock_s: float = 0.0
var _clock_was_processing: bool = true


func before_each() -> void:
	Projectile.visual_scale = 1.0  # the chase camera draws bolts larger; these tests measure the true size
	_saved_clock_s = SimClock.now()
	_clock_was_processing = SimClock.is_physics_processing()
	SimClock.set_physics_process(false)  # tests advance the clock by hand
	SimClock.reset(100.0)
	fired_muzzles.clear()
	fired_times.clear()

	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles_node = Node3D.new()
	projectiles_node.name = "Projectiles"
	world.add_child(projectiles_node)

	body = _make_body()
	body.transform = Transform3D(Basis.from_euler(Vector3(0.3, 1.2, -0.4)), Vector3(10.0, -20.0, 30.0))
	body.linear_velocity = Vector3(5.0, -3.0, 12.0)
	world.add_child(body)

	var muzzles_data: Array = _read_muzzles()
	muzzle_nodes.clear()
	muzzle_local.clear()
	for entry: Dictionary in muzzles_data:
		var local: Vector3 = _vec3(entry["position"])
		var marker := Marker3D.new()
		marker.name = "Muzzle_%s" % entry["name"]
		marker.position = local
		body.add_child(marker)
		muzzle_nodes.append(marker)
		muzzle_local.append(local)

	cannon = PulseCannon.new()
	cannon.name = "PulseCannon"
	body.add_child(cannon)
	cannon.setup(body, muzzle_nodes, projectiles_node, null, true)
	cannon.projectile_fired.connect(_on_fired)
	cannon.set_physics_process(false)  # tests call step() themselves, except the real-loop test
	cmd = CombatCommand.new()
	cannon.set_combat_command(cmd)


func after_each() -> void:
	SimClock.reset(_saved_clock_s)
	SimClock.set_physics_process(_clock_was_processing)


func _on_fired(muzzle_index: int, _projectile: Projectile) -> void:
	fired_muzzles.append(muzzle_index)
	fired_times.append(SimClock.now())


## A frictionless, gravity-free body with the ship's Newtonian settings (architecture §5.4).
func _make_body() -> RigidBody3D:
	var ship := RigidBody3D.new()
	ship.name = "StandInShip"
	ship.gravity_scale = 0.0
	ship.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	ship.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	ship.linear_damp = 0.0
	ship.angular_damp = 0.0
	ship.can_sleep = false
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	ship.add_child(shape)
	return ship


func _read_muzzles() -> Array:
	var file := FileAccess.open(FIXTURE, FileAccess.READ)
	assert_not_null(file, "fixture opens")
	var data: Variant = JSON.parse_string(file.get_as_text())
	assert_true(data is Dictionary, "fixture is a JSON object")
	var muzzles: Array = (data as Dictionary)["muzzles"]
	assert_eq(muzzles.size(), 2, "the fixture has two muzzles")
	return muzzles


static func _vec3(value: Variant) -> Vector3:
	var parts: Array = value
	return Vector3(float(parts[0]), float(parts[1]), float(parts[2]))


func _vec_tol(tol: float) -> Vector3:
	return Vector3(tol, tol, tol)


## One 1/60 s tick: the clock moves on, then the cannon steps at the new time.
func _tick() -> void:
	SimClock.advance(DT)
	cannon.step(SimClock.now())


func _bolts() -> Array[Projectile]:
	var found: Array[Projectile] = []
	for child: Node in projectiles_node.get_children():
		if child is Projectile and not child.is_queued_for_deletion():
			found.append(child as Projectile)
	return found


## One tick with `weapon_next` pressed (and the trigger as it is), then released.
func _press_weapon_next() -> void:
	cmd.weapon_next = true
	cannon.set_combat_command(cmd)
	_tick()
	cmd.weapon_next = false
	cannon.set_combat_command(cmd)


func _hold_fire_for(seconds: float) -> void:
	cmd.fire = true
	cannon.set_combat_command(cmd)
	for i: int in roundi(seconds / DT):
		_tick()
