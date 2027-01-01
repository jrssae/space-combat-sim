class_name RackConsole
extends RefCounted
## The `hangar` command on a carrier whose craft are warships (`WarshipRacks`): the same words as for a hangar (`HangarConsole`), as far as
## racks have what they name. Static.

const HELP: String = "racks take: info, stock, empty, launch [n], recall, jump, auto on|off, order <wing|all> <attack|form|will|defend|recall|launch> [target]"


static func run(racks: WarshipRacks, action: StringName, what: String, how: String, target: Targetable) -> ConsoleResult:
	var label: String = (racks.get_parent() as CapitalShip).targetable.display_name
	match action:
		&"info":
			return ConsoleResult.line("%s: %s" % [label, racks.describe()])
		&"stock":
			racks.restock()
			return ConsoleResult.line("%s: %d hang on its racks" % [label, racks.aboard()])
		&"empty":
			racks.empty()
			return ConsoleResult.line("%s: racks emptied" % label)
		&"launch":
			return ConsoleResult.line("%s launches %d" % [label, racks.launch(int(what) if what.is_valid_int() else -1)])
		&"recall":
			return ConsoleResult.line("%s calls %d home" % [label, racks.recall_and_hold()])
		&"jump":
			return ConsoleResult.line("%s: %s" % [label, "ready to jump" if racks.ready_to_jump() else "waiting for its ships"])
		&"auto":
			racks.auto = what != "off"
			return ConsoleResult.line("%s launches on its own: %s" % [label, "on" if racks.auto else "off"])
		&"order":
			var order: int = CarrierWing.order_from(how)
			var wing: int = RackWings.ALL if what == "all" else racks.wings.find(what)
			if how == "launch" and wing >= RackWings.ALL:
				return ConsoleResult.line("%s launches %d" % [label, racks.launch(-1, wing)])
			if order < 0 or wing < RackWings.ALL:
				return ConsoleResult.failure(HELP)
			var answer: Dictionary = racks.give(order as CarrierWing.Order, target.get_instance_id() if target != null else 0, wing)
			var line: String = "%s: %s" % [label, answer["line"]]
			return ConsoleResult.line(line) if bool(answer["ok"]) else ConsoleResult.failure(line)
	return ConsoleResult.failure(HELP)


static func describe(racks: WarshipRacks) -> String:
	return "%d hang, %d out of at most %d (%s), %d waiting to drop, %d coming home, %d sent, %d back, %d lost" % [racks.aboard(), racks.out_count(),
			racks.out_most, CarrierWing.WORDS[racks.order], racks.waiting_count(), racks.homeward_count(), racks.sent, racks.recoveries, racks.lost]
