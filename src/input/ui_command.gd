class_name UiCommand
extends RefCounted
## Player-only requests for one tick, all edges (architecture §6.2). AI pilots never produce these.

var toggle_camera: bool = false
## The mouse wheel's notches this tick, each moving the camera a place: + out (rolled toward the user), - in.
var camera_steps: int = 0
var reset: bool = false
var pause: bool = false
var toggle_overlay: bool = false
var screenshot: bool = false
## Wing orders (keys 1-4, M3-T07): `Main` hands them to the `WingDirector`.
var wing_attack: bool = false
var wing_form: bool = false
var wing_engage: bool = false
var wing_cover: bool = false
## Key 6 (M8-T06): the damaged wingmen dock in the main docking bay for repair (`DockingDirector.order_wing`).
var wing_dock: bool = false
## Keys 7 and 8 (M8-T19): the hold-fire orders, form up and hold fire, and hold position and hold fire.
var wing_form_hold: bool = false
var wing_hold: bool = false
## D-pad Left, key 5 (M3-T27): the player's running lights on or off.
var toggle_running_lights: bool = false
## The comms menu (D54, M5-T46): D-pad Right or F (an edge) opens it; while it is open F closes it again (the D-pad does
## nothing in a radial menu, M8-T24; B closes it on the pad); its stick, A and B are the radial ones below.
var comms_open: bool = false
## The target menu (M5-T25): a hold of the target button asks for it (`target_menu_open`, an edge). While a radial menu is open
## `InputAdapter.sample_radial` gives the direction pointed (`radial_point`: x right, y up, 0..1; zero when nothing points)
## and the select and back edges.
var target_menu_open: bool = false
var radial_point: Vector2 = Vector2.ZERO
var radial_select: bool = false
var radial_back: bool = false
## A numbered key (1-8: 0-7) pressed while a radial menu is open: the entry in that place of the ring's page order to pick
## (M8-T24); -1 when none was pressed.
var radial_entry: int = -1
## For a list in a radial menu (the target menu's "more" list): the stick or the arrow keys alone (`radial_point` without the
## mouse; x right, y up), the mouse's travel this tick (pixels, y down), the wheel's notches (+ down) and a page key's edge
## (LB or Page Up -1, RB or Page Down +1).
var radial_stick: Vector2 = Vector2.ZERO
var radial_mouse: Vector2 = Vector2.ZERO
var radial_wheel: int = 0
var radial_page: int = 0
## X (the auto-track action) held `InputAdapter.interact_hold_s` while the selected target offers an interaction (M7-T27): run it
## (a gate's jump; a bay's placeholder answers "not available"). An edge. `interact_progress` is how far the hold has run, 0..1
## (0 = no hold): the HUD's bar across the top.
var interact: bool = false
var interact_progress: float = 0.0
## Free look (L3 held on a pad, the middle mouse button held): the camera turns, the ship does not. `look_stick` is the right
## stick as an absolute look direction (x right, y up, -1..1); `look_mouse_px` is the mouse travel this tick in pixels
## (x right, y up). Under an autopilot (M10-T110) the look input is filled with no button held: `look_active` still says L3 is.
var look_active: bool = false
var look_stick: Vector2 = Vector2.ZERO
var look_mouse_px: Vector2 = Vector2.ZERO
## A fresh press of L3 or R3 (the middle mouse button or X) while an autopilot flies: the view goes back to its destination
## (M10-T110). An edge.
var look_reset: bool = false


func to_dict() -> Dictionary:
	return {
		"toggle_camera": toggle_camera, "camera_steps": camera_steps, "reset": reset, "pause": pause,
		"toggle_overlay": toggle_overlay, "screenshot": screenshot,
		"wing_attack": wing_attack, "wing_form": wing_form, "wing_engage": wing_engage, "wing_cover": wing_cover,
		"wing_dock": wing_dock, "wing_form_hold": wing_form_hold, "wing_hold": wing_hold,
		"toggle_running_lights": toggle_running_lights,
		"comms_open": comms_open,
		"target_menu_open": target_menu_open, "radial_point": radial_point, "radial_select": radial_select,
		"radial_back": radial_back, "radial_entry": radial_entry, "radial_stick": radial_stick, "radial_mouse": radial_mouse,
		"radial_wheel": radial_wheel, "radial_page": radial_page, "interact": interact, "interact_progress": interact_progress,
		"look_active": look_active, "look_stick": look_stick, "look_mouse_px": look_mouse_px, "look_reset": look_reset,
	}
