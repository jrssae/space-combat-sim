class_name BayBerths
extends RefCounted
## Where a capital carrier's craft sit in its bays (M10-T17, Q58, Q71, Q73): the places a launch starts from and a recovery
## ends on, as `CarrierCradles` the dock can fly. Pure: read from the hull's `hardpoints.json` `bays` and the hangar's options.
##
## A bay is a hall behind a mouth (`exit`, `forward`, `up`, `mouth_m`, `depth_m`); its floor lies a third of the mouth's height
## under the exit point (as `InteriorZones` reads the hall). Each bay gives one cradle per lane, every craft nose out of the
## mouth: a bay with a lift (`elevator`, `elevator_travel_m`: the Nova) has `elevator_abreast` lanes side by side in `elevator_rows`
## rows on the lift (round its point, `elevator_row_gap_m` apart along the hall); a
## big hall without one (the Omega) has `lanes` lanes at the back of the hall; a bay with `berths` (the Hyperion's shuttle bay)
## that many mid-hall; any other bay one, mid-hall (the Hyperion's single-fury bays).
##
## A bay wider than its mouth (the Asimov's, M10-T53) fans its berths: each has its own straight lane through the mouth's
## middle, `berth_fan_deg` its way out (turned to starboard of the bay's), `berth_run_m` how far back along it the craft
## rests, and `berth_craft` the one craft it takes. A berth its `berth_use` calls `visitor` is for visitors alone (`visitors`): it
## names no craft, so the hangar never sends its own there, and `berth_run_m` is where a visitor's stern hangs. A bay with `berth_across_m` (the Primus's) has its berths side by side, each a
## straight lane out for the one craft of `berth_craft`: `berth_across_m` to starboard of the mouth's middle, `berth_run_m` back from
## it and `berth_height_m` over it is where the middle of that craft comes to rest, hanging there, not standing on a floor.
##
## Which of its crafts a bay sends out and which it takes home is its hardpoint's `launches` and `recovers`: lists of types, each every craft
## of the bay when left out. The Warlock's bow bay launches fighters and recovers none; the bays in its flanks take them home.
##
## A bay whose lane lies between the ship's own beams (the G'Quan's two halls) says which way its launches break off: `break_up`, 1 up
## or -1 down (`BayHolds.way_out`). A bay whose lanes turn on their way out (the Victory's) says how: `lane` (`LaneBend`). A berth named in
## `berth_alone` takes a craft that needs the whole mouth: it and the others never use their lanes at one time. `berth_stands` gives the
## places beside a berth's lane where its craft wait in sight, from the berth (`HangarStands`). A berth with a `berth_run_m` below 0 lies
## ahead of the mouth, on the open deck.

## Lanes side by side are at most this far apart, m (a Starfury is 15.4 m across).
const LANE_SPACING_M: float = 20.0
## A big hall's lanes start this far in front of its back wall, m.
const BACK_GAP_M: float = 15.0
## What `berth_use` calls a berth for visitors.
const VISITOR: String = "visitor"


## The cradles of every bay in `hardpoints` that takes craft, by `options` (`HangarRules.options`); none when they say it takes none.
static func of(hardpoints: Dictionary, options: Dictionary) -> CarrierCradles:
	var out := CarrierCradles.new()
	if not bool(options.get("takes_craft", true)):
		return out
	for raw: Variant in SkinBays.with_bays(hardpoints, options):
		var bay: Dictionary = raw if raw is Dictionary else {}
		if str(bay.get("kind", "")) != "bay" or not bay.has("exit") or str(bay.get("craft", "")).is_empty():
			continue
		for lane: Dictionary in lanes_of(bay, options):
			_add(out, bay, lane, options)
	return out


## Adds the racks of `hardpoints` `cradles` to a hangar's `cradles`: each ring of them is a bay with one lane a rack, straight out from the
## hull, where the one craft it holds waits in sight.
static func add_racks(cradles: CarrierCradles, hardpoints: Dictionary, options: Dictionary) -> void:
	var on_ring: Dictionary[String, int] = {}
	for rack: Dictionary in racks_of(hardpoints):
		var ring: String = rack_bay(rack)
		on_ring[ring] = int(on_ring.get(ring, 0)) + 1
	for rack: Dictionary in racks_of(hardpoints):
		var up: Vector3 = JsonFile.vec3(rack.get("up"), Vector3.UP).normalized()
		var at: Vector3 = JsonFile.vec3(rack["position"], Vector3.ZERO)
		var index: int = cradles.count()
		_add(cradles, {"name": rack_bay(rack), "section": rack.get("section", ""), "up": rack.get("up"), "capacity": on_ring[rack_bay(rack)],
				"craft": rack["craft"]}, {"at": at, "lift_m": 0.0, "run_in_m": 0.0, "out": up, "stands": [[0.0, 0.0, 0.0]]}, options)
		cradles.names[index] = str(rack.get("name", cradles.names[index]))
		cradles.bases[index] = Hardpoints.look_basis(JsonFile.vec3(rack.get("forward"), Vector3.FORWARD), up)  # it leaves sideways, nose ahead
		cradles.approach_m[index] = JsonFile.vec3(rack.get("approach_from"), at + up * CarrierCradles.DEFAULT_APPROACH_M).distance_to(at)
		cradles.outside[index] = true


## The racks of a hull that carry a craft each.
static func racks_of(hardpoints: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw: Variant in hardpoints.get("cradles", []):
		if raw is Dictionary and (raw as Dictionary).has("position") and not str((raw as Dictionary).get("craft", "")).is_empty():
			out.append(raw)
	return out


## The bay a rack belongs to: its ring's.
static func rack_bay(rack: Dictionary) -> String:
	return "rack_%s" % str(rack.get("ring", rack.get("section", "")))


## The section each ring of racks stands on, by its bay's name.
static func rack_sections(hardpoints: Dictionary) -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	for rack: Dictionary in racks_of(hardpoints):
		out[rack_bay(rack)] = str(rack.get("section", ""))
	return out


## How many craft of `type` the bays it leaves by hold together, by the same two.
static func capacity_for(hardpoints: Dictionary, options: Dictionary, type: StringName) -> int:
	var room: int = 0
	for raw: Variant in SkinBays.with_bays(hardpoints, options):
		var bay: Dictionary = raw
		if launched_by(bay).has(String(type)):
			room += maxi(int(bay.get("capacity", 1)), 1)
	return room


## The craft types a bay takes: its `craft`, any its `poses` name (the Hyperion's shuttle bay takes the Kestrel too) and its
## berths' own (`berth_craft`).
static func crafts_of(bay: Dictionary) -> PackedStringArray:
	var out := PackedStringArray([str(bay.get("craft", ""))])
	var more: Array = (bay["poses"] as Dictionary).keys() if bay.get("poses") is Dictionary else []
	more.append_array(bay["berth_craft"] if bay.get("berth_craft") is Array else [])
	for key: Variant in more:
		if not str(key).is_empty() and not out.has(str(key)):
			out.append(str(key))
	return out


## The craft types a bay sends out (`launches`).
static func launched_by(bay: Dictionary) -> PackedStringArray:
	return _listed(bay, "launches")


## The craft types a bay takes home (`recovers`).
static func recovered_by(bay: Dictionary) -> PackedStringArray:
	return _listed(bay, "recovers")


static func _listed(bay: Dictionary, key: String) -> PackedStringArray:
	return PackedStringArray(bay[key] as Array) if bay.get(key) is Array else crafts_of(bay)


## Whether berth `index` of a bay is for visitors alone, whatever craft they fly.
static func is_visitors(bay: Dictionary, index: int) -> bool:
	var use: Array = bay["berth_use"] if bay.get("berth_use") is Array else []
	return index < use.size() and str(use[index]) == VISITOR


## Whether a bay's berths give the place of a craft's middle rather than a point on the floor.
static func are_middles(bay: Dictionary) -> bool:
	return bay.get("berth_across_m") is Array


## The middle of a bay's mouth in the hull's frame (its `exit` lies a sixth of the mouth's height under it).
static func middle_of_mouth(bay: Dictionary) -> Vector3:
	var mouth: Array = bay.get("mouth_m", [0.0, 0.0]) as Array
	return JsonFile.vec3(bay.get("exit"), Vector3.ZERO) + JsonFile.vec3(bay.get("up"), Vector3.UP) * (float(mouth[1]) / 6.0)


## A bay's lanes in the hull's frame: `{at, lift_m, run_in_m}` each (the floor point, the lift's drop, the way from it to
## the mouth along `forward`); a fanned berth also has `out` (its own way out), `craft` (the one type it takes) and `visitor`.
static func lanes_of(bay: Dictionary, options: Dictionary) -> Array[Dictionary]:
	var forward: Vector3 = JsonFile.vec3(bay.get("forward"), Vector3.FORWARD).normalized()
	var up: Vector3 = JsonFile.vec3(bay.get("up"), Vector3.UP).normalized()
	var right: Vector3 = forward.cross(up).normalized()
	var mouth: Array = bay.get("mouth_m", [20.0, 10.0]) as Array
	var depth: float = float(bay.get("depth_m", 20.0))
	var floor_at: Vector3 = JsonFile.vec3(bay.get("exit"), Vector3.ZERO) - up * (float(mouth[1]) / 3.0)
	if bay.get("berth_fan_deg") is Array:
		return _fan(bay, floor_at, forward, right)
	if are_middles(bay):
		return _beside(bay, middle_of_mouth(bay), forward, right, up)
	var capacity: int = maxi(int(bay.get("capacity", 1)), 1)
	var lift_m: float = float(bay.get("elevator_travel_m", 0.0)) if bay.has("elevator") else 0.0
	var count: int = 1
	var rows: int = 1
	var row_gap: float = 0.0
	var run_in: float = 0.5 * depth
	if lift_m > 0.0:
		count = mini(maxi(int(options.get("elevator_abreast", 3)), 1), capacity)
		rows = clampi(int(options.get("elevator_rows", 1)), 1, maxi(capacity / count, 1))
		row_gap = float(options.get("elevator_row_gap_m", 14.0))
		run_in = (JsonFile.vec3(bay.get("exit"), Vector3.ZERO) - JsonFile.vec3(bay.get("elevator"), Vector3.ZERO)).dot(forward)
	elif bay.has("berths"):
		count = mini(maxi(int(bay["berths"]), 1), capacity)
	elif capacity > 1:
		count = mini(maxi(int(options.get("lanes", 3)), 1), capacity)
		run_in = maxf(depth - BACK_GAP_M, 0.5 * depth)
	var spacing: float = minf(LANE_SPACING_M, float(mouth[0]) / float(count))
	var out: Array[Dictionary] = []
	for r: int in rows:
		var back: float = (float(r) - 0.5 * float(rows - 1)) * row_gap  # the rows round the lift's point, front row first
		for k: int in count:
			var across: float = (float(k) - 0.5 * float(count - 1)) * spacing
			out.append({"at": floor_at - forward * (run_in + back) + right * across, "lift_m": lift_m, "run_in_m": run_in + back})
	return out


# A fanned bay's berths: each lane leaves through the middle of the mouth's sill, so two craft too wide to pass the mouth
# side by side still rest side by side in the hall.
static func _fan(bay: Dictionary, sill: Vector3, forward: Vector3, right: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var fan: Array = bay["berth_fan_deg"]
	var runs: Array = bay.get("berth_run_m", []) if bay.get("berth_run_m") is Array else []
	var crafts: Array = bay.get("berth_craft", []) if bay.get("berth_craft") is Array else []
	for k: int in fan.size():
		var turn: float = deg_to_rad(float(fan[k]))
		var way: Vector3 = (forward * cos(turn) + right * sin(turn)).normalized()
		var run: float = float(runs[k]) if k < runs.size() else 0.5 * float(bay.get("depth_m", 20.0))
		out.append({"at": sill - way * run, "lift_m": 0.0, "run_in_m": run, "out": way, "craft": str(crafts[k]) if k < crafts.size() else "",
				"visitor": is_visitors(bay, k)})
	return out


# Berths side by side, each `at` the place of its craft's middle; a visitor's is the point of the deck its stern hangs over.
static func _beside(bay: Dictionary, mouth: Vector3, forward: Vector3, right: Vector3, up: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var across: Array = bay["berth_across_m"]
	var crafts: Array = bay.get("berth_craft", [])
	for k: int in across.size():
		var run: float = _nth(bay.get("berth_run_m"), k, 0.5 * float(bay.get("depth_m", 20.0)))
		var at: Vector3 = mouth - forward * run + right * float(across[k]) + up * _nth(bay.get("berth_height_m"), k, 0.0)
		out.append({"at": at, "lift_m": 0.0, "run_in_m": run, "out": forward, "craft": str(crafts[k]) if k < crafts.size() else "",
				"visitor": is_visitors(bay, k), "alone": bay.get("berth_alone") is Array and bool(bay["berth_alone"][k]),
				"stands": bay["berth_stands"][k] if bay.get("berth_stands") is Array else []})
	return out


static func _nth(values: Variant, k: int, fallback: float) -> float:
	return float((values as Array)[k]) if values is Array and k < (values as Array).size() else fallback


static func _add(out: CarrierCradles, bay: Dictionary, lane: Dictionary, options: Dictionary) -> void:
	var forward: Vector3 = lane.get("out", JsonFile.vec3(bay.get("forward"), Vector3.FORWARD).normalized())
	var up: Vector3 = JsonFile.vec3(bay.get("up"), Vector3.UP).normalized()
	var bay_name: String = str(bay.get("name", "bay"))
	var lane_index: int = out.bays.count(bay_name)
	var run_in: float = float(lane["run_in_m"])
	out.names.append("%s_%d" % [bay_name, lane_index])
	out.positions.append(lane["at"])
	out.bases.append(Hardpoints.look_basis(forward, up))
	out.approach_m.append(run_in + float(options.get("approach_m", HangarRules.DEFAULTS["approach_m"])))
	out.prow_m = float(options.get("prow_m", HangarRules.DEFAULTS["prow_m"]))
	out.states.append(CarrierCradles.State.FREE)
	out.sections.append(str(bay.get("section", "")))
	out.capacities.append(maxi(int(bay.get("capacity", 1)), 1))
	out.out_axes.append(forward)
	out.run_in_m.append(run_in)
	out.launch_m.append(run_in + float(options.get("clear_m", HangarRules.DEFAULTS["clear_m"])))
	out.lift_m.append(float(lane["lift_m"]))
	out.breaks.append(signf(float(bay.get("break_up", 0.0))))
	out.middles.append(are_middles(bay))
	out.bends.append(LaneBend.of_bay(bay, run_in))
	out.alone.append(bool(lane.get("alone", false)))
	var stands := PackedVector3Array()
	for offset: Variant in lane.get("stands", []):
		stands.append(JsonFile.vec3(offset, Vector3.ZERO))
	out.stands.append(stands)
	out.on_deck.append(run_in < 0.0)
	out.outside.append(false)
	out.bays.append(bay_name)
	out.lanes.append(lane_index)
	if bool(lane.get("visitor", false)):
		out.crafts.append(PackedStringArray())
	else:
		out.crafts.append(PackedStringArray([lane["craft"]]) if not str(lane.get("craft", "")).is_empty() else crafts_of(bay))
	out.launching.append(launched_by(bay))
	out.recovering.append(recovered_by(bay))
