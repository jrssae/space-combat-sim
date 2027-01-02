class_name DockingTuning
extends RefCounted
## The docking's numbers from `data/station/docking.json`: the lane's speeds and corridor, the bay's priority over the traffic,
## the wingmen's waiting points and stand-offs, Control's offer, the relaunch and the outside start. Defaults until loaded.

var join_out_m: float = 400.0
## Fighters first at the bay (the data's `priority`): a fighter claims the bay on the lane, or on its approach within
## `claim_within_m` of the mouth; a civilian on the lane farther out than `commit_out_m` then moves `yield_off_m` aside; a
## fighter that must wait does so `wait_off_m` below the lane, never on it.
var claim_within_m: float = 3000.0
var commit_out_m: float = 700.0
var yield_off_m: float = 300.0
var wait_off_m: float = 150.0
## Where the player's wingmen stand off while the player docks (`wing_wait`): to their side of the lane, below it and off the
## mouth, one `stand_spacing_m` farther per slot, flown at `stand_cruise_mps`.
var stand_side_m: float = 1500.0
var stand_below_m: float = 700.0
var stand_out_m: float = 800.0
var stand_spacing_m: float = 150.0
var stand_cruise_mps: float = 120.0
var corridor_m: float = 35.0
var approach_mps: float = 140.0
var via_mps: float = 45.0
var lane_mps: float = 40.0
var inner_mps: float = 20.0
var join_max_mps: float = 70.0
var clear_m: float = 35.0
var via_m: float = 60.0
var timeout_s: float = 240.0
var wingman_auto: bool = true
var wingman_hull_below: float = 0.25
## A fighter docks only at its home dock (`Combatant.home`), and only with that dock's bay within this range of it, metres.
var dock_range_m: float = 60000.0
var wingman_cruise_mps: float = 120.0
## On the way back from far off.
var wingman_far_cruise_mps: float = 400.0
## A fighter that must wait holds a place of its own `hold_radius_m` from the lane's first point, at least `hold_spacing_m` from the next.
var hold_radius_m: float = 700.0
var hold_spacing_m: float = 130.0
## The fighters' speed from the lane's first point into the bay, and how far ahead the one before must be when the next leaves its place.
var wingman_inner_mps: float = 30.0
var follow_gap_m: float = 60.0
## A wingman flying faster than `peel_above_mps` first swings `peel_out_m` out of its formation, `peel_ahead_s` on along its
## course at the speed it has, and only then turns for the bay: braking where it flew would put it in the way of the ships behind.
var peel_above_mps: float = 50.0
var peel_out_m: float = 250.0
var peel_ahead_s: float = 3.0
var offer_hull_below: float = 0.5
var offer_text: String = ""
var relaunch_wing: String = "alpha"
var relaunch_door: int = 1
var retry_s: float = 0.5
var give_up_s: float = 90.0
## Where a hull too big for the bay starts free flight (`outside_start`): off the mouth, to the lane's side, toward the spine.
var outside_out_m: float = 1500.0
var outside_side_m: float = 1200.0
var outside_up_m: float = 300.0
## What each metre a capital reaches from its origin adds to the start's three numbers (`outside_start.per_reach_m`).
var outside_per_reach := Vector3(1.0, 1.0, 0.5)
var repair: DockRepair = DockRepair.new()
## The keep-out boxes the way round the station avoids.
var boxes: Array[AABB] = []


## Reads `path` over the defaults; false (defaults kept) when it is missing or not a JSON object.
func load_file(path: String) -> bool:
	var parsed: Variant = JsonFile.read_if_any(path)
	if not (parsed is Dictionary):
		push_warning("DockingDirector: %s is missing or not a JSON object; defaults" % path)
		return false
	var d: Dictionary = parsed
	join_out_m = maxf(float(d.get("join_out_m", join_out_m)), 100.0)
	corridor_m = maxf(float(d.get("corridor_m", corridor_m)), 5.0)
	approach_mps = maxf(float(d.get("approach_mps", approach_mps)), 10.0)
	via_mps = clampf(float(d.get("via_mps", via_mps)), 5.0, approach_mps)
	lane_mps = maxf(float(d.get("lane_mps", lane_mps)), 5.0)
	inner_mps = clampf(float(d.get("inner_mps", inner_mps)), 2.0, lane_mps)
	join_max_mps = maxf(float(d.get("join_max_mps", join_max_mps)), lane_mps)
	clear_m = maxf(float(d.get("clear_m", clear_m)), 0.0)
	via_m = maxf(float(d.get("via_m", via_m)), clear_m + 1.0)
	timeout_s = maxf(float(d.get("timeout_s", timeout_s)), 10.0)
	repair = DockRepair.from_dict(d.get("repair"))
	var wingman: Dictionary = d.get("wingman", {})
	wingman_auto = bool(wingman.get("auto", wingman_auto))
	wingman_hull_below = clampf(float(wingman.get("hull_below", wingman_hull_below)), 0.0, 1.0)
	dock_range_m = maxf(float(d.get("dock_range_m", dock_range_m)), 0.0)
	wingman_cruise_mps = maxf(float(wingman.get("cruise_mps", wingman_cruise_mps)), 10.0)
	wingman_far_cruise_mps = maxf(float(wingman.get("far_cruise_mps", wingman_far_cruise_mps)), 10.0)
	hold_radius_m = maxf(float(wingman.get("hold_radius_m", hold_radius_m)), 200.0)
	hold_spacing_m = clampf(float(wingman.get("hold_spacing_m", hold_spacing_m)), 60.0, hold_radius_m)
	wingman_inner_mps = clampf(float(wingman.get("inner_mps", wingman_inner_mps)), 5.0, DockingPlan.DOCK_CRUISE_MPS)
	follow_gap_m = maxf(float(wingman.get("follow_gap_m", follow_gap_m)), 30.0)
	peel_above_mps = maxf(float(wingman.get("peel_above_mps", peel_above_mps)), 0.0)
	peel_out_m = maxf(float(wingman.get("peel_out_m", peel_out_m)), 0.0)
	peel_ahead_s = maxf(float(wingman.get("peel_ahead_s", peel_ahead_s)), 0.5)
	var offer: Dictionary = d.get("offer", {})
	offer_hull_below = clampf(float(offer.get("hull_below", offer_hull_below)), 0.0, 1.0)
	offer_text = str(offer.get("line", offer_text))
	var relaunch: Dictionary = d.get("relaunch", {})
	relaunch_wing = str(relaunch.get("wing", relaunch_wing)).to_lower()
	relaunch_door = maxi(int(relaunch.get("door", relaunch_door)), 1)
	retry_s = maxf(float(relaunch.get("retry_s", retry_s)), 0.1)
	give_up_s = maxf(float(relaunch.get("give_up_s", give_up_s)), 1.0)
	var outside: Dictionary = d.get("outside_start", {})
	outside_out_m = maxf(float(outside.get("out_m", outside_out_m)), DockingBayLaunch.RELEASE_OUT_M)
	outside_side_m = float(outside.get("side_m", outside_side_m))
	outside_up_m = float(outside.get("up_m", outside_up_m))
	var per_reach: Variant = outside.get("per_reach_m")
	if per_reach is Array and (per_reach as Array).size() == 3:
		outside_per_reach = Vector3(float(per_reach[0]), float(per_reach[1]), float(per_reach[2]))
	var priority: Dictionary = d.get("priority", {})
	claim_within_m = maxf(float(priority.get("claim_within_m", claim_within_m)), 0.0)
	commit_out_m = maxf(float(priority.get("commit_out_m", commit_out_m)), join_out_m)
	yield_off_m = maxf(float(priority.get("yield_off_m", yield_off_m)), 50.0)
	wait_off_m = maxf(float(priority.get("wait_off_m", wait_off_m)), 2.0 * corridor_m)
	var wing_wait: Dictionary = d.get("wing_wait", {})
	stand_side_m = maxf(float(wing_wait.get("side_m", stand_side_m)), 500.0)
	stand_below_m = maxf(float(wing_wait.get("below_m", stand_below_m)), 0.0)
	stand_out_m = maxf(float(wing_wait.get("out_m", stand_out_m)), 0.0)
	stand_spacing_m = maxf(float(wing_wait.get("spacing_m", stand_spacing_m)), 50.0)
	stand_cruise_mps = maxf(float(wing_wait.get("cruise_mps", stand_cruise_mps)), 10.0)
	boxes = DockKeepOut.boxes_from(d.get("keep_out"))
	return true


## The oversize start's place off the mouth (out along the lane, to its side, up) for a hull reaching `reach_m` from its
## origin: 0 for a ship, whose room the plain numbers hold.
func capital_start(reach_m: float) -> Vector3:
	return Vector3(outside_out_m, outside_side_m, outside_up_m) + outside_per_reach * reach_m
