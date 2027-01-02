class_name FlownWeapons
extends RefCounted
## The weapons of a capital the player flies, as modes of one trigger (Q195). What is locked ahead, or needs the pilot's word, is on
## the trigger; whatever turns by itself picks its targets and fires on its own, as on an AI's ship. The native rows do the firing
## (`on_trigger.rs`): this says which mount is in which mode, cycles the modes the hull has, and hands the rows the trigger and
## the pilot's selected target once a tick.
##
## - **In turn or linked:** guns its hull's loadout names `in_sequence` fire one after the other, evenly spaced; the weapon
##   button links them, to fire together, before it goes on to the next mode.
## - **Guns:** a gun that cannot swing past `LOCKED_SWING_DEG`. All their shots, and the beams, go through one point on the bow's line, as far
##   ahead as the selected target is away, or fly parallel to the bow. One that its hull's loadout puts there though it turns (`on_trigger`:
##   the Shadow scout's) aims itself at the selected target, or the part picked, inside its cone and fires straight ahead otherwise. One that
##   fires bursts has one burst in store: every shot takes its share, a press fires the rounds that are there, and a held trigger full bursts.
## - **Beams:** an emitter that faces the bow (`BEAM_AHEAD_COS`). A press of the trigger switches them on, each with any charge at all, and
##   the next switches them off; one whose charge is used up goes off by itself. One that faces elsewhere, or a small one against
##   fighters, turns and fires on its own. **On a Vorlon ship** (`taps`) a tap does that, as the button comes up, and a button held
##   down holds the beams between its prongs up in place of the shot, and the shield with them (`hold_shield`).
## - **The big gun** (`MainGun`), last of them: the one that leaves the ship without power is never next to the first mode by accident. A
##   press held for its `hold_s` sets it off; a trigger already down when the mode comes round is no press.
## - **Missiles** (and torpedoes): the trigger alone fires them, one a press, from the next loaded tube (`CapitalTubes`). They steer for the selected enemy wherever it lies, and with none
##   they fly ahead along the bow, from a launcher in the ship's side too.
## - **Knocked out:** a mode whose last mount is lost is out. The weapon button passes it by, and when it is the one chosen the next that stands
##   is chosen at once (`watch`), which the HUD says; the trigger must come up first. Mended, it is chosen like any other.
## - **Mines:** a drop each time the layer is ready.
## - **The collapser** (`JumpCollapser`): a press fires it at the opening the selected ship goes out by (`CollapserAim`).
## - **The mass driver** (`MassDrivers`): the trigger, pressed or held, begins a shot at the planet or moon the bow points at.

enum Mode { OWN = 0, GUNS = 1, BEAMS = 2, MISSILES = 3, MINES = 4, MAIN_GUN = 5, COLLAPSER = 6, DRIVER = 7 }

## A gun that swings this far or less, degrees, is aimed by turning the ship: the Hyperion's bow guns (3), not the Vorchan's
## wing guns (30) or the Avioki's light ones (15).
const LOCKED_SWING_DEG: float = 5.0
## The least cosine between a beam emitter's facing and the bow for it to be on the trigger (45 degrees).
const BEAM_AHEAD_COS: float = 0.7071
## How long the HUD says what was knocked out, s.
const NOTE_S: float = 4.0
const NAMES: Dictionary = {Mode.OWN: "none", Mode.GUNS: "guns", Mode.BEAMS: "beams", Mode.MISSILES: "missiles", Mode.MINES: "mines",
		Mode.MAIN_GUN: "big gun", Mode.COLLAPSER: "collapser", Mode.DRIVER: "mass driver"}

## The modes the hull has, in the order the weapon button cycles them; empty for an unarmed one.
var modes: Array[Mode] = []
var mode: Mode = Mode.OWN
## The guns that take turns fire together.
var linked: bool = false
## The trigger is held now, or in the beam mode: the beams are on.
var held: bool = false
## The trigger went down in the big gun's mode and has stayed down since.
var _gun_pressed: bool = false
# The pilot holds the shield up now.
var _shielding: bool = false

var _turns: bool = false  # some guns on the trigger take turns
var _capital: CapitalShip = null
var _names: Dictionary = {}  # Mode -> what the HUD calls it on this hull
# Mode -> [its first weapon's spec, its mounts' middle in the ship's frame, its beams' or guided rounds' reach, its shots' reach, m, its guns' specs]
var _shown: Dictionary = {}
var _reaches: Dictionary = {}  # Mode -> its mounts that reach out to a target, each [spec, its place in the ship's frame, its name, its reach, m]
var _mounts: Dictionary[Mode, PackedStringArray] = {}  # its mounts' names; none for what is no mount
var _is_out: bool = false  # no mount of the mode chosen stands
var _let_go_first: bool = false  # the trigger is down since the mode before this one
var _said: String = ""
var _said_until_s: float = -INF


func _init(capital: CapitalShip) -> void:
	_capital = capital
	var hardpoints: Dictionary = capital.hardpoints()
	var by_mode: Dictionary = {}
	for m: Dictionary in CapitalGunMounts.of_hardpoints(hardpoints, capital.type_id):
		_note(by_mode, mode_of_gun(m), m)
	for m: Dictionary in BeamMounts.of_hardpoints(hardpoints, capital.type_id):
		_note(by_mode, mode_of_beam(m), m)
	for m: Dictionary in MineLayers.of_hardpoints(hardpoints, capital.type_id):
		_note(by_mode, Mode.MINES, m)
	if JumpCollapser.muzzle_of(capital) != Vector3.ZERO:
		_note(by_mode, Mode.COLLAPSER, {"position": JumpCollapser.muzzle_of(capital)})
	var driver: Dictionary = MassDriver.block_of(hardpoints)
	if not driver.is_empty():
		_note(by_mode, Mode.DRIVER, {"position": JsonFile.vec3(driver["cradle"])})
	for each: Mode in [Mode.GUNS, Mode.BEAMS, Mode.MISSILES, Mode.MINES, Mode.DRIVER, Mode.COLLAPSER, Mode.MAIN_GUN]:
		if not by_mode.has(each):
			continue
		var mounts: Array = by_mode[each]
		var middle := Vector3.ZERO
		var reach_m: float = 0.0
		var shots_m: float = 0.0
		var specs: Array[WeaponSpec] = []
		for m: Dictionary in mounts:
			middle += m["position"] as Vector3
			if each == Mode.BEAMS or each == Mode.MAIN_GUN:
				reach_m = maxf(reach_m, _note_reach(each, m, (m["spec"] as WeaponSpec).beam_range_m))
				shots_m = reach_m
			elif each == Mode.MISSILES:
				reach_m = maxf(reach_m, _note_reach(each, m, (m["spec"] as WeaponSpec).turret_range_m))
			elif each == Mode.GUNS:
				shots_m = maxf(shots_m, _note_reach(each, m, (m["spec"] as WeaponSpec).aim_reach_m()))
				if not specs.has(m["spec"]):
					specs.append(m["spec"])
		modes.append(each)
		_shown[each] = [(mounts[0] as Dictionary).get("spec"), middle / float(mounts.size()), reach_m, shots_m, specs]
		_names[each] = NAMES[each]
		_mounts[each] = PackedStringArray(mounts.filter(func(m: Dictionary) -> bool: return m.has("name")).map(func(m: Dictionary) -> String: return m["name"]))
	if modes.has(Mode.MISSILES) and by_mode[Mode.MISSILES].all(func(m: Dictionary) -> bool:
			return (m["spec"] as WeaponSpec).warhead == WeaponSpec.WARHEAD_TORPEDO):
		_names[Mode.MISSILES] = "torpedoes"
	_turns = by_mode.get(Mode.GUNS, []).any(func(m: Dictionary) -> bool: return bool(m.get("in_sequence", false)))
	if not modes.is_empty():
		mode = modes[0]


static func _note(by_mode: Dictionary, which: Mode, m: Dictionary) -> void:
	if which != Mode.OWN:
		(by_mode.get_or_add(which, []) as Array).append(m)


func _note_reach(each: Mode, m: Dictionary, reach_m: float) -> float:
	(_reaches.get_or_add(each, []) as Array).append([m["spec"], m["position"], m.get("name", ""), reach_m])
	return reach_m


## The mode a gun or launcher mount (`CapitalGunMounts` entry) fires in, OWN for one that fires by itself.
static func mode_of_gun(m: Dictionary) -> Mode:
	match str(m["kind"]):
		"missile":
			return Mode.MISSILES
		"interceptor":
			return Mode.OWN
	if bool(m.get("on_trigger", false)):
		return Mode.GUNS
	return Mode.GUNS if bool(m["on_axis"]) and (m.has("arc") or float(m["half_deg"]) <= LOCKED_SWING_DEG) else Mode.OWN  # a hinge too


## The mode a beam emitter (`BeamMounts` entry) fires in, OWN for one that fires by itself: any small one against fighters too, and one on a housing that turns.
static func mode_of_beam(m: Dictionary) -> Mode:
	if (m["spec"] as WeaponSpec).is_against_fighters() or m.has("pod"):
		return Mode.OWN
	if (m["spec"] as WeaponSpec).takes_all_power():
		return Mode.MAIN_GUN
	return Mode.BEAMS if (m["forward"] as Vector3).normalized().dot(Vector3.FORWARD) >= BEAM_AHEAD_COS else Mode.OWN


## The next mode the hull has that stands, round again after the last; guns that take turns are linked first. Beams that are on go off.
func cycle() -> void:
	var next: Mode = _next_standing()
	if _turns and mode == Mode.GUNS and not linked and standing().x > 0:
		switch_off()
		linked = true
	elif next != mode or linked:
		switch_off()
		linked = false
		mode = next


# The mode after the one chosen that still has a mount; the one chosen with no other.
func _next_standing() -> Mode:
	var at: int = modes.find(mode)
	for i: int in range(1, modes.size()):
		var each: Mode = modes[(at + i) % modes.size()]
		if standing(each).x > 0:
			return each
	return mode


## How many mounts of mode `of` stand (x) of how many (y), with power or without; a weapon that is one gun, or no mount at all, counts as one.
func standing(of: Mode = mode) -> Vector2i:
	if of == Mode.DRIVER:
		var driver: MassDriver = driver_state()
		return Vector2i(0 if driver != null and driver.is_off else 1, 1)
	var names: PackedStringArray = _mounts.get(of, PackedStringArray())
	if names.is_empty():
		return Vector2i.ONE if modes.has(of) else Vector2i.ZERO
	var left: int = 0
	for name: String in names:
		left += 1 if _is_there(name) else 0
	return Vector2i(mini(left, 1), 1) if of == Mode.MAIN_GUN else Vector2i(left, names.size())



# Whether mount `name` is there, with power or without: not shot off, and not with its section.
func _is_there(name: String) -> bool:
	var m: CapitalMount = _capital.damage.mounts.get(name)
	var s: CapitalSection = _capital.damage.sections.get(m.section) if m != null else null
	return m != null and m.alive and (s == null or not s.lost())


## What the HUD calls mount `name`'s mode, in capitals; "" for one that is not on the trigger.
func label_of(name: String) -> String:
	for each: Mode in _mounts:
		if _mounts[each].has(name):
			return str(_names[each]).to_upper()
	return ""


## Once a tick, before the trigger: a mode that is knocked out gives way to the next that stands.
func watch() -> void:
	if modes.is_empty():
		return
	var was_out: bool = _is_out
	_is_out = standing().x == 0
	if not _is_out:
		if was_out:
			_say("%s WORK AGAIN" % _names[mode])
		return
	var next: Mode = _next_standing()
	if next != mode:
		var lost: String = _names[mode]
		cycle()
		linked = false
		_is_out = false
		_let_go_first = true
		_say("%s OUT: %s CHOSEN" % [lost, _names[mode]])
	elif not was_out:
		switch_off()
		_say("%s OUT: NO WEAPON LEFT" % _names[mode])


func _say(text: String) -> void:
	_said = text.to_upper()
	_said_until_s = SimClock.now() + NOTE_S


## Whether the ship has power for them.
func has_power() -> bool:
	return _capital.damage.has_power()


## What was knocked out a moment ago, "" for nothing.
func note_text() -> String:
	return _said if SimClock.now() < _said_until_s else ""


## Switches the beams off.
func switch_off() -> void:
	_gun_pressed = false
	var beams: CapitalBeams = CapitalBeams.of(_capital.get_parent())
	if beams != null:
		beams.switch_trigger(_capital, Mode.OWN)


## Whether the trigger switches the beams with a tap and holds the shield up while it is held.
func taps() -> bool:
	return _capital.gather != null and mode == Mode.BEAMS


## Holds the beams between the prongs up, and the shield with them (`up`), or lets both go. Beams that burn go off first, and what they
## have left of their charge fills up meanwhile.
func hold_shield(up: bool) -> void:
	if up == _shielding or _capital.gather == null:
		return
	_shielding = up
	if up:
		switch_off()
		_capital.gather.keep(true)
		_capital.gather.look(&"")  # at once, not at the next of its looks
	else:
		_capital.gather.free_again()
		_capital.gather.drop()


## Whether the shield ahead of the ship stands, held up or with a shot.
func shield_up() -> bool:
	return _capital.gather != null and _capital.gather.on


## Whether any of the beams the trigger switches is on.
func beams_on() -> bool:
	var beams: CapitalBeams = CapitalBeams.of(_capital.get_parent())
	return beams != null and beams.trigger_on(_capital)


## This tick's trigger, to the rows: `fire` held in the mode chosen, `pressed` on this tick (or tapped, where it `taps`), `target` the body the pilot has selected
## (null: none) and `part` where the part picked there lies in its frame (zero: its middle).
func pull(fire: bool, pressed: bool, target: Node3D, part: Vector3 = Vector3.ZERO) -> void:
	var world: Node = _capital.get_parent()
	_let_go_first = _let_go_first and fire and not pressed
	if _let_go_first or _is_out:
		fire = false
		pressed = false
	# A click shorter than a tick is a round too, or what a gun of bursts has in store, and the next gun's turn.
	var down: bool = fire or (pressed and (mode == Mode.MISSILES or mode == Mode.GUNS))
	var pulled: int = mode if down and mode != Mode.COLLAPSER and mode != Mode.DRIVER else Mode.OWN  # those are no mounts of the rows
	var guns: CapitalGuns = CapitalGuns.of(world)
	if guns != null:
		guns.set_linked(_capital, linked)
		guns.pull_trigger(_capital, pulled, target, part)
	var beams: CapitalBeams = CapitalBeams.of(world)
	if beams != null:
		beams.aim_trigger(_capital, target)
		if pressed and mode == Mode.BEAMS:
			beams.switch_trigger(_capital, Mode.OWN if beams.trigger_on(_capital) else Mode.BEAMS)
			if taps():
				_capital.gather.look(&"")  # the beams that feed it are there with it
		elif mode == Mode.MAIN_GUN:
			_gun_pressed = fire and (_gun_pressed or pressed)
			beams.switch_trigger(_capital, pulled if _gun_pressed else Mode.OWN)
	var layers: MineLayers = MineLayers.of(world)
	if layers != null:
		layers.pull_trigger(_capital, pulled)
	if pressed and mode == Mode.COLLAPSER and JumpCollapser.of(world) != null:
		CollapserAim.fire(JumpCollapser.of(world), _capital, target)
	if mode == Mode.DRIVER and (fire or pressed) and MassDrivers.of(world) != null:
		MassDrivers.of(world).trigger(_capital)
	held = beams_on() if mode == Mode.BEAMS else fire and mode != Mode.OWN


## What the HUD calls the mode chosen, "" for an unarmed hull.
func mode_name() -> String:
	if _turns and mode == Mode.GUNS:
		return "linked" if linked else "alternating"
	return str(_names.get(mode, ""))


## Every mode the hull has, by name, as the weapon button goes through them.
func mode_names() -> PackedStringArray:
	var out := PackedStringArray()
	for each: Mode in modes:
		if _turns and each == Mode.GUNS:
			out.append_array(["alternating", "linked"])
		else:
			out.append(str(_names[each]))
	return out


## The mode chosen's gun to lead with; null for what needs no lead (a beam, a guided round, a mine, an unarmed hull). With more than one kind
## on the trigger it is the first that has a gun whose shots reach `target`, else the kind that comes nearest to it.
func lead_spec(target: TargetReadout = null) -> WeaponSpec:
	if mode != Mode.GUNS:
		return null
	var specs: Array[WeaponSpec] = _shown[mode][4]
	if target == null or specs.size() == 1:
		return specs[0]
	var best: WeaponSpec = specs[0]
	var best_m: float = -INF
	for spec: WeaponSpec in specs:
		var led: Vector3 = InterceptMath.solve(muzzle_center(), _capital.linear_velocity, target.aim_position(), target.velocity,
				spec.aim_speed_mps(), INF)["lead_point"]
		var spare_m: float = nearest_mount(led, spec)["spare_m"]
		if spare_m >= 0.0:
			return spec
		if spare_m > best_m:
			best = spec
			best_m = spare_m
	return best


## The mount of the mode chosen that reaches `at` (World) best, measured from where it sits on the hull (a big ship's bow guns lie far ahead
## of her others) and passing by those shot off; of kind `spec` only, when given: `{at, reach_m, spare_m}`, its place (World), its reach and
## how much of that is left over at `at`, less than 0 for one that falls short. None: no reach.
func nearest_mount(at: Vector3, spec: WeaponSpec = null) -> Dictionary:
	var best: Dictionary = {"at": muzzle_center(), "reach_m": 0.0, "spare_m": -INF}
	for m: Array in _reaches.get(mode, []):
		if (spec != null and m[0] != spec) or not (m[2] == "" or _is_there(m[2])):
			continue
		var from: Vector3 = _capital.global_transform * (m[1] as Vector3)
		var spare_m: float = (m[3] as float) - from.distance_to(at)
		if spare_m > float(best["spare_m"]):
			best = {"at": from, "reach_m": m[3], "spare_m": spare_m}
	return best


## How far the beams of the mode chosen reach, or its guided rounds are good for, m: the farthest of them; 0 for a mode without.
func mark_reach_m() -> float:
	return _shown[mode][2] as float if _shown.has(mode) else 0.0


## Whether a gun of the mode chosen that aims itself has the selected target inside its cone: 1 yes, 0 no, -1 there is no such gun or
## nothing selected.
func bears() -> int:
	var guns: CapitalGuns = CapitalGuns.of(_capital.get_parent()) if mode == Mode.GUNS else null
	return guns.trigger_bears(_capital, mode) if guns != null else -1


## The middle of the mode chosen's mounts (World).
func muzzle_center() -> Vector3:
	return _capital.global_transform * (_shown[mode][1] as Vector3 if _shown.has(mode) else Vector3.ZERO)


## Where the chosen mode's shots cross: how far ahead of the ship their lines close on, m, and how far they have closed from parallel,
## 0 to 1 (both 0 while they fly parallel or do not cross at all).
func crossing() -> Vector2:
	var world: Node = _capital.get_parent()
	var guns: CapitalGuns = CapitalGuns.of(world) if mode == Mode.GUNS else null
	var beams: CapitalBeams = CapitalBeams.of(world) if mode == Mode.BEAMS or mode == Mode.MAIN_GUN else null
	return guns.crossing(_capital, mode) if guns != null else beams.crossing(_capital, mode) if beams != null else Vector2.ZERO


# The lens and the way of the chosen mode's beam that swings to its target, in the ship's frame; empty for a mode without.
func _swing() -> PackedVector3Array:
	var beams: CapitalBeams = CapitalBeams.of(_capital.get_parent()) if mode == Mode.BEAMS or mode == Mode.MAIN_GUN else null
	return beams.swing(_capital, mode) if beams != null else PackedVector3Array()


## Whether the sight stands on `sight_point`: with guns and beams, and with any other mode whose shots go anywhere but parallel to the bow.
func has_sight() -> bool:
	return crossing().y > 0.0 or _shots_reach_m() > 0.0 or not _swing().is_empty()


# How far the shots of the mode chosen fly, m; 0 for one that fires neither guns nor beams.
func _shots_reach_m() -> float:
	return _shown[mode][3] as float if _shown.has(mode) else 0.0


## Where the sight stands (World): the point the shots all go through, on the bow's line; it slides there from the end of their reach as the
## lines close, and back as they open. Nearer in, parallel shots would pass beside it on the screen: the camera looks from behind and above,
## and a long hull's bow is itself over 1 km ahead. With a beam that swings: on that beam's own line, as far from the ship.
func sight_point() -> Vector3:
	var at: Vector2 = crossing()
	var far_m: float = _shots_reach_m() if _shots_reach_m() > 0.0 else HudLayout.BORESIGHT_RANGE_M
	if at.y > 0.0:
		far_m = minf(at.x / at.y, maxf(far_m, at.x))
	var line: PackedVector3Array = _swing()
	if line.is_empty():
		return _capital.global_transform * Vector3(0.0, 0.0, -far_m)
	var back_m: float = line[0].dot(line[1])
	var along_m: float = sqrt(maxf(back_m * back_m - line[0].length_squared() + far_m * far_m, 0.0)) - back_m
	return _capital.global_transform * (line[0] + line[1] * maxf(along_m, 0.0))


## The hull's launch tubes: how many are loaded, how many still stand and the rounds left (`CapitalTubes.of`); all -1 for a hull without.
func tubes() -> Vector3i:
	var guns: CapitalGuns = CapitalGuns.of(_capital.get_parent())
	return guns.tubes.of(_capital) if guns != null and guns.tubes.has(_capital) else -Vector3i.ONE


## How ready the mode chosen is, 0 to 1 (for the beams: their charge): the mean over its mounts that work, 0 with none left.
func readiness() -> float:
	var world: Node = _capital.get_parent()
	if mode == Mode.COLLAPSER:
		var collapser: JumpCollapser = JumpCollapser.of(world)
		return float(collapser.recharge_state(_capital).get("level", 1.0)) if collapser != null else 0.0
	if mode == Mode.DRIVER:
		var driver: MassDriver = driver_state()
		return driver.readiness(SimClock.now()) if driver != null else 0.0
	var ready := PackedFloat64Array()
	match mode:
		Mode.GUNS, Mode.MISSILES:
			var guns: CapitalGuns = CapitalGuns.of(world)
			if guns != null:
				ready = guns.readiness(_capital, mode)
		Mode.BEAMS, Mode.MAIN_GUN:
			var beams: CapitalBeams = CapitalBeams.of(world)
			if beams != null:
				ready = beams.readiness(_capital, mode)
		Mode.MINES:
			var layers: MineLayers = MineLayers.of(world)
			if layers != null:
				ready = layers.readiness(_capital)
	var sum: float = 0.0
	for share: float in ready:
		sum += share
	return sum / float(ready.size()) if not ready.is_empty() else 0.0


## Whether the guns of the mode chosen have a shot to fire: every one of them loaded, or one round in store for a gun of bursts.
func has_a_shot() -> bool:
	var guns: CapitalGuns = CapitalGuns.of(_capital.get_parent())
	return guns != null and guns.has_a_shot(_capital, mode)


## The hull's mass driver as it stands, null for a hull without.
func driver_state() -> MassDriver:
	var drivers: MassDrivers = MassDrivers.of(_capital.get_parent())
	return drivers.driver_of(_capital) if drivers != null else null


## A weapon's readiness, 0 to 1, that may fire again at `ready_at` (sim seconds) after a cycle of `cycle_s`.
static func share_ready(ready_at: float, cycle_s: float) -> float:
	return clampf(1.0 - (ready_at - SimClock.now()) / maxf(cycle_s, 0.001), 0.0, 1.0)
