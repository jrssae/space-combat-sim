extends GutTest
## `PortableBasis.from_euler` (M9-T05): the parity tests' turned inputs with Linux's bits on every platform. Its stored
## entries must be what glibc gives on Linux, and everywhere it must be the engine's turn to within rounding. That it equals
## the engine's basis bit for bit on the tests' own inputs is held by those tests (`PortableBasis.finish`).


func test_the_stored_entries_are_the_engines_trig_on_linux() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(ParityFixture.DIR + PortableBasis.FIXTURE + ".json"))
	assert_true(data is Dictionary, "the entries are stored")
	if not data is Dictionary:
		return
	if not ParityFixture.exact():
		pass_test("the entries are glibc's: compared with the engine on Linux only")
		return
	var entries: int = 0
	var differ: PackedStringArray = []
	for case: Dictionary in (data as Dictionary).values():
		for key: String in case:
			var angle: float = key.hex_decode().to_float32_array()[0]
			var engine: Basis = Basis.from_euler(Vector3(angle, 0.0, 0.0))
			var sin_cos: String = case[key]
			entries += 1
			if engine.y.z != sin_cos.left(8).hex_decode().to_float32_array()[0] \
					or engine.y.y != sin_cos.right(8).hex_decode().to_float32_array()[0]:
				differ.append(key)
	assert_gt(entries, 0, "some angles need an entry")
	assert_eq(differ.size(), 0, "every entry is the engine's sine and cosine: %s" % [differ.slice(0, 4)])


func test_it_is_the_engines_turn_everywhere() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 906
	var worst: float = 0.0
	for i: int in 2000:
		var e := Vector3(rng.randf_range(-30.0, 30.0), rng.randf_range(-30.0, 30.0), rng.randf_range(-30.0, 30.0))
		var b: Basis = PortableBasis.from_euler(e)
		var engine: Basis = Basis.from_euler(e)
		for k: int in 3:
			worst = maxf(worst, (b[k] - engine[k]).length())
		worst = maxf(worst, absf(b.determinant() - 1.0))
	assert_lt(worst, 1.0e-5, "within rounding of the engine's turn, and a rotation (worst %.9f)" % worst)


func test_its_axis_turn_is_the_engines_turn_everywhere() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2020
	var worst: float = 0.0
	for i: int in 2000:
		var axis := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		if axis.length_squared() < 1e-6:
			continue
		axis = axis.normalized()
		var angle: float = rng.randf_range(-30.0, 30.0)
		var b: Basis = PortableBasis.from_axis_angle(axis, angle)
		var engine := Basis(axis, angle)
		for k: int in 3:
			worst = maxf(worst, (b[k] - engine[k]).length())
		worst = maxf(worst, absf(b.determinant() - 1.0))
	assert_lt(worst, 1.0e-5, "within rounding of the engine's axis turn, and a rotation (worst %.9f)" % worst)


func test_an_angle_missing_from_the_table_is_counted() -> void:
	if not ParityFixture.exact() or ParityFixture.recording():
		pass_test("the table is read bit for bit on Linux outside a recording only")
		return
	# The 2 000-angle sweep's inputs are not the parity tests' angles, so some need an entry the table lacks.
	PortableBasis.begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = 906
	var tried: int = 0
	while PortableBasis.missing() == 0 and tried < 2000:
		PortableBasis.from_euler(Vector3(rng.randf_range(-30.0, 30.0), 0.0, 0.0))
		tried += 1
	assert_gt(PortableBasis.missing(), 0, "an angle glibc rounds off the 64-bit value, not in the table, is met (%d tried)" % tried)
	# Outside a recording `finish` writes nothing; it must report the missing entry and forget it.
	assert_gt(PortableBasis.finish("unused"), 0, "finish counts the missing entry")
	assert_eq(PortableBasis.missing(), 0, "and starts the next test clean")
