extends TestSteps
## A hull's own term in the low-attention tier's to-hit roll (`ShipSpec.tier_target_scale`): a wide, flat hull presents less
## than its bounding sphere to a far fighter's rolled shot.

const RADIUS_M: float = 10000.0

var w: TierWorld
var _saved: Dictionary = {}


func before_each() -> void:
	_saved = TierWorld.save_settings()
	TierWorld.set_tier(RADIUS_M)
	Settings.set_value(&"tier_hz", 20.0)
	Settings.set_value(&"tier_brain_hz", 4.0)
	Settings.set_value(&"friendly_fire", false)
	Factions.reset()
	ContactScan.invalidate()
	SimClock.reset()


func after_each() -> void:
	if w != null:
		w.free_world()
	w = null
	TierWorld.restore_settings(_saved)
	Factions.reset()
	ContactScan.invalidate()
	await get_tree().physics_frame


func _world(raiders: int, allies: int) -> void:
	if w != null:
		w.free_world()
	await get_tree().physics_frame  # every world starts a frame after the last settings change, so seeded runs line up
	ContactScan.invalidate()
	w = TierWorld.new()
	w.build(self, raiders, allies)
	await get_tree().physics_frame


func _tiered(c: Combatant) -> bool:
	return c.ship.is_tier_parked() and w.sim.core.tier_has(c.ship.get_instance_id())


func test_a_hulls_target_term_shrinks_what_a_far_shot_counts() -> void:
	# The same seeded duel twice: the raider as built, then presenting a fifth of its sphere to a far shot.
	var spec: ShipSpec = ShipCatalog.spec_for(ShipPool.DEFAULT_TYPE)
	var keep: float = spec.tier_target_scale
	var landed: Array[int] = []
	for term: float in [1.0, 0.2]:
		spec.tier_target_scale = term
		await _world(1, 1)
		SimClock.reset()
		var raider: Combatant = w.fighter(ShipPool.DEFAULT_TYPE, "RAIDER", Vector3(0.0, 0.0, -20000.0), 5,
				Basis.IDENTITY, Vector3.ZERO, "raider")
		var ally: Combatant = w.fighter(ShipPool.ALLY_TYPE, "ALPHA 2", Vector3(0.0, 0.0, -21600.0), 6,
				Basis(Vector3.UP, PI), Vector3.ZERO, "ally_starfury")
		raider.damageable.invulnerable = true
		ally.damageable.invulnerable = true
		await _ticks(600)
		assert_true(_tiered(raider) and _tiered(ally), "both fight as tier rows")
		landed.append(int(w.hits_by_target.get(raider.ship.get_instance_id(), 0)))
	spec.tier_target_scale = keep
	assert_gt(landed[0], 0, "the Starfury hit the raider as built (%d hits)" % landed[0])
	assert_lt(landed[1], landed[0], "and less often the smaller target (%d against %d)" % [landed[1], landed[0]])
