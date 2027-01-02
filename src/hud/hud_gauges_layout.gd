class_name HudGaugesLayout
extends RefCounted
## Where the instruments go on the window, pure: the bars, the speed readout, the radar, the drift sphere and the damage wireframes. In
## the chase view the ship fills the middle, so they stand in the bottom corners on dark plates; the cockpit view without console screens
## has them along the bottom. `HudLayout.compute` calls it. Sizes are px at 1080p, scaled.

## The gap to the window's sides, and how far the bars' tops stand above its bottom edge.
const MARGIN_PX: float = 48.0
const HULL_UP_PX: float = 100.0
const LOW_BAR_UP_PX: float = 56.0
const HULL_BAR_PX: Vector2 = Vector2(300.0, 18.0)
const BAR_PX: Vector2 = Vector2(260.0, 14.0)
const LIGHTS_ABOVE_CHARGE_PX: float = 28.0
## The damage wireframes, and the room over one for its caption.
const WIRE_PX: Vector2 = Vector2(150.0, 112.0)
const WIRE_CAPTION_PX: float = 26.0
## The gap between the own wireframe and the lines of what is damaged, right of it over the hull bar.
const DAMAGE_GAP_PX: float = 10.0
## The speed readout: how far up its middle line stands, and the room its REF and ALT lines have beside the drift sphere.
const CHASE_SPEED_UP_PX: float = 408.0
const COCKPIT_SPEED_UP_PX: float = 76.0
const CHASE_SPEED_TEXT_PX: float = 248.0
const COCKPIT_SPEED_TEXT_PX: float = 268.0
const DRIFT_GAP_PX: float = 8.0
const CHASE_DRIFT_RADIUS_PX: float = 44.0
const COCKPIT_DRIFT_RADIUS_PX: float = 58.0
const CHASE_RADAR_RADIUS_PX: float = 100.0
const COCKPIT_RADAR_RADIUS_PX: float = 78.0
## How far the radar's centre stands from the right edge and above the bottom one.
const CHASE_RADAR_IN_PX: float = 186.0
const CHASE_RADAR_UP_PX: float = 198.0
const COCKPIT_RADAR_UP_PX: float = 216.0
const COCKPIT_WIRE_GAP_PX: float = 28.0
## The plates reach this far past what stands on them, and the target's stands this far left of the radar's.
const PLATE_PAD_PX: float = 12.0
const PLATE_GAP_PX: float = 4.0
## A window smaller than this one's scale keeps the widths the gauges have here: their text gets no smaller either.
const LEAST_WIDE: float = float(HudBrush.LEAST_PX) / HudPainter.READOUT_SIZE
## At this hull or less the bar blinks, this many times a second.
const LOW_HULL: float = 0.25
const BLINK_HZ: float = 2.0
## How much taller a caption gets for each time the text's size grows, and the chase view's name over a wireframe, the speed from its
## angles' baseline to its top, and the lines under that; the gap over them.
const CAPTION_CAP_PX: float = HudPainter.READOUT_SIZE * HudBrush.CAP_HEIGHT
const WIRE_NAME_CAP_PX: float = 10.8
const SPEED_TOP_PX: float = 42.8
const SPEED_LINES_PX: float = 79.0
const COCKPIT_LINES_PX: float = 66.0
const SPEED_GAP_PX: float = 6.0


static func compute(input: HudInput, f: HudFrame) -> void:
	_values(input, f)
	var s: float = f.scale
	var end: Vector2 = input.viewport_size
	var margin: float = MARGIN_PX * s
	var grown: float = text_grown(s)
	var across: float = maxf(s * HudText.larger(), LEAST_WIDE)  # kept apart from `wide`, whose numbers are less exact
	var wide := Vector2(across, s)
	f.hull_rect = Rect2(Vector2(margin, end.y - (HULL_UP_PX + CAPTION_CAP_PX * (grown - 1.0)) * s), HULL_BAR_PX * wide)
	f.hull_percent = true
	f.fuel_rect = Rect2(Vector2(margin, end.y - LOW_BAR_UP_PX * s), BAR_PX * wide)
	f.charge_rect = Rect2(Vector2(end.x - margin - BAR_PX.x * wide.x, end.y - LOW_BAR_UP_PX * s), BAR_PX * wide)
	f.running_lights_pos = f.charge_rect.position + Vector2(0.0, -LIGHTS_ABOVE_CHARGE_PX * grown * s)
	f.own_silhouette_rect = Rect2(Vector2(margin, f.hull_rect.position.y - (WIRE_CAPTION_PX + CAPTION_CAP_PX * (grown - 1.0) + WIRE_PX.y) * s), WIRE_PX * s)
	var beside: float = f.own_silhouette_rect.end.x + DAMAGE_GAP_PX * s
	f.own_damage_rect = Rect2(beside, f.own_silhouette_rect.position.y, f.hull_rect.end.x - beside, f.own_silhouette_rect.size.y)
	f.own_damage_size = HudText.of(HudPainter.DAMAGE_SIZE)
	f.own_damage_step = HudPainter.DAMAGE_LINE_PX * HudText.grown(HudPainter.DAMAGE_SIZE, s)
	if input.cockpit:
		_cockpit(f, s, across, end)
	else:
		_chase(f, s, across, end)
	if input.target_wire == null or input.target == null:
		f.target_silhouette_rect = Rect2()
	f.speed_size = HudText.of(HudPainter.SPEED_SIZE)
	f.speed_steps *= grown
	f.bar_caption_size = HudText.of(HudPainter.READOUT_SIZE)
	f.wire_caption_size = HudText.of(HudPainter.WIRE_SIZE)
	if not input.cockpit:
		f.plates = _plates(f, s, across)


## How much larger the gauges' captions are than by default; what stands round them never comes closer than it does then.
static func text_grown(s: float) -> float:
	return maxf(HudText.grown(HudPainter.READOUT_SIZE, s), 1.0)


## How far the chase view's gauges and their plates reach in from the window's sides, px: the bars, the target's wireframe beside the
## radar, or the speed beside the drift sphere.
static func corner_width(s: float) -> float:
	var bars: float = MARGIN_PX * s + HULL_BAR_PX.x * maxf(s * HudText.larger(), LEAST_WIDE)
	var wire: float = (MARGIN_PX + BAR_PX.x + 2.0 * PLATE_PAD_PX + PLATE_GAP_PX + WIRE_PX.x) * s
	var speed: float = (MARGIN_PX + DRIFT_GAP_PX + 2.0 * CHASE_DRIFT_RADIUS_PX) * s + CHASE_SPEED_TEXT_PX * maxf(s * HudText.larger(), LEAST_WIDE)
	return maxf(maxf(bars, wire), speed) + PLATE_PAD_PX * s


# The cockpit view without console screens: everything along the bottom, the readouts in the middle.
static func _cockpit(f: HudFrame, s: float, wide: float, end: Vector2) -> void:
	var more: float = text_grown(s) - 1.0
	f.speed_pos = Vector2(end.x * 0.5, end.y - (COCKPIT_SPEED_UP_PX + COCKPIT_LINES_PX * more) * s)  # room for three lines under it
	f.speed_align_right = false
	f.speed_text_width = COCKPIT_SPEED_TEXT_PX * wide
	f.drift_radius_px = COCKPIT_DRIFT_RADIUS_PX * s
	f.drift_centre = f.speed_pos + Vector2(-f.speed_text_width * 0.5 - DRIFT_GAP_PX * s - f.drift_radius_px, -30.0 * s)
	f.radar_radius_px = COCKPIT_RADAR_RADIUS_PX * s
	f.radar_centre = Vector2(end.x * 0.5, end.y - (COCKPIT_RADAR_UP_PX + (COCKPIT_LINES_PX + SPEED_TOP_PX) * more) * s)
	f.target_silhouette_rect = Rect2(f.radar_centre + Vector2(f.radar_radius_px + COCKPIT_WIRE_GAP_PX * s, -WIRE_PX.y * 0.5 * s), WIRE_PX * s)


# The chase view: the speed over the radar over the charge bar in the right corner, the target's wireframe left of the radar.
static func _chase(f: HudFrame, s: float, wide: float, end: Vector2) -> void:
	f.speed_pos = Vector2(end.x - MARGIN_PX * s, end.y - (CHASE_SPEED_UP_PX + SPEED_LINES_PX * (text_grown(s) - 1.0)) * s)
	f.speed_align_right = true
	f.speed_text_width = CHASE_SPEED_TEXT_PX * wide
	f.drift_radius_px = CHASE_DRIFT_RADIUS_PX * s
	f.drift_centre = f.speed_pos + Vector2(-f.speed_text_width - DRIFT_GAP_PX * s - f.drift_radius_px, 0.0)
	f.radar_radius_px = CHASE_RADAR_RADIUS_PX * s
	f.radar_centre = end - Vector2(CHASE_RADAR_IN_PX, CHASE_RADAR_UP_PX) * s
	var right: float = f.speed_pos.x - (BAR_PX.x + 2.0 * PLATE_PAD_PX + PLATE_GAP_PX) * s
	f.target_silhouette_rect = Rect2(Vector2(right - WIRE_PX.x * s, f.radar_centre.y - WIRE_PX.y * 0.5 * s), WIRE_PX * s)


# The dark plates behind the chase view's gauges, so they read over a station: the own ship, the speed, the radar, and the target when its
# wireframe shows.
static func _plates(f: HudFrame, s: float, wide: float) -> Array[Rect2]:
	var pad: float = PLATE_PAD_PX * s
	var more: float = text_grown(s) - 1.0
	var caption: float = (WIRE_CAPTION_PX + CAPTION_CAP_PX * more) * s
	var over: float = (WIRE_CAPTION_PX * 0.6 + WIRE_NAME_CAP_PX * more) * s
	var own := Rect2(Vector2(f.hull_rect.position.x, f.hull_rect.position.y - caption), Vector2(f.hull_rect.size.x, caption + f.hull_rect.size.y))
	if f.own_wire != null or f.own_layout != DamageZones.Layout.NONE:
		own = own.expand(f.own_silhouette_rect.position - Vector2(0.0, over))
	if not f.fuel_unlimited:
		own = own.expand(Vector2(own.position.x, f.fuel_rect.end.y))
	var right: float = f.speed_pos.x
	var speed_top: float = f.drift_centre.y - f.drift_radius_px - (14.0 + WIRE_NAME_CAP_PX * more) * s  # over the sphere's caption
	if more > 0.0:
		speed_top = minf(speed_top, f.speed_pos.y - (SPEED_TOP_PX * (more + 1.0) + SPEED_GAP_PX) * s)
	var radar_top: float = f.radar_centre.y - f.radar_radius_px
	var speed := Rect2(f.drift_centre.x - f.drift_radius_px, speed_top, 0.0, 0.0).expand(Vector2(right, radar_top - 2.0 * pad))
	var radar := Rect2(right - BAR_PX.x * s, radar_top, 0.0, 0.0).expand(Vector2(right, f.charge_rect.end.y))
	var out: Array[Rect2] = [own.grow(pad), speed.grow(pad)]
	if wide > s:  # the wider charge bar has a plate of its own under the radar's, so the target's keeps its place
		var lights: float = float(HudBrush.px_of(f.bar_caption_size * s)) if more > 0.0 else float(HudBrush.LEAST_PX)
		var foot := Rect2(f.charge_rect.position.x, f.running_lights_pos.y - lights, 0.0, 0.0).expand(f.charge_rect.end)
		radar.end.y = foot.position.y - 2.0 * pad
		out.append(foot.grow(pad))
	out.append(radar.grow(pad))
	if f.target_silhouette_rect.size != Vector2.ZERO:
		out.append(f.target_silhouette_rect.expand(f.target_silhouette_rect.position - Vector2(0.0, over)).grow(pad))
	return out


# What the gauges say.
static func _values(input: HudInput, f: HudFrame) -> void:
	f.hull_fraction = clampf(input.hull_fraction, 0.0, 1.0)
	f.hull_color = HudLayout.hull_color(f.hull_fraction)
	f.hull_low = f.hull_fraction <= LOW_HULL
	f.hull_lit = not f.hull_low or fposmod(input.now_s * BLINK_HZ, 1.0) < 0.5
	f.hull_word = ShipLife.word_of(input.hull_part)
	f.hull_healable = clampf(input.hull_healable, 0.0, 1.0)
	f.god = input.god
	f.own_stealth = HudLockNote.OWN[input.own_spotted]
	f.own_stealth_color = HudLockNote.own_color(input.own_spotted)
	f.fuel_fraction = clampf(input.fuel_fraction, 0.0, 1.0)
	f.fuel_unlimited = input.fuel_unlimited
	f.own_layout = input.damage_layout
	f.own_zones = input.damage_zones
	f.own_wire = input.own_wire
	f.own_damage = input.own_damage
	if input.target != null and input.target.damage_layout != DamageZones.Layout.NONE and not input.target_unknown:
		f.target_layout = input.target.damage_layout
		f.target_zones = input.target.damage_zones
	if input.target != null and input.target_wire != null:
		f.target_wire = input.target_wire
		f.target_wire_alpha = input.target_wire_alpha
	f.charge_fraction = clampf(input.charge_fraction, 0.0, 1.0)
	f.armed = input.armed or not input.tool_text.is_empty()
	f.fire_mode = input.fire_mode
	f.charge_text = _charge_text(input)
	f.charge_color = _charge_color(input)
	f.running_lights_dark = not input.running_lights
	f.running_lights_text = "LIGHTS OFF" if f.running_lights_dark else "LIGHTS ON"


# What stands over the charge bar: a tool in the gun's place, else the weapon, its fire mode, and the missiles left.
static func _charge_text(input: HudInput) -> String:
	if not input.tool_text.is_empty():
		return input.tool_text
	if _is_out(input):
		return "%s  %s" % [_mode_word(input), "OUT" if input.weapon_powered else "NO POWER"]
	if input.missiles_left >= 0 and input.missiles_chosen:
		return "MISSILES  %d" % input.missiles_left
	var text: String = ("CHARGE  %s %s" % [input.fire_mode, input.beams if input.gun_bears < 0 else HudLockNote.ARC[input.gun_bears]]).strip_edges().to_upper()
	if input.shield_up:  # no longer than the bar under it
		text = "%s  SHIELD UP" % (("%s ON" % input.fire_mode).to_upper() if input.beams.to_lower() == "on" else "CHARGE")
	elif input.weapon_standing.x < input.weapon_standing.y:  # some of them are shot off
		text = "%s  %d/%d LEFT" % [text.trim_prefix("CHARGE  "), input.weapon_standing.x, input.weapon_standing.y]
	if input.tubes.z >= 0:
		text = _tubes_text(input.fire_mode, input.tubes)
	return "%s  MSL %d" % [text, input.missiles_left] if input.missiles_left >= 0 else text


# Whether the weapon chosen cannot fire at all: none of it is left, or the ship has no power for it.
static func _is_out(input: HudInput) -> bool:
	return input.weapon_standing.y > 0 and (input.weapon_standing.x == 0 or not input.weapon_powered)


# The weapon, for a line with no room for how it fires.
static func _mode_word(input: HudInput) -> String:
	return "GUNS" if input.fire_mode in ["alternating", "linked"] else input.fire_mode.to_upper()


static func _charge_color(input: HudInput) -> Color:
	if not input.tool_text.is_empty():
		return HudLayout.LINE_COLOR
	return HudLayout.RED if _is_out(input) else HudLayout.AMBER if input.weapon_standing.x < input.weapon_standing.y else HudLayout.LINE_COLOR


# What the charge bar says of a capital's launch tubes (`HudInput.tubes`): `MISSILES  3/4  37 LEFT`.
static func _tubes_text(mode: String, tubes: Vector3i) -> String:
	var said: String = "EMPTY" if tubes.z == 0 else "TUBES LOST" if tubes.y == 0 else "%d/%d  %d LEFT" % [tubes.x, tubes.y, tubes.z]
	return "%s  %s" % [mode.to_upper(), said]
