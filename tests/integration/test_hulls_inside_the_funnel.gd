extends GutTest
## No part of a big hull is ever drawn outside the funnel it flies: not through its wall, not behind its base, at any moment from
## the mouth to the ring and from the ring until the stern is out, by a ship's own point and by the gate, fins and all.

const SLICE_M: float = 20.0
const SECTORS: int = 12
## The speed it flies on at once out of the mouth, m/s.
const OUT_MPS: float = 100.0
## Closer to the glowing wall than the eye tells, as a share of the mouth's radius.
const TOUCHES: float = 0.01

var world: WorldFrame
var transits: VortexTransits
var vortex: JumpVortex = null
var _hull := PackedVector3Array()
var _worst: float = 0.0
var _worst_at: String = ""


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	transits = VortexTransits.attach(world)


func after_each() -> void:
	Engine.physics_ticks_per_second = 60
	Engine.time_scale = 1.0
	Engine.max_physics_steps_per_frame = 8


func _capitals() -> Array[StringName]:
	var out: Array[StringName] = []
	for type: String in DirAccess.get_directories_at("res://assets/generated"):
		if FileAccess.file_exists("res://assets/generated/%s/hardpoints.json" % type) and ShipCatalog.data().has(StringName(type)) \
				and ShipCatalog.data().role(StringName(type)) == &"capital":
			out.append(StringName(type))
	return out


# The hull as drawn, in `cap`'s frame: of each slice along it the farthest points round it.
func _outline(cap: CapitalShip) -> PackedVector3Array:
	var far: Dictionary = {}
	for node: Node in cap.find_children("*", "MeshInstance3D", true, false):
		var drawn := node as MeshInstance3D
		if drawn.mesh == null or not drawn.is_visible_in_tree():
			continue
		var into: Transform3D = cap.global_transform.affine_inverse() * drawn.global_transform
		for s: int in drawn.mesh.get_surface_count():
			var points: PackedVector3Array = into * (drawn.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			for at: Vector3 in points:
				var key := Vector2i(floori(at.z / SLICE_M), floori((atan2(at.y, at.x) + PI) / TAU * SECTORS))
				var best: Vector3 = far.get(key, Vector3.ZERO)
				if at.x * at.x + at.y * at.y >= best.x * best.x + best.y * best.y:
					far[key] = at
	return PackedVector3Array(far.values())


# How far outside the drawn funnel the hull is now, as a share of the mouth's radius (0 or less: inside), beside the wall or behind the base.
func _outside(cap: CapitalShip) -> float:
	var scale_now: float = transits.scale_of(cap)
	if scale_now <= VortexTransit.HELD_SCALE or not cap.visible:
		return 0.0  # waiting, as good as gone
	var into: Transform3D = vortex.true_frame().affine_inverse() * cap.global_transform * Transform3D(Basis.from_scale(Vector3.ONE * scale_now), Vector3.ZERO)
	var shown: float = vortex.shape().shown if vortex.funnel.visible else 0.0
	var deep_m: float = vortex.funnel.scale.z
	var pinned: bool = vortex.age_s < vortex.timing.close_from_s
	var axes: Vector2 = vortex.fit.semi_axes()
	var rim_z: float = VortexTransit.depth_share_at(shown)
	var out: float = -1.0
	for p: Vector3 in _hull:
		var at: Vector3 = into * p
		if at.z <= 0.0:
			continue
		var q: float = Vector2(at.x / axes.x, at.y / axes.y).length()
		var z: float = at.z / deep_m
		if pinned:
			z = rim_z + z * (1.0 - rim_z)  # its rim stays in the mouth's plane while it unfolds
		var wall: float = minf(VortexTransit.radius_share_at(z), shown) if z < 1.0 else 0.0
		out = maxf(out, q - wall if z < 1.0 else maxf(q, (z - 1.0) * deep_m / axes.y))
	return out


func _note(cap: CapitalShip, what: String) -> void:
	var out: float = _outside(cap)
	if out > _worst:
		_worst = out
		_worst_at = "%s, middle %.0f m deep, scale %.2f, age %.2f, %s" % [what, (vortex.true_frame().affine_inverse() * cap.global_position).z,
				transits.scale_of(cap), vortex.age_s, vortex.phase_name()]


func _passage(type: StringName, at_gate: bool, arriving: bool, seconds: float) -> void:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), Vector3.ZERO)
	world.spawn(cap, world.to_universe(Vector3.ZERO), Basis.IDENTITY)
	await get_tree().physics_frame
	_hull = _outline(cap)
	var fit: VortexFit = VortexFit.for_gate(_gate_points()) if at_gate else VortexFit.for_ship(cap.widest_m(), cap.length_m())
	vortex = JumpVortex.create({}, not at_gate, false)
	world.add_child(vortex)
	_worst = 0.0
	_worst_at = ""
	var forward: Basis = Basis.IDENTITY if arriving else Basis(Vector3.UP, PI)
	vortex.open_at(Transform3D(forward, Vector3.ZERO), fit, JumpVortex.Direction.ARRIVAL if arriving else JumpVortex.Direction.DEPARTURE, 1.0)
	var done: Array[bool] = [false]
	if arriving:
		transits.begin_arrival(cap, vortex, Vector3.ZERO, Vector3(0.0, 0.0, -OUT_MPS), true, seconds)
	else:
		cap.global_position = Vector3(0.0, 0.0, 6000.0)
		while not vortex.is_open_for(JumpVortex.Direction.DEPARTURE):
			await get_tree().physics_frame
		cap.global_position = vortex.true_frame().origin
		transits.begin_departure(cap, vortex, func(_b: Node3D) -> void: done[0] = true, seconds)
	var began: float = SimClock.now()
	while not done[0] and SimClock.now() - began < 60.0 and vortex.is_active():
		await get_tree().physics_frame
		await get_tree().physics_frame
		vortex.update_visuals()
		if done[0]:
			break
		_note(cap, "%s %s %s" % [type, "gate" if at_gate else "point", "out" if arriving else "in"])
		if arriving and not transits.is_passing(cap) and (vortex.true_frame().affine_inverse() * cap.global_position).z < -cap.half_extents().z:
			break
	gut.p("room %-24s %-5s %-3s %.1f s: worst %.3f of the radius (%.0f m) %s" % [type, "gate" if at_gate else "point", "out" if arriving else "in",
			SimClock.now() - began, _worst, _worst * fit.mouth_radius_m, _worst_at])
	assert_lt(_worst, TOUCHES, _worst_at)
	vortex.stop()
	world.remove_child(cap)
	cap.free()


func _gate_points() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://assets/generated/jumpgate/hardpoints.json"))


func _run(at_gate: bool, arriving: bool, seconds: float) -> void:
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	Engine.max_physics_steps_per_frame = 32
	var tried: int = 0
	for type: StringName in _capitals():
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), Vector3.ZERO)
		var jumps: bool = cap != null and (GateFit.of_capital(cap).refusal(VortexFit.for_gate(_gate_points())).is_empty() if at_gate else cap.can_open_jump_point())
		if cap != null:
			cap.free()
		if jumps:
			tried += 1
			await _passage(type, at_gate, arriving, seconds)
	assert_gte(tried, 6, "the hulls are generated (scripts/gen_assets.sh)")


func test_into_its_own_point() -> void:
	await _run(false, false, CapitalWithdraw.PASSAGE_S)


func test_out_of_its_own_point() -> void:
	await _run(false, true, 0.0)


func test_into_a_gate() -> void:
	await _run(true, false, GateJump.SWALLOW_S)


func test_out_of_a_gate() -> void:
	await _run(true, true, GateJump.BURST_OUT_S)
