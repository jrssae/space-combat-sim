class_name CapitalStatus
extends RefCounted
## The rows a capital's pilot reads at the HUD's top left (Q207), pure but for `counts`, which reads the native rows: its
## turrets with the order they are under and its interceptors, one row for each the hull has, one for each of its wings, its mines
## once some are laid, its jump point while it is open or the drive charges, the gun that takes all its power (`MainGun`),
## and the vortex collapser while it is chosen or recharges.
##
## A row is `{label, share, bar, state, state_color, down}`: a bar of what still works (0 to 1) in the colour `bar`, the label
## beside it, and what it is doing in a column of its own. `HudStatusLayout.ship_rows` places them, however many there are.

## What `counts` holds: the weapons that fire by themselves, those that work, of those the ones holding a target and the ones
## holding the ship's ordered target; the interceptor batteries, and those that work.
enum Count { TURRETS = 0, WORKING = 1, ENGAGED = 2, BEARING = 3, INTERCEPTORS = 4, INTERCEPTORS_WORKING = 5 }

const NONE: PackedInt64Array = [0, 0, 0, 0, 0, 0]
const DOWN: String = "DOWN"
const LOST: String = "LOST"
const CANCELED: String = "LAUNCH CANCELED: JUMPING"
## A wing aboard has nothing to report: its state is drawn this faint.
const QUIET: float = 0.6
## Between an order and its count.
const GAP: String = "   "
## What a hold ordered open waits for, by what `CapitalPoses.waits_for` names.
const HOLD_WAITS: Dictionary[StringName, String] = {CapitalPoses.MOVING: "stop the ship", CapitalPoses.COMBAT: "the ship is in a fight",
		CapitalPoses.DOCKING: "a craft docks", CapitalPoses.LEAVING: "the ship is leaving"}
## An open jump point's last seconds are drawn amber.
const LAST_S: float = 15.0


## `ship`'s `Count`s, its guns' and beams' together.
static func counts(ship: CapitalShip) -> PackedInt64Array:
	var out: PackedInt64Array = NONE.duplicate()
	if ship == null or not ship.is_inside_tree():
		return out
	for rows: Node in [CapitalGuns.of(ship.get_parent()), CapitalBeams.of(ship.get_parent())]:
		var part: PackedInt64Array = rows.standing(ship) if rows != null else PackedInt64Array()
		for k: int in part.size():
			out[k] += part[k]
	return out


## The rows for `counts`, the turrets under `order` with a hostile selected or not (`has_target`), for `mines`
## (`MineLayers.standing`), for `wings` (`WingPage.states`), for `jump` (`OwnJumpPoint.state`), for `main_gun` (`MainGun.state`) and for `collapser` (`CollapserAim.look`, or `JumpCollapser.recharge_state` in another weapon mode),
## for `fade` (`OwnFade.state`), for `hold` (`CapitalPoses.hold_state`) and for `driver` (its mass driver, null without); `locked` false: the hostile is a
## stealthy ship this one has no lock on. `one_weapon` names the turrets when they are one gun (`TurretOrders.one_weapon`): it is
## engaged or not, and its bar is the share of its muzzles that work.
static func rows(counted: PackedInt64Array, order: TurretOrders.Order, has_target: bool, mines: PackedInt64Array = MineLayers.NONE_LAID,
		wings: Array[Dictionary] = [], jump: Dictionary = {}, locked: bool = true,
		main_gun: Dictionary = {}, collapser: Dictionary = {}, one_weapon: String = "",
		fade: Dictionary = {}, hold: Dictionary = {}, driver: MassDriver = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if counted[Count.TURRETS] > 0:
		var warns: bool = order == TurretOrders.Order.CEASE_FIRE or (order == TurretOrders.Order.MY_TARGET and not (has_target and locked))
		var label: String = "TURRETS" if one_weapon.is_empty() else one_weapon
		var state: String = _turrets_state(counted, order, has_target, locked, not one_weapon.is_empty())
		out.append(row(label, counted[Count.WORKING], counted[Count.TURRETS], state, warns))
	if counted[Count.INTERCEPTORS] > 0:
		out.append(row("INTERCEPTORS", counted[Count.INTERCEPTORS_WORKING], counted[Count.INTERCEPTORS], "ON", false))
	out.append_array(wing_rows(wings))
	if mines_laid(mines) > 0:
		out.append(_mines_row(mines))
	if float(jump.get("open_s", -1.0)) >= 0.0 or float(jump.get("drive_s", 0.0)) > 0.0 or bool(jump.get("called", false)):
		out.append(jump_row(jump))
	if int(fade.get("stage", OwnFade.Stage.HERE)) != OwnFade.Stage.HERE:
		out.append(fade_row(fade))
	if not hold.is_empty() and (bool(hold["ordered"]) or float(hold["open"]) > 0.0):
		out.append(hold_row(hold))
	if not main_gun.is_empty():
		out.append(main_gun_row(main_gun))
	if not collapser.is_empty():
		out.append(collapser_row(collapser))
	if driver != null:
		out.append(driver_row(driver, SimClock.now()))
	return out


## A row for each of `wings` (`WingPage.states`).
static func wing_rows(wings: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(wings.map(_wing_row))
	return out


## The rows of wings that launch or come home on the player's word and are not the flown ship's: `called` by their ship's name. With `named`, or
## with wings of more than one ship, each row says whose it is.
static func called_rows(called: Dictionary[String, Array], named: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ship: String in called:
		var wings: Array[Dictionary] = []
		wings.assign(called[ship])
		for row: Dictionary in wing_rows(wings):
			if named or called.size() > 1:
				row["state"] = "%s: %s" % [ship.to_upper(), row["state"]]
			out.append(row)
	return out


## How many mines `mines` (`MineLayers.standing`) has in play.
static func mines_laid(mines: PackedInt64Array) -> int:
	return mines[MineLayers.Standing.LIVE] + mines[MineLayers.Standing.ARMING] + mines[MineLayers.Standing.SAFE]


## A row as one line of text, for the console.
static func line(row: Dictionary) -> String:
	return "%s %d%%: %s" % [row["label"], roundi(float(row["share"]) * 100.0), row["state"]]


static func _turrets_state(counted: PackedInt64Array, order: TurretOrders.Order, has_target: bool, locked: bool, is_one: bool) -> String:
	var named: String = TurretOrders.NAMES[order].to_upper()
	match order:
		TurretOrders.Order.CEASE_FIRE:
			return named
		TurretOrders.Order.MY_TARGET when not has_target:
			return named + GAP + "NONE: AT WILL"
		TurretOrders.Order.MY_TARGET when not locked:
			return named + GAP + HudLockNote.NO_LOCK
		TurretOrders.Order.MY_TARGET when is_one:
			return named + GAP + ("BEARING" if counted[Count.BEARING] > 0 else "NOT BEARING")
		TurretOrders.Order.MY_TARGET:
			return named + GAP + "%d OF %d BEARING" % [counted[Count.BEARING], counted[Count.WORKING]]
	if is_one:
		return named + GAP + ("ENGAGED" if counted[Count.ENGAGED] > 0 else "NO TARGET")
	return named + GAP + "%d OF %d ENGAGED" % [counted[Count.ENGAGED], counted[Count.WORKING]]


# A wing: a bar of the share of its full strength, and what it is doing. Amber: an attack with nothing to
# attack yet, a launch the jump stopped; red: none left.
static func _wing_row(state: Dictionary) -> Dictionary:
	var lost: bool = WingPage.is_lost(state)
	var out: bool = WingPage.is_out(state) or not WingPage.recalled_text(state).is_empty()
	var stalled: bool = WingPage.order_of(state) == CarrierWing.Order.ATTACK and (str(state["target"]).is_empty() or _waits(state)) or state.has(JumpLaunchStop.KEY)
	var color: Color = HudLayout.LINE_COLOR if out else Color(HudLayout.LINE_COLOR, QUIET)
	if lost or stalled or not str(state.get("stuck", "")).is_empty():
		color = HudLayout.RED if lost else HudLayout.AMBER
	return {"label": WingPage.label_of(state), "share": float(state["left"]) / float(maxi(state["full"], 1)),
			"bar": HudLayout.RED if lost else Factions.FRIENDLY_COLOR, "state": LOST if lost else _wing_state(state), "state_color": color, "down": lost}


static func _wing_state(state: Dictionary) -> String:
	if state.has(JumpLaunchStop.KEY):
		return CANCELED
	var recalled: String = WingPage.recalled_text(state)
	if not recalled.is_empty():
		return recalled + (", " + _launching(state) if int(state["launching"]) > 0 else "")
	if not WingPage.is_out(state):
		return "JOINED" if bool(state.get("joined", false)) else "ABOARD"
	if not str(state.get("stuck", "")).is_empty():
		return "%d OUT, %s" % [state["out"], state["stuck"]]
	var order: CarrierWing.Order = WingPage.order_of(state)
	var target: String = str(state["target"]).to_upper()
	if order == CarrierWing.Order.ATTACK and target.is_empty():
		return "ATTACK" + GAP + "NONE: DEFENDS SHIP"
	if order == CarrierWing.Order.ATTACK and _waits(state):
		return "WAITS FOR %s" % target
	if bool(state.get("blocked", false)):
		return "HOLDING, LANE BLOCKED"
	if int(state["launching"]) > 0:
		return _launching(state)
	if state.has(FighterSupport.KEY):
		return state[FighterSupport.KEY]
	match order:
		CarrierWing.Order.ATTACK:
			return "ATTACK %s" % target
		CarrierWing.Order.FORM_UP when int(state.get("formed", 0)) < int(state["out"]):
			return "FORMING UP %d OF %d" % [state.get("formed", 0), state["out"]]
		CarrierWing.Order.FORM_UP:
			return "FORMED UP"
		CarrierWing.Order.RECALL:
			return "RECALLED"
	return WingPage.NAMES[order]


static func _launching(state: Dictionary) -> String:
	return "LAUNCHING %d OF %d" % [state["out"], int(state["out"]) + int(state["launching"])]


# Whether its target is out of the reach it may leave the ship for.
static func _waits(state: Dictionary) -> bool:
	return bool(state.get("waiting", false))


# The mines: how many of the most this ship may have out, and how many are live, not live yet and made safe; amber with any safe.
static func _mines_row(mines: PackedInt64Array) -> Dictionary:
	var laid: int = mines_laid(mines)
	var made_safe: int = mines[MineLayers.Standing.SAFE]
	var parts := PackedStringArray()
	for each: Array in [[mines[MineLayers.Standing.LIVE], "LIVE"], [mines[MineLayers.Standing.ARMING], "ARMING"], [made_safe, "SAFE"]]:
		if each[0] > 0:
			parts.append("%d %s" % each)
	var color: Color = HudLayout.AMBER if made_safe > 0 else HudLayout.LINE_COLOR
	return {"label": "MINES %d" % laid, "share": minf(float(laid) / float(maxi(mines[MineLayers.Standing.MOST], 1)), 1.0), "bar": color,
			"state": "SAFE" if made_safe == laid else ", ".join(parts), "state_color": color, "down": false}


## The jump point: called and who has formed up, how long it stays open and who has formed up, or the drive's recharge. Its bar is the
## drive's charge, which falls while a point is open. Amber: the ship is about to leave its hold
## range, or its time is nearly up.
static func jump_row(jump: Dictionary) -> Dictionary:
	var open_s: float = jump["open_s"]
	var called: bool = jump.get("called", false)
	if open_s < 0.0 and not called:
		return {"label": "JUMP POINT", "share": jump["drive"], "bar": HudLayout.LINE_COLOR, "state": "POINT STILL OPEN" if bool(jump.get("holding", false)) else "DRIVE %.0f S" % ceilf(jump["drive_s"]),
				"state_color": Color(HudLayout.LINE_COLOR, QUIET), "down": false}
	var crew: Vector2i = jump["crew"]
	var state: String = "CALLED" if called else "OPEN %.0f S" % ceilf(open_s)
	if bool(jump["going"]):
		state = "GOING THROUGH"
	elif bool(jump["near_edge"]):
		state = "COLLAPSES IN %.0f M" % float(jump["edge_m"])
	elif crew.y > 0:
		state += GAP + ("%d COMING HOME" % crew.y if bool(jump["docking"]) else "%d OF %d FORMED" % [crew.x, crew.y])
	var warns: bool = not bool(jump["going"]) and (bool(jump["near_edge"]) or open_s <= LAST_S and not called)
	var color: Color = HudLayout.AMBER if warns else HudLayout.LINE_COLOR
	return {"label": "JUMP POINT", "share": 1.0 if called else float(jump["drive"]), "bar": color, "state": state, "state_color": color, "down": false}


## The fade: called and who has formed up, or what the ship is at.
static func fade_row(fade: Dictionary) -> Dictionary:
	var stage: OwnFade.Stage = fade["stage"]
	var crew: Vector2i = fade["crew"]
	var state: String = OwnFade.STAGE_NAMES[stage].to_upper()
	if crew.y > 0:
		state += GAP + "%d OF %d FORMED" % [crew.x, crew.y]
	return {"label": "FADE", "share": fade["phase"], "bar": HudLayout.LINE_COLOR, "state": state, "state_color": HudLayout.LINE_COLOR, "down": false}


## The hold: how far open it is; amber while the ship cannot fly for it, or while it waits to open.
static func hold_row(hold: Dictionary) -> Dictionary:
	var share: float = hold["open"]
	var waits: String = HOLD_WAITS.get(hold["waits"], "")
	var state: String = "%s %.0f%%" % ["OPENING" if bool(hold["opens"]) else "CLOSING", 100.0 * share]
	if share >= 1.0 and bool(hold["opens"]):
		state = "OPEN" + GAP + "CANNOT FLY"
	elif share <= 0.0 and not waits.is_empty():
		state = "WAITS" + GAP + waits.to_upper()
	return {"label": "HOLD", "share": share, "bar": HudLayout.LINE_COLOR, "state": state, "state_color": HudLayout.AMBER, "down": false}


## The gun that takes all power: how ready it is; red while the ship has none after its shot.
static func main_gun_row(gun: Dictionary) -> Dictionary:
	var left_s: float = gun["left_s"]
	var works: bool = gun["works"]
	var state: String = "READY" if float(gun["ready"]) >= 1.0 else "RECHARGES"
	var share: float = gun["ready"]
	var color: Color = HudLayout.LINE_COLOR
	if not works:
		state = DOWN
		color = HudLayout.RED
	elif left_s > 0.0:
		state = "NO POWER %.0f S" % ceilf(left_s)
		share = 1.0 - left_s / float(gun["blackout_s"])
		color = HudLayout.RED
	elif float(gun["charge"]) > 0.0:
		state = "CHARGES"
		share = gun["charge"]
		color = HudLayout.AMBER
	elif float(gun["hold"]) > 0.0:
		state = "HOLD"
		share = gun["hold"]
		color = HudLayout.AMBER
	return {"label": "BIG GUN", "share": share if works else 0.0, "bar": color, "state": state, "state_color": color, "down": not works}


## The shot into a jump point: what it would be fired at and how far off that is, or why it cannot be fired now (amber), or how long until it
## can be fired again.
static func collapser_row(state: Dictionary) -> Dictionary:
	var verdict: CollapserAim.Verdict = state.get("verdict", CollapserAim.Verdict.RECHARGES)
	var opening: String = "GATE" if bool(state.get("at_gate", false)) else "JUMP POINT"
	var away_km: float = float(state.get("away_m", 0.0)) / 1000.0
	var text: String = "CANNOT FIRE NOW"
	var color: Color = HudLayout.AMBER
	match verdict:
		CollapserAim.Verdict.READY:
			text = "READY" + GAP + "%s %.1f KM" % [opening, away_km]
			color = HudLayout.LINE_COLOR
		CollapserAim.Verdict.CHARGES:
			text = "CHARGES"
		CollapserAim.Verdict.RECHARGES:
			text = "RECHARGES %.0f S" % ceilf(state["left_s"])
			color = Color(HudLayout.LINE_COLOR, QUIET)
		CollapserAim.Verdict.NO_TARGET:
			text = "NO TARGET"
		CollapserAim.Verdict.NO_OPENING:
			text = "TARGET USES NO JUMP POINT"
		CollapserAim.Verdict.NOT_OPEN:
			text = "%s NOT OPEN" % opening
		CollapserAim.Verdict.COLLAPSES:
			text = "%s ALREADY HIT" % opening
		CollapserAim.Verdict.TOO_LATE:
			text = "%s CLOSES TOO SOON" % opening
		CollapserAim.Verdict.TOO_FAR:
			text = "OUT OF REACH" + GAP + "%.1f OF %.0f KM" % [away_km, JumpCollapser.rule("range_m") / 1000.0]
	return {"label": "COLLAPSER", "share": state["level"], "bar": HudLayout.LINE_COLOR, "state": text, "state_color": color, "down": false}


static func row(label: String, working: int, all: int, state: String, warns: bool) -> Dictionary:
	var share: float = float(working) / float(all)
	var down: bool = working == 0
	return {"label": label, "share": share, "bar": HudLayout.hull_color(share), "state": DOWN if down else state,
			"state_color": HudLayout.RED if down else HudLayout.AMBER if warns else HudLayout.LINE_COLOR, "down": down}


## The mass driver: what it is ready to fire at and how far off that is, or why it does not fire (amber; red once it is shot off).
static func driver_row(driver: MassDriver, now: float) -> Dictionary:
	var text: String = driver.wait_text(now).to_upper()
	var color: Color = HudLayout.AMBER
	match driver.waits:
		MassDriver.Wait.NONE:
			text = "READY" + GAP + "%s %.0f KM" % [driver.ahead_name.to_upper(), driver.ahead_m / 1000.0]
			color = HudLayout.LINE_COLOR
		MassDriver.Wait.LOADS, MassDriver.Wait.RECOVERS:
			color = Color(HudLayout.LINE_COLOR, QUIET)
		MassDriver.Wait.SHOT_OFF, MassDriver.Wait.NO_POWER:
			color = HudLayout.RED
	var off: bool = driver.waits == MassDriver.Wait.SHOT_OFF
	return {"label": "MASS DRIVER", "share": driver.readiness(now), "bar": color, "state": text, "state_color": color, "down": off}
