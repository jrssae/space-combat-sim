extends GutTest
## State the mission and launch facades share with their helpers has one owner: a change made through the facade, at any
## time after it is made, reaches every helper, and what the helpers fill in place cannot be swapped out from under them.


func test_a_stage_set_after_the_api_is_made_reaches_its_helpers() -> void:
	var api := MissionApi.new()
	var stage := MissionStage.new()
	api.stage = stage
	assert_same(api.world.stage, stage, "the snapshot the helpers read holds the stage")
	assert_same(api.stage, stage)
	api.release()
	assert_null(api.world.stage, "a release lets go of it there too")
	assert_null(api.stage)


func test_the_journal_and_the_cinematics_cannot_be_reassigned() -> void:
	var api := MissionApi.new()
	var journal: PackedStringArray = api.journal
	var cinematics: Dictionary = api.cinematics
	api.journal = PackedStringArray(["swapped"])
	assert_push_error("never reassign it")
	api.cinematics = {}
	assert_push_error("never reassign it")
	api.note(&"course", &"par")
	assert_eq(api.journal, PackedStringArray(["note course par"]), "the facade still writes the one journal")
	assert_eq(journal, api.journal, "and it is the same array")
	var waits: MissionWaits = api.get(&"_waits")
	assert_eq(waits.get(&"_journal"), api.journal, "the waits append to it as well")
	assert_eq(api.load_cinematics({}), "")
	assert_same(api.cinematics, cinematics, "the shot table is the same one")
	assert_same(waits.get(&"_cinematics"), api.cinematics, "and the waits fill it")


func test_re_pointing_the_stages_parts_reaches_both_helpers() -> void:
	var stage := MissionStage.new()
	var player := Combatant.new()
	stage.player = player
	stage.seed_value = 42
	stage.system_id = &"sol"
	for helper: RefCounted in [stage.get(&"_arrivals"), stage.get(&"_pilots")]:
		assert_same(helper.get(&"player"), player, "%s sees the new player" % helper.get_script().get_global_name())
		assert_eq(helper.get(&"seed_value"), 42)
		assert_eq(helper.get(&"system_id"), &"sol")
	stage.player = null
	assert_null((stage.get(&"_arrivals") as MissionArrivals).player)
	assert_null((stage.get(&"_pilots") as MissionPilots).player)


func test_the_launch_directors_camera_reads_are_null_before_the_tree() -> void:
	var director := LaunchDirector.new()
	assert_null(director.camera)
	assert_null(director.sequencer, "no camera yet: no sequencer")
	assert_null(director.fill, "and no fill light")
	director.free()


func test_the_launch_camera_reads_the_directors_squadron() -> void:
	var director := LaunchDirector.new()
	add_child_autofree(director)
	director.process_mode = Node.PROCESS_MODE_DISABLED
	assert_null(director.camera.squadron)
	var squadron := SquadronLaunch.new(director, "alpha", 1, {})
	director.squadron = squadron
	assert_same(director.camera.squadron, squadron, "the camera sees the director's squadron launch")
	director.squadron = null
	assert_null(director.camera.squadron)
