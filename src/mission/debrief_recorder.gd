class_name DebriefRecorder
extends Node
## Keeps the player's counters for a mission's debrief (architecture §18, D56): feeds a `MissionTally` from the player's
## cannon (`projectile_fired`), the hit resolver (`hit_resolved`) and the destruction director (`ship_destroyed`), and adds
## them, with the kills and assists `WaveDirector`'s `KillCredit` holds, to the mission's result. A thin adapter; the counting
## rules are `MissionTally`'s. `MissionRunner` creates it under itself.

var services: GameServices = null
var tally: MissionTally = MissionTally.new()


func _ready() -> void:
	tally.player_id = services.ship.flown_body().get_instance_id()
	services.cannon.projectile_fired.connect(_on_fired)
	services.hits.hit_resolved.connect(tally.note_hit)
	services.director.ship_destroyed.connect(_on_ship_destroyed)


## `result` (`MissionApi.result`) with the counters the debrief shows added: a new dictionary, the original is left alone.
func report(result: Dictionary) -> Dictionary:
	var out: Dictionary = result.duplicate()
	out.merge(tally.stats(), true)
	out["kills"] = services.waves.credit.player_kills
	out["assists"] = services.waves.credit.player_assists
	return out


## The player's counters so far, for a checkpoint; `restore` counts on from them.
func counters() -> Dictionary:
	return report({})


func restore(saved: Dictionary) -> void:
	tally.shots_fired = int(saved.get("shots_fired", 0))
	tally.shots_hit = int(saved.get("shots_hit", 0))
	tally.wing_losses = int(saved.get("wing_losses", 0))
	services.waves.credit.player_kills = int(saved.get("kills", 0))
	services.waves.credit.player_assists = int(saved.get("assists", 0))


func _on_fired(_muzzle_index: int, _projectile: Projectile) -> void:
	tally.note_fired()


# The ship is still in its wing's slot here: the wings drop it at their next tick. The player leads their own wing but is
# not a loss of it.
func _on_ship_destroyed(combatant: Combatant, _info: HitInfo) -> void:
	if combatant == services.combatant:
		return
	var wing: Wing = services.wings.player_wing()
	if wing != null and (wing.slot_of(combatant) > 0 or wing.leader == combatant):
		tally.note_wing_loss()
