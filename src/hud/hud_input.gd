class_name HudInput
extends RefCounted
## Everything `HudLayout.compute` needs for one frame (architecture §15.9): the camera, the player's state, the selected
## target and the contacts. Plain data, filled by `Main` each rendered frame from the live nodes (never cached), so the layout
## stays pure and testable.

## The active camera: global transform, `Camera3D.get_camera_projection()` and the viewport size in pixels.
var camera_transform: Transform3D = Transform3D.IDENTITY
var projection: Projection = Projection.IDENTITY
var viewport_size: Vector2 = Vector2(1920.0, 1080.0)
var cockpit: bool = false
## Sim time, s: what blinks and fades on the HUD goes by it.
var now_s: float = 0.0
## The targeting grid is shown in the chase view too (`settings.hud_targeting_grid`).
var show_grid: bool = false
## The console's screens by id, each one's size in pixels (M3-T29). Empty when the ship has none: the cockpit view then keeps the whole HUD
## on the window.
var screen_sizes: Dictionary = {}
## The point of the target's hull nearest to a World point, asked for only while the target's middle is out of the picture (unset: unknown).
var target_hull_near: Callable = Callable()
## The pilot has the screen with the target's name and range in view: false once the head is turned away from it.
var target_screen_seen: bool = true
## The boxes other layers have on the picture now, window px (the radio line, the control hint, a tour's caption): no mark's label goes there.
var covered: Array[Rect2] = []
## Where the debug overlay's text ends on screen, pixels, while it is showing (0 otherwise): the wing roster moves below it.
var overlay_bottom_px: float = 0.0

## The player ship, World frame: pose, velocity, the mean muzzle position and the weapon's bolt speed and lifetime.
var own_position: Vector3 = Vector3.ZERO
var own_basis: Basis = Basis.IDENTITY
var own_velocity: Vector3 = Vector3.ZERO
## The reference the speed is read against (M6-T08, Q6: a station, a gate, or near a body the circular orbit at the ship),
## World frame, its velocity (the speed, the velocity marker, the drift sphere and the angles are read against it) and its
## name beside `REF` (empty: none shown).
var reference_position: Vector3 = Vector3.ZERO
var reference_velocity: Vector3 = Vector3.ZERO
var has_reference: bool = false
var reference_name: String = ""
## The ship's height above the body it is near, m, and that body's name; NAN when no body is near (the altitude rule).
var altitude_m: float = NAN
var altitude_body: String = ""
## Draw the in-world prograde / retrograde marker (`settings.hud_velocity_marker`; the drift sphere is always drawn).
var show_velocity_marker: bool = true
## Auto-track is holding the nose on the lead point.
var tracking: bool = false
## The player's running lights are on (M3-T27).
var running_lights: bool = true
## Flight assist is on, and the guns have the charge for a shot: lamps in the console's row (M3-T29).
var assist: bool = true
var guns_ready: bool = true
var muzzle_position: Vector3 = Vector3.ZERO
var weapon_speed_mps: float = 1000.0
var weapon_lifetime_s: float = 4.0
## The weapon chosen needs no lead (a beam, a guided round), and it reaches the target, or the part picked on it, now.
var marks_target: bool = false
var target_in_reach: bool = false
## Where the shots of guns locked ahead cross now (World), for the sight to stand there; without one it stands on the nose axis.
var has_sight_point: bool = false
var sight_point: Vector3 = Vector3.ZERO
var faction: StringName = Factions.EARTH_ALLIANCE

## Gauges, 0..1 (fuel is 1 and `fuel_unlimited` true while the tank is never drawn down). The hull bar is how far the ship is from
## being lost (`ShipLife`), and `hull_part` the kind of section that sets it, "" while the hull does.
var hull_fraction: float = 1.0
var hull_part: String = ""
## The share of the hull that will heal by itself, on top of `hull_fraction` (0: nothing).
var hull_healable: float = 0.0
## Whether the player's own stealth, if the ship has any, still hides it.
var own_spotted: Stealth.Spotted = Stealth.Spotted.NO_STEALTH
## Damage by main component of the player's ship (the silhouette over the hull gauge), 0..1 per zone of `damage_layout`.
var damage_layout: DamageZones.Layout = DamageZones.Layout.NONE
var damage_zones: PackedFloat32Array = PackedFloat32Array()
## The damage wireframes (`HudWires`): the hull the player flies and the target's (an unknown's outline only), null for none.
var own_wire: Texture2D = null
var target_wire: Texture2D = null
## What is damaged or lost of the ship flown, worst first (`OwnDamageList`), for the lines beside its wireframe.
var own_damage: Array[Dictionary] = []
## How opaque the target's wireframe is drawn (an unknown's outline fades in and out, Q176).
var target_wire_alpha: float = 1.0
var god: bool = false
## The hits of the last moments (`HitCue`): how strongly the last one still shows, 0..1, and per side the unit vector toward it (World) with
## how strongly it shows in `w`.
var hit_flash: float = 0.0
var hit_sides: Array[Vector4] = []
var fuel_fraction: float = 1.0
var fuel_unlimited: bool = true
var charge_fraction: float = 1.0
## The hull has a gun the trigger fires, its own or its turrets (M10-T100); without one the charge bar is hidden.
var armed: bool = true
var fire_mode: String = "alternating"
## How many of the weapons of a flown capital's mode still stand, of how many (ZERO: nothing to count), and whether they have power.
var weapon_standing: Vector2i = Vector2i.ZERO
var weapon_powered: bool = true
## Whether the beams the trigger switches are on: "on" or "off", "" for a weapon it does not switch.
var beams: String = ""
## The shield ahead of the ship stands (a Vorlon ship's).
var shield_up: bool = false
## Whether the gun that aims itself has the target inside its cone: 1 yes, 0 no, -1 nothing to say.
var gun_bears: int = -1
## A flown capital's launch tubes while its weapon mode is on them: how many are loaded, how many still stand, the rounds left. All -1:
## nothing to say.
var tubes: Vector3i = -Vector3i.ONE
## Missiles still under the ship's wings, -1 for a hull that carries none.
var missiles_left: int = -1
## The weapon switch is on them: the charge bar is the next one's.
var missiles_chosen: bool = false

## The selected target (position, velocity, faction, name, range, closing speed, hull or -1, bounding radius), or null.
var target: TargetReadout = null
## The selected target has not been identified (M5-T25): it shows as UNKNOWN in grey, with no name, hull or faction colour.
var target_unknown: bool = false
## The selected target was picked among the objectives (`TargetMenuDirector.marks_objective`): it is marked as one, whatever it is.
var target_objective: bool = false
## Who gives the lock on a stealthy target when that is not only the player (`HudLockNote.giver_text`), and the share of the target's
## hull that will heal by itself.
var target_lock_note: String = ""
var target_healable: float = 0.0
## Every targetable in sensor range as of this tick, and which one is selected (0 = none).
var contacts: Array[TargetInfo] = []
## How near a silent contact must be for the pilot to tell what it is, m.
var ident_range_m: float = TargetCategories.IDENT_RANGE_M
## The radar's contacts as packed arrays (M4-T36): `Main` gathers them each frame without building a `TargetInfo` each; when null
## the layout takes `contacts` instead.
var radar_contacts: RadarContacts = null
var selected_id: int = 0
## Capitals the HUD may mark far out (M8-T08, `CapitalContacts.gather`), and the rules for it (null: no markers).
var capitals: Array[Dictionary] = []
var capital_rules: CapitalMarkerRules = null
## The minefields of the pilot's own side near them (`MineMarks.gather`).
var minefields: Array[Dictionary] = []
## The damaged ships around, for a tender's pilot (`RepairMarks.gather`).
var repairs: Array[Dictionary] = []
## The ship a tender works at (`TenderWelder.at_hand`), {} for none.
var at_hand: Dictionary = {}
## A tool in a gun's place (the welder): what stands over the charge bar, "" for none; the bar is `charge_fraction`.
var tool_text: String = ""
## One line at the top centre (wave, raiders left, kills; on a route the instructor's `FOLLOW INSTRUCTOR — NAV 2/6 — NEXT: ROLL`);
## empty until something feeds it.
var status_line: String = ""
## The player's wing (M3-T11): one row per slot, `WingDirector.hud_roster` (`callsign`, `hull`, `behaviour`, `target`,
## `down`), in the wing's faction colour; and the latest order acknowledgement while it is shown ("" otherwise).
var roster: Array[Dictionary] = []
var roster_color: Color = Factions.FRIENDLY_COLOR
var ack_line: String = ""
## A flown capital's own systems (`CapitalStatus`), in the roster's place and over its rows; empty in any other ship.
var ship_rows: Array[Dictionary] = []
## A prompt for the player (M6-T14: `X: REQUEST JUMP` beside a targeted gate), "" for none. It shows on the acknowledgement's line
## while no acknowledgement does.
var prompt_line: String = ""
## The approach cue on the selected target while it offers an interaction (M8-T18, `InteractionHost.cue`), else null.
var approach_cue: ApproachCue = null
## How far the auto-track button's hold has run toward the targeted object's interaction (M7-T27), 0..1; 0 = no hold, no bar.
var interact_progress: float = 0.0
## The route waypoint to mark (M3-T09: the instructor's next waypoint), World frame, and its label (`NAV 2`).
var has_waypoint: bool = false
var waypoint_position: Vector3 = Vector3.ZERO
var waypoint_label: String = ""
## Where the distance to the waypoint is counted to: a station's nearest hull (`Targetable.near_point_of`); `INF` for the waypoint itself.
var waypoint_near: Vector3 = Vector3.INF
## The radar contact the waypoint sits on (a beacon's or an actor's `Targetable` id; 0 for a bare place): its radar entry is
## highlighted (M5-T25).
var waypoint_id: int = 0
## The waypoint is an objective's or a script's, not a beacon picked for itself.
var waypoint_objective: bool = true
## Which script set the waypoint above and when ("" for none): it changes whenever the script sets one anew, so the later of
## it and the pilot's own pick can win (`HudWaypoint`).
var waypoint_key: String = ""
## The active objectives (`ObjectiveSource.active()`), a mission's or free flight's events': `{id, text, primary, state}`; empty outside a
## mission.
var objectives: Array[Dictionary] = []
## A mission's timed run (`MissionClock`): its time, empty with none, and its mark.
var clock_text: String = ""
var clock_mark: StringName = &""
## The ships the mission has the player protect (M7-T54: the escorted civilian), each `{name, hull}` (hull 0..1, 0 once lost):
## a named hull bar under the objectives.
var escorts: Array[Dictionary] = []
