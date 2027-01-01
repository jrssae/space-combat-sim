extends GutTest
## Nothing of Babylon 5's death begins in empty space (`StationDeathFx`): every fireball, glow, scrap, and spark of all its variants is born
## on the hull as it is at that moment, turned with the drum and carried along with a scrap that has torn off, or inside it.

const Probe: GDScript = preload("res://tests/unit/station_hull_probe.gd")
const STRIDE: int = StationDeathFx.STRIDE
## Of the thousands of scraps, every how many is looked at.
const EVERY_SCRAP: int = 23

var _station: Station = null


func after_each() -> void:
	if _station != null:
		_station.free()  # before its drum's body, which hangs beside it
		_station = null


func test_every_birth_is_on_the_hull_or_inside_it() -> void:
	_station = Station.new()
	if not _station.build():
		pending("the babylon5_station_ref asset is not generated")
		return
	add_child(_station)
	await get_tree().process_frame  # its drum's body joins
	for variant: String in StationDeathPlan.names():
		var plan: StationDeathPlan = StationDeathPlan.load_variant(StringName(variant))
		var breakup := StationBreakup.new()
		breakup.prepare(_station, plan)
		_station.add_child(breakup)
		while breakup.step():
			pass
		var fx := StationDeathFx.new()
		fx.prepare(plan, breakup)
		_station.add_child(fx)
		while not String((fx._to_do[0] as Callable).get_method()).begins_with("_make_batch"):
			fx.step()
		var probe: RefCounted = Probe.new(breakup)
		var every: int = 1 if OS.has_environment("SCS_BIRTHS_ALL") else EVERY_SCRAP
		var seen: int = 0
		for kind: StringName in fx._rows:
			var rows: PackedFloat32Array = fx._rows[kind]
			var found: Dictionary[int, int] = {}
			var worst: String = ""
			for i: int in range(0, rows.size() / STRIDE, every if String(kind).begins_with("scrap") else 1):
				var at := Vector3(rows[i * STRIDE + 3], rows[i * STRIDE + 7], rows[i * STRIDE + 11])
				var birth_s: float = rows[i * STRIDE + 19]
				var what: int = probe.find(at, birth_s)
				found[what] = found.get(what, 0) + 1
				seen += 1
				if what > Probe.Found.INSIDE and OS.has_environment("SCS_BIRTHS_SHOW"):
					print("OFF %s %s %.0v %.2f r%.0f" % [variant, kind, at, birth_s, Vector2(at.x, at.y).length()])
				if what > Probe.Found.INSIDE and worst.is_empty():
					worst = "%.0v at %.2f s" % [at, birth_s]
			gut.p("%s %s: on the hull %d, inside %d, where the hull was %d, off %d" % [variant, kind, found.get(0, 0), found.get(1, 0), found.get(2, 0), found.get(3, 0)])
			assert_eq(found.get(2, 0) + found.get(3, 0), 0, "%s: no %s is born off the hull, such as %s" % [variant, kind, worst])
		assert_gt(seen, 1000, "%s: they were looked at" % variant)
		fx.free()
		breakup.free()
