class_name CarrierJumpsConsole
extends RefCounted
## The carriers' console (architecture §6.4): provider `carriers` and command `carrier`, owned by the `CarrierJumps` node.

const CARRIER_ACTIONS: Array[StringName] = [&"status", &"launch", &"recall", &"hurt", &"kill", &"charge"]
## The section of a capital ship the console's hit lands on.
const HURT_SECTION: String = "spine"

var jumps: CarrierJumps = null


func _init(owner: CarrierJumps) -> void:
	jumps = owner


static func register(owner: CarrierJumps) -> void:
	CarrierJumpsConsole.new(owner)._register()


func _register() -> void:
	DebugConsole.registry.register_provider(&"carriers", ConsoleVars.new({
		&"active": {"get": func() -> int: return jumps.runs().size(), "doc": "Carriers bringing fighters in or jumping back now (M6-T23)"},
		&"built": {"get": func() -> int: return jumps.size(), "doc": "Carriers built at load (pooled), and free now below"},
		&"free": {"get": func() -> int: return jumps.free_count(), "doc": "Carriers out of play, ready for a raid"},
		&"used": {"get": func() -> int: return jumps.carriers_used, "doc": "Carriers brought in so far"},
		&"fighters": {"get": func() -> int: return jumps.fighters_brought, "doc": "Fighters brought through a carrier's point so far"},
		&"departed": {"get": func() -> int: return jumps.carriers_departed, "doc": "Carriers gone back through their own point so far"},
		&"disabled": {"get": func() -> int: return jumps.carriers_disabled, "doc": "Carriers left dead in space by their raids so far (kills)"},
		&"state": {"get": func() -> String: return jumps.runs()[-1].state_name() if not jumps.runs().is_empty() else "none",
				"doc": "The newest carrier's state: arriving, holding, standoff, fleeing or leaving (none with no carrier at work)"},
		&"flee": {"get": func() -> String: return String(jumps.runs()[-1].flee_reason) if not jumps.runs().is_empty() else "",
				"doc": "Why the newest carrier flees: hurt, raid_over or all_docked (empty while it stays; M8-T08)"},
		&"move": {"get": func() -> String: return String(jumps.runs()[-1].move) if not jumps.runs().is_empty() else "",
				"doc": "What the newest fleeing carrier does: wait for its fighters, jump, run for the gate, or run from the enemy"},
		&"drive_left_s": {"get": func() -> float: return _drive_left_s(),
				"doc": "Seconds until the newest carrier's jump drive can open a point again (0: ready)"},
		&"gate_departures": {"get": func() -> int: return jumps.gate_departures,
				"doc": "Carriers gone through a jumpgate with their drive still recharging, so far"},
		&"docked": {"get": func() -> int: return _dock_count(&"docked_count"),
				"doc": "Fighters sitting on the newest carrier's cradles (M10-T19)"},
		&"returning": {"get": func() -> int: return _dock_count(&"returning_count"),
				"doc": "Fighters called back to the newest carrier and not yet docked"},
		&"launched": {"get": func() -> int: return jumps.fighters_launched, "doc": "Fighters launched from cradles so far"},
		&"recovered": {"get": func() -> int: return jumps.fighters_recovered, "doc": "Fighters aboard when their carrier left, so far"},
		&"left_behind": {"get": func() -> int: return jumps.maneuvers.fighters_left_behind,
				"doc": "Fighters their carrier left without (not able to follow it through within the window), so far"},
		&"followed": {"get": func() -> int: return jumps.maneuvers.fighters_followed,
				"doc": "Fighters not aboard that followed their carrier through its way out, so far"},
		&"leaving": {"get": _leaving_text, "doc": "The newest carrier leaving a fight: how many of its fighters are close enough, how long it has to live"},
		&"bay_door": {"get": func() -> float: return _door_amount(),
				"doc": "How far the newest carrier's bay door is open, 0 shut to 1 open (open while craft launch or come home)"},
		&"hull": {"get": func() -> float: return jumps.runs()[-1].carrier.damageable.hull.fraction() if not jumps.runs().is_empty() else 0.0,
				"doc": "The newest carrier's hull, 0..1"},
	}), jumps)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"carrier",
			"The newest raid carrier (M10-T19, M8-T08): `status` (its state, hull, jump drive and why it flees), `launch` its docked fighters, `recall` them (ends its raid: it flees), `hurt` it to just under the hull it flees at, `kill` it, or `charge` its jump drive now",
			[ConsoleArg.enum_optional(&"action", CARRIER_ACTIONS, &"status")]), run_carrier, jumps)


func _drive_left_s() -> float:
	return JumpCapability.recharge_left_s(jumps.runs()[-1].carrier, SimClock.now()) if not jumps.runs().is_empty() else 0.0


func _leaving_text() -> String:
	var leave: CarrierLeave = jumps.runs()[-1].leave if not jumps.runs().is_empty() else null
	return leave.describe() if leave != null else ""


func _door_amount() -> float:
	var doors: CarrierBayDoors = _pad_doors(jumps.runs()[-1].carrier) if not jumps.runs().is_empty() else null
	return doors.amount() if doors != null else 0.0


## Takes `points` off `cap`'s hull as the console's hit. On a capital ship it lands on the spine, where no cradle stands and
## nothing blows, so the hull's total falls and the ship stays whole.
static func hurt(cap: CapitalBody, points: float) -> void:
	var info := HitInfo.new(cap.get_instance_id(), 0, &"", points, cap.global_position, Vector3.ZERO, 0.0, HitInfo.CAUSE_CONSOLE)
	var ship := cap as CapitalShip
	var spine: CapitalSection = ship.damage.sections.get(HURT_SECTION) if ship != null else null
	if spine != null:
		info.set_meta(CapitalShip.SECTION_META, HURT_SECTION)
		info.set_meta(CapitalShip.REST_POINT_META, spine.box.get_center())
	cap.damageable.apply_hit(info)


# What holds `cap`'s bay doors open for its cradles' craft (null for a box, or a hull with no door).
func _pad_doors(cap: CapitalBody) -> CarrierBayDoors:
	return (cap as CapitalShip).pad_doors if is_instance_valid(cap) and cap is CapitalShip else null


func _dock_count(method: StringName) -> int:
	if jumps.runs().is_empty() or not is_instance_valid(jumps.runs()[-1].carrier) or jumps.runs()[-1].carrier.pads == null:
		return 0
	return int(jumps.runs()[-1].carrier.pads.call(method))


func run_carrier(args: Dictionary) -> ConsoleResult:
	if jumps.runs().is_empty():
		return ConsoleResult.failure("no carrier at work (bring one in: `transit carrier point fighter`)")
	var run: CarrierRun = jumps.runs()[-1]
	var cap: CapitalBody = run.carrier
	match StringName(args[&"action"]):
		&"launch":
			if cap.pads == null:
				return ConsoleResult.failure("this carrier has no cradles")
			var n: int = cap.pads.launch_all()
			jumps.fighters_launched += n
			return ConsoleResult.line("carrier: launching %d" % n)
		&"recall":
			jumps.end_raid(run)
			return ConsoleResult.line("carrier: its raid is over; it calls its fighters home and flees")
		&"hurt":
			var keep: float = maxf(float(run.options["retreat_hull"]) - 0.05, 0.01) * cap.damageable.hull.max_hp
			hurt(cap, maxf(cap.damageable.hull.hp - keep, 0.0))
			return ConsoleResult.line("carrier: hull at %.0f %%" % (100.0 * cap.damageable.hull.fraction()))
		&"kill":
			cap.damageable.kill()
			return ConsoleResult.line("carrier: destroyed")
		&"charge":
			cap.jump_drive.charge()
			return ConsoleResult.line("carrier: jump drive charged")
	var dock: CarrierDock = cap.pads
	var doors: CarrierBayDoors = _pad_doors(cap)
	var left_s: float = JumpCapability.recharge_left_s(cap, SimClock.now())
	var fleeing: String = "" if run.flee_reason == CarrierTactics.STAYS else ", flees (%s%s)" % [run.flee_reason,
			"" if run.move == &"" else ": " + String(run.move)]
	return ConsoleResult.line("carrier: %s, %s%s, hull %.0f %%, drive %s, docked %d, returning %d, cradles free %d, bay door %s" % [
			cap.targetable.display_name, run.state_name(), fleeing, 100.0 * cap.damageable.hull.fraction(),
			"ready" if left_s <= 0.0 else "recharging %.0f s" % left_s, dock.docked_count() if dock != null else 0,
			dock.returning_count() if dock != null else 0, dock.free_count() if dock != null else 0,
			"none" if doors == null else "open" if doors.amount() > 0.0 else "shut"])
