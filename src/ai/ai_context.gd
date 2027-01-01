class_name AiContext
extends RefCounted
## What the game tells an `AiPilot` (architecture §16 D34): the wing's orders and slot, the objective, the guard post and the
## route. `PilotWire` pushes what changed to the pilot's native slot, whose brain decides from it.
##
## One context per pilot, kept across ticks. The wing fields (`order`, `leader_id`, `leader_target_id`, `engage_radius_m`,
## the slot, the leader link) are set from outside (`WingDirector`, `BrainFactory`) and stay until changed.
##
## Objective (M3-T17, Q21): one target by display name (`objective_name`), set by `ai <name> objective`, a spawn's
## `objective` or (M5) a mission script. Attack flies to it from any broadcast range and attacks it once near, whatever
## its faction (a raider sent at a buoy).
##
## Guard post (M3-T10): while the post is known, a pilot attacks only a hostile inside the post's radius or one that has the
## guarded ship selected, whatever the order.
##
## Orders gate what may be attacked:
## - ENGAGE_AT_WILL (default, and a ship without a wing): any hostile ship.
## - ATTACK_MY_TARGET: only the leader's selected target; nothing while it has none.
## - FORM_ON_ME: nothing, and no retreat. An evasion is still allowed.
## - COVER_ME: defend the leader: hostiles within `engage_radius_m` of it, while within 3 km of it. With no leader at all,
##   engage at will.
## - FORM_HOLD_FIRE (M8-T19): as FORM_ON_ME, and no shot from the slot either.
## - HOLD_POSITION (M8-T19): nothing is attacked, no shot, and the ship stops where it is (the formation behaviour brakes).
##
## Flights of three (M8-T19, D85): a pilot with `cover` goes first for whoever attacks a flight-mate (`wing_ids`); a wingman
## with a `cohesion_m` that is farther than that from its lead has strayed and attacks nothing until it is back within
## `rejoined_m`, so the flight fights as a group.

enum Order { ENGAGE_AT_WILL, ATTACK_MY_TARGET, FORM_ON_ME, COVER_ME, FORM_HOLD_FIRE, HOLD_POSITION }

## Order words (scenario `orders`, the console's `wing order`), by `Order` value.
const ORDER_WORDS: Array[StringName] = [&"engage", &"attack", &"form", &"cover", &"form_hold", &"hold"]
const DEFAULT_ENGAGE_RADIUS_M: float = 2000.0

## Wing (set from outside the brain). Every field a native slot mirrors marks the context changed (`_changed`), so a pilot the
## host steps (M4-T35) pushes it at the next batch; assign `wing_ids` whole, never edit it in place.
var order: Order = Order.ENGAGE_AT_WILL:
	set(value):
		if value == order:
			return  # the wing director sets these every tick; only a real change goes to native
		order = value
		_changed()
## The leader's `Targetable` id (`Contact.id`), 0 for none.
var leader_id: int = 0:
	set(value):
		if value == leader_id:
			return
		leader_id = value
		_changed()
## The target the leader has selected (a `Contact.id`), 0 for none.
var leader_target_id: int = 0:
	set(value):
		if value == leader_target_id:
			return
		leader_target_id = value
		_changed()
var engage_radius_m: float = DEFAULT_ENGAGE_RADIUS_M:
	set(value):
		if value == engage_radius_m:
			return
		engage_radius_m = value
		_changed()
## The formation slot (M3-T07) and its offset from the leader in the leader's body frame (`Formation.offset`).
var has_slot: bool = false:
	set(value):
		if value == has_slot:
			return
		has_slot = value
		_changed()
## m, x right, y up, +z behind.
var slot_offset: Vector3 = Vector3.ZERO:
	set(value):
		if value == slot_offset:
			return
		slot_offset = value
		_changed()
## The `Targetable` ids of this ship's wingmates, leader included, itself not (M3-T10, for the rally); empty outside a wing.
var wing_ids: PackedInt64Array = PackedInt64Array():
	set(value):
		if value == wing_ids:
			return
		wing_ids = value
		_changed()
## The wing's link to its leader (M3-T07), World frame, null without a live leader. Used while the leader is beyond
## sensor range; in sight, its contact (with attitude) is used instead.
var leader_link_position: UniversePos = null:
	set(value):
		if value == leader_link_position or (value != null and leader_link_position != null and value.x == leader_link_position.x
				and value.y == leader_link_position.y and value.z == leader_link_position.z
				and value.system_id == leader_link_position.system_id):
			return
		leader_link_position = value
		_changed()
## Its speed against the World's rest (`WorldFrame.against_rest`).
var leader_link_velocity: Vector3 = Vector3.ZERO:
	set(value):
		if value == leader_link_velocity:
			return
		leader_link_velocity = value
		_changed()
## A flight of three's rules (M8-T19; `WingDirector` sets them for an AI flight): go first for whoever attacks a
## flight-mate, and as a wingman stay within `cohesion_m` of the lead (0: no limit), back within `rejoined_m` before fighting again.
## The lead gets only `rejoined_m`: idle, it waits for a wingman out past it (the native idle).
var cover: bool = false:
	set(value):
		if value == cover:
			return
		cover = value
		_changed()
var cohesion_m: float = 0.0:
	set(value):
		if value == cohesion_m:
			return
		cohesion_m = value
		_changed()
var rejoined_m: float = 0.0:
	set(value):
		if value == rejoined_m:
			return
		rejoined_m = value
		_changed()
## The evasion's leash (M8-T06; maintainer, 2026-11-18): a wingman evading farther than this from its lead breaks toward the
## lead, not on away, so whoever chases it is drawn into the wing's guns (0: none). `WingDirector` sets it to the flights'
## cohesion distance for an AI flight's wingmen and for a wing told to form up.
var leash_m: float = 0.0:
	set(value):
		if value == leash_m:
			return
		leash_m = value
		_changed()
## A long rejoin (M8-T17; `WingDirector` sets it from `FlightRules` for every ship with a slot): farther than `catch_up_m` from
## its slot the ship closes at up to `catch_up_mps`, braking back to formation's own closing in time (0: none).
var catch_up_m: float = 0.0:
	set(value):
		if value == catch_up_m:
			return
		catch_up_m = value
		_changed()
var catch_up_mps: float = 0.0:
	set(value):
		if value == catch_up_mps:
			return
		catch_up_mps = value
		_changed()
## Weapons free in formation (M8-T13; `WingDirector` sets it from `FlightRules` under FORM ON ME): the ship shoots at hostiles in
## its guns' range from any bearing, those within `form_engage_m` of its leader first; off its slot by more than `form_leash_m`, or for
## longer than `form_off_slot_s`, a burn back to it goes before a shot
## (0: only what crosses its leader's nose).
var form_engage_m: float = 0.0:
	set(value):
		if value == form_engage_m:
			return
		form_engage_m = value
		_changed()
var form_leash_m: float = 0.0:
	set(value):
		if value == form_leash_m:
			return
		form_leash_m = value
		_changed()
var form_off_slot_s: float = 0.0:
	set(value):
		if value == form_off_slot_s:
			return
		form_off_slot_s = value
		_changed()
## The pilot's squadron lost half its ships on a capital ship (M10-T16, D12.10; `WingDirector` sets it unless the wing is told
## to press): its attack runs on a capital regroup off it and hold their fire.
var capital_abort: bool = false:
	set(value):
		if value == capital_abort:
			return
		capital_abort = value
		_changed()
## The pilot flies in a carrier's wing (`CarrierWings`): its leader (a wingmate or the carrier) and the target it is sent at
## are found at any range, a carrier that leads is measured from its hull, and it keeps off its friends at all times: a fighter that
## leaves its flight for a docking lane has it on for that (`DockingWingmen`).
var carrier_wing: bool = false:
	set(value):
		if value == carrier_wing:
			return
		carrier_wing = value
		_changed()
## The carrier this pilot keeps near (`keep_near`), by `Targetable` id (0: no limit): at most `reach_out_m` from its hull, back
## within `reach_back_m`; past it, or with nothing to attack inside it, it flies to `reach_place` in the carrier's frame. A
## carrier that is lost or dark sets no limit.
var reach_ship: int = 0
var reach_out_m: float = 0.0
var reach_back_m: float = 0.0
var reach_place: Vector3 = Vector3.ZERO
## The route this pilot leads (M3-T09, the instructor; `BehaviourFollowPath.attach` sets it), or null.
var route: Route = null:
	set(value):
		route = value
		_changed()
## Read back from the native brain: the last target attack flew at, kept while other behaviours fly (M3-T18; evade tells its
## own target's fire from everyone else's by it), and the target selected at the last think (a rammer's pick).
var attack_target_id: int = 0
var current_target_id: int = 0
## The objective's display name ("NAV ALPHA", compared case-insensitively), "" for none (M3-T17).
var objective_name: String = "":
	set(value):
		objective_name = value
		_changed()
## The guard post (M3-T10): a fixed point, or a ship by display name with an offset in its body frame, and the radius.
var guard_post: UniversePos = null:
	set(value):
		guard_post = value
		_changed()
var guard_name: String = "":
	set(value):
		guard_name = value
		_changed()
var guard_offset: Vector3 = Vector3.ZERO:
	set(value):
		guard_offset = value
		_changed()
var guard_radius_m: float = 1500.0:
	set(value):
		guard_radius_m = value
		_changed()
## The pilot whose native slot mirrors this context (M4-T35), set when the slot is made; the batch asks it to push a changed
## context when the host steps its driver. Held weakly: the pilot owns this context, and a strong back-reference kept
## every pilot and context alive to the end of the process (CI's "instances leaked at exit").
var native_pilot: AiPilot:
	set(value):
		_native_pilot = weakref(value) if value != null else null
	get:
		return _native_pilot.get_ref() as AiPilot if _native_pilot != null else null
var _native_pilot: WeakRef = null
# The contexts changed since the last batch took them (M4-T35).
static var _dirty: Array[AiContext] = []
var _dirty_listed: bool = false

## The native host this pilot thinks in and its slot there (M4-T17), null before its first think: a behaviour asked from
## outside between thinks (`BehaviourRam.commit`) goes through it.
var native_host: Object = null
var native_slot: int = -1


## The `Order` for a word of `ORDER_WORDS`, or -1.
static func order_from_word(word: String) -> int:
	return ORDER_WORDS.find(StringName(word.to_lower()))


static func order_word(value: Order) -> StringName:
	return ORDER_WORDS[value]


## Back to a ship without a wing (the wing fields only).
func clear_wing() -> void:
	order = Order.ENGAGE_AT_WILL
	leader_id = 0
	leader_target_id = 0
	engage_radius_m = DEFAULT_ENGAGE_RADIUS_M
	has_slot = false
	slot_offset = Vector3.ZERO
	leader_link_position = null
	leader_link_velocity = Vector3.ZERO
	wing_ids = PackedInt64Array()
	cover = false
	cohesion_m = 0.0
	leash_m = 0.0
	rejoined_m = 0.0
	catch_up_m = 0.0
	catch_up_mps = 0.0
	form_engage_m = 0.0
	form_leash_m = 0.0
	form_off_slot_s = 0.0
	capital_abort = false
	carrier_wing = false
	keep_near(0, 0.0, 0.0, Vector3.ZERO)


## From now on this pilot keeps within `out_m` of the hull of carrier `ship` (`reach_ship`); 0 for no limit.
func keep_near(ship: int, out_m: float, back_m: float, place: Vector3) -> void:
	if ship == reach_ship and out_m == reach_out_m and back_m == reach_back_m and place == reach_place:
		return
	reach_ship = ship
	reach_out_m = out_m
	reach_back_m = back_m
	reach_place = place
	_changed()


## The contexts changed since the last call, each once; the list starts afresh (M4-T35, `BrainBatch`).
static func take_changed() -> Array[AiContext]:
	var out: Array[AiContext] = _dirty
	_dirty = []
	for ctx: AiContext in out:
		ctx._dirty_listed = false
	return out


# Lists this context for the next batch's push (once until taken).
func _changed() -> void:
	if not _dirty_listed:
		_dirty_listed = true
		_dirty.append(self)
