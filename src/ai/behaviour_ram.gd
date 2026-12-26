class_name BehaviourRam
extends AiBehaviour
## The last-ditch ram (architecture §16 D34, M3-T13, maintainer Q12): a reckless pilot that is losing flies into the enemy.
## The native brain rolls for it and flies it (`native/src/brain_behaviours/ram.rs`); a committed rammer's target is left out
## of its avoidance (`PilotBrain.avoid_exempt_id`), and `RamResolver` (M3-T04) does the damage.

var committed: bool = false
var target_id_value: int = 0
## Rolls made and the most friendly ships seen at once.
var rolls: int = 0
var max_friends_seen: int = 0


func _init() -> void:
	super(&"ram")


func reset() -> void:
	committed = false
	target_id_value = 0
	rolls = 0
	max_friends_seen = 0


## Commits to a ram now (tests call it directly): the last think's attack target, else its nearest hostile ship. False when
## there was none, or the pilot has not thought yet.
func commit(ctx: AiContext) -> bool:
	if ctx.native_host == null or not is_instance_valid(ctx.native_host) or ctx.native_slot < 0:
		return false
	var picked: int = ctx.native_host.ram_commit_now(ctx.native_slot)
	if picked <= 0:
		return false
	committed = true
	target_id_value = picked
	return true
