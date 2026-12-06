extends Node
## Scratch-only (M10.5-T02, Godot 4.8): texture streaming readouts.

func _ready() -> void:
	DebugConsole.registry.register_command(ConsoleCommand.new(&"t105s", "streaming readout", [] as Array[ConsoleArg]), _cmd, self)


func _cmd(_args: Dictionary) -> ConsoleResult:
	var ts: Object = Engine.get_singleton("TextureStreaming")
	var line := "T105S enabled=%s budget_used_mb=%.1f tex_mb=%.0f vmem_mb=%.0f" % [ProjectSettings.get_setting("rendering/textures/streaming/enabled", false),
		(ts.call("get_memory_budget_bytes_used") / 1048576.0) if ts != null else -1.0,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0]
	print(line)
	return ConsoleResult.line(line)
