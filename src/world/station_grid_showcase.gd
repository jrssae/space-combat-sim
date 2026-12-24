class_name StationGridShowcase
extends Node
## The defense grid's showcase on the reference Babylon 5: one of each new turret side by side on the deck aft of the bow tower,
## above the cargo bay, to look at and to try (`data/station/grid_showcase.json`). They are grid mounts in the core like the
## grid's own, but outside that list: they have no health, no lights and no part in a mission, and they start stowed behind their doors.
## They answer to the showcase alone: the grid's own switch (`StationGrid.set_on`, Control's orders) neither stows them nor
## calls them out, and they join no fight. Each may shoot only at the target the showcase gives it (`TurretMount.take_only`),
## whatever the grid's latch says, and at nothing while there is none.
##
## - `deploy` calls them out or back in (the core moves them, `TurretRig` shows it).
## - `aim_target` gives them something to shoot at: a drone drifting past, two drones side by side on different lines (`pair`: the
##   small turret's two guns take one each, as a split twin does), a raider that attacks, or missiles for the interceptor.
##   The interceptor shoots at nothing but incoming fire, so every pass it is called out for brings a salvo of missiles
##   whatever the target: alone on its turn of `each` or under its name, alongside the ship for `all`. While a target is out
##   the station's own mounts stand down, so only the showcase fires; `clear_target` puts them back.
## - `view` puts the player where the row is easy to watch; `film` holds a camera there for captures.
##
## Console: `grid showcase ...` (`StationGrid`).

const DATA_PATH: String = "res://data/station/grid_showcase.json"
const WEAPON_DIR: String = "res://assets/weapons"
## The console's names for the turrets, by the hardpoints' kind names.
const SHORT_NAMES: Dictionary[String, String] = {"light_pulse": "small", "rapid_fire": "rapid", "interceptor": "interceptor",
		"heavy_cannon": "heavy"}
const TARGETS: Array[String] = ["drone", "pair", "raider", "missile", "off"]
## `each` takes the turrets in turn, one a pass.
const WHICH_ALL: String = "all"
const WHICH_EACH: String = "each"
## A pause between a target's passes, s, and how long a raider gets before the next one comes.
const PASS_GAP_S: float = 2.5
## The held camera (`film`): its actor's name, how far in from the viewing spot it sits, and its field of view.
const FILM_ACTOR: String = "deck"
const FILM_IN: float = 0.25
const FILM_FOV_DEG: float = 50.0
const RAIDER_PASS_S: float = 45.0
## How long past the last missile's flight time a salvo lasts, s.
const SALVO_TAIL_S: float = 1.0
## The practice salvo's missiles.
const MISSILE_MPS: float = 350.0
const MISSILE_LIFETIME_S: float = 20.0
const PROJECTILE_SCENE: PackedScene = preload("res://src/weapons/projectile.tscn")
var grid: StationGrid = null
var mounts: Array[TurretMount] = []
## Each mount's console name (`small`, `rapid`, `interceptor`, `heavy`), in `mounts`' order.
var short_names: Array[String] = []
var data: Dictionary = {}
## The target out now ("" for none) and the guns it is for (`all`, `each` or a turret's console name).
var target_kind: String = ""
var target_which: String = WHICH_ALL
## The turrets the pass under way is for: `all` or one's console name.
var turn: String = WHICH_ALL
## Passes begun and missiles launched since the target was given (readouts).
var passes: int = 0
var missiles_launched: int = 0
## Whether the held camera is on (`film`).
var filming: bool = false

var _wanted_out: Array[bool] = []
var _target: Combatant = null
# The second drone of a `pair`, which a split twin's second gun takes; null for any other target.
var _second: Combatant = null
var _wait_s: float = 0.0
var _pass_s: float = 0.0
var _missile_s: float = 0.0
var _missiles_left: int = 0
## Whether the pass under way is a salvo of missiles.
var _salvo: bool = false
var _solo: bool = false
var _missile_weapon: WeaponSpec = null


## The showcase for `p_grid`'s station when the data names its asset and the turret models are generated; null otherwise.
static func make(p_grid: StationGrid) -> StationGridShowcase:
	var read: Dictionary = _read()
	if read.is_empty() or String(read.get("station", "")) != p_grid.station.asset_id:
		return null
	var showcase := StationGridShowcase.new()
	showcase.name = "Showcase"
	showcase.grid = p_grid
	showcase.data = read
	showcase._build()
	if showcase.mounts.is_empty():
		showcase.free()
		return null
	return showcase


func _ready() -> void:
	set_physics_process(false)


func _exit_tree() -> void:
	_target = null


## Calls the turrets out (`out`) or back behind their doors: every one, or the one called `which`. Returns how many answered.
func deploy(out: bool, which: String = WHICH_ALL) -> int:
	var count: int = 0
	for i: int in mounts.size():
		if which != WHICH_ALL and short_names[i] != which:
			continue
		_wanted_out[i] = out
		mounts[i].starts_deployed = out  # a mount bound again later starts as it was left
		mounts[i].set_deployed(out)
		count += 1
	return count


## How many turrets are called out.
func out_count() -> int:
	return _wanted_out.count(true)


## The mount called `which` (`small`, `rapid`, `interceptor`, `heavy`, or its own name such as `SC1`), or null.
func mount(which: String) -> TurretMount:
	for i: int in mounts.size():
		if short_names[i] == which or mounts[i].mount_name == which:
			return mounts[i]
	return null


## The turrets' console names.
func names() -> PackedStringArray:
	return PackedStringArray(short_names)


## Puts the player at the viewing spot, at rest against the station, looking at the row; with a turret's name, close in front
## of that turret instead. Returns "" or why not.
func view(which: String = "") -> String:
	var station: Station = grid.station
	var services: GameServices = station.services
	if services == null or services.ship == null or not services.player_alive:
		return "no player ship to place"
	var spot: Array[Vector3] = _view_spot(which)
	if spot.is_empty():
		return "the turrets are %s" % ", ".join(short_names)
	services.world.return_home()  # the frame back on the station's rail first, as the tour points do
	var at: Vector3 = station.frame_piece.global_transform * spot[0]
	var look: Vector3 = station.frame_piece.global_transform * spot[1]
	services.ship.reset_to(Transform3D(Basis.looking_at((look - at).normalized(), station.global_basis.y), at))
	services.ship.linear_velocity = services.world.rest_velocity()
	services.ship.angular_velocity = Vector3.ZERO
	return ""


## Holds a cinematic camera on the row, or close on one turret, for captures: the player goes to that viewing spot as with
## `view` (ships far from the player are flown at low attention, where no gun takes them), and the camera sits a quarter of
## the way in from it, so the player's ship is behind it. `off` gives the pilot's camera back. Returns "" or why not.
func film(which: String = "") -> String:
	var services: GameServices = grid.station.services
	if services == null or services.camera_rig == null:
		return "no camera in this world"
	if which == "off":
		if filming:
			services.camera_rig.stop_shot()
		filming = false
		return ""
	var spot: Array[Vector3] = _view_spot(which)
	if spot.is_empty():
		return "the turrets are %s (or off)" % ", ".join(short_names)
	var at: Vector3 = spot[0].lerp(spot[1], FILM_IN)
	var frame: Dictionary = {"position": {"actor": FILM_ACTOR, "offset": [at.x, at.y, at.z]},
			"look_at": {"actor": FILM_ACTOR, "offset": [spot[1].x, spot[1].y, spot[1].z]}, "fov": FILM_FOV_DEG}
	var made: Dictionary = CinematicShot.from_dict(&"grid_showcase", {"keys": [frame.merged({"t": 0.0}),
			frame.merged({"t": 3600.0})]})
	if not bool(made["ok"]):
		return String(made["error"])
	if not view(which).is_empty():
		services.world.return_home()  # no player to park: the frame on the station's rail all the same
	services.camera_rig.play_shot(made["shot"], _film_pose, Callable())
	if services.letterbox != null:
		services.letterbox.shown = false  # for captures
	filming = true
	return ""


## Gives the showcase a target: `drone` (a raider hull drifting slowly past that no hit harms, pass after pass), `pair` (two such
## drones on lines `pair_offset` apart: a twin's first gun takes the first, its second gun the other, the rest the first), `raider`
## (one that attacks the station) or `missile` (missiles at the deck by the interceptor), for every turret (`all`), each gun
## in turn (`each`) or one turret by name. The turrets it is for are called out, the rest stowed. Returns "" or why not.
func aim_target(kind: String, which: String = WHICH_ALL) -> String:
	if not TARGETS.has(kind) or kind == "off":
		return "a target is drone, pair, raider or missile"
	if which != WHICH_ALL and which != WHICH_EACH and not short_names.has(which):
		return "the turrets are %s (or all, each)" % ", ".join(short_names)
	var services: GameServices = grid.station.services
	if services == null or services.ships == null or services.world == null:
		return "no ships in this world"
	clear_target()
	target_kind = kind
	target_which = which
	passes = 0
	missiles_launched = 0
	_wait_s = 0.0
	_missiles_left = 0
	_salvo = false
	stand_down(true)
	_call_out_for_pass()
	set_physics_process(true)
	return ""


## Ends the target: the ship back to its pool, the turrets with nothing to shoot at, the station's own mounts back in play.
func clear_target() -> void:
	set_physics_process(false)
	_salvo = false
	_tell(true, TurretMount.ONLY_NOTHING)
	_release_target()
	if target_kind.is_empty():
		return
	target_kind = ""
	stand_down(false)


## What the console's `grid info` says of the showcase.
func text() -> String:
	var parts := PackedStringArray()
	for i: int in mounts.size():
		var state: Dictionary = mounts[i].rig_state()
		var share: float = float(state.get("deploy", 1.0 if _wanted_out[i] else 0.0))
		var word: String = "out" if share >= 1.0 else "stowed" if share <= 0.0 else ("opening" if _wanted_out[i] else "closing")
		parts.append("%s %s (%s, %d shots)" % [mounts[i].mount_name, short_names[i], word, mounts[i].shots])
	var target: String = "no target" if target_kind.is_empty() else "target %s for %s, pass %d%s" % [target_kind, target_which,
			passes, (", %d missiles" % missiles_launched) if missiles_launched > 0 or target_kind == "missile" else ""]
	return "%s; %s" % [", ".join(parts), target]


func _physics_process(delta: float) -> void:
	if target_kind.is_empty():
		return
	# A pass is its ship, its salvo or both; the next begins a pause after the last of them ends.
	if _salvo and _salvo_done(delta):
		_salvo = false
		_tell(true, TurretMount.ONLY_NOTHING)
		_wait_s = PASS_GAP_S
	if _target != null and _target_done(delta):
		_release_target()
		_wait_s = PASS_GAP_S
	if _salvo or _target != null:
		return
	_wait_s -= delta
	if _wait_s <= 0.0:
		_begin_pass()


# The row's viewing spot and the point it looks at, or one turret's close view (`which`), in the frame piece's own
# coordinates. Empty for a name that is no turret.
func _view_spot(which: String) -> Array[Vector3]:
	if which.is_empty() or which == WHICH_ALL:
		var spot: Dictionary = data.get("view", {})
		return [_vec3(spot.get("position")), _vec3(spot.get("look_at"))]
	var m: TurretMount = mount(which)
	if m == null:
		return []
	# In front of the turret, off to one side and above it, as its own frame lays those out.
	return [m.transform * _vec3(data.get("close_view", [30.0, 16.0, -60.0])),
			m.transform * _vec3(data.get("close_look_at", [0.0, 6.0, 0.0]))]


# The held camera's one actor: the station's fixed frame, which the views are laid out in.
func _film_pose(actor: String) -> Variant:
	return grid.station.frame_piece.global_transform if actor == FILM_ACTOR else null


# --- the build -------------------------------------------------------------------------------------------------------


static func _read() -> Dictionary:
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	return parsed if parsed is Dictionary else {}


func _build() -> void:
	var station: Station = grid.station
	var up: Vector3 = _vec3(data.get("up", [0.0, 1.0, 0.0]))
	var forward: Vector3 = _vec3(data.get("forward", [0.0, 0.0, 1.0]))
	var charges: Dictionary = data.get("charge_s", {})
	for entry: Dictionary in data.get("mounts", []):
		var kind_name: String = String(entry.get("kind", ""))
		var kind: StationGrid.Kind = StationGrid.KIND_OF.get(kind_name, StationGrid.Kind.LIGHT)
		var model: String = String(entry.get("model", ""))
		var weapon := load(WEAPON_DIR.path_join("%s.tres" % String(entry.get("weapon", "")))) as WeaponSpec
		var mount: TurretMount = StationGrid.rigged_mount(String(entry["name"]), kind, model, weapon, _vec3(entry.get("position")),
				up, forward, grid.faction, float(charges.get(kind_name, 0.0)))
		if mount == null:
			push_warning("StationGridShowcase: %s is not generated (run scripts/gen_assets.sh, then import); left out" % model)
			continue
		mount.host = station
		mount.starts_deployed = false
		mount.aside = true
		mount.only_id = TurretMount.ONLY_NOTHING  # until the showcase gives it a target
		mount.shot_fired.connect(grid.on_fired.bind(mount))
		mount.intercepted.connect(grid.on_intercepted)
		station.frame_piece.add_child(mount)
		mounts.append(mount)
		short_names.append(SHORT_NAMES.get(kind_name, kind_name))
		_wanted_out.append(false)


# --- the targets -----------------------------------------------------------------------------------------------------


## Takes the station's own mounts out of play (`on`), as while the showcase has a target, or puts them back.
func stand_down(on: bool) -> void:
	if _solo == on:
		return
	_solo = on
	for m: TurretMount in grid.mounts:
		var sim: SimCore = m.bound_sim()
		if sim != null:
			for s: int in m.slots():
				sim.core.set_turret_live(s, not on and m.can_process())


## Whether `body` is one of the showcase's own targets (the station's alert never counts them).
func owns(body: Node) -> bool:
	for ship: Combatant in [_target, _second]:
		if ship != null and ship.ship == body:
			return true
	return false


# Tells the guns (or, with `batteries`, the interceptors) the one thing they may shoot at; a split twin's second gun takes
# `second_id` when there is one.
func _tell(batteries: bool, id: int, second_id: int = 0) -> void:
	for m: TurretMount in mounts:
		if (m.grid_kind == StationGrid.Kind.INTERCEPTOR) == batteries:
			m.take_only(id, second_id)


# The turrets the coming pass is for come out, the others go in.
func _call_out_for_pass() -> void:
	turn = short_names[passes % short_names.size()] if target_which == WHICH_EACH else target_which
	var battery: TurretMount = _battery()
	if target_kind == "missile" and battery != null:
		turn = short_names[mounts.find(battery)]
	for i: int in mounts.size():
		var out: bool = turn == WHICH_ALL or short_names[i] == turn
		_wanted_out[i] = out
		mounts[i].starts_deployed = out
		mounts[i].set_deployed(out)


# The showcase's interceptor, or null.
func _battery() -> TurretMount:
	for m: TurretMount in mounts:
		if m.grid_kind == StationGrid.Kind.INTERCEPTOR:
			return m
	return null


func _begin_pass() -> void:
	var station: Station = grid.station
	var services: GameServices = station.services
	var spec: Dictionary = data.get("target", {})
	var body: String = String(data.get("body", StationHardpoints.FRAME))
	_call_out_for_pass()
	passes += 1
	_pass_s = 0.0
	var battery: TurretMount = _battery()
	if battery != null and _wanted_out[mounts.find(battery)]:
		_begin_salvo(battery)
		if turn != WHICH_ALL:
			return
	var from: Vector3
	var velocity: Vector3
	var behaviour: Dictionary
	if target_kind == "raider":
		from = station.to_world(_vec3(spec.get("raider_from")), body)
		velocity = (station.to_world(_vec3(data["view"]["look_at"]), body) - from).normalized() * float(spec.get("speed_mps", 60.0))
		behaviour = StationRaids.RAIDER_AI.duplicate()
		behaviour["objective"] = Station.DISPLAY_NAME
	else:
		from = station.to_world(_vec3(spec.get("pass_from")), body)
		var to: Vector3 = station.to_world(_vec3(spec.get("pass_to")), body)
		velocity = (to - from).normalized() * float(spec.get("speed_mps", 60.0))
		behaviour = {"type": "idle"}
	var ship_name: String = services.ships.next_name("DRONE" if target_kind != "raider" else ShipPool.NAME_PREFIX)
	var at: UniversePos = services.world.to_universe(from)
	var made: Dictionary = BrainFactory.from_behaviour(behaviour, at, hash([ship_name, passes]))
	if not bool(made["ok"]):
		push_warning("StationGridShowcase: %s" % String(made["error"]))
		_wait_s = PASS_GAP_S
		return
	services.ensure_free(ShipPool.DEFAULT_TYPE, 2 if target_kind == "pair" else 1)
	_target = services.ships.acquire(ship_name, at, Basis.looking_at(velocity.normalized(), station.global_basis.y),
			velocity + services.world.rest_velocity(), made["brain"] as PilotBrain, ShipPool.DEFAULT_TYPE)
	if _target == null:
		_wait_s = PASS_GAP_S
		return
	if target_kind != "raider":
		_target.damageable.invulnerable = true  # a practice drone: the hits land and it flies on
	var second_id: int = 0
	if target_kind == "pair":
		var offset: Vector3 = station.global_basis * _vec3(spec.get("pair_offset", [0.0, -200.0, 500.0]))
		_second = services.ships.acquire(services.ships.next_name("DRONE"), services.world.to_universe(from + offset),
				Basis.looking_at(velocity.normalized(), station.global_basis.y), velocity + services.world.rest_velocity(),
				BrainFactory.from_behaviour({"type": "idle"}, at, hash([ship_name, passes, 2]))["brain"] as PilotBrain,
				ShipPool.DEFAULT_TYPE)
		if _second != null:
			_second.damageable.invulnerable = true
			second_id = _second.ship.get_instance_id()
	_tell(false, _target.ship.get_instance_id(), second_id)


# Whether the target's pass is over: it was destroyed, a drone reached the end of its line, or a raider had its time.
func _target_done(delta: float) -> bool:
	_pass_s += delta
	var services: GameServices = grid.station.services
	if _target.ship == null or not is_instance_valid(_target.ship) or not services.ships.alive().has(_target):
		_target = null  # destroyed: the pool has it back already, and may send it out again as someone else
		return true
	if target_kind == "raider":
		return _pass_s >= RAIDER_PASS_S
	var spec: Dictionary = data.get("target", {})
	var body: String = String(data.get("body", StationHardpoints.FRAME))
	var from: Vector3 = grid.station.to_world(_vec3(spec.get("pass_from")), body)
	var to: Vector3 = grid.station.to_world(_vec3(spec.get("pass_to")), body)
	return (_target.ship.global_position - from).dot((to - from).normalized()) >= from.distance_to(to)


func _release_target() -> void:
	var services: GameServices = grid.station.services if grid != null and grid.station != null else null
	for ship: Combatant in [_target, _second]:
		if ship != null and services != null and services.ships != null and services.ships.alive().has(ship):
			ship.damageable.invulnerable = false
			services.ships.release(ship)
	_target = null
	_second = null
	_tell(false, TurretMount.ONLY_NOTHING)


# The interceptor's part of a pass: missiles at the deck beside it, once it is out.
func _begin_salvo(battery: TurretMount) -> void:
	_salvo = true
	_missiles_left = int((data.get("target", {}) as Dictionary).get("missiles", 8))
	_tell(true, get_instance_id())
	var out: bool = float(battery.rig_state().get("deploy", 0.0)) >= 1.0
	_missile_s = 0.0 if out or battery.rig == null else battery.rig.deploy_s


# Whether the salvo is over: one missile every interval from each launch point in turn, then the time the last one needs to
# reach the deck.
func _salvo_done(delta: float) -> bool:
	_missile_s -= delta
	if _missile_s > 0.0:
		return false
	if _missiles_left <= 0:
		return true
	var spec: Dictionary = data.get("target", {})
	_missiles_left -= 1
	_missile_s = float(spec.get("missile_interval_s", 1.5))
	var station: Station = grid.station
	var services: GameServices = station.services
	var body: String = String(data.get("body", StationHardpoints.FRAME))
	var starts: Array = spec.get("missile_from", [])
	if starts.is_empty() or services.projectiles == null:
		return false
	var from: Vector3 = station.to_world(_vec3(starts[missiles_launched % starts.size()]), body)
	var at: Vector3 = station.to_world(_vec3(spec.get("missile_at")), body)
	if _missiles_left <= 0:
		_missile_s = from.distance_to(at) / MISSILE_MPS + SALVO_TAIL_S
	if _missile_weapon == null:
		_missile_weapon = _practice_round()
	var missile := PROJECTILE_SCENE.instantiate() as Projectile
	services.projectiles.add_child(missile)
	missile.configure(_missile_weapon)
	missile.set_kind(Projectile.KIND_MISSILE)
	missile.faction = Factions.RAIDERS
	missile.shooter_id = get_instance_id()  # how the interceptor knows the showcase's own missiles
	missile.launch(from, (at - from).normalized() * MISSILE_MPS + services.world.rest_velocity(), SimClock.now())
	missiles_launched += 1
	return false


# The salvo's missile: one that gets through does the station no harm.
static func _practice_round() -> WeaponSpec:
	var made := WeaponSpec.new()
	made.muzzle_speed_mps = MISSILE_MPS
	made.lifetime_s = MISSILE_LIFETIME_S
	made.damage = 0.0
	made.hit_radius_m = Projectile.hit_radius_for(Projectile.KIND_MISSILE)
	made.bolt_length_m = 4.0
	made.bolt_radius_m = 0.3
	made.bolt_color = Color(3.0, 1.2, 0.4, 1.0)
	return made


static func _vec3(v: Variant) -> Vector3:
	var a: Array = v if v is Array else []
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a.size() >= 3 else Vector3.ZERO
