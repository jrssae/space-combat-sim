extends GutTest
## M9-T22: the shader warm-up node. Headless (GUT) it draws nothing and says so; its 2D shapes go to a canvas item without
## errors; the `warmup` provider is registered while it is in the tree.


func test_headless_it_skips_and_says_why() -> void:
	var warmup := ShaderWarmup.new()
	add_child_autofree(warmup)
	assert_eq(warmup.result, "not run")
	assert_eq(warmup.run(self), "headless")
	assert_eq(warmup.items, 0)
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
