extends TierHandoverCase
## A ship told to wait at a point ahead (`LaneOrder.hold`) begins its braking turn as early as its own turn rate and its mass now need,
## and stands at the point instead of running past it and coming back. Real pooled ships, real physics frames.

## [hull, cargo pods (-1: as it comes), how far ahead it is told to wait, m]
const FLOWN: Array[Array] = [[&"brakiri_bokmai", 0, 3000.0], [&"brakiri_bokmai", 0, 5000.0], [&"brakiri_bokmai", 3, 3000.0],
		[&"brakiri_bokmai", 3, 5000.0], [&"skylark_transport", -1, 3000.0], [&"narn_transport", -1, 4000.0]]
const PAST_M: float = 20.0
const THERE_M: float = 25.0
const GUARD_S: float = 150.0


func test_a_slow_ship_told_to_wait_ahead_stops_there_and_not_past_it() -> void:
	tier.set_physics_process(false)
	for hull: StringName in [&"brakiri_bokmai", &"skylark_transport", &"narn_transport"]:
		if not Hardpoints.load_file(ShipCatalog.spec_for(hull).hardpoints_path()).valid:
			pending("the %s asset is not generated (scripts/gen_assets.sh)" % hull)
			return
		pool.prepare(hull, FLOWN.filter(func(f: Array) -> bool: return f[0] == hull).size())
	var orders := PackedFloat64Array()
	var ids := PackedInt64Array()
	var flights: Array[Dictionary] = []
	for i: int in FLOWN.size():
		var at := Vector3(4000.0 * (i - 3), 3000.0, 9000.0)
		var c: Combatant = pool.acquire("WAITS %d" % i, world.to_universe(at), Basis.IDENTITY, Vector3.ZERO, _ai_brain(at, 7 + i), FLOWN[i][0])
		c.ship.tier_exempt = true
		if int(FLOWN[i][1]) >= 0:
			c.cargo_pods.set_count(FLOWN[i][1])
		var wait_at := Vector3(at.x, at.y, at.z - float(FLOWN[i][2]))
		orders.append_array(LaneOrder.hold(world, wait_at, Vector3.ZERO, Vector3.ZERO))
		ids.append(c.ship.get_instance_id())
		flights.append({"ship": c.ship, "at": world.to_universe(wait_at), "past": -INF, "there_s": -1.0,
				"name": "%s, %d pods, %.0f m" % FLOWN[i]})
	await _ticks(6)
	NativeBrains.host(get_tree()).set_lane_orders(orders, ids)
	var ticks: int = 0
	while ticks < GUARD_S * 60.0 and flights.any(func(f: Dictionary) -> bool: return float(f["there_s"]) < 0.0):
		await _ticks(6)
		ticks += 6
		for f: Dictionary in flights:
			var ship: Ship = f["ship"]
			var off: Vector3 = ship.global_position - world.universe_to_local(f["at"])
			f["past"] = maxf(f["past"], -off.z)
			if float(f["there_s"]) < 0.0 and off.length() < THERE_M and ship.linear_velocity.length() < 1.5:
				f["there_s"] = ticks / 60.0
	for f: Dictionary in flights:
		gut.p("%s: %.1f m past it, there after %.0f s" % [f["name"], f["past"], f["there_s"]])
		assert_lt(float(f["past"]), PAST_M, "%s: not past its point" % f["name"])
		assert_gt(float(f["there_s"]), 0.0, "%s: it stands there" % f["name"])
