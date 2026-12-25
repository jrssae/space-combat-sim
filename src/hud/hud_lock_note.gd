class_name HudLockNote
extends RefCounted
## What the HUD says of the hold on the target: whether a gun that aims itself reaches it (`ARC`), and of the lock on a stealthy ship: `NO LOCK` in the closing speed's place, who gives a lock that is not the pilot's
## own, and whether the pilot's own stealth still hides them. A lock just lost stays on the HUD for `KEPT_S`, so a small ship on the
## edge of its distance, which is locked and lost from one tick to the next, does not make it flicker; the guns never see that.

## How long a lock that is lost is still shown, s.
const KEPT_S: float = 0.3
const NO_LOCK: String = "NO LOCK"
const I_GIVE_IT: String = "YOU GIVE THE LOCK"
## A stealthy ship's own state, by `Stealth.Spotted`.
const OWN: Dictionary[Stealth.Spotted, String] = {Stealth.Spotted.NO_STEALTH: "", Stealth.Spotted.HIDDEN: "HIDDEN", Stealth.Spotted.SPOTTED: "SPOTTED"}

## Whether the gun that aims itself has the target in its cone, by `HudInput.gun_bears`.
const ARC: Dictionary[int, String] = {-1: "", 0: "OUT OF ARC", 1: "IN ARC"}

# The last lock shown: the target's marker, the state, and the sim time it was last held.
var _target: int = 0
var _held: PackedInt64Array = PackedInt64Array(Stealth.FREE)
var _held_at_s: float = -INF


## The lock to show for target `id` at sim time `now_s`: `lock`, or the last one held for a moment after it is lost.
func shown(id: int, lock: PackedInt64Array, now_s: float) -> PackedInt64Array:
	if lock[Stealth.Lock.LOCKED] != 0:
		_target = id
		_held = lock
		_held_at_s = now_s
		return lock
	return _held if id == _target and now_s >= _held_at_s and now_s - _held_at_s < KEPT_S else lock


## Whose lock it is, "" when it is the pilot's and no friend has it through them: `own_id` is their ship's body.
static func giver_text(lock: PackedInt64Array, own_id: int) -> String:
	if lock[Stealth.Lock.NEEDED] == 0 or lock[Stealth.Lock.LOCKED] == 0:
		return ""
	if lock[Stealth.Lock.I_GIVE] != 0:
		return I_GIVE_IT
	var giver: int = lock[Stealth.Lock.GIVER]
	if giver == 0 or giver == own_id or not is_instance_id_valid(giver):
		return ""
	var marker: Targetable = Targetable.of(instance_from_id(giver) as Node)
	return "LOCK: %s" % marker.display_name.to_upper() if marker != null else ""


## The color of a stealthy ship's own state.
static func own_color(spotted: Stealth.Spotted) -> Color:
	return HudLayout.AMBER if spotted == Stealth.Spotted.SPOTTED else HudLayout.LINE_COLOR
