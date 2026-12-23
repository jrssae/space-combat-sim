class_name CapitalStatus
extends RefCounted
## The rows a capital's pilot reads at the HUD's top left (Q207), pure but for `counts`, which reads the native rows: its
## turrets with the order they are under and its interceptors, one row for each the hull has, one for each of its wings, and its mines
## once some are laid.
##
## A row is `{label, share, bar, state, state_color, down}`: a bar of what still works (0 to 1) in the colour `bar`, the label
## beside it, and what it is doing in a column of its own. `HudStatusLayout.ship_rows` places them, however many there are.

## What `counts` holds: the weapons that fire by themselves, those that work, of those the ones holding a target and the ones
## holding the ship's ordered target; the interceptor batteries, and those that work.
enum Count { TURRETS = 0, WORKING = 1, ENGAGED = 2, BEARING = 3, INTERCEPTORS = 4, INTERCEPTORS_WORKING = 5 }

const NONE: PackedInt64Array = [0, 0, 0, 0, 0, 0]
const DOWN: String = "DOWN"
const LOST: String = "LOST"
## A wing aboard has nothing to report: its state is drawn this faint.
const QUIET: float = 0.6
## Between an order and its count.
const GAP: String = "   "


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
## (`MineLayers.standing`) and for `wings` (`WingPage.states`).
static func rows(counted: PackedInt64Array, order: TurretOrders.Order, has_target: bool,
		mines: PackedInt64Array = MineLayers.NONE_LAID, wings: Array[Dictionary] = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if counted[Count.TURRETS] > 0:
		var warns: bool = order == TurretOrders.Order.CEASE_FIRE or (order == TurretOrders.Order.MY_TARGET and not has_target)
		out.append(_row("TURRETS", counted[Count.WORKING], counted[Count.TURRETS], _turrets_state(counted, order, has_target), warns))
	if counted[Count.INTERCEPTORS] > 0:
		out.append(_row("INTERCEPTORS", counted[Count.INTERCEPTORS_WORKING], counted[Count.INTERCEPTORS], "ON", false))
	out.append_array(wing_rows(wings))
	if mines_laid(mines) > 0:
		out.append(_mines_row(mines))
	return out


## A row for each of `wings` (`WingPage.states`).
static func wing_rows(wings: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(wings.map(_wing_row))
	return out


## How many mines `mines` (`MineLayers.standing`) has in play.
static func mines_laid(mines: PackedInt64Array) -> int:
	return mines[MineLayers.Standing.LIVE] + mines[MineLayers.Standing.ARMING] + mines[MineLayers.Standing.SAFE]


## A row as one line of text, for the console.
static func line(row: Dictionary) -> String:
	return "%s %d%%: %s" % [row["label"], roundi(float(row["share"]) * 100.0), row["state"]]


static func _turrets_state(counted: PackedInt64Array, order: TurretOrders.Order, has_target: bool) -> String:
	var named: String = TurretOrders.NAMES[order].to_upper()
	match order:
		TurretOrders.Order.CEASE_FIRE:
			return named
		TurretOrders.Order.MY_TARGET when not has_target:
			return named + GAP + "NONE: AT WILL"
		TurretOrders.Order.MY_TARGET:
			return named + GAP + "%d OF %d BEARING" % [counted[Count.BEARING], counted[Count.WORKING]]
	return named + GAP + "%d OF %d ENGAGED" % [counted[Count.ENGAGED], counted[Count.WORKING]]


# A wing: the fighters it has left, a bar of the share of its full strength, and what it is doing. Amber: an attack with nothing to
# attack yet; red: none left.
static func _wing_row(state: Dictionary) -> Dictionary:
	var lost: bool = WingPage.is_lost(state)
	var out: bool = WingPage.is_out(state)
	var stalled: bool = WingPage.order_of(state) == CarrierWing.Order.ATTACK and (str(state["target"]).is_empty() or _waits(state))
	var color: Color = HudLayout.LINE_COLOR if out else Color(HudLayout.LINE_COLOR, QUIET)
	if lost or stalled:
		color = HudLayout.RED if lost else HudLayout.AMBER
	return {"label": WingPage.label_of(state), "share": float(state["left"]) / float(maxi(state["full"], 1)),
			"bar": HudLayout.RED if lost else Factions.FRIENDLY_COLOR, "state": LOST if lost else _wing_state(state), "state_color": color, "down": lost}


static func _wing_state(state: Dictionary) -> String:
	if not WingPage.is_out(state):
		return "ABOARD"
	var order: CarrierWing.Order = WingPage.order_of(state)
	var target: String = str(state["target"]).to_upper()
	if order == CarrierWing.Order.ATTACK and target.is_empty():
		return "ATTACK" + GAP + "NONE: DEFENDS SHIP"
	if order == CarrierWing.Order.ATTACK and _waits(state):
		return "WAITS FOR %s" % target
	if int(state["launching"]) > 0:
		return "LAUNCHING %d OF %d" % [state["out"], int(state["out"]) + int(state["launching"])]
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


static func _row(label: String, working: int, all: int, state: String, warns: bool) -> Dictionary:
	var share: float = float(working) / float(all)
	var down: bool = working == 0
	return {"label": label, "share": share, "bar": HudLayout.hull_color(share), "state": DOWN if down else state,
			"state_color": HudLayout.RED if down else HudLayout.AMBER if warns else HudLayout.LINE_COLOR, "down": down}
