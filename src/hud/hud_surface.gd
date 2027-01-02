class_name HudSurface
extends RefCounted
## One place the HUD draws on, and where each instrument goes on it (M3-T29): the 2D layer over the window, or a screen in the console.
## `HudLayout` fills it, `HudPainter` draws it. It holds layout only: the numbers come from the `HudFrame` it is drawn with.

## The instruments, by the name `items` lists them.
const BORESIGHT: StringName = &"boresight"
const VELOCITY: StringName = &"velocity"
## The target's brackets, or its edge arrow, and the lead mark: what must line up with the world.
const TARGET_MARKS: StringName = &"target_marks"
## The target's name, range and hull bar under its brackets.
const TARGET_LABEL: StringName = &"target_label"
## The same readout as a panel on a screen.
const TARGET_PANEL: StringName = &"target_panel"
const WAYPOINT: StringName = &"waypoint"
const GRID: StringName = &"grid"
const SPEED: StringName = &"speed"
const HULL_BAR: StringName = &"hull_bar"
const FUEL_BAR: StringName = &"fuel_bar"
const CHARGE_BAR: StringName = &"charge_bar"
const RUNNING_LIGHTS: StringName = &"running_lights"
const RADAR: StringName = &"radar"
const DRIFT: StringName = &"drift"
const OWN_SILHOUETTE: StringName = &"own_silhouette"
const TARGET_SILHOUETTE: StringName = &"target_silhouette"
const TRACKING: StringName = &"tracking"
const STATUS: StringName = &"status"
const ACK: StringName = &"ack"
const ROSTER: StringName = &"roster"
## The mission's active objectives (M5-T05): on the window in both views, only while there are any, so it is not in `ALL_ITEMS`.
const OBJECTIVES: StringName = &"objectives"
## Far capitals' markers (M8-T08): on the window in both views, only while there are any, so it is not in `ALL_ITEMS`.
const CAPITALS: StringName = &"capitals"
const REPAIRS: StringName = &"repairs"
## The interaction hold's progress bar across the top (M7-T27): on the window in both views, only while a hold runs, so it is not in
## `ALL_ITEMS`.
const INTERACT: StringName = &"interact"
## The protected ships' hull bars under the objectives (M7-T54): on the window in both views, only while a mission names one.
const ESCORT: StringName = &"escort"
## A mission's timed run: on the window in both views, only while one shows.
const CLOCK: StringName = &"clock"
## The arcs toward whoever just hit the ship: on the window in both views, only while a hit shows.
const HIT: StringName = &"hit"
## The dark plates behind the chase view's gauges.
const PLATES: StringName = &"plates"
## The gauges in the chase view's corners: the HUD draws them fainter there (`settings.hud_chase_opacity`), everything else at full strength.
const GAUGES: Array[StringName] = [SPEED, HULL_BAR, FUEL_BAR, CHARGE_BAR, RUNNING_LIGHTS, RADAR, DRIFT, OWN_SILHOUETTE, TARGET_SILHOUETTE]
## The whole HUD in one place, as the chase view draws it, in drawing order.
const ALL_ITEMS: Array[StringName] = [BORESIGHT, VELOCITY, TARGET_MARKS, TARGET_LABEL, WAYPOINT, GRID, SPEED, HULL_BAR, FUEL_BAR, CHARGE_BAR,
		RUNNING_LIGHTS, RADAR, DRIFT, OWN_SILHOUETTE, TARGET_SILHOUETTE, TRACKING, STATUS, ACK, ROSTER]

## What this surface shows, in drawing order.
var items: Array[StringName] = []
## Its size in pixels, and the factor every drawn size scales by: viewport height / 1080 on the 2D layer, its own on a screen.
var size: Vector2 = Vector2(1920.0, 1080.0)
var scale: float = 1.0
## The largest scale of its texts (`HudText`) there is room for.
var text_most: float = INF

var speed_pos: Vector2 = Vector2.ZERO
var speed_align_right: bool = false
## The widest the REF and ALT lines may run, px (0: unlimited): they wrap to the room beside the drift sphere.
var speed_text_width: float = 0.0
## The most REF and ALT lines there is room for (0: any): with more, REF is not wrapped but drawn smaller on one line.
var speed_max_lines: int = 0
## The speed's size in pixels at this surface's scale.
var speed_size: float = HudPainter.SPEED_SIZE
## The speed's baseline over its angles', the first REF or ALT line's under them and the step to the next, px at this surface's scale.
var speed_steps: Vector3 = Vector3(HudPainter.SPEED_ABOVE_PX, HudPainter.READOUT_FIRST_PX, HudPainter.READOUT_LINE_PX)
## The drift sphere: a ship-frame sphere with an arrow along the direction of travel.
var drift_centre: Vector2 = Vector2.ZERO
var drift_radius_px: float = 0.0
var plates: Array[Rect2] = []
var own_silhouette_rect: Rect2 = Rect2()
## The lines of what is damaged, beside the own wireframe: the room they have, their text's size at 1080p and how far apart they stand, px at
## this surface's scale.
var own_damage_rect: Rect2 = Rect2()
var own_damage_size: float = HudPainter.DAMAGE_SIZE
var own_damage_step: float = HudPainter.DAMAGE_LINE_PX
var target_silhouette_rect: Rect2 = Rect2()
## The size of the caption over a wireframe.
var wire_caption_size: float = HudPainter.WIRE_SIZE
var hull_rect: Rect2 = Rect2()
var fuel_rect: Rect2 = Rect2()
var charge_rect: Rect2 = Rect2()
## The bars' captions, larger where the bar is the only one in view; whether the hull's shows its number at the far end; and whether the word for
## what sets the hull bar stands in the bar itself, where it is tall enough.
var bar_caption_size: float = HudPainter.READOUT_SIZE
var hull_percent: bool = false
var hull_word_inside: bool = false
## The left end of a stealthy ship's own state (zero: it follows the hull bar's caption).
var own_stealth_pos: Vector2 = Vector2.ZERO
## The charge bar stands up and fills from the bottom, with `CHARGE` and the fire mode right-aligned above it, the label's baseline here.
var charge_vertical: bool = false
var charge_caption_pos: Vector2 = Vector2.ZERO
## The left end of the running-lights text.
var running_lights_pos: Vector2 = Vector2.ZERO

## The targeting grid: a reticle in the middle of square cells, and the target's offset from the nose as a marker (clamped to the grid;
## `grid_marker_inside` is false when the target is beyond its edge).
var grid_visible: bool = false
var grid_rect: Rect2 = Rect2()
var grid_cells: int = 8
var grid_marker_visible: bool = false
var grid_marker: Vector2 = Vector2.ZERO
var grid_marker_inside: bool = false
var grid_color: Color = HudLayout.LINE_COLOR
var grid_line_alpha: float = 0.22

## The radar sphere: its centre and radius in pixels. Contacts look the same on every surface; with `radar_labels` the range rings
## are named.
var radar_centre: Vector2 = Vector2.ZERO
var radar_radius_px: float = 0.0
var radar_labels: bool = false

## The target panel's name line (left end of its baseline; whose it is stands over it, the range under it) and its hull bar, and the line that closes the panel off (0 for none).
var target_panel_pos: Vector2 = Vector2.ZERO
var target_bar_rect: Rect2 = Rect2()
## From the panel's name to whose it is and to the range, and from its bar to the picked part, px at this surface's scale.
var panel_steps: Vector3 = Vector3(HudPainter.PANEL_WHO_PX, HudPainter.PANEL_RANGE_PX, HudPainter.PANEL_PART_PX)
## The room the panel's name and range lines have, px (0: unlimited): longer ones are drawn smaller.
var target_text_width: float = 0.0
var divider_y: float = 0.0

## Where the text lines go; `lines_centred` when they are centred on these points rather than starting at them. With a `lines_width` a
## line too long for it wraps.
var tracking_pos: Vector2 = Vector2.ZERO
var status_pos: Vector2 = Vector2.ZERO
var ack_pos: Vector2 = Vector2.ZERO
## The acknowledgement line's text size at 1080 px (larger where it stands alone, as the opening's skip prompt does).
var ack_text_size: float = HudPainter.ACK_SIZE
var lines_centred: bool = true
var lines_width: float = 0.0
## The wing roster: one row per slot, its text size, and where its `WING` caption goes (zero for none).
var roster_rows: Array[HudLayout.RosterRow] = []
var roster_text_size: float = HudLayout.ROSTER_TEXT_PX
## The room a roster row's text has, px (0: unlimited): a longer one is drawn smaller.
var roster_text_width: float = 0.0
var roster_caption_pos: Vector2 = Vector2.ZERO
