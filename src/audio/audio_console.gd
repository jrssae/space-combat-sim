class_name AudioConsole
extends RefCounted
## The console's side of the `AudioDirector`: the `audio` state and the `sfx` command.


static func register(audio: AudioDirector) -> void:
	DebugConsole.registry.register_provider(&"audio", ConsoleVars.new({
		&"sounds": {"get": func() -> PackedStringArray: return audio.sound_names(), "doc": "Sounds loaded"},
		&"voices_active": {"get": audio.voices_active, "doc": "3D voices playing now (at most %d)" % AudioDirector.VOICES},
		&"volume": {"get": func() -> float: return float(Settings.get_value(&"sfx_volume")),
				"set": func(value: Variant) -> void: Settings.set_value(&"sfx_volume", clampf(float(value), 0.0, 1.0)),
				"type": TYPE_FLOAT, "min": 0.0, "max": 1.0, "doc": "SFX gain 0..1 (settings.sfx_volume)"},
		&"engine_voices": {"get": audio.engine_voices_granted, "doc": "Engine voices granted now (at most settings.engine_voice_cap)"},
		&"engine_sounding": {"get": audio.engine_voices_sounding, "doc": "Engine voices playing now"},
		&"engine_frame_work": {"get": func() -> int: return audio.engine_frame_work,
				"doc": "Engine voices and voiced ships touched in the last frame"},
		&"shots_culled": {"get": func() -> int: return audio.shots_culled, "doc": "Gun shots and capitals' event sounds skipped as beyond earshot"},
		&"tails_fading": {"get": audio.tails_fading, "doc": "Voices fading out as a ship's cut-off shot (T87)"},
		&"crowd_db": {"get": func() -> float: return audio.voices.crowds[ShotVoices.Crowd.SMALL].level_db,
				"doc": "How much softer each small gun and hit plays because there are many, dB"},
		&"engine_crowd_db": {"get": func() -> float: return audio._engines.crowd.level_db,
				"doc": "How much softer each other ship's engine plays because there are many, dB"},
		&"world_duck_db": {"get": func() -> float: return audio.duck.level_db,
				"doc": "How far the world gives way to the player's guns, the warnings and the radio now, dB"},
		&"master_peak_db": {"get": audio.bus_peak_db.bind(AudioBuses.MASTER),
				"doc": "Master bus peak now, dBFS (the limiter holds it under %.1f)" % SoundMix.LIMITER_CEILING_DB},
		&"sfx_peak_db": {"get": audio.bus_peak_db.bind(AudioBuses.SFX), "doc": "SFX bus peak now, dBFS (above 0: the limiter is working)"},
		&"capital_weapon_voices": {"get": func() -> int: return audio._capitals.weapons.count(),
				"doc": "Capitals' beams, missiles and mines heard now (at most %d)" % CapitalWeaponSounds.VOICES},
		&"capital_drives": {"get": func() -> int: return audio._capitals.drives.granted(),
				"doc": "Capitals whose drive has a voice now (out of settings.engine_voice_cap)"},
		&"engine_rank_work": {"get": audio.engine_allocate_work,
				"doc": "Ships the last engine-voice re-rank walked (the ones in earshot, not all in play)"},
	}), audio)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"sfx", "Play a sound at the player",
			[ConsoleArg.enum_required(&"name", AudioDirector.SOUND_NAMES + AudioDirector.PICK_NAMES)] as Array[ConsoleArg]), _cmd_sfx.bind(audio), audio)


static func _cmd_sfx(args: Dictionary, audio: AudioDirector) -> ConsoleResult:
	var sound_name: StringName = StringName(args[&"name"])
	if not audio.has_sound(sound_name):
		return ConsoleResult.failure("%s is not loaded (run scripts/gen_assets.sh, then import)" % sound_name)
	var player: Combatant = audio.player
	var at: Vector3 = player.ship.global_position if player != null and is_instance_valid(player.ship) else Vector3.ZERO
	audio.play(sound_name, at)
	return ConsoleResult.line("playing %s" % sound_name)
