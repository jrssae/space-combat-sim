extends GutTest
## Where the repair crews work on a capital's hull (`RepairSpots`), for hulls of very different build: every section gets places of its own or near
## it, and no way there, between them, or home comes nearer to the hull, or to what turns on it, than the craft is big.

const HULLS: Array[StringName] = [&"ea_warlock", &"ea_omega", &"ea_explorer", &"minbari_sharlin", &"shadow_battlecrab_2000", &"drakh_carrier", &"brakiri_avioki",
		&"isa_victory", &"isa_whitestar", &"vree_xill"]
const TENDER_SIZE_M: float = 5.6
const BOT_SIZE_M: float = 2.9

var world: WorldFrame


func test_the_places_and_the_ways_are_clear_on_every_hull() -> void:
	world = WorldFrame.new()
	add_child_autofree(world)
	for type: StringName in HULLS:
		var ship: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "Ship", Vector3.ZERO)
		if ship == null:
			pending("%s is not generated" % type)
			continue
		world.spawn(ship, UniversePos.new())
		_look(type, ship)
		ship.queue_free()
		await get_tree().process_frame


func _look(type: StringName, ship: CapitalShip) -> void:
	var spots: RepairSpots = RepairSpots.of_ship(ship)
	var all: Array[RepairSpots.Spot] = []
	var own: int = 0
	var slowest_us: int = 0
	for s: CapitalSection in ship.damage.sections.values():
		var search: RepairSpots.Search = spots.seek(s.box, 4, s.name)
		while not search.done:
			var t0: int = Time.get_ticks_usec()
			spots.look_on(search, RepairCrew.LOOKS_A_TICK)
			slowest_us = maxi(slowest_us, Time.get_ticks_usec() - t0)
		var found: Array[RepairSpots.Spot] = search.found
		assert_gt(found.size(), 0, "%s: a place for %s" % [type, s.name])
		own += 1 if found.any(func(p: RepairSpots.Spot) -> bool: return s.box.grow(15.0).has_point(p.point)) else 0
		all.append_array(found)
	var nearest: float = INF
	var way_us: int = 0
	var start := Vector3(0.0, 0.0, -1.0) * (spots.box.size.length() + 200.0)
	for i: int in all.size():
		var tender: bool = i % 2 == 0
		var t0: int = Time.get_ticks_usec()
		var over: PackedVector3Array = spots.way_between(all[i], all[(i * 7 + 3) % all.size()], tender) if (i * 7 + 3) % all.size() != i else PackedVector3Array()
		way_us = maxi(way_us, Time.get_ticks_usec() - t0)
		for way: PackedVector3Array in [over, spots.way_in(start, all[i], tender), spots.way_out(all[i], start, tender)]:
			if way.size() > 1:
				var route: BotRoute = BotRoute.from_corners(way, 10.0 if way == over and way.size() == 4 else RepairCrew.HULL_TURN_M)
				nearest = minf(nearest, _nearest(spots, route) - (TENDER_SIZE_M if tender else BOT_SIZE_M))
	assert_gt(nearest, 0.0, "%s: no way touches it" % type)
	gut.p("%s: %d places, %d of %d sections their own, nearest %.1f m; a tick's looks %.1f ms, a way %.1f ms" % [type, all.size(), own,
			ship.damage.sections.size(), nearest, slowest_us / 1000.0, way_us / 1000.0])


# How near a route comes to the ship and to what turns on it, looked at every 15 m.
func _nearest(spots: RepairSpots, route: BotRoute) -> float:
	var out: float = INF
	var s: float = 0.0
	while s <= route.length_m:
		var at: Vector3 = route.point_at(s)
		for turn: RepairSpots.Turn in spots.turning:
			out = minf(out, turn.distance_to(at))
		for i: int in spots.shapes.size():
			if at.distance_to(spots._middles[i]) - spots._radii[i] < minf(out, 30.0):
				out = minf(out, spots.shapes[i].nearest_point(at).distance_to(at))
		s += 15.0
	return out
