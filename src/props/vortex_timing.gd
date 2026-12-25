class_name VortexTiming
extends RefCounted
## When a jump vortex flashes, unfolds, stays open and closes (M6-T14, T19, D69; M7-T23), on the reference's timing
## (`docs/design-references.md`, "Jumpgate (M6)"): an optional lead-in that belongs to whoever opens it (a jumpgate's arm
## sequence, `GateActivation`; none for a ship-made point), then the flash at the centre, the funnel unfolding from that point
## to its rim, open while ships pass, then folding back to the point and ending in a flash there like the opening one (the
## maintainer, 2026-11-12). Pure: every answer is a function of the age (sim seconds
## since the opening began), so a pause freezes it and a test can ask any instant.
##
## One opening has one direction. `extend` keeps it open longer while a ship is still on its way; `close_now` starts the close as
## soon as the vortex is fully open (a gate is not shut down quickly).

enum Phase { ACTIVATE, FLASH, GROW, OPEN, CLOSING, END_FLASH, CLOSED }
const PHASE_NAMES: Array[String] = ["activate", "flash", "grow", "open", "closing", "end_flash", "closed"]

## Seconds, from `data/jump/vortex_look.json` (M7-T23, read off the maintainer's GIF): the flash from its start to the funnel's
## first growth, and the funnel's unfolding.
static var FLASH_S: float = VortexLook.number("timing", "flash_s", 1.4)
static var GROW_S: float = VortexLook.number("timing", "grow_s", 1.2)
## The funnel folds back to its centre within about a second of starting to close.
static var CLOSE_S: float = VortexLook.number("timing", "close_s", 1.0)
## Then the closing flash at the centre dies away.
static var END_FLASH_S: float = VortexLook.number("timing", "end_flash_s", 1.0)
## Open long enough for a ship that is already lined up to pass (3 to 4 s in the clips).
static var DEFAULT_HOLD_S: float = VortexLook.number("timing", "hold_s", 4.0)
## A ship's own point stays open this long once fully open, or until the whole ship is through and `POINT_AFTER_S` more,
## whichever is longer.
static var POINT_HOLD_S: float = VortexLook.number("point", "hold_s", 20.0)
static var POINT_AFTER_S: float = VortexLook.number("point", "after_s", 8.0)
## An opening holds its lead-in at most this long while AI pilots are still leaving its funnel (M8-T17: `JumpVortex`).
static var CLEAR_WAIT_S: float = VortexLook.number("timing", "clear_wait_s", 6.0)
## A ship's own jump point: a small star that holds this long before it flares (the lead-in of a point).
static var POINT_LEAD_S: float = VortexLook.number("point", "lead_s", 1.4)
static var SPARK_RISE_S: float = VortexLook.number("point", "spark_rise_s", 0.2)
static var SPARK_LEVEL: float = VortexLook.number("point", "spark_level", 0.1)
## How long the burst of a point that was shot down shows, in place of its closing flash and no longer than it.
static var BURST_S: float = minf(VortexLook.number("ruin", "burst_s", 1.0), END_FLASH_S)
## Where in the flash its peak falls, as a share: a gate's bursts at once, a point's star swells to it.
static var GATE_FLASH_PEAK: float = VortexLook.number("gate", "flash_peak", 0.15)
static var POINT_FLASH_PEAK: float = VortexLook.number("point", "flash_peak", 0.7)
## The starburst is out this share into the funnel's unfolding; its white core holds this long into the unfolding, s, inside
## the widening ring, then fades into the throat by then.
static var BURST_OUT_SHARE: float = VortexLook.number("burst", "out_share", 0.7)
static var BURST_TRAVEL_SHARE: float = VortexLook.number("burst", "travel_share", 0.45)
static var BURST_FILL_FROM: float = VortexLook.number("burst", "fill_from", 0.15)
static var BURST_CORE_HOLD_S: float = VortexLook.number("burst", "core_hold_s", 0.45)
## The starburst's share of its whole size as the funnel starts to unfold, and the share of the unfolding by which it is whole.
static var BURST_START_SHARE: float = VortexLook.number("burst", "start_share", 0.4)
static var BURST_SWELL_SHARE: float = VortexLook.number("burst", "swell_share", 0.3)

## The opener's lead-in before the flash (0 for a ship-made point).
var lead_s: float = 0.0
## Age at which the funnel is fully open.
var open_at_s: float = FLASH_S + GROW_S
## How long it was opened for once fully open, whatever kept it open longer.
var hold_s: float = DEFAULT_HOLD_S
## Age at which the close starts.
var close_from_s: float = open_at_s + DEFAULT_HOLD_S
## The opening collapsed (M6-T23): straight into its closing flash, whatever phase it was in.
var collapsed: bool = false
## The age at which a hit from outside collapses it (INF: nothing hit it).
var doomed_at_s: float = INF
## The age at which that hit came.
var hit_at_s: float = INF
## A ship's own point: its lead-in shows the small star, and the flash swells to a late peak.
var spark: bool = false


func _init(p_hold_s: float = DEFAULT_HOLD_S, p_lead_s: float = 0.0, p_spark: bool = false) -> void:
	reset(p_hold_s, p_lead_s, p_spark)


## A ship's own jump point held `p_hold_s`: the star and its pause, then the flare.
static func for_point(p_hold_s: float = DEFAULT_HOLD_S) -> VortexTiming:
	return VortexTiming.new(p_hold_s, POINT_LEAD_S, true)


## How long a ship's own point takes from its star to fully open.
static func point_forming_s() -> float:
	return POINT_LEAD_S + FLASH_S + GROW_S


## Starts over as a new opening held `p_hold_s` after the lead-in `p_lead_s` (a pooled vortex reuses its timing).
func reset(p_hold_s: float = DEFAULT_HOLD_S, p_lead_s: float = 0.0, p_spark: bool = false) -> void:
	lead_s = maxf(p_lead_s, 0.0)
	spark = p_spark
	open_at_s = lead_s + FLASH_S + GROW_S
	hold_s = maxf(p_hold_s, 0.0)
	close_from_s = open_at_s + hold_s
	collapsed = false
	doomed_at_s = INF
	hit_at_s = INF


## Which part of the opening `age_s` falls in.
func phase(age_s: float) -> Phase:
	if age_s < 0.0:
		return Phase.CLOSED
	if collapsed and age_s >= close_from_s + CLOSE_S:
		return Phase.END_FLASH if age_s < done_at_s() else Phase.CLOSED
	if age_s < lead_s:
		return Phase.ACTIVATE
	if age_s < lead_s + FLASH_S:
		return Phase.FLASH
	if age_s < open_at_s:
		return Phase.GROW
	if age_s < close_from_s:
		return Phase.OPEN
	if age_s < close_from_s + CLOSE_S:
		return Phase.CLOSING
	if age_s < done_at_s():
		return Phase.END_FLASH
	return Phase.CLOSED


func phase_name(age_s: float) -> String:
	return PHASE_NAMES[phase(age_s)]


## Whether ships may pass now: fully open and not closing.
func is_open(age_s: float) -> bool:
	return phase(age_s) == Phase.OPEN


## Whether the opening is over, its closing flash out.
func is_done(age_s: float) -> bool:
	return age_s >= done_at_s()


## The age at which the opening is over.
func done_at_s() -> float:
	return close_from_s + CLOSE_S + END_FLASH_S


## Seconds until it is fully open (0 once open or after).
func open_in_s(age_s: float) -> float:
	return maxf(open_at_s - age_s, 0.0)


## Holds the lead-in `by_s` longer, everything after it later by as much (it waits for its mouth to clear).
func delay(by_s: float) -> void:
	lead_s += by_s
	open_at_s += by_s
	close_from_s += by_s


## Keeps it open at least `by_s` past `age_s`, while it has not begun to close.
func extend(age_s: float, by_s: float) -> void:
	if age_s < close_from_s:
		close_from_s = maxf(close_from_s, maxf(age_s, open_at_s) + by_s)


## Starts the close now, or as soon as the funnel is fully open.
func close_now(age_s: float) -> void:
	if age_s < close_from_s:
		close_from_s = maxf(age_s, open_at_s)


## Something hit it at `age_s` that collapses it `in_s` later; a second hit changes nothing.
func doom(age_s: float, in_s: float) -> void:
	if doomed_at_s == INF:
		doomed_at_s = age_s + in_s
		hit_at_s = age_s


## Whether it was hit and is about to collapse.
func is_doomed() -> bool:
	return doomed_at_s < INF and not collapsed


## How far a hit from outside has ruined the funnel at `age_s`, for its picture alone: 0 with no hit, up to 1 at the collapse, then on
## to 2 while it bursts (`BURST_S`), and 0 again.
func ruin(age_s: float) -> float:
	var over_at: float = close_from_s + CLOSE_S
	if age_s <= hit_at_s:
		return 0.0
	if age_s < over_at:
		return minf((age_s - hit_at_s) / maxf(doomed_at_s - hit_at_s, 1e-3), 0.999)
	var flown: float = (age_s - over_at) / maxf(BURST_S, 1e-3)
	return 1.0 + flown if collapsed and flown < 1.0 else 0.0


## Collapses it at `age_s` (its opener lost it, M6-T23): no fold, the closing flash at its peak at once.
func collapse_now(age_s: float) -> void:
	if collapsed or age_s >= close_from_s + CLOSE_S:
		return
	close_from_s = age_s - CLOSE_S
	collapsed = true


## How far the funnel has unfolded from its centre toward the rim, 0..1: nothing until the flash ends, an eased unfolding, full
## while open, folding back while it closes, nothing during the closing flash.
func growth(age_s: float) -> float:
	var grow_from: float = lead_s + FLASH_S
	if age_s < grow_from or age_s >= close_from_s + CLOSE_S:
		return 0.0
	if age_s < open_at_s:
		return smoothstep(0.0, 1.0, (age_s - grow_from) / GROW_S)
	if age_s < close_from_s:
		return 1.0
	return 1.0 - smoothstep(0.0, 1.0, (age_s - close_from_s) / CLOSE_S)


## The flash at the centre, 0..1. Opening (the starburst, Q149): a point's small star through its lead-in, then up to the peak
## (early for a gate's burst, late for a point's swelling star), held there until the funnel starts to unfold, and out by
## `burst_out_at`. Closing: up through the last third of the fold, at its peak as the funnel reaches the centre, out by the end.
func flash(age_s: float) -> float:
	var folded: float = close_from_s + CLOSE_S
	if age_s >= folded - CLOSE_S / 3.0 and age_s < done_at_s():
		return _ramp(age_s, folded - CLOSE_S / 3.0, folded, done_at_s())
	if age_s < 0.0:
		return 0.0
	var floor_level: float = SPARK_LEVEL if spark else 0.0
	if age_s < lead_s:
		return floor_level * minf(age_s / maxf(SPARK_RISE_S, 1e-3), 1.0)
	var peak_at: float = lead_s + FLASH_S * (POINT_FLASH_PEAK if spark else GATE_FLASH_PEAK)
	if age_s < peak_at:
		# A point's star swells slowly, then bursts; a gate's flash is on at once.
		var up: float = (age_s - lead_s) / (peak_at - lead_s)
		var level: float = lerpf(floor_level, 1.0, up * up if spark else up)
		# With no pause the star still fades in rather than popping.
		return level * minf(age_s / maxf(SPARK_RISE_S, 1e-3), 1.0) if spark else level
	# The starburst holds its peak until the funnel starts to unfold out of it (Q149: it never dims or shrinks before the rim
	# takes over), then goes out as the funnel fills its arms.
	var grow_from: float = lead_s + FLASH_S
	if age_s < grow_from:
		return 1.0
	return 1.0 - smoothstep(grow_from, burst_out_at(), age_s)


## How far the opening's starburst has swollen (Q149), 0..1: a small star at the mouth's centre from the end of the lead-in, at
## `BURST_START_SHARE` as the funnel starts to unfold, then whole `BURST_SWELL_SHARE` into the unfolding, so the funnel grows
## out of it.
func burst_swell(age_s: float) -> float:
	var grow_from: float = lead_s + FLASH_S
	if age_s < grow_from:
		var t: float = clampf((age_s - lead_s) / FLASH_S, 0.0, 1.0)
		return BURST_START_SHARE * t * (2.0 - t)
	var after: float = smoothstep(grow_from, grow_from + GROW_S * BURST_SWELL_SHARE, age_s)
	return lerpf(BURST_START_SHARE, 1.0, after)


## The starburst's white core, 0..1 (Q149): with the flash until the funnel starts to unfold, held there `BURST_CORE_HOLD_S`
## inside the widening ring, then fading into the throat by `burst_out_at`.
func burst_core(age_s: float) -> float:
	var grow_from: float = lead_s + FLASH_S
	if age_s < grow_from:
		return flash(age_s)
	return 1.0 - smoothstep(grow_from + BURST_CORE_HOLD_S, burst_out_at(), age_s)


## How far the starburst's core has gone back from the mouth's centre to the funnel's base (Q149), 0..1: from when the funnel
## starts to unfold to `BURST_TRAVEL_SHARE` into the unfolding. The funnel's base goes back with it.
func burst_travel(age_s: float) -> float:
	var grow_from: float = lead_s + FLASH_S
	return smoothstep(grow_from, grow_from + GROW_S * BURST_TRAVEL_SHARE, age_s)


## How far the unfolding funnel has filled in round the starburst's rays on its walls (Q149), 0..1: the rays alone until
## `BURST_FILL_FROM` into the unfolding, the whole funnel by `burst_out_at`.
func burst_fill(age_s: float) -> float:
	return smoothstep(lead_s + FLASH_S + GROW_S * BURST_FILL_FROM, burst_out_at(), age_s)


## The age at which the opening's starburst is out, the funnel filling its arms.
func burst_out_at() -> float:
	return lead_s + FLASH_S + GROW_S * BURST_OUT_SHARE


# A flash's level at `age_s`: up linearly from `start` to its peak, back down linearly to `end`.
static func _ramp(age_s: float, start: float, peak: float, end: float) -> float:
	if age_s < start or age_s >= end:
		return 0.0
	if age_s < peak:
		return (age_s - start) / (peak - start)
	return 1.0 - (age_s - peak) / (end - peak)
