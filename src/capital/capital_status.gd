class_name CapitalStatus
extends RefCounted
## The rows a capital's pilot reads at the HUD's top left (Q207), pure but for `counts`, which reads the native rows: its
## turrets with the order they are under and its interceptors, one row for each the hull has.
##
## A row is `{label, share, bar, state, state_color, down}`: a bar of what still works (0 to 1) in the colour `bar`, the label
## beside it, and what it is doing in a column of its own. `HudStatusLayout.ship_rows` places them, however many there are.

## What `counts` holds: the weapons that fire by themselves, those that work, of those the ones holding a target and the ones
## holding the ship's ordered target; the interceptor batteries, and those that work.
enum Count { TURRETS = 0, WORKING = 1, ENGAGED = 2, BEARING = 3, INTERCEPTORS = 4, INTERCEPTORS_WORKING = 5 }

const NONE: PackedInt64Array = [0, 0, 0, 0, 0, 0]
const DOWN: String = "DOWN"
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


## The rows for `counts`, the turrets under `order` with a hostile selected or not (`has_target`).
static func rows(counted: PackedInt64Array, order: TurretOrders.Order, has_target: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if counted[Count.TURRETS] > 0:
		var warns: bool = order == TurretOrders.Order.CEASE_FIRE or (order == TurretOrders.Order.MY_TARGET and not has_target)
		out.append(_row("TURRETS", counted[Count.WORKING], counted[Count.TURRETS], _turrets_state(counted, order, has_target), warns))
	if counted[Count.INTERCEPTORS] > 0:
		out.append(_row("INTERCEPTORS", counted[Count.INTERCEPTORS_WORKING], counted[Count.INTERCEPTORS], "ON", false))
	return out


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


static func _row(label: String, working: int, all: int, state: String, warns: bool) -> Dictionary:
	var share: float = float(working) / float(all)
	var down: bool = working == 0
	return {"label": label, "share": share, "bar": HudLayout.hull_color(share), "state": DOWN if down else state,
			"state_color": HudLayout.RED if down else HudLayout.AMBER if warns else HudLayout.LINE_COLOR, "down": down}
