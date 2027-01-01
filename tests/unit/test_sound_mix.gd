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


# The Victory's big gun is louder than all else; its file has its peaks rounded off for it.
func test_levels_stay_within_a_sane_window() -> void:
	for sound: StringName in SoundMix.LEVEL_DB:
		assert_between(SoundMix.LEVEL_DB[sound], -10.0, 15.0 if sound == &"victory_main_gun_fire" else 10.0, String(sound))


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


func test_a_capital_going_up_is_no_louder_than_a_fighter() -> void:
	assert_eq(SoundMix.level_db(&"explosion_capital"), SoundMix.level_db(&"explosion"))
	assert_eq(SoundMix.voice_unit_size_m(&"explosion"), SoundMix.UNIT_SIZE_M[&"shot"], "every other pooled sound is a shot")
	assert_eq(SoundMix.voice_unit_size_m(&"no_such_sound"), SoundMix.UNIT_SIZE_M[&"shot"])
	assert_gt(SoundMix.voice_unit_size_m(&"explosion_capital"), SoundMix.UNIT_SIZE_M[&"shot"], "it swells from farther")


func test_a_sound_swells_only_up_to_the_most() -> void:
	assert_eq(SoundMix.most_db(0.0), 3.0)
	assert_eq(SoundMix.most_db(5.0), SoundMix.NEAR_MOST_DB)
	assert_eq(SoundMix.most_db(8.0), 8.0, "a louder one stays at its level")


func test_every_3d_kind_has_a_unit_size() -> void:
	for kind: StringName in [&"shot", &"capital_blast", &"pod", &"rcs", &"jump_point"]:
		assert_gt(SoundMix.UNIT_SIZE_M.get(kind, 0.0), 0.0, String(kind))
	for sound: StringName in SoundMix.VOICE_KIND:
		assert_true(SoundMix.UNIT_SIZE_M.has(SoundMix.VOICE_KIND[sound]), String(sound))
