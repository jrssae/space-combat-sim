extends SceneTree
## Same seeded pile-up of rigid bodies on each engine build: a trajectory digest and contact counts, no game code.
var bodies: Array[RigidBody3D] = []
var tick := 0
var contacts := 0
var digests := PackedStringArray()

func _initialize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 24:
		var b := RigidBody3D.new()
		b.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		b.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		b.gravity_scale = 0.0
		b.contact_monitor = true
		b.max_contacts_reported = 8
		var s := CollisionShape3D.new()
		if i % 2 == 0:
			var box := BoxShape3D.new(); box.size = Vector3(4, 2, 8); s.shape = box
		else:
			var cap := CapsuleShape3D.new(); cap.radius = 1.5; cap.height = 6; s.shape = cap
		b.add_child(s)
		b.mass = 10.0
		var p := Vector3(rng.randf_range(-4000, 4000), rng.randf_range(-4000, 4000), rng.randf_range(-4000, 4000))
		b.position = p
		b.linear_velocity = Vector3(rng.randf(), rng.randf(), rng.randf()) * 5.0
		b.angular_velocity = Vector3(rng.randf(), rng.randf(), rng.randf())
		root.add_child(b)
		bodies.append(b)

func _physics_process(_delta: float) -> bool:
	for b in bodies:
		b.apply_central_force(Vector3(1, -2, 3))   # a pull to the middle, re-applied each tick as the game's thrust is
		contacts += b.get_contact_count()
	tick += 1
	if tick % 150 == 0:
		var parts := PackedStringArray()
		for b in bodies:
			parts.append(var_to_str(b.global_transform))
		digests.append("%d:%s" % [tick, "|".join(parts).sha256_text().substr(0, 12)])
	if tick >= 600:
		print("ENGINE ", Engine.get_version_info().string, " ", ProjectSettings.get_setting("physics/3d/physics_engine"))
		var fa := FileAccess.open(OS.get_environment("OUT"), FileAccess.WRITE)
		for b in bodies: fa.store_line(var_to_str(b.global_transform) + " " + var_to_str(b.angular_velocity) + " " + var_to_str(b.linear_velocity))
		fa.close()
		print("DIGESTS ", " ".join(digests), " contacts ", contacts, " body0 ", bodies[0].global_position)
		return true
	return false
