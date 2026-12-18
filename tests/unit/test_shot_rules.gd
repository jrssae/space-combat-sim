extends GutTest
## The frame rules (`ShotRules`, Q149): no cinematic frame is all black, all white or one dead flat colour, but for exactly two
## moments of the player's
## gate jump: the white ring flash as the ship goes through, and the 0.75 s hard cut to black after it. The tests pin those two
## to their state and length, and every other moment of a jump to no exception.

const DT: float = 1.0 / 60.0


static func _flat(colour: Color, w: int = 320, h: int = 180) -> Image:
	var image := Image.create(w, h, false, Image.FORMAT_RGB8)
	image.fill(colour)
	return image


# A funnel's wall: `colour` in streaks of light and dark, as a camera down a lit vortex sees it.
static func _streaks(colour: Color, w: int = 320, h: int = 180) -> Image:
	var image: Image = _flat(colour, w, h)
	for y: int in range(0, h, 6):
		image.fill_rect(Rect2i(0, y, w, 3), colour.lightened(0.35))
	return image


func test_a_frame_is_all_black_only_with_nothing_lit_in_it() -> void:
	assert_eq(ShotRules.kind_of(_flat(Color.BLACK)), ShotRules.Kind.BLACK)
	assert_eq(ShotRules.kind_of(_flat(Color(0.02, 0.02, 0.02))), ShotRules.Kind.BLACK, "near black is black")
	# The darkest frame the gate's forming take shows (mean about 0.01): lit arms and a blue speck in the dark. A picture.
	var dim: Image = _flat(Color(0.005, 0.005, 0.01))
	dim.fill_rect(Rect2i(40, 60, 60, 4), Color(0.9, 0.3, 0.4))
	dim.fill_rect(Rect2i(200, 90, 4, 4), Color(0.2, 0.5, 1.0))
	assert_eq(ShotRules.kind_of(dim), ShotRules.Kind.PICTURE, "lamps in the dark are a picture")
	var speck: Image = _flat(Color.BLACK)
	speck.fill_rect(Rect2i(150, 80, 1, 1), Color.WHITE)
	assert_eq(ShotRules.kind_of(speck), ShotRules.Kind.BLACK, "one lit pixel is not a picture")
	# A small ship in a black throat (a camera down the funnel just before the ring): nearly black, so it breaks the rule.
	var ship: Image = _flat(Color.BLACK)
	ship.fill_rect(Rect2i(0, 0, 320, 22), Color.BLACK)
	ship.fill_rect(Rect2i(150, 60, 8, 4), Color(0.7, 0.7, 0.7))
	assert_eq(ShotRules.kind_of(ship), ShotRules.Kind.BLACK, "a speck of a ship does not save a black frame")


func test_a_frame_is_all_white_only_with_nothing_showing_through() -> void:
	assert_eq(ShotRules.kind_of(_flat(Color.WHITE)), ShotRules.Kind.WHITE)
	assert_eq(ShotRules.kind_of(_flat(Color(1.0, 0.95, 0.97))), ShotRules.Kind.WHITE, "a tinted white-out is white")
	var ship: Image = _flat(Color.WHITE)
	ship.fill_rect(Rect2i(130, 70, 60, 30), Color(0.1, 0.1, 0.12))  # a ship's silhouette against the glow
	assert_eq(ShotRules.kind_of(ship), ShotRules.Kind.PICTURE, "a silhouette in the glow is a picture")
	assert_eq(ShotRules.kind_of(_streaks(Color(0.3, 0.5, 0.9))), ShotRules.Kind.PICTURE, "a bright blue vortex is not white")


func test_the_letterbox_bars_are_no_part_of_the_picture() -> void:
	# A cinematic take is letterboxed: black bars over and under the picture.
	var white: Image = _flat(Color.WHITE)
	white.fill_rect(Rect2i(0, 0, 320, 22), Color.BLACK)
	white.fill_rect(Rect2i(0, 158, 320, 22), Color.BLACK)
	assert_eq(ShotRules.kind_of(white), ShotRules.Kind.WHITE, "the ring flash filling the picture is all white")
	var black: Image = _flat(Color.BLACK)
	assert_eq(ShotRules.kind_of(black), ShotRules.Kind.BLACK)
	var nearly_white: Image = white.duplicate() as Image
	nearly_white.fill_rect(Rect2i(150, 80, 4, 3), Color(0.2, 0.2, 0.2))
	assert_eq(ShotRules.kind_of(nearly_white), ShotRules.Kind.WHITE, "a speck does not save a white frame either")
	var picture: Image = white.duplicate() as Image
	picture.fill_rect(Rect2i(0, 22, 200, 136), Color(0.05, 0.1, 0.3))
	assert_eq(ShotRules.kind_of(picture), ShotRules.Kind.PICTURE, "a white glow over part of the picture is a picture")


func test_only_the_black_cut_allows_black_and_only_the_ring_flash_allows_white() -> void:
	var black: Image = _flat(Color.BLACK)
	var white: Image = _flat(Color.WHITE)
	var picture: Image = _streaks(Color(0.2, 0.3, 0.5))
	assert_eq(ShotRules.broken(black, ShotRules.Exception.BLACK_CUT), "")
	assert_eq(ShotRules.broken(white, ShotRules.Exception.RING_FLASH), "")
	assert_ne(ShotRules.broken(black), "", "black anywhere else breaks the rule")
	assert_ne(ShotRules.broken(white), "", "white anywhere else breaks the rule")
	assert_ne(ShotRules.broken(white, ShotRules.Exception.BLACK_CUT), "", "the black cut is no excuse for white")
	assert_ne(ShotRules.broken(black, ShotRules.Exception.RING_FLASH), "", "nor the ring flash for black")
	for exception: ShotRules.Exception in [ShotRules.Exception.NONE, ShotRules.Exception.RING_FLASH, ShotRules.Exception.BLACK_CUT]:
		assert_eq(ShotRules.broken(picture, exception), "", "a picture is always fine")
	assert_eq(ShotRules.EXCEPTION_NAMES.size(), 3, "two exceptions and none")


func test_a_dead_flat_colour_frame_breaks_the_rule_outside_the_two_exceptions() -> void:
	# The funnel's wall with its streaks gone, close to the ring: one flat orange, a small ship on it or not.
	var orange: Image = _flat(Color(0.7, 0.35, 0.06))
	assert_eq(ShotRules.kind_of(orange), ShotRules.Kind.FLAT)
	orange.fill_rect(Rect2i(150, 70, 12, 6), Color(0.6, 0.6, 0.65))
	assert_eq(ShotRules.kind_of(orange), ShotRules.Kind.FLAT, "a small ship does not save a dead frame")
	var blue: Image = _flat(Color(0.05, 0.2, 0.5))
	blue.fill_rect(Rect2i(250, 20, 40, 40), Color(0.6, 0.45, 0.4))  # a moon over a flat blue wall
	assert_eq(ShotRules.kind_of(blue), ShotRules.Kind.FLAT, "nor does a moon in a corner")
	assert_ne(ShotRules.broken(orange), "", "a dead frame breaks the rule")
	assert_eq(ShotRules.broken(orange, ShotRules.Exception.RING_FLASH), "", "on its way into the ring flash it may")
	assert_eq(ShotRules.broken(orange, ShotRules.Exception.BLACK_CUT), "", "or out of the black cut")
	# What is no dead frame: the same wall with its streaks, a dark starfield, a large lit hull over the wall.
	assert_eq(ShotRules.kind_of(_streaks(Color(0.7, 0.35, 0.06))), ShotRules.Kind.PICTURE, "streaks are detail")
	var stars: Image = _flat(Color(0.01, 0.01, 0.02))
	for i: int in 200:
		stars.fill_rect(Rect2i((i * 37) % 320, (i * 53) % 180, 1, 1), Color(0.8, 0.8, 0.9))
	assert_ne(ShotRules.kind_of(stars), ShotRules.Kind.FLAT, "a dark sky is no flat colour")
	var hull: Image = _flat(Color(0.05, 0.2, 0.5))
	hull.fill_rect(Rect2i(0, 90, 320, 50), Color(0.4, 0.4, 0.42))
	assert_eq(ShotRules.kind_of(hull), ShotRules.Kind.PICTURE, "a hull across the frame is a picture")


func test_the_black_cut_is_0_75_s_after_the_ring_flash() -> void:
	assert_almost_eq(GateJump.AWAY_S, 0.75, 1e-4, "Q149's black cut")
	assert_gt(GateJump.RING_HOLD_S, 0.0)
	assert_eq(ShotRules.exception_at(GateJump.State.FLASH, 0.0), ShotRules.Exception.RING_FLASH)
	assert_eq(ShotRules.exception_at(GateJump.State.FLASH, GateJump.RING_HOLD_S), ShotRules.Exception.NONE)
	assert_eq(ShotRules.exception_at(GateJump.State.AWAY, GateJump.AWAY_S - 0.01), ShotRules.Exception.BLACK_CUT)
	assert_eq(ShotRules.exception_at(GateJump.State.AWAY, GateJump.AWAY_S), ShotRules.Exception.NONE)
	for state: int in GateJump.STATE_NAMES.size():
		if state != GateJump.State.FLASH and state != GateJump.State.AWAY:
			assert_eq(ShotRules.exception_at(state as GateJump.State, 0.1), ShotRules.Exception.NONE,
					"no exception while %s" % GateJump.STATE_NAMES[state])


# A whole jump, tick by tick: the run-in, through the ring (with wingmen following when `held`), the black, the arrival and
# the way out. Returns per tick [exception, black level].
func _jump(held: bool) -> Array:
	var jump := GateJump.new()
	jump.start()
	var departure := Vector3(0.0, 0.0, -1000.0)
	var ticks: Array = []
	var through_at: int = 90
	var hold_ends_at: int = through_at + 120
	var placed_at: int = 0
	for tick: int in 900:
		var went_through: bool = tick == through_at
		jump.hold_wanted = held and tick < hold_ends_at
		var placed: bool = jump.state == GateJump.State.ARRIVING and placed_at == 0
		if placed:
			placed_at = tick
		var local: Vector3 = departure if jump.state == GateJump.State.LINE_UP \
				else Vector3(0.0, 0.0, -(tick - placed_at) * DT * 400.0) if placed_at > 0 else Vector3.ZERO
		jump.step(DT, local, departure, true, went_through, placed, 0.0)
		ticks.append([ShotRules.exception_of(jump), jump.black_level, jump.state])
		if jump.state == GateJump.State.IDLE:
			break
	assert_eq(jump.completed, 1, "the jump ran through")
	return ticks


# The ticks of each run of `exception` in `ticks`: [first, count] pairs.
static func _runs(ticks: Array, exception: ShotRules.Exception) -> Array:
	var out: Array = []
	for i: int in ticks.size():
		if ticks[i][0] == exception:
			if out.is_empty() or int(out[-1][0]) + int(out[-1][1]) != i:
				out.append([i, 0])
			out[-1][1] = int(out[-1][1]) + 1
	return out


func test_a_jump_has_one_ring_flash_then_one_black_cut_and_no_other_exception() -> void:
	var ticks: Array = _jump(false)
	var flashes: Array = _runs(ticks, ShotRules.Exception.RING_FLASH)
	var cuts: Array = _runs(ticks, ShotRules.Exception.BLACK_CUT)
	assert_eq(flashes.size(), 1, "one ring flash")
	assert_eq(cuts.size(), 1, "one black cut")
	assert_almost_eq(int(flashes[0][1]) * DT, GateJump.RING_HOLD_S, DT * 1.5, "the ring flash's length")
	assert_almost_eq(int(cuts[0][1]) * DT, 0.75, DT * 1.5, "the black cut's 0.75 s")
	assert_eq(int(cuts[0][0]), int(flashes[0][0]) + int(flashes[0][1]), "the cut straight after the flash")
	for i: int in ticks.size():
		var in_cut: bool = ticks[i][0] == ShotRules.Exception.BLACK_CUT
		if float(ticks[i][1]) > 0.0:
			assert_true(in_cut, "the screen's black only in the cut (tick %d, %s)" % [i, GateJump.STATE_NAMES[ticks[i][2]]])


func test_a_jump_held_for_its_wingmen_cuts_away_at_the_flash_and_keeps_the_black_cut() -> void:
	var ticks: Array = _jump(true)
	assert_eq(_runs(ticks, ShotRules.Exception.RING_FLASH).size(), 0, "the hold cuts outside at the flash's peak, never on white")
	var cuts: Array = _runs(ticks, ShotRules.Exception.BLACK_CUT)
	assert_eq(cuts.size(), 1, "then the one black cut")
	assert_almost_eq(int(cuts[0][1]) * DT, 0.75, DT * 1.5)
	for i: int in ticks.size():
		if float(ticks[i][1]) > 0.0:
			assert_eq(ticks[i][0], ShotRules.Exception.BLACK_CUT, "the screen's black only in the cut (tick %d)" % i)
