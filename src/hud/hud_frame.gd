class_name HudFrame
extends HudSurface
## One frame of the combat HUD as screen-space data (architecture §15.9): what `HudLayout.compute` returns and `Hud` draws.
## Positions are pixels with y down (as Godot's `Camera3D.unproject_position`); an element that is `visible` is on screen
## and in front of the camera. As a `HudSurface` it is also the layout of the 2D layer; `screens` holds the console's (M3-T29), which
## draw from this same data.

## The cockpit view is showing. In the chase view the ship fills the middle of the screen, so the gauges, the radar and the speed
## readout move out to the corners (`speed_align_right` is true there), on `plates`.
var cockpit: bool = false
var viewport_size: Vector2 = Vector2(1920.0, 1080.0)
## The console's screens by id (`octagon`, `left`, `right`, each a `HudSurface`), when the cockpit view has them; empty otherwise.
var screens: Dictionary = {}
## The console's indicator lamps by id, on or off: real states, `HudLayout.LAMP_COLORS` gives their colours.
var lamps: Dictionary = {}

## Where marks and their labels may stand: the window, in the cockpit view the part above the console. And the rects in it that the gauges and
## the lines of text have taken.
var view_area: Rect2 = Rect2(0.0, 0.0, 1920.0, 1080.0)
var keep_clear: Array[Rect2] = []

## Boresight (the nose axis at 1 km).
var boresight_visible: bool = false
var boresight_pos: Vector2 = Vector2.ZERO
## Velocity marker: prograde, or retrograde when prograde is behind the camera.
var velocity_visible: bool = false
var velocity_pos: Vector2 = Vector2.ZERO
var retrograde: bool = false
var speed_mps: float = 0.0
## Where the ship is going relative to where its nose points, degrees: horizontal (+ = to the right of the nose) and
## vertical (+ = above the nose). 0 / 0 is flying straight ahead, 180 horizontal is flying backward. `velocity_angles_valid`
## is false below `HudLayout.MIN_SPEED_FOR_MARKER_MPS`, where the direction means nothing.
var velocity_h_deg: float = 0.0
var velocity_v_deg: float = 0.0
var velocity_angles_valid: bool = false
## The drift sphere's arrow: the unit direction of travel in radar space (X right, Y forward, Z up; zero when the ship is not moving).
var drift_dir: Vector3 = Vector3.ZERO
## The reference: its name, distance to it, and the rate at which that distance closes (+ = approaching), m/s. `speed_mps` is
## read against it (M6-T08).
var reference_valid: bool = false
var reference_name: String = ""
var reference_range_m: float = 0.0
var reference_closing_mps: float = 0.0
## The altitude above the body the ship is near (M6-T08, Q6), m, and that body's name; `altitude_valid` false when none.
var altitude_valid: bool = false
var altitude_m: float = 0.0
var altitude_body: String = ""
## Auto-track is holding the nose on the lead point.
var tracking: bool = false

## Hits: how strongly the hull's bar and wireframe flash, 0..1, and an arc round the crosshair toward each attacker, `(angle, half its
## width, strength)`, angles in radians on the screen.
var hit_flash: float = 0.0
var hit_arcs: Array[Vector3] = []
var hit_centre: Vector2 = Vector2.ZERO
var hit_radius_px: float = 0.0

## The selected target: present, the box around it (only when it is on screen), its colour by relation and the readout.
var target_present: bool = false
var target_on_screen: bool = false
var target_box: Rect2 = Rect2()
var target_color: Color = Factions.UNIDENTIFIED_COLOR
var target_relation: Factions.Relation = Factions.Relation.NEUTRAL
var target_name: String = ""
## The target's transponder line (its faction's name, M10-T02); "" for a beacon or an unidentified contact.
var target_iff: String = ""
var target_range_m: float = 0.0
var target_closing_mps: float = 0.0
## False for a stealthy enemy this ship has no lock on: no lead, no closing speed, no part.
var target_locked: bool = true
## Who gives the lock on a stealthy target ("" when that is only the pilot, or it takes none).
var target_lock_note: String = ""
## 0..1, or -1 without a hull (no bar); and the word for the part that sets it ("" while the hull does), in its color.
var target_hull: float = -1.0
var target_hull_word: String = ""
var target_hull_word_color: Color = Factions.HUD_LINE_COLOR
## The share of its hull that will heal, drawn pale past the bar's fill.
var target_healable: float = 0.0
## A navigation target (a nav buoy, a gate, a station bay; M7-T27): drawn as a diamond in the navigation colour, not brackets.
var target_nav: bool = false
## The approach cue on a navigation target with an interaction (M8-T18): its readout (`+450 m/s  BRAKE`), the bar's fill (the
## stopping distance) and brake mark (the room left, -1 for none), 0..1, and the state's colour.
var cue_present: bool = false
var cue_text: String = ""
var cue_fill: float = 0.0
var cue_mark: float = -1.0
var cue_color: Color = Color.WHITE
## Edge arrow: shown when the target is off screen or behind; `edge_arrow_angle` points the way (radians, screen frame).
var edge_arrow_visible: bool = false
var edge_arrow_pos: Vector2 = Vector2.ZERO
var edge_arrow_angle: float = 0.0
## The arrow has the target's name and range beside it even where the console has them: the pilot looks away from that screen.
var edge_arrow_named: bool = false
## The selected subsystem of a capital (M10-T18, Q17): its line for the box ("" for none: the whole ship), the colour of its state,
## its points 0..1, and its marker where it projects on the hull (only on screen).
var subsystem_line: String = ""
var subsystem_color: Color = Factions.HUD_LINE_COLOR
var subsystem_fraction: float = 1.0
var subsystem_marker_visible: bool = false
var subsystem_marker_pos: Vector2 = Vector2.ZERO
## Lead reticle (a white circle with a dot): hidden without an intercept solution, beyond the bolt's range and for a friendly ship.
var lead_visible: bool = false
var lead_pos: Vector2 = Vector2.ZERO
var lead_tof_s: float = 0.0

## Bottom-edge gauges.
var hull_fraction: float = 1.0
## The part that sets the hull bar, "" while the hull does.
var hull_word: String = ""
var hull_color: Color = Factions.HUD_LINE_COLOR
## Nearly lost, and false in the dark half of the blinking that says so.
var hull_low: bool = false
var hull_lit: bool = true
var hull_healable: float = 0.0
var god: bool = false
## A stealthy ship's own state beside `HULL` (`HudLockNote.OWN`), "" without stealth, and its color.
var own_stealth: String = ""
var own_stealth_color: Color = Factions.HUD_LINE_COLOR
var fuel_fraction: float = 1.0
var fuel_unlimited: bool = true
## Damage by zone: the player's (over the hull gauge) and the selected target's (beside the radar), and their damage
## wireframes (`HudWires`), drawn into `own_silhouette_rect` and `target_silhouette_rect`; null draws nothing.
var own_layout: DamageZones.Layout = DamageZones.Layout.NONE
var own_zones: PackedFloat32Array = PackedFloat32Array()
var target_layout: DamageZones.Layout = DamageZones.Layout.NONE
var target_zones: PackedFloat32Array = PackedFloat32Array()
var own_wire: Texture2D = null
## The lines beside it, worst first (`OwnDamageList`).
var own_damage: Array[Dictionary] = []
var target_wire: Texture2D = null
var target_wire_alpha: float = 1.0
var charge_fraction: float = 1.0
## False: the hull has nothing the trigger fires, so no charge bar (M10-T100).
var armed: bool = true
var fire_mode: String = ""
## What stands over the charge bar: the fire mode, and for beams whether they are on.
var charge_text: String = ""
## Its color: the damage color for a weapon that is out or has lost some of its guns.
var charge_color: Color = Factions.HUD_LINE_COLOR
## The running-lights indicator (M3-T27): its text; `running_lights_dark` when off.
var running_lights_text: String = ""
var running_lights_dark: bool = false

## The radar's contacts on the sphere (far to near, the selected one last), packed for the painter (M4-T36).
var radar_plot: RadarPlot = RadarPlot.new()

var status_line: String = ""
## The order acknowledgement under the status line ("" for none).
var ack_line: String = ""

## The route waypoint marker (M3-T09; T11 draws the final look): present, its label and range, on screen at `waypoint_pos`,
## else an edge arrow at `waypoint_edge_pos` pointing `waypoint_edge_angle` (radians, screen frame), as the target's.
var waypoint_present: bool = false
var waypoint_on_screen: bool = false
var waypoint_pos: Vector2 = Vector2.ZERO
var waypoint_label: String = ""
var waypoint_color: Color = Factions.HUD_LINE_COLOR
var waypoint_range_m: float = 0.0
var waypoint_edge_visible: bool = false
var waypoint_edge_pos: Vector2 = Vector2.ZERO
var waypoint_edge_angle: float = 0.0
## The waypoint's contact in `radar_plot` (M5-T25), or -1: the radar marks it with square brackets.
var waypoint_radar_index: int = -1

## Far capitals' markers (M8-T08, `CapitalMarksLayout`) and own minefields' (`MineMarks`): each `{on_screen, pos, angle, label, range_m, color}`; off screen, `pos`
## and `angle` are its edge arrow's.
var capital_marks: Array[Dictionary] = []
## Whether the markers are switched on (off: `capital_marks` holds no capital).
var capital_marks_enabled: bool = false
## The hull bars under the damaged ships around, for a tender's pilot (`RepairMarks`).
var repair_marks: Array[RepairMarks.Mark] = []
## The ship at hand right below the crosshair, its `name` over its bar, while the usual ones are out of sight; null otherwise.
var at_hand: RepairMarks.Mark = null

## The mission's objectives list (M5-T05), top right, right-aligned: the caption's baseline, then one line per active objective
## (`{text: String, pos: Vector2, primary: bool}`).
var objectives_caption_pos: Vector2 = Vector2.ZERO
var objective_lines: Array[Dictionary] = []
## Where the last of them stands, px at 1080p.
var objectives_end_px: float = 0.0
## The timed run's time and mark (`HudClock` places it).
var clock_text: String = ""
var clock_mark: StringName = &""

## The protected ships (M7-T54), right-aligned under the objectives: the `ESCORT` caption's baseline, then per ship its name and
## hull number (`text`, right end of its baseline at `text_pos`) over a hull bar (`bar_rect`, filled to `hull`, in `color`).
var escort_caption_pos: Vector2 = Vector2.ZERO
var escort_rows: Array[HudLayout.RosterRow] = []

## The interaction hold (M7-T27): how far it has run, 0..1 (0 = no bar), and the bar across the top of the window.
var interact_progress: float = 0.0
var interact_rect: Rect2 = Rect2()
