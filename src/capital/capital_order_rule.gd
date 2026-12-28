class_name CapitalOrderRule
extends RefCounted
## Who takes the player's orders (M10-T77, Q100, the maintainer's rule), pure. Decides whether a capital of a faction shows its
## orders in the comms menu instead of the wing's:
##
## 1. Renegades never take orders from the player: a faction that broadcasts another's transponder (`FactionTable.transponder`,
##    the Earthforce renegades). Asked of the faction the player sees, a disguised renegade passes for its disguise and shows its
##    orders; asked of its true faction, it does not carry them out (Q101, `CapitalOrders.complies`).
## 2. Nobody who has turned on the player himself does (`PlayerStanding`); otherwise Earth Alliance capitals always comply.
## 3. Any other faction by the mission's word when it gave one (`MissionApi.set_capital_orders`), else the scenario's
##    (`per_faction`, its `capital_orders`), else by its relation to the player's people: an ally takes orders, a neutral or hostile one
##    does not, nor one he only fights beside (`PlayerStanding.ally`).

## The scenario's word per faction: faction id -> whether its capitals take the player's orders.
var per_faction: Dictionary[StringName, bool] = {}


## Whether a capital of true faction `capital` takes orders from a player of faction `player`; `mission` is the running
## mission's word per faction, over the scenario's.
func takes_orders(player: StringName, capital: StringName, mission: Dictionary = {}) -> bool:
	if is_renegade(capital):
		return false
	if player == Factions.table().side_apart() and Factions.is_hostile(player, capital):
		return false
	if capital == Factions.EARTH_ALLIANCE:
		return true
	if mission.has(capital):
		return bool(mission[capital])
	if per_faction.has(capital):
		return per_faction[capital]
	return Factions.relation(Factions.people(player), capital) == Factions.Relation.FRIENDLY


## Sets whether `faction`'s capitals take the player's orders, over its relation; renegades and the Earth Alliance keep their
## rule. Returns "" or why it was refused.
func set_for(faction: StringName, takes: bool) -> String:
	if not Factions.is_known(faction):
		return "no faction '%s'" % faction
	if is_renegade(faction) or faction == Factions.EARTH_ALLIANCE:
		return "%s keeps its rule (Q100: renegades never take orders, the Earth Alliance always does)" % faction
	per_faction[faction] = takes
	return ""


## Reads a scenario's `capital_orders` (`{faction: bool}`). Returns the table or why it is wrong.
static func parse(raw: Variant, where: String) -> Variant:
	if raw == null:
		return {}
	if not raw is Dictionary:
		return "%s must be an object of faction ids to true or false" % where
	var out: Dictionary[StringName, bool] = {}
	for key: Variant in raw:
		var faction := StringName(str(key))
		if not Factions.is_known(faction):
			return "%s: no faction '%s'" % [where, faction]
		if not (raw[key] is bool):
			return "%s.%s must be true or false" % [where, faction]
		out[faction] = raw[key]
	return out


## Whether `faction` is a renegade side: its ships broadcast another faction's transponder.
static func is_renegade(faction: StringName) -> bool:
	if not Factions.is_known(faction):
		return false
	var shown: StringName = Factions.table().transponder(faction)
	return not shown.is_empty() and shown != faction
