extends GutTest
## `PixelWatch`: its effects go into the frame round the game's own and come out again, and what the shader's buffer says is read and
## told right. What the shader finds is `test_plume_edges_gpu.gd`'s and `scripts/pixel_probe.sh`'s to show.


func _watch() -> PixelWatch:
	var world := WorldEnvironment.new()
	world.compositor = Compositor.new()
	world.compositor.compositor_effects = [SparkleGuardEffect.new()]
	add_child_autofree(world)
	var watch := PixelWatch.new(world)
	add_child_autofree(watch)
	return watch


func _data(broken: int, bright: int, kinds: Array[int]) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(PixelWatchEffect.HEAD_BYTES + PixelWatchEffect.ROOM * PixelWatchEffect.NOTE_BYTES)
	data.encode_u32(0, broken)
	data.encode_u32(4, bright)
	data.encode_float(8, 7.5)
	data.encode_u32(12, kinds.size())
	for i: int in mini(kinds.size(), PixelWatchEffect.ROOM):
		data.encode_float(16 + i * 32, 100.0 + i)
		data.encode_float(20 + i * 32, 200.0)
		data.encode_float(28 + i * 32, kinds[i])
	return data


func test_it_watches_every_pass_round_the_games_own_effects() -> void:
	var watch: PixelWatch = _watch()
	var guard: CompositorEffect = watch.environment.compositor.compositor_effects[0]
	watch.start()
	watch.start()
	var stages: Array = watch.environment.compositor.compositor_effects.map(
			func(e: CompositorEffect) -> StringName: return (e as PixelWatchEffect).stage if e is PixelWatchEffect else &"guard")
	assert_eq(stages, [&"opaque", &"sky", &"before_guard", &"transparent", &"guard", &"after_guard", &"post"])
	watch.stop()
	assert_eq(watch.environment.compositor.compositor_effects, [guard] as Array[CompositorEffect], "only the game's own are left")


func test_it_tells_the_pass_and_the_place_of_what_was_found() -> void:
	var watch: PixelWatch = _watch()
	watch.start()
	watch._on_found(PixelWatchEffect.finding(&"opaque", 5, Vector2i(640, 360), _data(0, 0, [])))
	watch._on_found(PixelWatchEffect.finding(&"transparent", 5, Vector2i(640, 360), _data(2, 1, [2, 1, 3])))
	var said: String = "\n".join(watch.report())
	assert_string_contains(said, "1 frames looked at")
	assert_string_contains(said, "opaque: 0 frames with a broken pixel")
	assert_string_contains(said, "transparent: 1 frames with a broken pixel")
	assert_string_contains(said, "frame 5, 2 broken, 1 too bright, of (640, 360): inf at 100, 200; nan at 101, 200; bright at 102, 200")


func test_more_findings_than_there_is_room_for_are_counted_but_not_noted() -> void:
	var kinds: Array[int] = []
	kinds.resize(40)
	kinds.fill(1)
	var finding: Dictionary = PixelWatchEffect.finding(&"sky", 1, Vector2i.ONE, _data(40, 0, kinds))
	assert_eq(finding["broken"], 40)
	assert_eq((finding["pixels"] as Array).size(), PixelWatchEffect.ROOM)


func test_the_command_needs_a_renderer() -> void:
	if RenderingServer.get_rendering_device() != null:
		pending("only without a renderer")
		return
	var watch: PixelWatch = _watch()
	assert_false(DebugConsole.registry.execute("pixelwatch on")[0].ok)
	assert_false(watch.running())
	assert_true(DebugConsole.registry.execute("pixelwatch")[0].ok, "the report works all the same")
