extends GutTest
## The mix table (M8-T12): every sound the game plays has a level against the one loudness reference, and the table keeps
## the order the mix was set by (explosions over the guns over the jets, the squelches under the menu sounds).


func test_every_sound_played_has_a_level() -> void:
	var names: Array[StringName] = []
	names.append_array(AudioDirector.SOUND_NAMES)
	names.append_array(AudioDirector.UI_SOUND_NAMES)
	names.append_array(AudioDirector.PICK_NAMES)
	for sound: StringName in names:
		assert_true(SoundMix.LEVEL_DB.has(sound), "%s has a mix level" % sound)


func test_levels_stay_within_a_sane_window() -> void:
	for sound: StringName in SoundMix.LEVEL_DB:
		assert_between(SoundMix.LEVEL_DB[sound], -10.0, 10.0, String(sound))


func test_the_mix_keeps_its_order() -> void:
	var at := SoundMix.level_db
	assert_gt(at.call(&"explosion"), at.call(&"main_burst"))
	assert_gt(at.call(&"pulse_fire"), at.call(&"main_burst"), "a gun is heard over the engines")
	assert_gt(at.call(&"sharlin_beam"), at.call(&"engine_gravitic_large"), "and a beam")
	assert_gt(at.call(&"main_burst"), at.call(&"rcs_burst"))
	assert_gt(at.call(&"ui_accept"), at.call(&"radio_open"))
	assert_gt(at.call(&"ui_accept"), at.call(&"ui_move"))
	assert_gt(at.call(&"engine_starfury"), at.call(&"engine_maneuvering_jets"))
	assert_eq(at.call(&"no_such_sound"), 0.0, "an unlisted sound plays at the reference")


func test_the_mine_blast_is_mixed_as_the_explosion_it_replaces() -> void:
	assert_eq(SoundMix.level_db(&"mine_detonate"), SoundMix.level_db(&"explosion"))


# How loud a pooled voice plays `sound` at `distance_m`: its level less the inverse distance from its unit size, never above the
# voice's `max_db`, which holds both together.
func _heard_db(sound: StringName, distance_m: float) -> float:
	var voice := AudioStreamPlayer3D.new()
	assert_eq(voice.attenuation_model, AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE)
	voice.free()
	var level: float = SoundMix.level_db(sound)
	return minf(SoundMix.most_db(level), level + 20.0 * log(SoundMix.voice_unit_size_m(sound) / distance_m) / log(10.0))


func test_a_capital_going_up_carries_farther_and_is_no_louder_up_close() -> void:
	assert_eq(SoundMix.level_db(&"explosion_capital"), SoundMix.level_db(&"explosion"))
	assert_eq(SoundMix.voice_unit_size_m(&"explosion"), SoundMix.UNIT_SIZE_M[&"shot"], "every other pooled sound is a shot")
	assert_eq(SoundMix.voice_unit_size_m(&"no_such_sound"), SoundMix.UNIT_SIZE_M[&"shot"])
	assert_gt(SoundMix.voice_unit_size_m(&"explosion_capital"), SoundMix.UNIT_SIZE_M[&"shot"])
	for near_m: float in [1.0, 20.0, 40.0]:
		assert_almost_eq(_heard_db(&"explosion_capital", near_m), _heard_db(&"explosion", near_m), 0.001, "up close, %d m" % near_m)
	var far_db: float = _heard_db(&"explosion_capital", 3000.0)
	assert_gte(far_db, _heard_db(&"explosion", 1000.0), "at 3 km as a fighter's blast at 1 km")
	# A shot is dropped as unheard past `ShotCull.SOUND_RANGE_M`: the capital's blast at 3 km is well above a shot there.
	assert_gt(far_db, _heard_db(&"pulse_fire", ShotCull.SOUND_RANGE_M) + 10.0, "heard at 3 km")


func test_every_3d_kind_has_a_unit_size() -> void:
	for kind: StringName in [&"shot", &"capital_blast", &"pod", &"rcs", &"jump_point"]:
		assert_gt(SoundMix.UNIT_SIZE_M.get(kind, 0.0), 0.0, String(kind))
	for sound: StringName in SoundMix.VOICE_KIND:
		assert_true(SoundMix.UNIT_SIZE_M.has(SoundMix.VOICE_KIND[sound]), String(sound))
