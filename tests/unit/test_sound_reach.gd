extends GutTest
## How far sounds carry (`SoundReach`), from where they are heard (`SoundEar`), and how many at once share their loudness (`SoundCrowd`),
## give way to the player's own (`SoundDuck`) and to what matters more (`ShotVoices`).

const TOL_DB: float = 0.05
const STEP_S: float = 1.0 / 60.0


func _tone(seconds: float = 10.0) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = 8000
	var data := PackedByteArray()
	data.resize(roundi(8000.0 * seconds))
	wav.data = data
	return wav


# The pool's voices heard from the origin.
func _pool(count: int) -> ShotVoices:
	var ear := SoundEar.new()
	ear.has_camera = true
	var parent := Node3D.new()
	add_child_autofree(parent)
	return ShotVoices.new(parent, count, AudioDirector.BUS, ear)


func test_a_sound_is_whole_to_4_km_and_gone_at_8() -> void:
	for near_m: float in [0.0, 1000.0, 4000.0]:
		assert_eq(SoundReach.gain_db(near_m), 0.0, "%.0f m: as beside the ship" % near_m)
	assert_almost_eq(SoundReach.gain_db(6000.0), -10.0, TOL_DB, "half as loud to the ear half way out")
	for far_m: float in [8000.0, 8100.0, 50000.0]:
		assert_eq(SoundReach.gain(far_m), 0.0, "%.0f m" % far_m)
		assert_false(SoundReach.is_heard(far_m))
	assert_true(SoundReach.is_heard(7999.0))


func test_the_fall_is_even_to_the_ear_and_ends_in_nothing() -> void:
	var loudness := func(at_m: float) -> float: return pow(SoundReach.gain(at_m), 0.6)
	for m: int in range(4000, 8000, 500):
		assert_almost_eq(float(loudness.call(float(m))) - float(loudness.call(m + 500.0)), 0.125, 1e-4, "the same step from %d m" % m)
	assert_lt(SoundReach.gain_db(7950.0), -60.0, "no jump at the end")


func test_a_voice_is_heard_at_its_level_at_any_distance_from_the_camera() -> void:
	var node: AudioStreamPlayer3D = SoundReach.voice(self, "Voice", AudioDirector.BUS)
	assert_eq(node.max_distance, 0.0, "no range of its own")
	for way: Array in [[100.0, 100.0, 0.0], [4000.0, 4000.0, 0.0], [6000.0, 6000.0, -10.0], [0.0, 13000.0, 0.0]]:
		SoundReach.set_level(node, 4.0, way[0], way[1], 60.0)
		assert_almost_eq(HeardLevel.of(node, way[1]), 4.0 + float(way[2]), TOL_DB, "%s" % [way])
	SoundReach.set_level(node, 4.0, 10.0, 10.0, 60.0)
	assert_almost_eq(HeardLevel.of(node, 10.0), SoundMix.NEAR_MOST_DB, TOL_DB, "it swells a little as it goes by")
	node.free()


func test_the_ear_is_the_camera_and_the_whole_flown_hull() -> void:
	var ear := SoundEar.new()
	assert_eq(ear.distance_to(Vector3(0.0, 0.0, 9e4)), 0.0, "nobody listens: nothing is lost")
	ear.has_camera = true
	ear.camera = Vector3(0.0, 0.0, 13000.0)
	ear.put_ship(Transform3D.IDENTITY, AABB(Vector3(-1000.0, -500.0, -3400.0), Vector3(2000.0, 1000.0, 6800.0)))
	assert_eq(ear.distance_to(Vector3(0.0, 0.0, -3000.0)), 0.0, "a gun in the bow")
	assert_almost_eq(ear.distance_to(Vector3(0.0, 0.0, -6400.0)), 3000.0, 0.1, "a raider 3 km off the bow, 19 km from the camera")
	assert_almost_eq(ear.distance_to(Vector3(0.0, 0.0, 14000.0)), 1000.0, 0.1, "one behind the camera")
	assert_almost_eq(ear.distance_to(Vector3(0.0, 0.0, -9400.0), 1500.0), 4500.0, 0.1, "from the mouth's rim")
	ear.hears_ship = false
	assert_almost_eq(ear.distance_to(Vector3(0.0, 0.0, 5000.0)), 8000.0, 0.1, "a cinematic shot is heard from its camera")


func test_every_3d_voice_is_made_by_the_one_rule() -> void:
	# A source that made its own player would have a range of its own.
	var makers: Array[String] = []
	var dirs: Array[String] = ["res://src"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for sub: String in DirAccess.get_directories_at(dir):
			dirs.append(dir.path_join(sub))
		for file: String in DirAccess.get_files_at(dir):
			if file.ends_with(".gd"):
				var text: String = FileAccess.get_file_as_string(dir.path_join(file))
				if text.contains("AudioStreamPlayer3D.new()") or text.contains("max_distance =") and text.contains("AudioStreamPlayer3D"):
					makers.append(file)
			elif file.ends_with(".tscn") and FileAccess.get_file_as_string(dir.path_join(file)).contains("AudioStreamPlayer3D"):
				makers.append(file)
	assert_eq(makers, ["sound_reach.gd"] as Array[String], "`SoundReach.voice` makes them all")


func test_a_crowd_is_as_loud_as_one_and_comes_back_slowly() -> void:
	assert_eq(SoundCrowd.level_for(0.0), 0.0)
	assert_eq(SoundCrowd.level_for(1.0), 0.0, "one alone plays at its level")
	assert_almost_eq(SoundCrowd.level_for(10.0), -10.0, TOL_DB)
	assert_almost_eq(SoundCrowd.level_for(1000.0), -SoundCrowd.MOST_DB, TOL_DB)
	var crowd := SoundCrowd.new()
	_crowd(crowd, 10, 1.0, 0.1)
	assert_lt(crowd.level_db, -9.0, "down within a tenth of a second")
	_crowd(crowd, 1, 1.0, STEP_S)
	assert_lt(crowd.level_db, -8.5, "no jump back")
	_crowd(crowd, 1, 1.0, 3.0)
	assert_gt(crowd.level_db, -0.1)


func test_a_far_fight_is_as_much_softer_as_a_far_gun() -> void:
	var near := SoundCrowd.new()
	var far := SoundCrowd.new()
	_crowd(near, 10, 1.0, 3.0)
	_crowd(far, 10, SoundReach.gain(6000.0), 3.0)
	assert_almost_eq(far.level_db, near.level_db, TOL_DB, "the crowd does not make up for the way")
	near.hear(1.0)
	_crowd(near, 10, SoundReach.gain(7000.0), 3.0)
	assert_gt(near.level_db, -1.0, "and ten far off hardly lower the one near by")


func _crowd(crowd: SoundCrowd, count: int, share: float, seconds: float) -> void:
	for _i: int in count:
		crowd.hear(share)
	crowd.step(seconds)


func test_the_world_gives_way_to_the_players_guns_and_the_radio() -> void:
	var duck := SoundDuck.new()
	duck.step(1.0, false)
	assert_eq(duck.level_db, 0.0)
	duck.own_shot()
	duck.step(0.2, false)
	assert_almost_eq(duck.level_db, -SoundDuck.BY_DB, 0.1)
	duck.step(0.2, false)
	duck.step(3.0, false)
	assert_almost_eq(duck.level_db, 0.0, TOL_DB, "and comes back")
	duck.step(0.3, true)
	assert_lt(duck.level_db, -SoundDuck.BY_DB + 0.1, "the radio")


func test_the_voices_go_to_what_matters_most() -> void:
	var pool: ShotVoices = _pool(3)
	var tone: AudioStreamWAV = _tone()
	var far: AudioStreamPlayer3D = pool.play(tone, Vector3(3000.0, 0.0, 0.0), 0.0, 60.0, 1.0, 1, 3000.0)
	pool.play(tone, Vector3(1000.0, 0.0, 0.0), 0.0, 60.0, 1.0, 2, 1000.0)
	pool.play(tone, Vector3(2000.0, 0.0, 0.0), 0.0, 60.0, 1.0, 3, 2000.0)
	assert_null(pool.play(tone, Vector3(3500.0, 0.0, 0.0), 0.0, 60.0, 1.0, 4, 3500.0), "a farther one waits")
	assert_eq(pool.active(), 3)
	assert_not_null(pool.play(tone, Vector3(3900.0, 0.0, 0.0), 0.0, 60.0, 1.0, 5, 3900.0 - ShotVoices.FOE_NEARER_M), "the target's is heard")
	assert_eq(pool.active(), 3, "never more than its count")
	assert_true(far.playing, "the farthest gives way")
	pool.update(ShotTails.FADE_S * 0.5)
	assert_between(far.volume_db, -20.0, -3.0, "by a fade, not a click")
	pool.update(ShotTails.FADE_S)
	assert_false(far.playing)
	for i: int in 3:
		assert_not_null(pool.play(tone, Vector3.ZERO, 0.0, 60.0, 1.0, 10 + i, ShotVoices.OWN_RANK), "the player's own always")
	assert_null(pool.play(tone, Vector3.ZERO, 0.0, 60.0, 1.0, 20, 0.0), "and nothing takes them")
	pool.stop_all()


func test_many_guns_play_softer_and_a_blast_or_the_players_own_does_not() -> void:
	var pool: ShotVoices = _pool(24)
	var tone: AudioStreamWAV = _tone()
	var guns: Array[AudioStreamPlayer3D] = []
	for i: int in 10:
		guns.append(pool.play(tone, Vector3(2000.0, 0.0, 10.0 * i), 4.0, 60.0, 1.0, i + 1, 2000.0, AudioBuses.WORLD, ShotVoices.Crowd.SMALL))
	var big: AudioStreamPlayer3D = pool.play(tone, Vector3(2000.0, 0.0, 0.0), 6.0, 180.0, 1.0, 50, 2000.0, AudioBuses.WORLD, ShotVoices.Crowd.BIG)
	var own: AudioStreamPlayer3D = pool.play(tone, Vector3(0.0, 0.0, 80.0), 5.0, 60.0, 1.0, 51, ShotVoices.OWN_RANK)
	for i: int in 60:
		pool.update(STEP_S)
	for gun: AudioStreamPlayer3D in guns:
		assert_almost_eq(gun.volume_db, 4.0 - 10.0, 0.1, "ten together as loud as one")
	assert_almost_eq(big.volume_db, 6.0, TOL_DB, "a capital's gun is no smaller for them")
	assert_almost_eq(own.volume_db, 5.0, TOL_DB)
	pool.stop_all()
