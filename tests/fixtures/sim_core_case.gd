class_name SimCoreCase
extends GutTest
## The shared world of the native core's tests: light bodies (a rigid body with a `Targetable` and a `Damageable`, props,
## a hull without a marker, bolts), a seeded crowd of them and the row comparison. Setup and teardown keep the settings and
## the contact scan's statics as they were.

const ROWS_COMPARED: Array[String] = ["_body_ids", "_ids", "_names", "_factions", "_positions", "_velocities", "_forwards",
		"_ups", "_radii", "_is_ship", "_kinds"]
const FIXTURE: String = "sim_core"
const SPEC_PATH: String = "res://assets/ships/starfury_aurora.tres"
const PROJECTILE_SCENE: PackedScene = preload("res://src/weapons/projectile.tscn")
const SIDES: Array[StringName] = [Factions.RAIDERS, Factions.EARTH_ALLIANCE, Factions.NEUTRAL, &"drifters"]
const SETTINGS: Array[StringName] = [&"fuel_unlimited", &"friendly_fire"]

var world: WorldFrame
var projectiles: Node3D
var _saved: Dictionary = {}


func before_each() -> void:
	for key: StringName in SETTINGS:
		_saved[key] = Settings.get_value(key)
	Settings.set_value(&"fuel_unlimited", true)
	Settings.set_value(&"friendly_fire", false)  # the parity recordings were made with it off (M7-T47 made it the default)
	Factions.reset()
	ContactScan.invalidate()
	ContactScan.clear_statics()
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)


func after_each() -> void:
	ContactScan.clear_statics()
	ContactScan.invalidate()
	for key: StringName in SETTINGS:
		Settings.set_value(key, _saved[key])
	Factions.reset()


# --- the world ---------------------------------------------------------------------------------------------------------


# A rigid body with a marker and a hull, as `ShipAssembly` builds them (without the rest of a ship).
func _body(at: Vector3, faction: StringName, label: String, radius: float = 12.0, marker: Targetable = null) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.freeze = true
	world.add_child(body)
	body.add_to_group(WorldFrame.SHIFTABLE_GROUP)
	body.global_transform = Transform3D(PortableBasis.from_euler(Vector3(at.x * 0.001, at.y * 0.002, at.z * 0.003)), at)
	body.linear_velocity = Vector3(at.z * 0.01, -at.x * 0.01, 3.0)
	body.angular_velocity = Vector3(at.y * 0.0001, 0.01, -at.x * 0.0001)
	var hull := Damageable.new()
	hull.faction = faction
	hull.bounding_radius = radius
	body.add_child(hull)
	var t: Targetable = marker if marker != null else Targetable.new()
	t.name = "Targetable"
	t.display_name = label
	t.faction = faction
	body.add_child(t)
	return body


# A prop: a plain node with a marker that drifts (its velocity on the marker) and a hull.
func _prop(at: Vector3, label: String) -> Node3D:
	var prop := Node3D.new()
	world.add_child(prop)
	prop.add_to_group(WorldFrame.SHIFTABLE_GROUP)
	prop.global_position = at
	var hull := Damageable.new()
	hull.bounding_radius = 3.0
	prop.add_child(hull)
	var t := Targetable.new()
	t.display_name = label
	t.velocity = Vector3(0.5, 0.0, -0.25)
	prop.add_child(t)
	return prop


# A rigid body with a hull and no marker (a drone).
func _drone(at: Vector3) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.freeze = true
	world.add_child(body)
	body.add_to_group(WorldFrame.SHIFTABLE_GROUP)
	body.global_position = at
	body.linear_velocity = Vector3(1.0, 2.0, 3.0)
	var hull := Damageable.new()
	hull.faction = Factions.RAIDERS
	hull.bounding_radius = 4.0
	body.add_child(hull)
	return body


# A bolt as the game launches it: at `at` along `velocity`, with no step behind it yet (`last_step` is zero until its first
# `_physics_process`, §15.3); `flown` gives it one tick of flight, as `_physics_process` would.
func _bolt(at: Vector3, velocity: Vector3, faction: StringName, shooter_id: int, kind: StringName = Projectile.KIND_BOLT,
		flown: bool = false) -> Projectile:
	var bolt := PROJECTILE_SCENE.instantiate() as Projectile
	bolt.faction = faction
	bolt.shooter_id = shooter_id
	bolt.damage = 5.0
	projectiles.add_child(bolt)
	bolt.set_kind(kind)
	bolt.launch(at, velocity, 0.0)
	if flown:
		_fly(bolt)
	return bolt


# One tick of a bolt's flight by hand, as `Projectile._physics_process` does it.
func _fly(bolt: Projectile) -> void:
	bolt.last_step = bolt.velocity * (1.0 / 60.0)
	bolt.global_position += bolt.last_step


# A hull killed where it stands (the `destroyed` signal fires; nothing hides the body here).
func _kill(body: Node3D) -> void:
	var hull: Damageable = Damageable.of(body)
	hull.apply_hit(HitInfo.new(body.get_instance_id(), 0, &"", hull.hull.max_hp, body.global_position, Vector3.ZERO, 0.0))


func _park(body: Node3D) -> void:
	body.visible = false
	body.process_mode = Node.PROCESS_MODE_DISABLED


func _unpark(body: Node3D) -> void:
	body.process_mode = Node.PROCESS_MODE_INHERIT
	body.visible = true


# A seeded crowd of every sort of body, some of them parked, some rocks and mines as static rows, and bolts among them.
func _crowd(rng: RandomNumberGenerator, n: int, bolts: int = 0, statics: int = 0) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for i: int in n:
		var at := Vector3(rng.randf_range(-6000.0, 6000.0), rng.randf_range(-2000.0, 2000.0), rng.randf_range(-6000.0, 6000.0))
		var roll: float = rng.randf()
		var body: Node3D
		if roll < 0.08:
			body = _prop(at, "BUOY %d" % i)
		elif roll < 0.14:
			body = _drone(at)
		elif roll < 0.22:
			var marker := Targetable.new()
			marker.kind = [Targetable.Kind.CAPITAL, Targetable.Kind.PROP, Targetable.Kind.TURRET,
					Targetable.Kind.SHIP][rng.randi_range(0, 3)]
			body = _body(at, SIDES[rng.randi_range(0, 3)], "KIND %d" % i, rng.randf_range(5.0, 600.0), marker)
		else:
			body = _body(at, SIDES[rng.randi_range(0, 3)], "SHIP %d" % i, rng.randf_range(5.0, 30.0))
		if rng.randf() < 0.15:
			_park(body)
		out.append(body)
	for s: int in statics:
		var at := Vector3(rng.randf_range(-6000.0, 6000.0), rng.randf_range(-2000.0, 2000.0), rng.randf_range(-6000.0, 6000.0))
		var mine: bool = rng.randf() < 0.3
		ContactScan.register_static(900000 + s, at, 50.0 if mine else rng.randf_range(20.0, 200.0),
				BodyKind.MINE if mine else BodyKind.STATIC, SIDES[rng.randi_range(0, 3)] if mine else Factions.NEUTRAL, world)
	for b: int in bolts:
		# Some bolts about to reach a body (a pair for the sweep), the rest well off it.
		var near: Node3D = out[rng.randi_range(0, out.size() - 1)]
		var spread: float = 20.0 if b % 2 == 0 else 200.0
		var at: Vector3 = near.global_position + Vector3(rng.randf_range(-spread, spread), rng.randf_range(-spread, spread),
				rng.randf_range(-spread, spread))
		var velocity: Vector3 = (near.global_position - at).normalized() * rng.randf_range(300.0, 900.0)
		var kind: StringName = Projectile.KIND_MISSILE if rng.randf() < 0.1 else Projectile.KIND_BOLT
		# Half the bolts have flown a tick, the rest are on their launch tick (no step behind them yet).
		_bolt(at, velocity, SIDES[rng.randi_range(0, 3)], out[rng.randi_range(0, out.size() - 1)].get_instance_id(), kind,
				b % 4 < 2)
	return out


func _core() -> SimCore:
	var core: SimCore = SimCore.attach(world)
	assert_not_null(core, "a core attaches to the world (%s)" % NativeLib.version(SimCore.NATIVE_CLASS))
	return core


# Fails, naming the first difference, unless both scans hold the same rows bit for bit.
func _assert_same_rows(a_scan: ContactScan, b_scan: ContactScan, label: String) -> void:
	for field: String in ROWS_COMPARED:
		var a: Variant = a_scan.get(field)
		var b: Variant = b_scan.get(field)
		if a == b:
			continue
		var first: int = -1
		for i: int in mini(a.size(), b.size()):
			if a[i] != b[i]:
				first = i
				break
		fail_test("%s: %s differs (sizes %d and %d, first at row %d: %s against %s)" % [label, field, a.size(), b.size(),
				first, str(a[first]) if first >= 0 else "", str(b[first]) if first >= 0 else ""])
		return
	pass_test("%s: the same rows" % label)


static func _ids(contacts: Array[Contact]) -> PackedInt64Array:
	var out := PackedInt64Array()
	for c: Contact in contacts:
		out.append(c.id)
	return out
