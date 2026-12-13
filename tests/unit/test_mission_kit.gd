extends GutTest
## `MissionKit`, the helpers mission scripts share: places, numbered names, a line of ships, a carrier ride and a whole wave,
## the last on an API with no stage, so its world changes show in the journal and its ships in the snapshot.

const RAIDER: Dictionary = {"type": "raider_fighter", "anchor": "origin", "behaviour": {"type": "ai", "profile": "raider"},
		"arrival": "jump", "via": "carrier"}


func _api(system_id: StringName = &"gamma_leporis") -> MissionApi:
	var world := MissionWorld.new()
	world.system_id = system_id
	return MissionApi.new(world, ObjectiveBook.new())


func test_at_is_the_point_in_the_missions_system() -> void:
	var place: UniversePos = MissionKit.at(_api(&"sol"), Vector3(10.0, -20.0, -3000.0))
	assert_eq(place.system_id, &"sol")
	assert_eq(UniversePos.new(0.0, 0.0, 0.0, &"sol").offset_to(place), Vector3(10.0, -20.0, -3000.0))


func test_names_count_on_from_the_first_number() -> void:
	assert_eq(MissionKit.names("RAIDER", 7, 3), PackedStringArray(["RAIDER 7", "RAIDER 8", "RAIDER 9"]))
	assert_eq(MissionKit.names("DRONE", 1, 0), PackedStringArray())


func test_a_line_is_centred_and_evenly_spaced_across_its_side() -> void:
	var points: PackedVector3Array = MissionKit.line_up(Vector3(0.0, 0.0, -100.0), Vector3.RIGHT, 150.0, 4)
	assert_eq(points, PackedVector3Array([Vector3(-225.0, 0.0, -100.0), Vector3(-75.0, 0.0, -100.0),
			Vector3(75.0, 0.0, -100.0), Vector3(225.0, 0.0, -100.0)]))
	assert_eq(MissionKit.line_up(Vector3(1.0, 2.0, 3.0), Vector3.UP, 50.0, 1), PackedVector3Array([Vector3(1.0, 2.0, 3.0)]))


func test_carried_rides_docked_on_its_named_carrier_and_leaves_the_template_alone() -> void:
	var entry: Dictionary = MissionKit.carried(RAIDER, "RAIDER CARRIER 2")
	assert_eq_deep(entry["carrier"], {"arrival": "docked", "name": "RAIDER CARRIER 2"})
	assert_eq(entry["type"], "raider_fighter")
	assert_false(RAIDER.has("carrier"), "the template is copied, not changed")
	entry["behaviour"]["profile"] = "civilian"
	assert_eq(RAIDER["behaviour"]["profile"], "raider", "a deep copy")


func test_a_wave_spawns_each_name_on_its_line_and_sends_it_at_the_target() -> void:
	var m: MissionApi = _api()
	var names: PackedStringArray = MissionKit.names("RAIDER", 1, 3)
	MissionKit.spawn_wave(m, RAIDER, names, Vector3(0.0, 0.0, -9000.0), Vector3.RIGHT, 150.0, "CALLIOPE")
	assert_eq(m.journal, PackedStringArray(["spawn RAIDER 1 raider_fighter", "send RAIDER 1 -> CALLIOPE",
			"spawn RAIDER 2 raider_fighter", "send RAIDER 2 -> CALLIOPE", "spawn RAIDER 3 raider_fighter",
			"send RAIDER 3 -> CALLIOPE"]))
	var origin: UniversePos = MissionKit.at(m, Vector3.ZERO)
	assert_eq(origin.offset_to(m.world.position_of("RAIDER 1")), Vector3(-150.0, 0.0, -9000.0))
	assert_eq(origin.offset_to(m.world.position_of("RAIDER 3")), Vector3(150.0, 0.0, -9000.0))
	assert_push_error_count(0)


func test_a_wave_with_no_target_is_only_spawned() -> void:
	var m: MissionApi = _api()
	MissionKit.spawn_wave(m, RAIDER, MissionKit.names("RAIDER", 1, 2), Vector3.ZERO, Vector3.RIGHT, 120.0)
	assert_eq(m.journal, PackedStringArray(["spawn RAIDER 1 raider_fighter", "spawn RAIDER 2 raider_fighter"]))
