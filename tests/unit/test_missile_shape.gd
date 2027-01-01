extends BoltRowsCase
## Every guided round of the game, seen in flight: each weapon the loadouts call a missile or a torpedo, and each fighter's, has a body and
## a rocket plume (`MissileShape`), is drawn on every tick from its launch to the end of its burn or the tick it is spent, and burns as far
## as it can hit. How it looks from behind and far off is `test_missile_plume_gpu`.

## How long the growing trail is watched, s.
const WATCHED_S: float = 0.5
const HOLDS: Array[String] = ["missile", "torpedo"]


# Every guided weapon, id -> its spec: the capitals' by their loadout, and what fighters carry.
func _guided() -> Dictionary[String, WeaponSpec]:
	var out: Dictionary[String, WeaponSpec] = {}
	var weapons: Dictionary = JsonFile.object_if_any("res://data/capitals/loadouts.json")["weapons"]
	for id: String in weapons:
		if HOLDS.has(str((weapons[id] as Dictionary).get("kind", ""))):
			out[id] = WeaponSpec.of_weapon(StringName(id))
	for type: StringName in ShipCatalog.data().ids():
		var spec := load(ShipCatalog.data().spec_path(type)) as ShipSpec  # also of a hull whose model is not built here
		if spec != null and spec.missile_weapon != null:
			out[String(spec.missile_weapon.weapon_id)] = spec.missile_weapon
	return out


# The colors the engines of the ships of `weapon`'s people burn in.
func _engine_colors(weapon: String) -> Array[Color]:
	var people: String = str(((JsonFile.object_if_any("res://data/capitals/loadouts.json")["weapons"] as Dictionary)[weapon] as Dictionary)["faction"])
	var out: Array[Color] = []
	for type: StringName in ShipCatalog.data().ids():
		var spec := load(ShipCatalog.data().spec_path(type)) as ShipSpec  # also of a hull whose model is not built here
		if spec != null and ShipCatalog.entry_text(type, "faction") == people:
			out.append(spec.engine_glow_color)
	return out


func test_every_guided_round_has_a_body_and_a_plume_in_its_peoples_color() -> void:
	var guided: Dictionary[String, WeaponSpec] = _guided()
	assert_gt(guided.size(), 5, "the loadouts have several")
	for id: String in guided:
		var spec: WeaponSpec = guided[id]
		assert_not_null(spec, "%s has its spec" % id)
		if spec == null:
			continue
		assert_true(spec.has_plume(), "%s burns" % id)
		assert_gt(spec.trail_m, 0.0, "%s leaves a trail" % id)
		assert_true(_engine_colors(id).any(func(c: Color) -> bool: return c.is_equal_approx(spec.plume_color)),
				"%s burns as an engine of its people does: %s" % [id, spec.plume_color])
		var look: int = BoltMesh.look_for(spec)
		assert_true(BoltMesh.has_plume(look), id)
		var plume := MissileShape.mesh(spec).surface_get_material(1) as ShaderMaterial
		assert_eq(plume.shader, MissileShape.PLUME_SHADER, id)
		assert_eq([BoltMesh.drawn_scale(look, 1.0), BoltMesh.drawn_scale(look, 4.5)], [1.0, 1.0], "%s: its body keeps its size in every view" % id)


func test_no_gun_has_a_plume() -> void:
	for id: StringName in [&"ea_pulse_light", &"ea_plasma_heavy", &"thunderbolt_guns", &"raider_plasma"]:
		assert_false(BoltMesh.has_plume(BoltMesh.look_for(WeaponSpec.of_weapon(id))), String(id))


# Whether the one round of `look` is drawn now.
func _drawn(core: Object, look: int) -> bool:
	var rows: PackedFloat32Array = core.bolt_transforms(look, 1.0, 1.0, Basis.IDENTITY, 0, BoltMesh.tail_m(look))
	return int(core.bolt_instances(look)) == 1 and Vector3(rows[0], rows[4], rows[8]).length() > 0.99 and Vector3(rows[2], rows[6], rows[10]).length() > 0.0


func test_every_round_is_drawn_until_it_burns_out_and_burns_as_far_as_it_hits() -> void:
	var guided: Dictionary[String, WeaponSpec] = _guided()
	for id: String in guided:
		var spec: WeaponSpec = guided[id]
		var look: int = BoltMesh.look_for(spec)
		var core: Object = _core(0)
		core.add_bolt(Vector3.ZERO, Vector3(0.0, 0.0, -spec.muzzle_speed_mps), Factions.RAIDERS, 7, &"missile", 2.0, 10.0, Color.WHITE, look, spec.lifetime_s, 0.0)
		var ticks: int = roundi(spec.lifetime_s / DELTA)
		var missing: int = 0 if _drawn(core, look) else 1
		for tick: int in range(1, ticks):
			core.sync_in(tick, DELTA)
			core.step_bolts(tick * DELTA, DELTA)
			missing += 0 if _drawn(core, look) else 1
		assert_eq(missing, 0, "%s: drawn on every tick of its %.0f s" % [id, spec.lifetime_s])
		core.sync_in(ticks + 1, DELTA)
		core.step_bolts((ticks + 1) * DELTA, DELTA)
		assert_eq(int(core.bolt_instances(look)), 0, "%s: its plume goes out as it burns out" % id)
		var slow_m: float = 0.5 * (spec.muzzle_speed_mps - spec.launch_speed_mps) * spec.speed_up_s
		assert_gte(spec.muzzle_speed_mps * spec.lifetime_s - slow_m, spec.turret_range_m, "%s burns as far as it can hit" % id)


func test_a_round_that_strikes_or_is_shot_down_goes_out_at_once() -> void:
	var spec: WeaponSpec = WeaponSpec.of_weapon(&"ea_torpedo")
	var look: int = BoltMesh.look_for(spec)
	var core: Object = _core(0)
	var id: int = core.add_bolt(Vector3.ZERO, Vector3(0.0, 0.0, -250.0), Factions.RAIDERS, 7, &"missile", 2.0, 10.0, Color.WHITE, look, 43.0, 0.0)
	assert_true(_drawn(core, look))
	core.spend_bolt(id)
	assert_false(_drawn(core, look), "in the same tick")


func test_the_trail_starts_at_the_tube_and_grows() -> void:
	var spec: WeaponSpec = WeaponSpec.of_weapon(&"ea_torpedo")
	var look: int = BoltMesh.look_for(spec)
	assert_almost_eq(BoltMesh.tail_m(look), 0.5 * spec.bolt_length_m + spec.trail_m, 1e-6)
	var core: Object = _core(0)
	core.add_bolt(Vector3.ZERO, Vector3(0.0, 0.0, -50.0), Factions.RAIDERS, 7, &"missile", 2.0, 10.0, Color.WHITE, look, 43.0, 0.0)
	var last: float = 0.0
	for tick: int in range(1, roundi(WATCHED_S / DELTA)):
		core.sync_in(tick, DELTA)
		core.step_bolts(tick * DELTA, DELTA)
		var rows: PackedFloat32Array = core.bolt_transforms(look, 1.0, 1.0, Basis.IDENTITY, 0, BoltMesh.tail_m(look))
		var reach: float = Vector3(rows[2], rows[6], rows[10]).length() * BoltMesh.tail_m(look)
		assert_lte(reach, 50.0 * tick * DELTA + 0.1, "no longer than it has flown")
		assert_gte(reach, last)
		last = reach
	assert_gt(last, 20.0)
