class_name ShipSpec
extends Resource
## Tunable parameters of one ship type (architecture §5.1). Pure data: the flight model, the ship node and the
## tests all read the same resource, so expected values in tests are derived from it, never hard-coded.
##
## Mass and inertia are design values, not the generator's `mass_kg` / `inertia_estimate_kg_m2` from
## `hardpoints.json`: the estimate is point masses at part centroids (a lower bound, documented as informational
## in docs/assets-starfury.md), while the rates, RCS torque (= inertia × angular acceleration) and the trim numbers
## in §5.1 are all pinned to the inertia here. Geometry (nozzle positions, centre of mass) does come from the
## hardpoints, through `ThrusterLayout`.

## Where `tools/procgen` writes every asset (one folder per `asset_id`): the one definition `Ship`, `MeshAssets` and `DebrisPool` share.
const ASSET_ROOT: String = "res://assets/generated"

## Folder name under assets/generated/ that holds this ship's meshes, maps and hardpoints.json.
@export var asset_id: String = ""
## kg.
@export var mass: float = 48000.0
## Body-frame diagonal inertia, kg·m²: x pitch, y yaw, z roll.
@export var inertia: Vector3 = Vector3(6.0e5, 6.0e5, 5.0e5)
## N per pod main nozzle (exhaust +Z, thrust forward).
@export var pod_main_thrust: float = 3.6e5
## N per pod retro nozzle (exhaust -Z, thrust aft). The Starfury reverses as hard as it goes forward (M3-T15, Q20).
@export var pod_retro_thrust: float = 3.6e5
## N, body frame: x sway, y heave, z 0 (fore/aft is the pods' job). The Starfury's is half its forward thrust on both axes
## (M3-T15, Q20).
@export var rcs_force_max: Vector3 = Vector3(7.2e5, 7.2e5, 0.0)
## N·m, body frame: x pitch, y yaw, z roll.
@export var rcs_torque_max: Vector3 = Vector3(9.4e5, 9.4e5, 1.57e6)
## deg/s, pilot axes (pitch, yaw, roll): the assist's rate target at full deflection.
@export var rate_max: Vector3 = Vector3(60.0, 60.0, 90.0)
## s⁻¹, rate controller P gain.
@export var assist_gain_k: float = 6.0
## Assist on: one full one-sided trigger commands `pod_yaw_gain × rate_max.y` of yaw.
@export var pod_yaw_gain: float = 0.5
## Assist on: trigger (and bumper) side differences below this fly straight.
@export var pod_yaw_deadzone: float = 0.10
## s, first-order smoothing time constant of the pod-yaw command.
@export var pod_yaw_smoothing_s: float = 0.15
## s⁻¹, translational brake P gain.
@export var brake_gain_k: float = 2.0
## m/s, the reaction-mass flow: `mass_flow = Σ thrust / exhaust_velocity` (`FlightOutput.mass_flow_kg_s`).
@export var exhaust_velocity: float = 30000.0
## kg of reaction mass the tank holds (`FuelTank`). The default is 10 minutes of both pods' mains at full
## (4 × 0.36 MN / 30 km/s = 48 kg/s × 600 s). Only drawn down when `settings.fuel_unlimited` is off.
@export var fuel_capacity_kg: float = 28800.0
## m/s: the hard ceiling. Inertia grows with speed (`SpeedGovernor`), so thrust fades to zero as the ship nears it.
@export var speed_limit_mps: float = 9999.0
## m/s: flight assist's "maximum safe speed". With assist on, thrust that would push the ship faster than this is
## cancelled; with assist off the ship can go on up to `speed_limit_mps`.
@export var assist_speed_max_mps: float = 5000.0
## Hull points (`HullHealth`, M2-T03). 300 is about 30 hits from a Starfury pulse bolt.
@export var hull_max: float = 300.0
## m/s: ram damage (§16 D32, `RamMath`). A change of the ship's own velocity up to this in a collision is harmless...
@export var ram_safe_dv_mps: float = 5.0
## m/s: ... and one of this or more takes the whole hull, quadratic in between. A 30 m/s head-on between two Starfuries is
## about 15 m/s each, about 60 % of the hull at the Starfury's 18.
@export var ram_lethal_dv_mps: float = 18.0
## HDR colour of the engine plumes (`ThrusterVisuals`). The default is the Starfury's blue-white.
@export var engine_glow_color: Color = Color(0.7, 0.9, 1.8, 1.0)
## How white a big ship's plumes and nozzles are at their heart: 1 white, less keeps some of `engine_glow_color` there.
@export var engine_heart_white: float = 1.0
## An extra scale on the main plumes, on top of the size their nozzles give them (M10-T108).
@export var main_plume_scale: float = 1.0
## HDR color of the braking jets; with no alpha they burn in `engine_glow_color`. With a color of their own a soft halo stands about them
## (`JetHalos`). And extra scales on their width and their length.
@export var retro_glow_color: Color = Color(0.0, 0.0, 0.0, 0.0)
@export var retro_plume_width_scale: float = 1.0
@export var retro_plume_length_scale: float = 1.0
## Whether the main nozzles draw plumes, whatever the drive kind. A fighter's or civilian's without them keep their light. A
## capital's draw their nozzles' light too (`CapitalPlumes`), so a hull whose own texture paints it says false; that light follows the
## thrust when the hull has a `drive` surface (`DriveLight`).
@export var main_plumes: bool = true
## The share of its full light a capital's nozzle, or the light painted on any hull's `drive` surface, keeps when the ship coasts: 0 for a
## drive that burns, a little for a gravity drive.
@export_range(0.0, 1.0) var engine_idle_glow: float = 0.0
## The drive gives no light of any kind (the Shadows'): no plume, no attitude jet, no light on what is near a nozzle, coasting or at
## full thrust, near or far, or out of a gate. Such a hull sets `main_plumes` to false and paints no `drive` surface.
@export var dark_drive: bool = false
## Which main components the HUD's damage silhouette shows (`DamageZones.layout_from_name`): `x_fighter` or `delta`.
@export var damage_layout: StringName = &"x_fighter"
## The ship's guns; null falls back to a default `WeaponSpec` (the Starfury's M1 numbers).
@export var weapon: WeaponSpec = null
## The low-attention tier's per-hull term (M4-T22 fix round 1): what its rolled shots' chance is scaled by, so this hull's
## fighters land in the tier the hits they land up close (fitted per hull against full-fidelity fights; 1 = the model as is).
## The default is the Starfury's fitted term, as the other defaults are the Starfury's (§5.1); the raider sets its own.
## Refitted in M7-T16 with the raider's new hull (0.92 and 1.25 before; the fit in architecture §17.14).
@export var tier_hit_scale: float = 2.3
## The missiles under its wings (`MissileRack`), one at each of the hull's `missile_stations`; null for a hull that carries none.
@export var missile_weapon: WeaponSpec = null
## How much of this hull's bounding radius a far fighter's rolled shot counts as its target (the tier's model takes a share
## of the sphere as the hull's disc): under 1 for a wide, flat hull that presents less than its sphere. Fitted on held-out
## duels (the duel of `test_tier_outcomes` on other seeds), shots at this hull only; 1 = the model as is.
@export var tier_target_scale: float = 1.0
## How far apart a wing of this hull flies its slots, m (`Wing`, `Formation.spacing_m`): about 2.6 spans, so wingtips stay
## clear and the slots sit outside avoidance's reach (two bounding radii and its margin). The default is the Starfury's.
@export var formation_spacing_m: float = 40.0
## The defensive turrets' gun (M5-T21, D61), for a hull whose hardpoints list `turrets[]`; null takes the light turret
## (`assets/weapons/turret_light.tres`).
@export var turret_weapon: WeaponSpec = null


## Whether this ship can open a jump point of its own (M6-T23, `JumpCapability`). No designed hull can (the Starfury, the raiders,
## the civilian ships): they come and go through a jumpgate or a point a capable ship holds open.
@export var can_open_jump_point: bool = false
## How far from its point's mouth a capable ship holds the point open, m; 0 takes twice its length.
@export var jump_hold_range_m: float = 0.0


## How a capital hull moves (M10-T07, Q51): `reaction` (EA, Drazi and other reaction drives: mains, and retros where the hull
## has room, else it flips and burns) or `gravitic` (Minbari, Vorlon, Shadow, ISA: thrust along any axis, no flip). A fighter
## or civilian ship flies the same either way, by its own thrust numbers. Whether its engines show is `main_plumes`.
@export var propulsion: StringName = &"reaction"
## A gravitic hull's thrust along any axis other than forward, as a fraction of its forward thrust (Q51); unused for reaction.
@export_range(0.0, 1.0) var gravitic_fraction: float = 0.0
## Sideways and up, when that is another fraction than the one it brakes with; under 0 it is `gravitic_fraction` there too.
@export_range(-1.0, 1.0) var gravitic_side_fraction: float = -1.0


## Whether the asset has a first-person `cockpit_interior.obj` (the Starfury does; AI ships such as the raider do not,
## so the ship does not look for it or warn about it).
@export var has_cockpit_interior: bool = true
## Whether the chase camera's own place backs off until the stern fills no more of the view than a capital's
## (`CameraPlaces.STERN_FILLS_DEG`), before `scripts/chase_views.py` evens the ships out: for a small ship so wide that it hides what
## is ahead.
@export var chase_by_outline: bool = false
## The color of the lamp that lights the cabin in the first-person view (`settings.cockpit_light_energy` scales it).
@export var cabin_lamp_color: Color = NavLights.CABIN_LAMP_COLOR


## This type with a load aboard, one copy per load, so every ship that carries the same shares it (and the tier's one type).
var _loaded: Dictionary[Array, ShipSpec] = {}


## This type as a ship flies it with `total_kg` and `total_inertia` in all, its load counted: itself with nothing aboard, else a
## copy that differs in those two alone. The thrust stays, so a load costs acceleration.
func loaded(total_kg: float, total_inertia: Vector3) -> ShipSpec:
	if total_kg == mass and total_inertia == inertia:
		return self
	var key: Array = [total_kg, total_inertia]
	if not _loaded.has(key):
		var copy: ShipSpec = duplicate()
		copy.mass = total_kg
		copy.inertia = total_inertia
		_loaded[key] = copy
	return _loaded[key]


## Where this ship's generated hardpoints live.
func hardpoints_path() -> String:
	return "%s/%s/hardpoints.json" % [ASSET_ROOT, asset_id]


## Its asset's manifest, empty before it is generated.
func manifest() -> Dictionary:
	return MeshAssets.read_manifest(asset_id)


## `rate_max` in rad/s.
func rate_max_rad() -> Vector3:
	return Vector3(deg_to_rad(rate_max.x), deg_to_rad(rate_max.y), deg_to_rad(rate_max.z))
