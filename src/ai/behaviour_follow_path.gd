class_name BehaviourFollowPath
extends AiBehaviour
## Lead a route, paced to the player, and show a demo move at a waypoint (architecture §16 D37, M3-T09, maintainer Q5): the
## instructor's behaviour. The native brain flies it (`native/src/brain_behaviours/follow_path.rs`); the route is the
## context's (`AiContext.route`, set by `attach`), and its progress is mirrored here for the HUD, the console and the mission.
##
## States (`state_name`, the console's `route.state`):
## - `lead`: toward the waypoint at the route's paced speed. Within `Route.ARRIVAL_M` it is reached: its demo comes next,
##   else its hold, else the next waypoint. With the pace ship beyond `Route.WAIT_BEYOND_M` it waits.
## - `wait`: brake, with the pace ship selected so the nose turns onto it, until it is within 800 m. A demo also waits for
##   that, so the player is close enough to see it.
## - `run_up`: a move that takes speed away (`Manoeuvre.needs_speed`) is shown from cruise, so the ship first speeds up.
## - `demo`: the `Manoeuvre` flies the ship until its goal is met; the result goes into `results`.
## - `hold`: brake for the waypoint's `hold_s`.
## - `done`: the end of a route that does not loop; the score drops to 0 and the pilot idles.
## Pacing never interrupts a move that has started. Losing control to another behaviour restarts a running move on return.

enum Phase { LEAD, WAIT, RUN_UP, DEMO, HOLD, DONE }
const PHASE_NAMES: Array[String] = ["lead", "wait", "run_up", "demo", "hold", "done"]

## The waypoint flown to (or shown at).
var index: int = 0
var phase: Phase = Phase.LEAD
## m: the distance to the pace ship last tick (INF out of sight, 0 without pacing).
var lag_m: float = 0.0
## Waypoint indices in the order they were reached, and each finished demo's result plus `demo` and `index` (the tests).
var visited: PackedInt32Array = PackedInt32Array()
var results: Array[Dictionary] = []

var _route: Route = null


func _init() -> void:
	super(&"follow_path")


## Gives `pilot` the route to lead: sets `context.route` and adds this behaviour (once). A route given in place of another
## starts at its first waypoint (the native slot restarts with it, `AiPilotSlot._sync_context`). Returns the behaviour.
static func attach(pilot: AiPilot, route: Route) -> BehaviourFollowPath:
	pilot.context.route = route
	var b := pilot.behaviour(&"follow_path") as BehaviourFollowPath
	if b == null:
		b = BehaviourFollowPath.new()
		pilot.add_behaviour(b)
	elif b._route != null and b._route != route:
		b.reset()  # so its callers never read the old route's end as the new one's
	b._route = route  # readable (HUD, console) before its first tick
	return b


func state_name() -> String:
	return PHASE_NAMES[phase]


## 1-based number of the waypoint flown to (the HUD's `NAV n`).
func nav_number() -> int:
	return index + 1


## Waypoints on the route (0 before the first tick with one).
func waypoint_count() -> int:
	return _route.count() if _route != null else 0


## The current waypoint's demo (`""` for none or after the end).
func demo_name() -> String:
	if _route == null or phase == Phase.DONE or index >= _route.count():
		return ""
	return String(_route.waypoint(index).demo)


## The HUD's label for the waypoint flown to, `NAV 2`.
func waypoint_label() -> String:
	return _route.label(index) if _route != null else ""


## The waypoint flown to as a universe position, or null after the end.
func waypoint_position() -> UniversePos:
	if _route == null or phase == Phase.DONE or index >= _route.count():
		return null
	return _route.waypoint(index).position


## The HUD's status line: what the player should do (follow, watch, close up), the leader's callsign, the NAV number and the
## next demo.
func status_line(leader_name: String) -> String:
	if _route == null:
		return ""
	if phase == Phase.DONE:
		return "FOLLOW %s — ROUTE COMPLETE" % leader_name
	var nav: String = "NAV %d/%d" % [nav_number(), _route.count()]
	var demo: String = demo_name()
	var demo_word: String = Manoeuvres.display_name(StringName(demo))
	var next: String = " — NEXT: " + demo_word if not demo.is_empty() else ""
	match phase:
		Phase.RUN_UP, Phase.DEMO:
			return "WATCH %s — %s — %s" % [leader_name, nav, demo_word]
		Phase.WAIT:
			return "CLOSE UP ON %s — %s%s" % [leader_name, nav, next]
		Phase.HOLD:
			return "FOLLOW %s — %s" % [leader_name, nav]  # its demo is over
	return "FOLLOW %s — %s%s" % [leader_name, nav, next]


func reset() -> void:
	index = 0
	phase = Phase.LEAD
	lag_m = 0.0
	visited.clear()
	results.clear()
