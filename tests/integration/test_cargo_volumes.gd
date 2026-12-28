extends TierHandoverCase
## A box off a cargo vessel's hull leaves nothing behind to hit: bolts, bodies and the hull's own bounds meet what is aboard, box by
## box, and a box set back on is hit again. Real pooled ships in a real world.

const START: Vector3 = Vector3(-3000.0, 0.0, 6000.0)
const HULLS: Array[StringName] = [&"saturn_3_freighter", &"saturn_4_transport", &"saturn_4_tanker", &"saturn_8_transport",
		&"saturn_8_tanker", &"brakiri_bokmai"]

var resolver: HitResolver
var hits: Array[HitInfo] = []


func before_each() -> void:
	super.before_each()
	hits.clear()
	resolver = HitResolver.new()
	add_child_autofree(resolver)
	resolver.set_physics_process(false)
	resolver.hit_resolved.connect(func(info: HitInfo) -> void: hits.append(info))


func _vessel(type: StringName) -> Ship:
	if not Hardpoints.load_file(ShipCatalog.spec_for(type).hardpoints_path()).valid:
		pending("%s is not generated (scripts/gen_assets.sh)" % type)
		return null
	if pool.free_count(type) == 0:
		pool.prepare(type, 1)
	var c: Combatant = pool.acquire("VESSEL", world.to_universe(START), Basis.IDENTITY, Vector3.ZERO, IdleBrain.new(), type)
	c.damageable.invulnerable = true
	return c.ship


func _put_on(ship: Ship, boxes: PackedStringArray) -> void:
	StationCall.record_blocks(ship, boxes)
	StationCall.show(ship)


# A point well inside each box of `ship`'s hull, World: below its middle, clear of a Bokmai's spindle, which stays.
static func _insides(ship: Ship) -> Dictionary:
	var out: Dictionary = {}
	for entry: Dictionary in FreighterCargo.chunk_boxes(ship):
		if FreighterCargo.is_cargo(String(entry["name"])) or CargoPods.of(ship) != null and FreighterCargo.cargo_names(ship).has(entry["name"]):
			var box: AABB = entry["box"]
			out[entry["name"]] = ship.global_transform * (box.get_center() + Vector3(0.0, -0.3 * box.size.y, 0.0))
	return out


# Whether a bolt flying 1 m through `at` hits the hull.
func _bolt_hits(ship: Ship, at: Vector3) -> bool:
	var bolt := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	projectiles.add_child(bolt)
	var weapon := WeaponSpec.new()
	weapon.damage = 10.0
	bolt.configure(weapon)
	bolt.shooter_id = 0
	bolt.faction = Factions.RAIDERS
	bolt.launch(at - Vector3(0.0, 0.5, 0.0), Vector3(0.0, 60.0, 0.0), SimClock.now())
	bolt.set_physics_process(false)
	var before: int = hits.size()
	bolt._physics_process(1.0 / 60.0)
	resolver.resolve(1.0 / 60.0)
	bolt.queue_free()
	return hits.size() > before


# Whether a body at `at` touches the hull in the physics world.
func _touches(ship: Ship, at: Vector3) -> bool:
	var query := PhysicsPointQueryParameters3D.new()
	query.position = at
	query.collision_mask = 0xFFFFFFFF
	for found: Dictionary in ship.get_world_3d().direct_space_state.intersect_point(query, 32):
		if found["collider"] == ship:
			return true
	return false


func test_only_the_boxes_aboard_are_hit_and_touched() -> void:
	for type: StringName in HULLS:
		var ship: Ship = _vessel(type)
		if ship == null:
			return
		await _ticks(2)
		var all: PackedStringArray = FreighterCargo.cargo_names(ship)
		for aboard: int in [all.size(), all.size() - 1, 0, all.size() / 2, all.size()]:
			_put_on(ship, all.slice(0, aboard))
			await _ticks(2)
			var insides: Dictionary = _insides(ship)
			assert_eq(insides.size(), all.size(), "%s: every box found" % type)
			for k: int in all.size():
				var at: Vector3 = insides[all[k]]
				var what: String = "%s, %d of %d aboard, %s" % [type, aboard, all.size(), all[k]]
				assert_eq(_bolt_hits(ship, at), k < aboard, "%s: a bolt" % what)
				assert_eq(_touches(ship, at), k < aboard, "%s: a body" % what)
		pool.release(pool.alive(type)[0])


func test_an_empty_hull_is_smaller_to_those_who_keep_clear_and_whole_again_from_the_pool() -> void:
	var ship: Ship = _vessel(&"saturn_4_transport")
	if ship == null:
		return
	var hull: Damageable = Damageable.of(ship)
	var full_m: Vector3 = hull.ram_bounds.size
	var volumes: int = hull.shapes.size()
	StationCall.set_loaded(ship, false)
	assert_lt(hull.ram_bounds.size.x, full_m.x - 40.0, "its boxes are its width")
	assert_eq(hull.shapes.size(), volumes - 4)
	pool.release(pool.alive(&"saturn_4_transport")[0])
	var again: Ship = _vessel(&"saturn_4_transport")
	assert_same(again, ship, "the same ship from the pool")
	assert_eq(hull.ram_bounds.size, full_m)
	assert_eq(hull.shapes.size(), volumes)


func test_the_wireframe_and_the_wreck_have_only_the_boxes_aboard() -> void:
	var ship: Ship = _vessel(&"saturn_4_transport")
	if ship == null:
		return
	var chunks: Array[Dictionary] = ship.get_hardpoints().chunks
	var whole_key: String = HudWires.hull_key_of(ship)
	assert_eq(CargoHull.parts(ship).size(), 0, "whole: drawn as its one hull mesh")
	assert_eq(CargoHull.chunks_aboard(ship, chunks).size(), chunks.size())
	_put_on(ship, FreighterCargo.cargo_names(ship).slice(0, 1))
	assert_eq(HudWires.parts_of(ship).size(), chunks.size() - 3)
	assert_eq(TargetMenuFacts.parts(pool.alive(&"saturn_4_transport")[0].targetable.get_instance_id()).size(), chunks.size() - 3)
	assert_ne(HudWires.hull_key_of(ship), whole_key, "drawn anew")
	for entry: Dictionary in CargoHull.chunks_aboard(ship, chunks):
		assert_false(ship.boxes_off.has(String(entry["name"])))
	StationCall.set_loaded(ship, true)
	assert_eq(HudWires.hull_key_of(ship), whole_key)


func test_boxes_coming_off_and_on_in_flight_give_the_same_run_with_one_thread_and_six() -> void:
	var type := &"saturn_4_transport"
	if _vessel(type) == null:
		return
	var threads_before: Variant = Settings.get_value(&"perf_threads")
	var runs: Array[PackedInt64Array] = []
	for threads: int in [1, 6]:
		Settings.set_value(&"perf_threads", threads)
		await _rebuild()
		pool.prepare(type, 3)
		for i: int in 3:
			var at := START + Vector3(400.0 * i, 0.0, 0.0)
			pool.acquire("T%d" % i, world.to_universe(at), Basis.IDENTITY, Vector3(0.0, 0.0, -20.0), _ai_brain(at, 11 + i), type)
		var digests := PackedInt64Array()
		for tick: int in 300:
			if tick % 60 == 30:
				for c: Combatant in pool.alive(type):
					_put_on(c.ship, FreighterCargo.cargo_names(c.ship).slice(0, tick / 60))
			await get_tree().physics_frame
			digests.append(int(sim.core.rows_digest()))
		runs.append(digests)
	Settings.set_value(&"perf_threads", threads_before)
	assert_eq(SeededBattle.first_difference(runs[0], runs[1]), -1, "the same rows every tick")
