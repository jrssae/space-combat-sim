class_name ShotRules
extends RefCounted
## The frame rules of every cinematic take (architecture §21, "No all-black or all-white frame"): no frame is all black, all
## white or one flat colour with no detail (a dead frame), with exactly two exceptions, both in the player's gate jump (Q149): the white ring flash as the ship goes through the
## black ring (`GateJump`'s `FLASH`, `RING_HOLD_S` long) and the hard cut to black after it (`AWAY`, `AWAY_S`, 0.75 s). Pure: a
## frame's picture and the jump's state and clock. The shot reviews' captures judge every frame by it.

enum Exception { NONE, RING_FLASH, BLACK_CUT }
const EXCEPTION_NAMES: Array[StringName] = [&"none", &"ring_flash", &"black_cut"]

## What a frame shows as a whole.
enum Kind { PICTURE, BLACK, WHITE, FLAT }
const KIND_NAMES: Array[StringName] = [&"picture", &"black", &"white", &"flat"]

## All black, or nearly: under this share of its pixels are over `BLACK_LUMA`, so a speck or a small ship in the dark does not
## make it a picture (lit lamps along a gate's arms do).
const BLACK_LUMA: float = 0.04
const BLACK_LIT_SHARE: float = 0.003
## All white, or nearly: all but this share of its pixels are over `WHITE_LUMA`.
const WHITE_LUMA: float = 0.85
const WHITE_DARK_SHARE: float = 0.02
## One flat colour, a dead frame: its middle colour is lit (luma at least `FLAT_LUMA`, under `WHITE_LUMA`) and at least `FLAT_SHARE` of its pixels
## are within `FLAT_DELTA` of it in every channel (a funnel's wall whose streaks have gone, a small ship on it or not).
const FLAT_LUMA: float = 0.08
const FLAT_DELTA: float = 0.06
const FLAT_SHARE: float = 0.875
## Frames are judged on a copy this many pixels wide (the picture's own aspect).
const SAMPLE_W: int = 160
## The letterbox's bars: dark rows at the top and the bottom, each at most this share of the height.
const BAR_SHARE: float = 0.2


## What `image` shows as a whole.
static func kind_of(image: Image) -> Kind:
	if image == null or image.is_empty():
		return Kind.PICTURE
	var sample: Image = image.duplicate() as Image
	if sample.is_compressed():
		sample.decompress()
	sample.convert(Image.FORMAT_RGB8)
	var w: int = mini(SAMPLE_W, sample.get_width())
	sample.resize(w, maxi(roundi(float(w) * sample.get_height() / sample.get_width()), 1), Image.INTERPOLATE_NEAREST)
	# The cinematic letterbox's black bars are no part of the picture: only the rows between them are judged.
	var rows: Vector2i = _picture_rows(sample)
	var lit: int = 0  # pixels over the black threshold
	var dark: int = 0  # pixels under the white one
	var pixels: Array[Color] = []
	var channels: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
	for y: int in range(rows.x, rows.y + 1):
		for x: int in sample.get_width():
			var c: Color = sample.get_pixel(x, y)
			var luma: float = c.get_luminance()
			if luma >= BLACK_LUMA:
				lit += 1
			if luma < WHITE_LUMA:
				dark += 1
			pixels.append(c)
			channels[0].append(c.r)
			channels[1].append(c.g)
			channels[2].append(c.b)
	var total: float = float(pixels.size())
	if lit < total * BLACK_LIT_SHARE:
		return Kind.BLACK
	if dark <= floori(total * WHITE_DARK_SHARE):
		return Kind.WHITE
	return Kind.FLAT if _flat(pixels, channels) else Kind.PICTURE


# Whether `pixels` are one lit colour with next to no detail: most of them close to their middle colour (each channel's median).
static func _flat(pixels: Array[Color], channels: Array[PackedFloat32Array]) -> bool:
	var middle := Color()
	for i: int in 3:
		channels[i].sort()
		middle[i] = channels[i][channels[i].size() / 2]
	if middle.get_luminance() < FLAT_LUMA or middle.get_luminance() >= WHITE_LUMA:
		return false  # a dark sky, or a glow the white rule judges
	var near: int = 0
	for c: Color in pixels:
		if absf(c.r - middle.r) < FLAT_DELTA and absf(c.g - middle.g) < FLAT_DELTA and absf(c.b - middle.b) < FLAT_DELTA:
			near += 1
	return near >= FLAT_SHARE * pixels.size()


# The rows of `sample` between the letterbox's bars: dark rows at the top and the bottom, up to `BAR_SHARE` of the height each.
static func _picture_rows(sample: Image) -> Vector2i:
	var h: int = sample.get_height()
	var bar_max: int = floori(h * BAR_SHARE)
	var top: int = 0
	while top < bar_max and _row_dark(sample, top):
		top += 1
	var bottom: int = h - 1
	while h - 1 - bottom < bar_max and _row_dark(sample, bottom):
		bottom -= 1
	return Vector2i(top, bottom)


static func _row_dark(sample: Image, y: int) -> bool:
	for x: int in sample.get_width():
		if sample.get_pixel(x, y).get_luminance() >= BLACK_LUMA:
			return false
	return true


## The allowed exception the player's jump is in at `state`, `state_s` seconds into it (NONE when none).
static func exception_at(state: GateJump.State, state_s: float) -> Exception:
	if state == GateJump.State.FLASH and state_s < GateJump.RING_HOLD_S:
		return Exception.RING_FLASH
	if state == GateJump.State.AWAY and state_s < GateJump.AWAY_S:
		return Exception.BLACK_CUT
	return Exception.NONE


## The exception `jump` is in now (NONE with no jump).
static func exception_of(jump: GateJump) -> Exception:
	return exception_at(jump.state, jump.state_s) if jump != null else Exception.NONE


## Whether a frame of `kind` keeps the rules in `exception`: a picture always; all black only in the black cut, all white only in
## the ring flash; a flat one only on its way into or out of either.
static func allows(kind: Kind, exception: Exception) -> bool:
	match kind:
		Kind.BLACK:
			return exception == Exception.BLACK_CUT
		Kind.WHITE:
			return exception == Exception.RING_FLASH
		Kind.FLAT:
			return exception != Exception.NONE
	return true


## Why `image`, taken with the jump in `exception`, breaks a rule ("" when it keeps them).
static func broken(image: Image, exception: Exception = Exception.NONE) -> String:
	var kind: Kind = kind_of(image)
	if allows(kind, exception):
		return ""
	return "%s frame (%s)" % ["a dead, flat-colour" if kind == Kind.FLAT else "an all-%s" % KIND_NAMES[kind], "outside the jump's two exceptions" if exception == Exception.NONE \
			else "in the %s" % String(EXCEPTION_NAMES[exception]).replace("_", " ")]
