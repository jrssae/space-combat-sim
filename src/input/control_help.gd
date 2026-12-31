class_name ControlHelp
extends RefCounted
## The mapping pages' words for the game's actions: the groups the pages list them in, and each action's full name and what it does.
## `PadLegend` has the few shorter names the controller diagram draws.

## Every game action stands in exactly one group.
const GROUPS: Array[Dictionary] = [
	{"id": &"engines", "title": "Engines", "actions": [
		InputAdapter.MAIN_LEFT, InputAdapter.MAIN_RIGHT, InputAdapter.RETRO_LEFT, InputAdapter.RETRO_RIGHT, InputAdapter.BRAKE,
		InputAdapter.TOGGLE_ASSIST]},
	{"id": &"turn", "title": "Turn and roll", "actions": [
		InputAdapter.PITCH_UP, InputAdapter.PITCH_DOWN, InputAdapter.YAW_LEFT, InputAdapter.YAW_RIGHT, InputAdapter.ROLL_LEFT,
		InputAdapter.ROLL_RIGHT, InputAdapter.ROLL_LEFT_CLIMB, InputAdapter.ROLL_RIGHT_CLIMB, InputAdapter.ROLL_LEFT_DIVE,
		InputAdapter.ROLL_RIGHT_DIVE]},
	{"id": &"strafe", "title": "Strafe", "actions": [
		InputAdapter.STRAFE_LEFT, InputAdapter.STRAFE_RIGHT, InputAdapter.STRAFE_UP, InputAdapter.STRAFE_DOWN]},
	{"id": &"weapons", "title": "Weapons and targets", "actions": [
		InputAdapter.FIRE, InputAdapter.WEAPON_NEXT, InputAdapter.TARGET_CYCLE, InputAdapter.TARGET_NEXT, InputAdapter.TARGET_PREV,
		InputAdapter.TARGET_AHEAD, InputAdapter.SUBSYSTEM_NEXT, InputAdapter.AUTOTRACK]},
	{"id": &"wing", "title": "Wing and comms", "actions": [
		InputAdapter.COMMS_MENU, InputAdapter.WING_ATTACK, InputAdapter.WING_FORM, InputAdapter.WING_ENGAGE, InputAdapter.WING_COVER,
		InputAdapter.WING_DOCK, InputAdapter.WING_FORM_HOLD, InputAdapter.WING_HOLD]},
	{"id": &"view", "title": "View", "actions": [InputAdapter.TOGGLE_CAMERA, InputAdapter.CAMERA_LOOK]},
	{"id": &"game", "title": "Game", "actions": [
		InputAdapter.PAUSE, InputAdapter.RESET_SHIP, InputAdapter.TOGGLE_RUNNING_LIGHTS, InputAdapter.SCREENSHOT, InputAdapter.TOGGLE_OVERLAY]},
]

## An action's name on the page, and what it does.
const TEXT: Dictionary[StringName, Array] = {
	InputAdapter.MAIN_LEFT: ["Left main pod", "Fires the left main engine pod. Both together push the ship forward."],
	InputAdapter.MAIN_RIGHT: ["Right main pod", "Fires the right main engine pod. Both together push the ship forward."],
	InputAdapter.RETRO_LEFT: ["Left retro", "Fires the left retro engine. Both together push the ship backward."],
	InputAdapter.RETRO_RIGHT: ["Right retro", "Fires the right retro engine. Both together push the ship backward."],
	InputAdapter.BRAKE: ["Brake", "Hold to bring the ship to a full stop."],
	InputAdapter.TOGGLE_ASSIST: ["Flight assist", "Turns flight assist on or off. It stops drift and spin for you."],
	InputAdapter.PITCH_UP: ["Pitch up", "Raises the nose."],
	InputAdapter.PITCH_DOWN: ["Pitch down", "Lowers the nose."],
	InputAdapter.YAW_LEFT: ["Yaw left", "Turns the nose to the left."],
	InputAdapter.YAW_RIGHT: ["Yaw right", "Turns the nose to the right."],
	InputAdapter.ROLL_LEFT: ["Roll left", "Rolls the ship to the left."],
	InputAdapter.ROLL_RIGHT: ["Roll right", "Rolls the ship to the right."],
	InputAdapter.ROLL_LEFT_CLIMB: ["Roll left and climb", "Rolls to the left and raises the nose, for a climbing turn."],
	InputAdapter.ROLL_RIGHT_CLIMB: ["Roll right and climb", "Rolls to the right and raises the nose, for a climbing turn."],
	InputAdapter.ROLL_LEFT_DIVE: ["Roll left and dive", "Rolls to the left and lowers the nose, for a diving turn."],
	InputAdapter.ROLL_RIGHT_DIVE: ["Roll right and dive", "Rolls to the right and lowers the nose, for a diving turn."],
	InputAdapter.STRAFE_LEFT: ["Strafe left", "Slides the ship to the left without turning it."],
	InputAdapter.STRAFE_RIGHT: ["Strafe right", "Slides the ship to the right without turning it."],
	InputAdapter.STRAFE_UP: ["Strafe up", "Slides the ship up without turning it."],
	InputAdapter.STRAFE_DOWN: ["Strafe down", "Slides the ship down without turning it."],
	InputAdapter.FIRE: ["Fire", "Fires your weapon while you hold it."],
	InputAdapter.WEAPON_NEXT: ["Next weapon", "Changes to your next weapon or way of firing."],
	InputAdapter.TARGET_CYCLE: ["Target / target menu", "Tap to target the nearest enemy. Hold to open the target menu."],
	InputAdapter.TARGET_NEXT: ["Target / target menu (second button)", "Does the same as Target / target menu, on a control of its own."],
	InputAdapter.TARGET_PREV: ["Previous target", "Goes back to the target before this one."],
	InputAdapter.TARGET_AHEAD: ["Target ahead", "Targets the ship you are pointing at."],
	InputAdapter.SUBSYSTEM_NEXT: ["Next subsystem", "Goes to the next part of a large ship you have targeted, such as its engines."],
	InputAdapter.AUTOTRACK: ["Auto-track", "Tap to keep the nose on your target. Hold to use the gate or docking bay you have targeted."],
	InputAdapter.COMMS_MENU: ["Comms menu", "Opens the menu to talk to your wing, the station, and other ships."],
	InputAdapter.WING_ATTACK: ["Wing: attack", "Orders your wing to attack your target."],
	InputAdapter.WING_FORM: ["Wing: form on me", "Orders your wing to form up on you."],
	InputAdapter.WING_ENGAGE: ["Wing: engage", "Orders your wing to attack any enemy they choose."],
	InputAdapter.WING_COVER: ["Wing: cover me", "Orders your wing to attack whoever attacks you."],
	InputAdapter.WING_DOCK: ["Wing: dock for repair", "Sends your wing home to dock for repair."],
	InputAdapter.WING_FORM_HOLD: ["Wing: form up, hold fire", "Orders your wing to form up on you and not to shoot."],
	InputAdapter.WING_HOLD: ["Wing: hold position, hold fire", "Orders your wing to stay where they are and not to shoot."],
	InputAdapter.TOGGLE_CAMERA: ["Camera", "Changes between the cockpit and the view from behind the ship."],
	InputAdapter.CAMERA_LOOK: ["Free look", "Hold to look around without turning the ship."],
	InputAdapter.PAUSE: ["Pause", "Opens and closes the pause menu."],
	InputAdapter.RESET_SHIP: ["Reset ship", "Puts your ship back where the flight began, with a full hull."],
	InputAdapter.TOGGLE_RUNNING_LIGHTS: ["Running lights", "Turns your ship's running lights on or off."],
	InputAdapter.SCREENSHOT: ["Screenshot", "Saves a picture of the game."],
	InputAdapter.TOGGLE_OVERLAY: ["Flight data overlay", "Shows a page of numbers about the ship and the game."],
}


## The action's name as the mapping pages write it.
static func title_of(action: StringName) -> String:
	return String(TEXT[action][0]) if TEXT.has(action) else String(action).replace("_", " ").capitalize()


static func text_of(action: StringName) -> String:
	return String(TEXT[action][1]) if TEXT.has(action) else ""
