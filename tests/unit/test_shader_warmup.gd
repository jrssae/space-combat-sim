extends GutTest
## M9-T22: the shader warm-up node. Headless (GUT) it draws nothing and says so; its 2D shapes go to a canvas item without
## errors; the `warmup` provider is registered while it is in the tree; the pace of its queue, its bar and when it speaks up.


func test_headless_it_skips_and_says_why() -> void:
	var warmup := ShaderWarmup.new()
	add_child_autofree(warmup)
	assert_eq(warmup.result, "not run")
	assert_eq(warmup.run(self, ShaderLedger.FLIGHT), "headless")
	assert_eq(warmup.items, 0)
	assert_false(warmup.told)
	assert_eq(warmup.missed(), "none")


func test_it_registers_the_warmup_provider() -> void:
	var warmup := ShaderWarmup.new()
	add_child_autofree(warmup)
	assert_true(DebugConsole.registry.has_provider(&"warmup"))
	assert_eq(DebugConsole.registry.read("warmup.result")["value"], "not run")
	remove_child(warmup)
	assert_false(DebugConsole.registry.has_provider(&"warmup"))


func test_the_canvas_shapes_are_drawn_with_what_they_keep() -> void:
	var item: RID = RenderingServer.canvas_item_create()
	var kept: Array[Resource] = WarmupCanvas.fill(item)
	assert_eq(kept.size(), 3, "the nine-patch texture, the 2D mesh and its multimesh")
	RenderingServer.free_rid(item)


func test_a_batch_asks_for_about_a_shader_per_core() -> void:
	assert_eq(ShaderWarmup.next_batch(16, 0, 8), 64, "nothing new in them: take many")
	assert_eq(ShaderWarmup.next_batch(16, 6, 8), 32)
	assert_eq(ShaderWarmup.next_batch(16, 20, 8), 8, "more than the cores can start at once")
	assert_eq(ShaderWarmup.next_batch(1, 20, 8), 1)
	assert_eq(ShaderWarmup.next_batch(2, 1, 1), 4, "one core still moves on")


func test_the_bar_never_goes_back_and_ends_full() -> void:
	var last: float = 0.0
	for step: int in range(0, 11):
		var share: float = ShaderWarmup.bar_share(step / 10.0)
		assert_gte(share, last)
		last = share
	assert_almost_eq(last, 1.0, 0.0001)
	assert_lt(ShaderWarmup.SKY_DONE, float(ShaderWarmup.QUEUE_DONE[WorkerMarker.Queue.SHADERS]))
	assert_lt(float(ShaderWarmup.QUEUE_DONE[WorkerMarker.Queue.SHADERS]), float(ShaderWarmup.QUEUE_DONE[WorkerMarker.Queue.VARIANTS]))


func test_a_filled_cache_is_never_mistaken_for_a_build() -> void:
	assert_false(ShaderWarmup.worth_telling(240.0, 197), "a later launch on an M1")
	assert_false(ShaderWarmup.worth_telling(1200.0, 197), "a later launch on a computer five times slower")
	assert_false(ShaderWarmup.worth_telling(600.0, 2), "over before the player wonders")
	assert_true(ShaderWarmup.worth_telling(2400.0, 14), "a new driver, after a few of its shaders")


func test_a_quit_is_asked_of_the_way_out() -> void:
	var warmup: ShaderWarmup = autofree(ShaderWarmup.new())
	assert_false(bool(warmup.quitting.call()))
