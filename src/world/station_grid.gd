class_name StationGrid
extends Node
## The station's defense grid (M7-T07, AC6): its mounts (`StationHardpoints.grid_mounts`, from `data/station/grid_mounts.json`)
## bound to the native turret rows as the grid's kinds. On the reference Babylon 5 (Q164) that is 17 mounts: 10 twin turrets and 4
## rapid guns (anti-fighter), a heavy cannon (capitals first) and 2 interceptors. Everything a mount decides runs in the core
## (`grid_kernels`): the guns' pick in the AI job one tick behind, the aim, gate and shot, and the interceptors' choice, on the
## main thread. This node builds the mounts, says what they did and holds the console.
##
## - **The station never fires first** (maintainer): the guns hold fire until a hostile fires on the station or on a friendly
##   near it; from then on the grid is weapons free against that side for the rest of the fight (the core's latch).
## - **Interceptors fire whenever the grid is up** (no latch): each fires pale blue-white pulses, one barrel at a time, at
##   hostile missiles and pulse bolts whose path meets the hull (never beams); a pulse flies, can miss, and takes the first such
##   projectile it meets (M7-T41).
## - **Every mount is a deployable turret** (`TurretRig`, one model and weapon a kind, `TURRETS`): it stands out of its bay while
##   the grid is up, and stows behind its doors while it is down. The core opens, aims and fires it; the frame pass shows it.
##   A mount on the drum turns with the drum; the station's own frame and drum block every gun's line of fire.
## - **The grid stands down until a threat comes** (Q172): it is up only while the station's alert is raised (`StationAlert`: a
##   hostile within 40 km, until the all clear), Control has it on (`set_on`) and the station has power (`set_powered`).
##   `is_on` is Control's switch with power; `is_up` whether the mounts are out and may fire now.
## - **Mounts can be knocked out** (maintainer, after T07): each has its own health (`GridMountHealth`); a hit on the station near
##   it wears it down (the hull half as much, `StationDamage`), and at zero it stops (dark, silent) until `repair` (a mission, or
##   `grid repair`). A station with no power (a hulk or a wreck, M10-T65) keeps its grid off (`set_powered`).
## - **Sub-points**: `sub_points` (and the core's `grid_points`) give each mount's place and whether it works, for attackers (T10).
## - **The showcase** (`StationGridShowcase`): on the reference Babylon 5, one of each turret stands on the deck aft of the bow
##   tower, apart from the grid's mounts (no health, no lights, no point for attackers), stowed until called out. They answer to
##   `grid showcase` alone: `set_on` leaves them be, and they shoot only at the showcase's own targets. While a showcase target is
##   out the grid's mounts stand down (Q160).
##
## Console: provider and command `grid`.

enum Kind { LIGHT = 1, HEAVY = 2, INTERCEPTOR = 3, RAPID = 4 }

## The hardpoints' kind names (`StationHardpoints.grid_mounts[].kind`): `light_pulse` is the twin turret.
const KIND_OF: Dictionary[String, Kind] = {"light_pulse": Kind.LIGHT, "heavy_cannon": Kind.HEAVY, "interceptor": Kind.INTERCEPTOR,
		"rapid_fire": Kind.RAPID}
const KIND_NAMES: Dictionary[Kind, String] = {Kind.LIGHT: "twin turret", Kind.HEAVY: "heavy cannon",
		Kind.INTERCEPTOR: "interceptor", Kind.RAPID: "rapid gun"}
## The turret each kind is, by asset id: its model (a `TurretRig`) and its weapon (`WEAPON_DIR/<id>.tres`) share the id.
const TURRETS: Dictionary[Kind, String] = {Kind.LIGHT: "grid_small_turret", Kind.HEAVY: "grid_heavy_turret",
		Kind.INTERCEPTOR: "grid_interceptor_turret", Kind.RAPID: "grid_rapid_gun"}
const WEAPON_DIR: String = "res://assets/weapons"
## How long a kind charges before each shot, s (its lenses glow): the interceptor and the heavy cannon.
const CHARGE_S: Dictionary[Kind, float] = {Kind.INTERCEPTOR: 0.1, Kind.HEAVY: 0.3}
## An interceptor's barrels (M7-T41): each recharges this long after it fires, s; the volley's interval spaces them.
const BARREL_RECHARGE_S: float = 1.0
## Each kind's muzzle flash: the flash's warm colour scaled by the tint, and its size. The twin turret's is warm, the rapid gun's
## a white-blue burst, the interceptor's blue-white and the heavy cannon's a big green bloom.
const FLASH_TINT: Dictionary[Kind, Color] = {Kind.LIGHT: Color(1.0, 0.95, 0.7), Kind.HEAVY: Color(0.35, 1.6, 0.55),
		Kind.INTERCEPTOR: Color(0.53, 1.0, 2.0), Kind.RAPID: Color(0.55, 0.85, 2.2)}
const FLASH_SIZE: Dictionary[Kind, float] = {Kind.LIGHT: 2.6, Kind.HEAVY: 18.0, Kind.INTERCEPTOR: 6.0, Kind.RAPID: 4.8}
## The lens glow while a kind charges.
const GLOW_COLOR: Dictionary[Kind, Color] = {Kind.HEAVY: Color(0.5, 2.4, 0.8), Kind.INTERCEPTOR: Color(0.9, 1.5, 2.4)}
## A pulse meeting a projectile shows a smaller flash than a hit on a hull (M7-T41).
const MEET_FLASH_SCALE: float = 0.6
## A mount's cone round its base's up, degrees, when its model gives none (a hemisphere and a little below it).
const ARC_DEG: float = 200.0
## How each kind's shot sounds (M10-T87): the sound, its pitch, and level (dB) on top of its `SoundMix` level. The twin turrets
## have their own pulse (`grid_light_pulse`), the heavy guns play the Starfury shot's family (`GunSounds`, the pitch already in
## the sound); the interceptors keep their own pulse.
const SOUND_NAME: Dictionary[Kind, StringName] = {Kind.LIGHT: &"grid_light_pulse", Kind.HEAVY: &"gun_heavy",
		Kind.INTERCEPTOR: &"interceptor_fire", Kind.RAPID: &"grid_light_pulse"}
const SOUND_PITCH: Dictionary[Kind, float] = {Kind.LIGHT: 1.0, Kind.HEAVY: 1.0, Kind.INTERCEPTOR: 1.6, Kind.RAPID: 1.45}
const SOUND_DB: Dictionary[Kind, float] = {Kind.LIGHT: 1.0, Kind.HEAVY: 6.0, Kind.INTERCEPTOR: -2.0, Kind.RAPID: -3.0}
const PROVIDER: StringName = &"grid"
const ACTIONS: Array[StringName] = [&"info", &"free", &"hold", &"repair", &"on", &"off", &"showcase"]
const SHOWCASE_ACTIONS: Array[String] = ["info", "on", "off", "view", "film", "target"]

## A mount was knocked out (its health gone) or repaired: its name.
signal mount_knocked_out(mount_name: String)
signal mount_repaired(mount_name: String)

var station: Station = null
var mounts: Array[TurretMount] = []
## The hardpoint of each mount in `mounts` (`name`, `kind`, `body`, `position`, `up`, `forward`), in the same order.
var points: Array[Dictionary] = []
## The station's people: who the grid fires for.
var faction: StringName = Factions.EARTH_ALLIANCE
## Each mount's own health, in `mounts`' order.
var health: GridMountHealth = null
## False while the station has no power (`set_powered`).
var powered: bool = true
## The turrets shown side by side on the reference station (`StationGridShowcase`), null where there is none.
var showcase: StationGridShowcase = null
## The station's alert (Q172): the grid is up only while it is raised.
var alert: StationAlert = null
## Whether the station tour has the grid up for its gun stops (Q175): a demonstration with no threat near, apart from the alert;
## it still needs Control's switch and power (`set_demo`).
var demo: bool = false
var _wanted_on: bool = true

var _pool: MuzzleFlashPool = null
var _fx: FxPool = null


## Hides a mount once its piece's far level is drawn (from about 20 km): there a turret is a pixel or two, and drawn shrunk past
## the far plane it kept its finest levels.
static func hide_past_swap(mount: Node3D, piece: RenderPiece) -> void:
	if piece != null and piece.far_node != null:
		mount.visibility_parent = mount.get_path_to(piece.far_node)


## The grid's mounts for `p_station` (built, its hardpoints read), each under the station's visuals and bound to its frame or
## drum body as the core comes. A mount whose turret is not generated is left out, with a warning. Call before the station
## enters the tree.
func build(p_station: Station) -> void:
	station = p_station
	name = "Grid"
	for entry: Dictionary in station.hardpoints.grid_mounts:
		var kind: Kind = KIND_OF.get(String(entry.get("kind", "")), Kind.LIGHT)
		var on_drum: bool = entry["body"] == StationHardpoints.DRUM
		var up: Vector3 = entry.get("up", Vector3.UP)
		var rest: Array = rest_of(up, entry.get("rest", Vector3.ZERO), entry.get("forward", Vector3.ZERO))
		var mount: TurretMount = rigged_mount(String(entry["name"]), kind, TURRETS[kind], weapon_of(kind), entry["position"], up,
				rest[0], faction, CHARGE_S.get(kind, 0.0))
		if mount == null:
			push_warning("StationGrid: %s is not generated (run scripts/gen_assets.sh, then import); mount %s left out" % [
					TURRETS[kind], entry["name"]])
			continue
		mount.rest_elevation_deg = rest[1]
		mount.host = station.drum_body if on_drum else station
		mount.starts_deployed = false  # stowed until the alert (Q172)
		mount.shot_fired.connect(on_fired.bind(mount))
		mount.intercepted.connect(_on_intercepted.bind(mount))
		(station.drum_pivot if on_drum else station.frame_piece).add_child(mount)
		hide_past_swap(mount, station.drum_piece if on_drum else station.frame_piece)
		mounts.append(mount)
		points.append(entry)
	health = GridMountHealth.from_mounts(points, func(kind_name: String) -> int: return KIND_OF.get(kind_name, Kind.LIGHT))
	showcase = StationGridShowcase.make(self)
	if showcase != null:
		add_child(showcase)
	alert = StationAlert.make(station, faction)
	alert.raised.connect(_apply_on)
	alert.all_clear.connect(_apply_on)
	alert.polled.connect(_on_alert_polled)
	add_child(alert)


## A turret of `kind` wearing `model`'s rig, its pivot at `position` on a base whose normal is `up`, its bay looking `forward`,
## firing `weapon` for `p_faction` and charging `charge_s` before each shot; parked as its model stows. Null when the model is
## not generated or the weapon is missing.
static func rigged_mount(mount_name: String, kind: Kind, model: String, weapon: WeaponSpec, position: Vector3, up: Vector3,
		forward: Vector3, p_faction: StringName, charge_s: float) -> TurretMount:
	var rig_entry: Dictionary = TurretRig.entry_of(model)
	if rig_entry.is_empty() or weapon == null:
		return null
	var mount: TurretMount = TurretMount.create({"name": mount_name, "position": position, "up": up,
			"arc_deg": float(rig_entry.get("arc_deg", ARC_DEG)), "barrel_m": float(rig_entry.get("barrel_m", 3.0))}, weapon, p_faction)
	mount.grid_kind = kind
	mount.forward = forward
	mount.transform.basis = TurretMount.base_basis_toward(up, forward)
	mount.rig = TurretRig.build(mount, model)
	mount.rig.glow_color = GLOW_COLOR.get(kind, Color.WHITE)
	# The core aims and fires from the trunnion's height over the mount.
	mount.trunnion_m = Vector3(0.0, mount.rig.heads[0].y, 0.0) + mount.rig.trunnion
	mount.barrel_recharge_s = BARREL_RECHARGE_S
	mount.charge_s = charge_s
	mount.rig.pose(0.0, 0.0)
	mount.turn_to(0.0, deg_to_rad(mount.rig.park_elevation_deg))
	return mount


## A mount entry's rest as `[forward, elevation_deg]` on a base whose normal is `up`: its `rest` direction (where the barrels
## point at rest, such as the station's zenith for a gun leaning on a ramp) split into the azimuth's direction and the
## elevation above the base; without one, `forward` resting level.
static func rest_of(up: Vector3, rest: Vector3, forward: Vector3) -> Array:
	if rest.is_zero_approx():
		return [forward, 0.0]
	var u: Vector3 = up.normalized()
	var r: Vector3 = rest.normalized()
	return [r, rad_to_deg(asin(clampf(u.dot(r), 0.0, 1.0)))]


## The weapon a kind's turret fires.
static func weapon_of(kind: Kind) -> WeaponSpec:
	return load(WEAPON_DIR.path_join("%s.tres" % TURRETS[kind])) as WeaponSpec


## Repairs mount `mount_name` (or every mount for `all`); false for no such mount.
func repair(mount_name: String) -> bool:
	if mount_name == "all":
		for i: int in mounts.size():
			_repair_at(i)
		return true
	var i: int = health.index_of(mount_name)
	if i < 0:
		return false
	_repair_at(i)
	return true


## Adds `amount` to mount `i`'s health (a maintenance bot's work, M7-T35); a knocked-out mount comes back once above zero.
func repair_some(i: int, amount: float) -> void:
	if health != null and health.heal(i, amount):
		mounts[i].knocked_out = false
		mount_repaired.emit(mounts[i].mount_name)


## Takes `amount` off mount `i` alone (the console's staged damage, M7-T35).
func damage_mount(i: int, amount: float) -> void:
	if health != null and health.wear(i, amount):
		knock_out(i)


## Mount `i` was worn to nothing (`damage_mount`, or a hit the station's damage landed): it stops until repaired.
func knock_out(i: int) -> void:
	mounts[i].knocked_out = true
	mount_knocked_out.emit(mounts[i].mount_name)


func _repair_at(i: int) -> void:
	if health.repair(i):
		mounts[i].knocked_out = false
		mount_repaired.emit(mounts[i].mount_name)


## The knocked-out mounts' names.
func knocked_out() -> PackedStringArray:
	var out := PackedStringArray()
	for m: TurretMount in mounts:
		if m.knocked_out:
			out.append(m.mount_name)
	return out


## Each mount as a point an attacker can aim at (M7-T10): `name`, `kind`, `position` (World, now) and `alive`.
func sub_points() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m: TurretMount in mounts:
		out.append({"name": m.mount_name, "kind": m.grid_kind, "position": m.global_position, "alive": not m.knocked_out})
	return out


func _ready() -> void:
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## The mounts of one kind.
func of_kind(kind: Kind) -> Array[TurretMount]:
	var out: Array[TurretMount] = []
	for m: TurretMount in mounts:
		if m.grid_kind == kind:
			out.append(m)
	return out


## The mount named `mount_name` (`S1-Ts`, `S3-H`, ...), or null.
func mount(mount_name: String) -> TurretMount:
	for m: TurretMount in mounts:
		if m.mount_name == mount_name:
			return m
	return null


## The sides the grid is weapons free against now.
func free_sides() -> PackedStringArray:
	var out := PackedStringArray()
	var sim: SimCore = _sim()
	if sim == null:
		return out
	var pairs: PackedStringArray = sim.core.grid_free_sides()
	for i: int in range(0, pairs.size() - 1, 2):
		if StringName(pairs[i]) == faction:
			out.append(pairs[i + 1])
	return out


## Sets the grid weapons free against `side` (as a hostile shot would), or holds fire against it (every side when empty).
func set_free(side: StringName, on: bool) -> void:
	var sim: SimCore = _sim()
	if sim != null:
		sim.core.set_grid_free(faction, side, on)


## Whether the grid is on (M8-T34, Control's "defense grid on/off") and has power: off, no gun or interceptor fires and the
## mounts stow behind their doors; the weapons-free latch is kept for when it comes back on. On, it still stands down until the
## alert (`is_up`). The showcase's turrets are not the grid's: they answer to `grid showcase` alone (Q158).
func is_on() -> bool:
	return _wanted_on and powered


## Whether the grid is up now: on, with power, and the station's alert raised (Q172) or the tour's demonstration on (Q175); its
## mounts come out and may fire.
func is_up() -> bool:
	var sim: SimCore = _sim()
	return not sim.core.grid_is_off(faction) if sim != null else _wants_up()


func set_on(on: bool) -> void:
	_wanted_on = on
	_apply_on()


## Whether the station has power for the grid (M10-T65, Q72): a hulk's or a wreck's grid stays off whatever it is told, and
## comes back as it was told once the station is whole again.
func set_powered(on: bool) -> void:
	powered = on
	_apply_on()


## The station tour shows the grid on its gun stops (Q175): `on` brings the mounts out with no threat near, `false` hands the grid
## back to the alert (stowed again unless a hostile is near). Control's switch and power still rule.
func set_demo(on: bool) -> void:
	if demo == on:
		return
	demo = on
	_apply_on()


func _wants_up() -> bool:
	return is_on() and (alert == null or alert.alerted or demo)


# Each poll of the alert: the grid comes up or stands down when it is not as the alert, the switch and the power say (a core
# that came after the last change included).
func _on_alert_polled() -> void:
	var sim: SimCore = _sim()
	if sim == null or sim.core.grid_is_off(faction) == _wants_up():
		_apply_on()


func _apply_on() -> void:
	var on: bool = _wants_up()
	var sim: SimCore = _sim()
	if sim != null:
		sim.core.set_grid_off(faction, not on)
	for m: TurretMount in mounts:
		m.starts_deployed = on  # a mount bound again later starts as the grid is
		m.set_deployed(on)


## How far from the station's centre its guns reach, m: the furthest any mount's fire goes (M8-T08: what a raider carrier
## stays outside of). 0 with no mount.
func reach_m() -> float:
	var reach: float = 0.0
	for mount: TurretMount in mounts:
		if mount.weapon != null:
			reach = maxf(reach, mount.position.length() + mount.weapon.turret_range_m)
	return reach


## Covering fire (M8-T34): every gun that reaches takes hostiles within `radius_m` of `ship` first, nearest it first; null ends it.
func set_cover(ship: Node3D, radius_m: float) -> void:
	var sim: SimCore = _sim()
	if sim != null:
		sim.core.set_grid_cover(faction, ship.get_instance_id() if ship != null else 0, radius_m)


## The body the grid covers now (its instance id), or 0.
func cover_body() -> int:
	var sim: SimCore = _sim()
	return int(sim.core.grid_cover_body(faction)) if sim != null else 0


## `[light pulse shots, heavy cannon shots, projectiles shot down, of them missiles, shots the hull blocked, interceptor pulses
## fired, rapid-fire shots]`.
func readouts() -> PackedInt64Array:
	var sim: SimCore = _sim()
	return sim.core.grid_readouts() if sim != null else PackedInt64Array([0, 0, 0, 0, 0, 0, 0])


## How many mounts stand fully out of their bays now.
func deployed_count() -> int:
	var n: int = 0
	for m: TurretMount in mounts:
		n += 1 if float(m.rig_state().get("deploy", 0.0)) >= 1.0 else 0
	return n


## How many mounts the core holds for the grid now.
func bound_count() -> int:
	var n: int = 0
	for m: TurretMount in mounts:
		n += 1 if m.slot() >= 0 else 0
	return n


func _sim() -> SimCore:
	return SimCore.for_tree(get_tree()) if is_inside_tree() else null


## A shot from `m`: the flash at the muzzle of the barrel that fired, on the head that carries it.
func on_fired(_at: Vector3, m: TurretMount) -> void:
	var holder: Node3D = m.rig.barrel_holder(maxi(m.last_barrel, 0)) if m.rig != null else m.pitch
	if holder != null:
		var muzzle: Vector3 = m.rig.barrel_muzzle(maxi(m.last_barrel, 0)) if m.rig != null else Vector3(0.0, 0.0, -m.barrel_m)
		flash(holder, muzzle, FLASH_TINT.get(m.grid_kind, Color.WHITE), FLASH_SIZE.get(m.grid_kind, 1.0))


# A battery's pulse met a projectile (M7-T41): a small flash and a scatter of sparks, both in the projectile's own colour.
func _on_intercepted(point: Vector3, color: Color, _m: TurretMount) -> void:
	on_intercepted(point, color)


## The meeting of a pulse and a projectile of colour `color` at `point`, shown.
func on_intercepted(point: Vector3, color: Color) -> void:
	var world: Node3D = WorldFrame.of(self)
	if world == null:
		return
	var flash := ImpactFlash.create(color, 0, MEET_FLASH_SCALE)
	world.add_child(flash)
	flash.global_position = point
	flash.reset_physics_interpolation()
	if _fx == null or not is_instance_valid(_fx):
		_fx = world.get_node_or_null(^"Fx") as FxPool
	if _fx != null:
		_fx.tint(_fx.burst(FxSpecs.INTERCEPT, point, Vector3.UP, Vector3.ZERO), color)


## A muzzle flash at `local` in `holder`'s frame (a head's pitch holder), riding with it.
func flash(holder: Node3D, local: Vector3, tint: Color = Color.WHITE, size_scale: float = 1.0) -> void:
	if _pool == null or not is_instance_valid(_pool):
		_pool = MuzzleFlashPool.attach(WorldFrame.of(self))
	if _pool != null:
		_pool.trigger(holder, Transform3D(Basis.IDENTITY, local), tint, size_scale)


# --- console -----------------------------------------------------------------------------------------------------


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"mounts": {"get": func() -> String: return _mounts_text(),
				"doc": "The grid's mounts by kind (Q164: 10 twin turrets, 4 rapid guns, 1 heavy cannon, 2 interceptors) and how many the core holds"},
		&"on": {"get": func() -> bool: return is_on(),
				"doc": "Control has the grid on and it has power (M8-T34: Control's defense grid on/off)"},
		&"up": {"get": func() -> bool: return is_up(),
				"doc": "The grid is up: on, and the station's alert raised (Q172); stowed and silent until a hostile comes near"},
		&"demo": {"get": func() -> bool: return demo,
				"doc": "The station tour has the grid up for its gun stops (Q175), with no threat near"},
		&"cover": {"get": func() -> int: return cover_body(), "doc": "The body covering fire protects (M8-T34), 0 for none"},
		&"free": {"get": func() -> String: return ", ".join(free_sides()) if not free_sides().is_empty() else "holding",
				"doc": "The sides the grid is weapons free against (it never fires first; a hostile shot at the station frees it)"},
		&"targets": {"get": func() -> String: return targets_text(),
				"doc": "What the grid's guns aim at now, each target by name with the mounts on it"},
		&"knocked_out": {"get": func() -> String: return _knocked_out_text(),
				"doc": "The mounts knocked out (dark and silent until grid repair), and each damaged one's health"},
		&"shots": {"get": func() -> String: return _shots_text(),
				"doc": "Shots by the light, rapid-fire and heavy guns, interceptor pulses fired, projectiles shot down (missiles), "
						+ "shots the station's hull blocked"},
		&"showcase": {"get": func() -> String: return _showcase_text(),
				"doc": "The turrets shown on the deck aft of the bow tower, apart from the grid's mounts: each one's state "
						+ "(stowed, opening, out, closing) and shots, and the target they are given"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"The station's defense grid (M7-T07): info, free <side>, hold [side], repair <mount|all>, on, off, "
					+ "showcase [info|on [turret]|off [turret]|view [turret]|film [turret|off]|"
					+ "target <drone|pair|raider|missile|off> [small|rapid|interceptor|heavy|all|each]]",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info"), ConsoleArg.string_optional(&"side"),
			ConsoleArg.string_optional(&"what"), ConsoleArg.string_optional(&"which")]), _cmd_grid, self)


func _mounts_text() -> String:
	return "%d twin turrets, %d rapid guns, %d heavy cannons, %d interceptors; %d bound, %d out of their bays" % [
			of_kind(Kind.LIGHT).size(), of_kind(Kind.RAPID).size(), of_kind(Kind.HEAVY).size(), of_kind(Kind.INTERCEPTOR).size(),
			bound_count(), deployed_count()]


func _up_text() -> String:
	if not is_on():
		return "off" if powered else "off (no power)"
	return "%s (alert: %s%s)" % ["up" if is_up() else "standing by", alert.text() if alert != null else "none",
			"; the tour's demonstration" if demo else ""]


func _knocked_out_text() -> String:
	var parts := PackedStringArray()
	for i: int in health.count():
		if health.health[i] < health.max_health[i]:
			parts.append("%s %s" % [health.names[i], "KNOCKED OUT" if health.is_out(i) else "%.0f/%.0f" % [health.health[i],
					health.max_health[i]]])
	return "%d knocked out%s" % [health.out_count(), (": " + ", ".join(parts)) if not parts.is_empty() else ""]


## What the guns hold as their targets now: each one's name with the mounts on it (`Raider Omega (S3-H, S1-Ts)`), or none.
func targets_text() -> String:
	var on: Dictionary[int, PackedStringArray] = {}
	var sim: SimCore = _sim()
	for m: TurretMount in mounts:
		for slot: int in m.slots():
			var id: int = int(sim.core.turret_state(slot).get("target", 0)) if sim != null else 0
			if id == 0 or (on.has(id) and on[id].has(m.mount_name)):
				continue
			var names: PackedStringArray = on.get(id, PackedStringArray())
			names.append(m.mount_name)
			on[id] = names
	var parts := PackedStringArray()
	for id: int in on:
		var body := instance_from_id(id) as Node3D if is_instance_id_valid(id) else null
		var targetable: Targetable = Targetable.of(body) if body != null else null
		parts.append("%s (%s)" % [targetable.display_name if targetable != null else "unknown", ", ".join(on[id])])
	return ", ".join(parts) if not parts.is_empty() else "none"


func _shots_text() -> String:
	var r: PackedInt64Array = readouts()
	return "light %d, rapid fire %d, heavy %d, interceptor pulses %d, shot down %d (missiles %d), blocked by the hull %d" % [r[0],
			r[6] if r.size() > 6 else 0, r[1], r[5], r[2], r[3], r[4]]


func _showcase_text() -> String:
	return showcase.text() if showcase != null else "none on this station"


# `grid showcase [info|on [turret]|off [turret]|view [turret]|target <drone|pair|raider|missile|off> [turret|all|each]]`.
func _cmd_showcase(action: String, what: String, which: String) -> ConsoleResult:
	if showcase == null:
		return ConsoleResult.failure("grid showcase: this station has none (the reference Babylon 5 has, once its turrets are generated)")
	match action if not action.is_empty() else "info":
		"on", "off":
			var turret: String = what if not what.is_empty() else StationGridShowcase.WHICH_ALL
			if action == "off" and turret == StationGridShowcase.WHICH_ALL:
				showcase.clear_target()
			if showcase.deploy(action == "on", turret) == 0:
				return ConsoleResult.failure("grid showcase %s [%s|all]" % [action, "|".join(showcase.names())])
			return ConsoleResult.line("grid showcase: %s %s" % [turret, "coming out" if action == "on" else "stowing"])
		"view":
			var why: String = showcase.view(what)
			return ConsoleResult.failure("grid showcase view [%s]: %s" % ["|".join(showcase.names()), why]) if not why.is_empty() \
					else ConsoleResult.line("grid showcase: at the viewing spot%s" % ("" if what.is_empty() else " of %s" % what))
		"film":
			var why: String = showcase.film(what)
			if not why.is_empty():
				return ConsoleResult.failure("grid showcase film [%s|off]: %s" % ["|".join(showcase.names()), why])
			return ConsoleResult.line("grid showcase: %s" % ("the pilot's camera again" if what == "off" else "camera held on %s" % (
					"the row" if what.is_empty() else what)))
		"target":
			if what == "off":
				showcase.clear_target()
				return ConsoleResult.line("grid showcase: target gone; the station's own mounts are back")
			var why: String = showcase.aim_target(what, which if not which.is_empty() else StationGridShowcase.WHICH_ALL)
			if not why.is_empty():
				return ConsoleResult.failure("grid showcase target <drone|pair|raider|missile|off> [%s|all|each]: %s" % [
						"|".join(showcase.names()), why])
			return ConsoleResult.line("grid showcase: %s for %s; the station's own mounts stand down until 'grid showcase target off'" % [
					what, showcase.target_which])
		"info":
			return ConsoleResult.line("grid showcase: %s" % showcase.text())
	return ConsoleResult.failure("grid showcase [%s]" % "|".join(SHOWCASE_ACTIONS))


func _cmd_grid(args: Dictionary) -> ConsoleResult:
	var side: String = str(args[&"side"]) if args[&"side"] != null else ""
	if _sim() == null:
		return ConsoleResult.failure("grid: no native core in this world")
	match StringName(args[&"action"]):
		&"free":
			if side.is_empty() or not Factions.is_hostile(faction, StringName(side)):
				return ConsoleResult.failure("grid free <side>: a side hostile to %s" % faction)
			set_free(StringName(side), true)
			return ConsoleResult.line("grid weapons free against %s" % side)
		&"hold":
			set_free(StringName(side), false)
			return ConsoleResult.line("grid holding fire%s" % (" against %s" % side if not side.is_empty() else ""))
		&"repair":
			if side.is_empty() or not repair(side):
				return ConsoleResult.failure("grid repair <mount|all>; mounts: %s" % ", ".join(health.names))
			return ConsoleResult.line("grid repaired %s; %s" % [side, _knocked_out_text()])
		&"on", &"off":
			set_on(StringName(args[&"action"]) == &"on")
			return ConsoleResult.line("grid %s" % ("off" if not _wanted_on else "on" if is_up() else "on, standing by until the alert"))
		&"showcase":
			return _cmd_showcase(side, str(args[&"what"]) if args[&"what"] != null else "",
					str(args[&"which"]) if args[&"which"] != null else "")
	return ConsoleResult.line("grid: %s; %s; free against %s; targets: %s; %s; %s; showcase: %s" % [_mounts_text(), _up_text(),
			", ".join(free_sides()) if not free_sides().is_empty() else "nobody (holding)", targets_text(), _knocked_out_text(),
			_shots_text(), _showcase_text()])
