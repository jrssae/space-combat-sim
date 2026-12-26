class_name HangarStands
extends Node3D
## The craft that wait in the open beside the lanes of a capital's bay, on its deck and under its roof (the Victory's Starfuries), each drawn
## in its own place. One that launches leaves its place empty and comes over into its lane (`dock_kernels.rs`, `Row::stand`); one that comes
## home takes an empty place of the lane it came in by. They are pictures: a craft only exists while it is out.
##
## The places come from the bay's `berth_stands` (`CarrierCradles.stands`). The hangar's stock stays the count that matters: `match_stock`
## fills or clears places when it changes other than by a launch or a landing.

## Farther off than this they are not drawn, m.
const SEEN_M: float = 5000.0

var cradles: CarrierCradles = null

var _places: Array[Dictionary] = []  # {cradle, at (from the lane's place), node, full, craft (the one on its way to it, 0: none)}


## The places beside the lanes of `p_cradles`; null for a hangar that has none.
static func make(p_cradles: CarrierCradles) -> HangarStands:
	var made := HangarStands.new()
	made.name = "Stands"
	made.cradles = p_cradles
	var most: int = 0
	for offsets: PackedVector3Array in p_cradles.stands:
		most = maxi(most, offsets.size())
	for nth: int in most:  # one of each lane before the second of any, so that a wing leaves no lane twice
		for i: int in p_cradles.count():
			if nth < p_cradles.stands[i].size():
				made._add_place(i, p_cradles.stands[i][nth])
	if made._places.is_empty():
		made.free()
		return null
	return made


func _add_place(index: int, offset: Vector3) -> void:
	var type := StringName(cradles.crafts[index][0])
	var shown := MeshInstance3D.new()
	shown.mesh = MeshAssets.for_asset(ShipCatalog.spec_for(type).asset_id)
	if not cradles.outside[index]:
		shown.visibility_range_end = SEEN_M
		shown.layers = LightRig.INTERIOR_LAYER  # they stand under a roof
	shown.visible = false
	add_child(shown)
	if shown.mesh != null:
		LightsOut.dress(shown, false)  # nobody is aboard; the lights are on in the craft that leaves
		shown.transform = cradles.docked_transform(index, cradles.meets(index, shown.mesh.get_aabb(), CarrierDock.DOCK_GAP_M))
	shown.position += offset
	_places.append({"cradle": index, "at": offset, "node": shown, "full": false, "craft": 0})


## Whether craft for lane `index` stand beside it at all.
func has_places(index: int) -> bool:
	return not cradles.stands[index].is_empty()


## Whether a craft stands beside lane `index` now, ready to launch: one still on its way to its place does not count.
func has_craft(index: int) -> bool:
	return _places.any(func(p: Dictionary) -> bool: return int(p["cradle"]) == index and bool(p["full"]))


## Craft that stand beside lane `index`, or are on their way there.
func full_at(index: int) -> int:
	return _places.filter(func(p: Dictionary) -> bool: return int(p["cradle"]) == index and (bool(p["full"]) or int(p["craft"]) != 0)).size()


## Craft standing there in all.
func count() -> int:
	return _places.filter(func(p: Dictionary) -> bool: return bool(p["full"])).size()


## The craft beside lane `index` leaves: where it stood, from its place in the lane. Zero when none stands there.
func take(index: int) -> Vector3:
	for place: Dictionary in _places:
		if int(place["cradle"]) == index and bool(place["full"]):
			_show(place, false)
			return place["at"]
	return Vector3.ZERO


## Keeps an empty place of lane `index` for `craft` coming in: where it is, from the lane's place. Zero when none is empty.
func keep(index: int, craft: int) -> Vector3:
	for place: Dictionary in _places:
		if int(place["cradle"]) == index and not bool(place["full"]) and int(place["craft"]) == 0:
			place["craft"] = craft
			return place["at"]
	return Vector3.ZERO


## `craft` has reached the place kept for it.
func put(craft: int) -> void:
	for place: Dictionary in _places:
		if int(place["craft"]) == craft:
			_show(place, true)


## As many places are full as `aboard` has craft of each type (type -> count). `held` are the craft in the dock's hands: a place kept for
## any other is given up. A lost lane's places stay empty.
func match_stock(aboard: Dictionary, held: Dictionary) -> void:
	var left: Dictionary = aboard.duplicate()
	for place: Dictionary in _places:
		if _is_lost(place):
			_show(place, false)
		if int(place["craft"]) != 0 and not held.has(int(place["craft"])):
			place["craft"] = 0
		if bool(place["full"]):
			var type: StringName = _type_of(place)
			left[type] = int(left.get(type, 0)) - 1
			if int(left[type]) < 0:
				_show(place, false)
	for place: Dictionary in _places:
		if not _is_lost(place) and not bool(place["full"]) and int(place["craft"]) == 0 and int(left.get(_type_of(place), 0)) > 0:
			left[_type_of(place)] = int(left[_type_of(place)]) - 1
			_show(place, true)


func _is_lost(place: Dictionary) -> bool:
	return cradles.states[int(place["cradle"])] == CarrierCradles.State.LOST


func _type_of(place: Dictionary) -> StringName:
	return StringName(cradles.crafts[int(place["cradle"])][0])


func _show(place: Dictionary, full: bool) -> void:
	place["full"] = full
	place["craft"] = 0
	(place["node"] as MeshInstance3D).visible = full
