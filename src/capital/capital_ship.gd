class_name CapitalShip
extends CapitalBody
## A capital ship in the game (M10-T07, D12.4, AC7), built from its catalogue entry and its generated asset (T05's framework):
##
## - **Flight.** Its numbers are a capital-scale `ShipSpec` (mass, inertia, slow turn rates, thrust per engine, propulsion,
##   `can_open_jump_point`). Its engines are the flight step's nozzles (`CapitalPropulsion`) and `CapitalFlight` flies it through
##   the native flight step each tick from its helm's command (the core's native helm, M10-T16: a heading and the velocity
##   `cruise_velocity` mirrors). No damping; forces are re-applied every tick.
## - **Brain** (M10-T16, D12.10): its native `capital` brain (`CapitalBrains`) steers the helm and names its weapons' target,
##   until `set_course` gives it orders (Hold); `release_helm` hands the helm back.
## - **Collision.** The hull piece's sections are compound shapes on this body (Jolt's compound); each rotating piece is a
##   `CapitalRotor`, a kinematic body turned about its pivot. Every section's hit volumes, with the convex hulls they are fitted
##   to, go to the native core as the body's surface (`ScsSimCore.set_surface`), so the hit sweep, the rams and the turrets' line
##   of fire see the real shape; a hit or ram is named by its section (`section_hit`), by the volume the core's sweep entered.
## - **Damage by what is hit** (M10-T08, D12.5; M10-T65, Q72). Its `Damageable` routes every hit to `damage` (`CapitalDamage`):
##   a subsystem struck takes it in full and the hull half, any other hit is hull damage. An engine lost or the reactor's power
##   down a stage refits the drive (the live engines' nozzles at the power left); a magazine, fuel or reactor section at 0 blows
##   it up, a hulk or not; the bridge at 0, the reactor at a tenth (Q78) or the hull below a tenth makes it a hulk.
##   `mount_works`, `bay_works` and `damage.fire_rate()` are what its weapons and launches read (T12 to T17).
## - **Weapons** (M10-T12, M10-T14, D12.9): its beam mounts are rows of `CapitalBeams`, its turrets, fixed guns and launchers of
##   `CapitalGuns`, from its `_ready` until it leaves the tree; a lost mount or section, a disabled or destroyed ship stops them.
## - **Disguise** (M10-T02, Q55): a faction that broadcasts another's transponder (the renegades) does so from its capitals too,
##   until a hostile shot or hit gives the ship away.
## - **Disabled** (M10-T10, D12.7), it winds down in stages (`hulk_stages`): power first (weapons, bays, doors; its lights die,
##   `CapitalHulkLights`, its bay lamps with them), then control (the helm stops steering), then thrust (the mains' last setting winds down to cold), and
##   then it drifts on its last motion with no force, still a target whose sections can be hit and blow (a hulk row in the tier). `scuttle()` makes one silently.
## - **In play.** `Targetable` of kind capital, heard as far as its class broadcasts (`CapitalData.broadcast_range_m`); in the
##   low-attention tier it is a capital row (`CapitalBody`); it opens and holds its own jump point at its anchor when its type
##   can (`open_own_point`). Destroyed, the `DestructionDirector` draws its blast and it leaves play (`leave_play`).
##
## The build is `CapitalAssembly`, the core's surface `CapitalSurfaces`, the drive refit `CapitalPropulsion` (`drive`).
## Console: provider and command `capital` (`CapitalConsole`).

## A hit or a ram landed: the section it landed on ("" when none was found) and the hit.
signal section_hit(section: String, info: HitInfo)
## A section changed state (`CapitalSection.State`), a weapon mount was lost, power or control is gone (M10-T08).
signal section_changed(section: String, state: int)
signal mount_lost(mount: String)
signal ship_disabled
## Its drive is cold: from now it drifts with no force (M10-T10).
signal hulk_cold

const GROUP: StringName = &"capital_ships"
## Contact points Jolt keeps for the hull, which the ram tracker reads by body RID (as a ship's, `Ship.CONTACTS_REPORTED`).
const CONTACTS_REPORTED: int = 16
## Set on a hit a rotor passes on: the piece it landed on (none: the hull).
const PIECE_META: StringName = &"capital_piece"
## Set on every hit it takes: the section it landed on and where, in the body frame with the rotating pieces at rest.
const SECTION_META: StringName = &"capital_section"
const REST_POINT_META: StringName = &"capital_rest_point"

## The catalogue type it was built from and its capital class (`capital_class` there: what its broadcast and drive read).
var type_id: StringName = &""
var capital_class: StringName = &""
## Set by a mission: this ship dies as in a cutscene, with the full spray (`CapitalData.cutscene_death` for a whole class).
var cutscene_death: bool = false
var civilian: bool = false  # a liner: shown as a civilian, takes no orders, flies no wings (Q122)
## The sections as its collision knows them, the engines as nozzles and the spec the flight step flies (its helm is native).
var sections: CapitalSections = null
var layout: ThrusterLayout = null
var flight_spec: ShipSpec = null
## Its bodies that move on the hull: the rotating sections, then its turning guns (`gun_pairs`, the same nodes).
var rotors: Array[CapitalRotor] = []
var gun_pairs: Array[CapitalGunPair] = []
var hull_piece: RenderPiece = null
var _marks: Array[HullMarkNode] = []
## The bays' roll-up doors (M10-T22), by bay name; shut until a launch or a docking opens one.
var bay_doors: Dictionary = {}
## Its bays' halls as trigger volumes (a ship inside is lit as the hall is) and its open bays' lamps; null without (M10-T72).
var bay_zones: InteriorZones = null
var bay_lamps: CapitalBayLamps = null
## Its outside lights: their switch, and their dying when it is disabled.
var lights: CapitalLights = CapitalLights.make(self)
## The small lights at the tips of its masts and aerials; null for a hull without.
var tip_lights: CapitalTipLights = null
## Its hangar (M10-T17): the craft its bays launch and recover; null for a hull whose bays take none. Empty until stocked.
var hangar: CapitalHangar = null
## Its parts with two poses and what holds them closed; null for a hull without.
var poses: CapitalPoses = null
var fight: CapitalFight = null  # whether it is in one
## The emitters whose beams meet at one point before they go on as one, and those beams with their shield; null for a hull without.
var beam_focus: BeamFocus = null
var gather: CapitalGather = null
## Its docking collars (M10-T53): where small craft mate with it; null for a hull without `docking_ports`.
var dock: ShipDock = null
## What holds its bays' doors open for the craft of its cradles (`pads`); null for a hull without both.
var pad_doors: CarrierBayDoors = null
## 1 when this ship wears its style's second coloring (a fifth of the Vorlons are red), by its own name, else 0; its wreck takes it too.
var skin_variant: float = 0.0
## The section the last hit or ram landed on, and how many landed per section (a readout for T08 and the console).
var last_section: String = ""
var section_hits: Dictionary = {}
## The flight step's slot (set by `CapitalFlight`; -1 when not registered).
var flight_slot: int = -1
## Its damage by section (M10-T08): states, mounts, engines and bays that still work.
var damage: CapitalDamage = null
## How it winds down once disabled (M10-T10).
var hulk_stages: HulkStages = null

## Its sections as the native core's surface, and its drive as refitted (`CapitalSurfaces`, `CapitalPropulsion`).
var surfaces: CapitalSurfaces = CapitalSurfaces.new()
var drive: CapitalPropulsion = CapitalPropulsion.new()

## In shock (`CapitalRecovery`): it drifts and fires nothing, whoever flies it.
var in_shock: bool = false

## The player's seat when the player flies it: `CapitalFlight` flies the pilot's command in place of the helm's. Null under an AI.
var pilot: FlownCapital = null

static var _by_body: Dictionary[int, CapitalShip] = {}

var _dir: String = ""
var _manifest: Dictionary = {}
var _hardpoints: Dictionary = {}
var _half: Vector3 = Vector3.ZERO
var _hull_shapes: int = 0
var _world_signals: WorldFrame = null
var helm_orders: Array = []  ## its helm's orders from outside, [heading, velocity, close_in]; [] while its brain steers
var _door_holders: Dictionary = {}  # bay -> who holds its door open (a set of names)
var _tier_type: int = -1  # its thrusters as the tier flies them, for `_tier_type_core` and `_tier_type_spec`
var _tier_type_core: Object = null
var _tier_type_spec: ShipSpec = null


## The capital ship of catalogue type `type`, for `p_faction`, called `display_name`, holding `velocity` (World frame). Null
## when the type is unknown or its asset is not generated. Add it to the tree with `WorldFrame.spawn`. `spec_override` flies
## other numbers on the type's hull (tests: the same hull with another drive).
static func create(type: StringName, p_faction: StringName, display_name: String, velocity: Vector3,
		spec_override: ShipSpec = null) -> CapitalShip:
	var catalog: ShipCatalogData = ShipCatalog.data()
	var loaded: ShipSpec = load(catalog.spec_path(type)) as ShipSpec if catalog.has(type) and catalog.role(type) == &"capital" else null
	if loaded != null and spec_override != null:
		loaded = spec_override
	if loaded == null:
		push_warning("CapitalShip: %s is not a capital in the catalogue" % type)
		return null
	var cap := CapitalShip.new()
	cap.type_id = type
	cap.capital_class = StringName(ShipCatalog.entry_text(type, "capital_class"))
	cap.civilian = catalog.is_civilian_capital(type)
	cap.faction = p_faction
	cap.cruise_velocity = velocity
	cap.linear_velocity = velocity
	cap.name = display_name.replace(" ", "_")
	if not cap._build(loaded, display_name):
		cap.free()
		return null
	return cap


## The capital ship whose body is `body_id`, or null.
static func of_body(body_id: int) -> CapitalShip:
	var found: CapitalShip = _by_body.get(body_id)
	return found if found != null and is_instance_valid(found) else null


func _enter_tree() -> void:
	add_to_group(GROUP)
	_by_body[get_instance_id()] = self
	if damage != null and damage.is_disabled:
		SimCore.set_disabled(get_instance_id(), true)  # back in play still disabled
	CapitalShadows.dress(self)


func _ready() -> void:
	for rotor: CapitalRotor in rotors:
		rotor.snap()
	_world_signals = WorldFrame.of(self)
	if world == null:
		world = _world_signals
	if _world_signals != null and not _world_signals.rebased.is_connected(_on_rebased):
		_world_signals.rebased.connect(_on_rebased)
	enter_play()


func _exit_tree() -> void:
	_by_body.erase(get_instance_id())
	SimCore.set_disabled(get_instance_id(), false)
	_leave_tables()
	if _world_signals != null and is_instance_valid(_world_signals) and _world_signals.rebased.is_connected(_on_rebased):
		_world_signals.rebased.disconnect(_on_rebased)
	_world_signals = null


## Into play (its `_ready`, and a pooled carrier taken for a raid): its sections are the core's surface, and its helm, brain,
## flight and weapons are on the native rows. Twice is harmless.
func enter_play() -> void:
	if surfaces.core != null or not is_inside_tree():
		return
	_register_surfaces()
	if _world_signals != null:
		_join_brain()
		CapitalFlight.attach(_world_signals).join(self)
		CapitalBeams.attach(_world_signals).join(self)  # its beam emitters on the native rows (M10-T12)
		CapitalGuns.attach(_world_signals).join(self)  # its guns and launchers on the native rows (M10-T14)
		MineLayers.join_ship(self, _world_signals)  # its mine mounts, laid by the core (M10-T15)
		CapitalRecovery.attach(_world_signals).join(self)  # it heals, or goes into shock, if its kind does
	var destruction: DestructionDirector = DestructionDirector.current()
	if destruction != null:
		destruction.watch_capital(self)  # its death is drawn and takes it out of play (M10-T21)


## Out of play but kept (a pooled carrier between raids): hidden, off the native rows, its doors shut, until `enter_play`.
func stow() -> void:
	leave_play()
	_leave_tables()
	helm_orders = []
	_door_holders.clear()
	for door: Variant in bay_doors.values():
		(door as BayDoorNode).snap(false)
	if pad_doors != null:
		pad_doors.reset()
	fight.reset()
	if poses != null:
		poses.reset()


# Off the core's helm, brain, flight and weapon rows, its surface with them.
func _leave_tables() -> void:
	if _world_signals != null and is_instance_valid(_world_signals):
		var tables: Array[Node] = [CapitalRecovery.of(_world_signals), CapitalFlight.of(_world_signals), CapitalBrains.of(_world_signals),
				CapitalBeams.of(_world_signals), CapitalGuns.of(_world_signals), MineLayers.of(_world_signals)]
		for table: Node in tables:
			if table != null:
				table.call(&"leave", self)
	surfaces.clear(get_instance_id(), rotors)


func _process(_delta: float) -> void:
	var fraction: float = Engine.get_physics_interpolation_fraction()
	for rotor: CapitalRotor in rotors:
		rotor.draw_turn(fraction)
	if lights.hulk != null and hulk_stages.lights_fading():
		lights.fade(hulk_stages.lights_level())


func half_extents() -> Vector3:
	return _half


## The drawn hull's box about the ship's origin, m; its half extents all round when the asset does not say.
func outline() -> AABB:
	var drawn: AABB = ChaseCameraMath.outline(_manifest)
	return drawn if drawn.has_volume() else AABB(-_half, 2.0 * _half)


func drawn_mesh() -> Mesh:
	return hull_piece.whole_mesh() if hull_piece != null else null


## The painted marks it wears (name, letters, emblem, stickers), wherever they hang: a sliced hull's ride their sections.
func marks() -> Array[HullMarkNode]:
	return _marks


func set_faction(p_faction: StringName) -> void:
	super.set_faction(p_faction)
	for rotor: CapitalRotor in rotors:
		rotor.hull.faction = p_faction
	CapitalAssembly.show_marks_for_faction(_marks, faction)
	if targetable != null:
		targetable.disguise_as(Factions.table().transponder(p_faction))
	BellPaint.wear(self)


## Orders for the helm: the bow toward `heading` (World; zero holds the bow where it is) and `velocity` to hold (World
## frame), past any station or jump point in its way unless `close_in`. Its brain holds until `release_helm`. A disabled hull takes no orders.
func set_course(heading: Vector3, velocity: Vector3, close_in: bool = false) -> void:
	if is_hulk():
		return
	cruise_velocity = velocity
	helm_orders = [heading, velocity, close_in]
	if surfaces.core != null and is_instance_valid(surfaces.core):
		surfaces.core.capital_set_course(get_instance_id(), heading, velocity, close_in)


func course_heading() -> Vector3:
	return helm_orders[0] if not helm_orders.is_empty() else Vector3.ZERO


func carrier_class() -> StringName:
	return capital_class


## Its brain steers the helm again (after `set_course`'s orders).
func release_helm() -> void:
	helm_orders = []
	if surfaces.core != null and is_instance_valid(surfaces.core):
		surfaces.core.capital_release(get_instance_id())


## Its helm as the core holds it: `{heading, velocity, flipping, detour}` (detour: it flies round something; empty before it
## joined).
func helm_state() -> Dictionary:
	var raw: Array = surfaces.core.capital_helm_state(get_instance_id()) if surfaces.core != null and is_instance_valid(surfaces.core) else []
	if raw.size() < 3:
		return {}
	return {"heading": raw[0], "velocity": raw[1], "flipping": raw[2], "detour": raw.size() > 4 and bool(raw[4])}


## The tier type its thrusters fly as when it is a far row (M10-T16: its helm steers it there live), registered with `core` once
## per drive it has (a refit registers again); -1 without one.
func tier_type(core: Object) -> int:
	if core == null or flight_spec == null or layout == null:
		return -1
	if _tier_type < 0 or _tier_type_core != core or _tier_type_spec != flight_spec:
		var a: Array = FlightBatch.type_arrays(flight_spec, layout)
		_tier_type = int(core.tier_register_type(a[0], a[1], a[2], a[3], a[4], a[5], layout.center_of_mass))
		_tier_type_core = core
		_tier_type_spec = flight_spec
	return _tier_type


## Whether its helm is mid-flip (a reaction hull with no retros turned to burn against its motion).
func helm_flipping() -> bool:
	return bool(helm_state().get("flipping", false))


## The command a disabled hull flies this tick: its helm's `asked`, shaped by the stage it has reached (`HulkStages.shape`);
## none for a destroyed or cold hull, which drifts, and none for one that stands open, which only keeps still.
func hulk_command(asked: FlightCommand) -> FlightCommand:
	if damage.is_destroyed or hulk_stages.is_cold() or not damage.is_disabled and stands_open():
		return FlightCommand.new()
	return hulk_stages.shape(asked if hulk_stages.has_control() else null)


## The command it flew on the last tick (a readout for the console and tests).
func flight_command() -> FlightCommand:
	var flight: CapitalFlight = CapitalFlight.of(_world_signals) if _world_signals != null else null
	return flight.last_command(self) if flight != null else FlightCommand.new()


## Whether its helm's command needs `hulk_command` this tick (a disabled or destroyed hull, or one that stands open).
func needs_hulk_command() -> bool:
	return damage.is_disabled or damage.is_destroyed or hulk_stages.is_cold() or stands_open()


## Whether it can neither fly nor jump yet: its hull stands open (`CapitalPoses`) or craft it sent off are not clear (`DockCollars`).
func stands_open() -> bool:
	return poses != null and poses.stands_open() or dock != null and dock.collars.holds_ship()


## Whether the flight step flies its assist this tick: the helm's, gone with control.
func flight_assist() -> bool:
	return hulk_stages.assist_on()


## One tick of a disabled hull's wind-down (`CapitalFlight` calls it before the command); cold, the drive is refitted to none.
func advance_hulk(delta: float) -> void:
	if hulk_stages.advance(delta) and hulk_stages.is_cold():
		_refit_drive()
		hulk_cold.emit()


func is_hulk() -> bool:
	return damage != null and damage.is_disabled and not damage.is_destroyed and not damageable.hull.destroyed


func settle_as_hulk() -> void:
	if hulk_stages.is_cold():
		return
	hulk_stages.finish()
	_refit_drive()
	lights.fade(0.0)
	hulk_cold.emit()


## The crew scuttles the ship (M10-T10, D12.7): silent, no blast; it stops firing and winds down into a hulk. A ship that never
## becomes a hulk (`CapitalData.never_hulk`) explodes instead. For the AI and the missions; false when it is already disabled.
func scuttle() -> bool:
	if damage.is_disabled or damage.is_destroyed:
		return false
	return damage.scuttle()


## The force its engines applied on the last tick, World frame (the ram resolver takes it off a contact's velocity change).
func applied_force() -> Vector3:
	var flight: CapitalFlight = CapitalFlight.of(_world_signals) if _world_signals != null else null
	var row: int = flight.row_of(self) if flight != null else -1
	return flight.out_vectors[row * FlightBatch.OUT_VECTORS + FlightBatch.Out.FORCE] if row >= 0 else Vector3.ZERO


func unpark_from_tier(xform: Transform3D, velocity: Vector3, spin: Vector3) -> void:
	super.unpark_from_tier(xform, velocity, spin)
	# Its helm steered it in the tier too (M10-T16): the mirror takes the helm's course back, never the other way.
	cruise_velocity = helm_state().get("velocity", cruise_velocity)
	for rotor: CapitalRotor in rotors:
		rotor.snap()


## Out of play for good once destroyed: its sections leave the core too, so no bolt or ram meets the wreck before T11's break-up.
func leave_play() -> void:
	CarrierComplement.gone_with(self)
	super.leave_play()
	surfaces.clear(get_instance_id(), rotors)


## Opens its own jump point at its anchor from `pool` and holds it; null when it cannot (no drive, recharging, no anchor, none free).
func open_own_point(pool: JumpPointPool, direction: JumpVortex.Direction = JumpVortex.Direction.DEPARTURE) -> JumpVortex:
	if pool == null or jump_anchor.is_empty():
		return null
	var fwd: Vector3 = -global_basis.z
	var mouth: Vector3 = global_transform * (jump_anchor["position"] as Vector3)
	var xform := Transform3D(Basis.looking_at(-fwd, global_basis.y), mouth)  # its way out faces the ship
	return pool.open_with(xform, VortexFit.for_ship(widest_m(), length_m()), direction, JumpPointPool.BY_RULE, self)


## The break-up chunk `chunk_name`'s mesh (or its further `fragment`'s), drawn with its own piece's maps; null when missing.
func chunk_mesh(chunk_name: String, fragment: int = 0) -> Mesh:
	for chunk: Dictionary in _hardpoints.get("chunks", []):
		if str(chunk.get("name", "")) != chunk_name:
			continue
		var file: String = str(CapitalWreckPart.entries_of(chunk)[fragment].get("mesh", ""))
		var piece: Dictionary = (_manifest.get("pieces", {}) as Dictionary).get(str(chunk.get("piece", CapitalSections.HULL)), {})
		var piece_mesh: Dictionary = piece.get("mesh", {}) as Dictionary
		# The manifest is already read: `MeshAssets.chunk_mesh` would parse it again for every chunk (M10-T11: a break-up's).
		if not piece_mesh.is_empty() and piece_mesh != _manifest.get("mesh", {}):
			return MeshAssets.section_mesh(_dir, piece_mesh, file, true)
		return MeshAssets.chunk_mesh(_dir, file)
	return null


## How much its death's blasts throw: a cutscene's full spray when its class's data or a mission asks for it.
func death_look() -> ExplosionPool.Look:
	return ExplosionPool.Look.CUTSCENE if cutscene_death or CapitalData.cutscene_death(type_id) else ExplosionPool.Look.BATTLE


## Whether weapon mount `mount` can fire, and bay `bay` launch (M10-T08: alive, its section standing, the ship fighting).
## Its hardpoints as generated (`hardpoints.json`): weapons, bays, engines, ... Shared and read-only to the caller.
func hardpoints() -> Dictionary:
	return _hardpoints


func mount_works(mount: String) -> bool:
	return damage.mount_works(mount)


func bay_works(bay: String) -> bool:
	return damage.bay_works(bay)


## Takes hit `info` by what it struck (its `Damageable`'s and each rotor's `hit_router`, Q72): a subsystem in full and the hull
## half, else the section it landed on and the hull's total; a section that blows takes the rest of the hull. Returns the hull
## points removed.
func route_hit(info: HitInfo) -> float:
	if not info.has_meta(SECTION_META):
		surfaces.name_hit(info, self, rotors, sections)
	var removed: float = damage.hit(str(info.get_meta(SECTION_META)), info.get_meta(REST_POINT_META) as Vector3, info.damage)
	var hull: HullHealth = damageable.hull
	return hull.apply(hull.hp if damage.is_destroyed else removed)


## How many collision shapes the hull body has (the rotors' are their own).
func hull_shape_count() -> int:
	return _hull_shapes


## Whether the native core holds its sections as surfaces.
func surfaces_held() -> bool:
	return surfaces.core != null and is_instance_valid(surfaces.core) and int(surfaces.core.surface_volume_count(get_instance_id())) > 0


func _build(loaded: ShipSpec, display_name: String) -> bool:
	if not CapitalAssembly.build(self, loaded, display_name):
		return false
	damageable.hit_taken.connect(_on_hit)
	damageable.hits_landed.connect(_on_hits_landed)
	damage = CapitalDamage.build(sections, _hardpoints, spec.hull_max)
	damage.own_drive = CapitalPropulsion.is_own_drive(_hardpoints, spec)
	damage.section_changed.connect(section_changed.emit)
	damage.mount_lost.connect(mount_lost.emit)
	hulk_stages = HulkStages.from_rules(hash(display_name))
	damage.disabled.connect(_on_disabled)  # before the signal, so its listeners see the wind-down started
	damage.disabled.connect(ship_disabled.emit)
	damage.drive_changed.connect(_refit_drive)
	damageable.hit_router = route_hit
	damageable.restored.connect(_on_restored)
	CapitalWreckPart.load_meshes(self)
	return true


## Opens (true) or shuts a bay's door for `who`; false when the hull has no door for that bay or no power to move it (the
## hangar calls this around a launch or a docking, M10-T17). A door stays open while anyone holds it open: the hangar for a
## craft through the mouth, the cradles' craft launching or coming home (`CarrierBayDoors`).
func set_bay_door(bay: String, open: bool, instant: bool = false, who: StringName = &"hangar") -> bool:
	var door: BayDoorNode = bay_doors.get(bay) as BayDoorNode
	if door == null or not damage.has_power():
		return false
	var holders: Dictionary = _door_holders.get_or_add(bay, {})
	if open:
		holders[who] = true
	else:
		holders.erase(who)
	if instant:
		door.snap(not holders.is_empty())
	else:
		door.set_open(not holders.is_empty())
	return true


## Whether a bay's door is open or opening; false for a shut door or an unknown bay.
func bay_door_open(bay: String) -> bool:
	var door: BayDoorNode = bay_doors.get(bay) as BayDoorNode
	return door != null and door.is_open()


# Its helm and brain join the core's capital table: the helm holds what it was told (its velocity at least).
func _join_brain() -> void:
	CapitalBrains.attach(_world_signals).join(self)
	if surfaces.core == null or not is_instance_valid(surfaces.core):
		return
	surfaces.core.capital_set_helm_velocity(get_instance_id(), cruise_velocity)
	if not helm_orders.is_empty():
		surfaces.core.capital_set_course(get_instance_id(), helm_orders[0], helm_orders[1], helm_orders[2])


# The sections' hit volumes to the native core, as the body's surface and each rotor's (named by this hull).
func _register_surfaces() -> void:
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim == null or sim.core == null:
		return
	surfaces.register(sim.core, get_instance_id(), name, rotors, damageable, damage)
	surfaces.lay_doors(self)


# A hit or ram on the hull or a rotor (which says which) is named by the section it landed in.
func _on_hit(info: HitInfo) -> void:
	if not info.has_meta(SECTION_META):
		surfaces.name_hit(info, self, rotors, sections)
	last_section = str(info.get_meta(SECTION_META))
	section_hits[last_section] = int(section_hits.get(last_section, 0)) + 1
	section_hit.emit(last_section, info)


# A tick's beam hits (M10-T75): each counted on its section, as `_on_hit` counts a hit.
func _on_hits_landed(summary: HitSummary) -> void:
	for slot: int in summary.sections:
		last_section = damage.section_name(slot)
		section_hits[last_section] = int(section_hits.get(last_section, 0)) + 1


# An engine lost or the reactor's power changed: the flight step flies the live engines' nozzles, each at the thrust it had as
# built, scaled by the power left (every engine's nozzles at no thrust with none left), the helm keeping its course.
func _refit_drive() -> void:
	var refit: Dictionary = drive.refit(_hardpoints, damage, hulk_stages, spec)
	layout = refit["layout"]
	flight_spec = refit["flight_spec"]
	var brains: CapitalBrains = CapitalBrains.of(_world_signals) if _world_signals != null else null
	if brains != null and brains.ships().has(self):
		brains.join(self)  # the helm's numbers again, its course, memory and orders kept
	var flight: CapitalFlight = CapitalFlight.of(_world_signals) if _world_signals != null else null
	if flight != null and flight.ships().has(self):
		flight.join(self)
	if is_tier_parked() and not is_hulk() and surfaces.core != null and is_instance_valid(surfaces.core):
		surfaces.core.capital_tier_helm(get_instance_id(), tier_type(surfaces.core))  # far off, its row flies on what is left as well


# Disabled: the wind-down starts, its lights get their own materials to dim; a hull already in the tier is a hulk row at once.
func _on_disabled() -> void:
	SimCore.set_disabled(get_instance_id(), true)
	if pilot != null or CapitalData.never_hulk(faction, type_id):  # nobody is left to fly a drifting hulk
		_blow_instead.call_deferred()  # not inside the hit that disabled it
		return
	hulk_stages.start(lights.power())
	lights.start_dying()
	_refit_drive()
	if is_tier_parked():
		var tier: TierDirector = TierDirector.current()
		if tier != null:
			tier.mark_hulk(self, true)
		settle_as_hulk()


## Its lights at `level` of their strength while it is short of power (`MainGun`); a hulk's go out by themselves.
func dim_lights(level: float) -> void:
	if is_hulk():
		return
	if level >= 1.0:
		lights.come_back()
		return
	lights.start_dying()
	lights.fade(level)


# A ship that never becomes a hulk blows up the moment it is disabled, as any ship of its kind is destroyed.
func _blow_instead() -> void:
	if is_instance_valid(self) and damage != null and damage.is_disabled and not damage.is_destroyed:
		damageable.kill(HitInfo.CAUSE_NO_HULK)


# Whole again (the console's heal, a rebuild): every section and mount, the drive as built, its lights back on.
func _on_restored() -> void:
	var was_hulk: bool = is_hulk()
	damage.restore()
	SimCore.set_disabled(get_instance_id(), false)
	hulk_stages.reset()
	drive.drive_power = 1.0
	lights.come_back()
	_refit_drive()
	if was_hulk and is_tier_parked() and TierDirector.current() != null:
		TierDirector.current().mark_hulk(self, false)


# After a rebase moved the hull, the rotors are put beside it at once (they are not in the shifted group).
func _on_rebased(_offset: Vector3) -> void:
	for rotor: CapitalRotor in rotors:
		rotor.snap()
