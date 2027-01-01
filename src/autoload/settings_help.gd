class_name SettingsHelp
extends RefCounted
## What the settings pages tell the player: a text for every setting in the menu, the names of the choices whose id does not read
## as one, and which settings do nothing while another is set otherwise. The schema's `doc` is for the console. A control is named
## by its action (`ControlText`), never by a button.

const TEXT: Dictionary[StringName, String] = {
	&"mouse_sensitivity": "How far the ship and the free look turn for the same movement of the mouse. Higher turns farther.",
	&"invert_y": "Off: pull back and the nose goes up. On: pull back and the nose goes down.\nIt works on the stick and the mouse. The free look has its own switch.",
	&"invert_look_y": "Off: push forward and the view goes up. On: push forward and the view goes down.\nIt works on the stick and the mouse, while you look around. The ship is not affected.",
	&"stick_deadzone": "How far a stick moves before the ship answers. Raise it if the ship drifts with the stick let go.",
	&"trigger_deadzone": "How far a trigger is pulled before the engines answer. Raise it if they burn with the trigger let go.",
	&"target_hold_s": "How long you hold {action:target_cycle,target_next} to open the target menu. A shorter press picks the nearest enemy.",
	&"interact_hold_s": "How long you hold {action:autotrack} to use the gate or docking bay you have targeted. A shorter press turns auto-track on or off.",
	&"assist_default": "Whether you start with flight assist on. It stops drift and spin for you.",
	&"fuel_unlimited": "On: the tanks stay full. Off: every burn uses fuel, and the tanks can run dry.",
	&"encounters_civilian": "Neutral ships in free flight: travelers, ships that wait to dock at the station, and ships on their way to the jumpgate.",
	&"encounters_allied": "Starfury patrols on your side pass through in free flight.",
	&"encounters_enemy": "Raiders and their carriers attack in free flight.",
	&"encounter_interval_s": "The usual time between encounters in free flight. Some come sooner and some later.",
	&"encounter_max_ships": "The most raiders, patrols, and other encounter ships near you at one time in free flight. A lower limit makes raids smaller or later.",
	&"friendly_fire": "On: shots hurt every ship they hit, friends and you too. Off: only enemies are hurt.",
	&"ram_damage": "On: a collision does damage, more the faster you hit. Off: ships bounce and take none.",
	&"camera_default": "The view a flight starts in.",
	&"chase_distance": "How far behind the ship the chase camera sits, in every ship.",
	&"pause_backdrop": "On: the camera circles your ship while the game is paused. Off: the picture stands still.",
	&"pause_backdrop_loop_s": "How long the camera takes to go once around your ship while the game is paused.",
	&"menu_text_size": "The size of the text in the menus and on the HUD in flight. The debug overlay has its own.",
	&"particle_density": "How many sparks and how much debris an explosion or a hit throws out. Lower is easier on a slow graphics card.",
	&"master_volume": "The volume of everything.",
	&"sfx_volume": "The volume of engines, guns, explosions, and everything else in space.",
	&"ui_volume": "The volume of the menus' sounds.",
	&"comms_volume": "The volume of the radio.",
	&"engine_voice_cap": "How many engines you hear at one time. Your own always come first, then the nearest ships'.",
	&"lens_flare": "Glare around the sun. A ship in front of it hides it.",
	&"motion_blur": "Smears the stars and ships when you turn fast.",
	&"motion_blur_strength": "How strong the motion blur is.",
	&"sparkle_guard": "Takes the flickering bright dots off ships far away. Their lights still show.",
	&"camera_chase_smoothing_s": "How long the chase camera takes to follow the ship's turns. At 0 it is fixed to the ship.",
	&"chase_bolt_scale": "How much larger shots are drawn in the chase view, so you can see them from behind the ship. The cockpit view shows their true size.",
	&"target_menu_blur": "How far the view goes out of focus while the target menu or the comms menu is open.",
	&"show_hud": "Shows the target box, the aiming mark, the radar, and the gauges.",
	&"hud_targeting_grid": "Shows the targeting grid in the chase view too. In the cockpit it is always on the console.",
	&"hud_chase_opacity": "How solid the corner gauges look in the chase view. Target marks and labels are always solid. In the cockpit the gauges are always solid.",
	&"hud_velocity_marker": "Also marks the way you drift in space ahead of or behind the ship. The drift sphere always shows it.",
	&"ambient_level": "How bright the side of a ship is that the sun does not reach. Lower gives darker shadows.",
	&"texture_detail": "High: every seam, hatch, and panel. Low: the main seams alone.",
	&"anti_aliasing": "Smooths jagged edges.\nSMAA is a good choice for most graphics cards. FXAA is faster and softer. MSAA smooths only the edges of ships. TAA is the smoothest, but small moving things blur.",
	&"contact_shadows": "Small shadows where parts of a ship meet its hull. They cost some speed.",
	&"capital_shadows": "Which ships throw shadows in the sunlight.\nOff is for a slow graphics card. Nearby is a good choice for most.",
	&"upscaler": "Draws space at a lower resolution and enlarges it, which is faster on a slow graphics card. The HUD and the menus stay sharp.\nFSR 2 also smooths edges, in place of anti-aliasing.",
	&"upscale_preset": "The resolution space is drawn at before it is enlarged. Lower is faster and less sharp.",
	&"fsr_sharpness": "How soft FSR leaves the picture. 0 is the sharpest.",
	&"adaptive_resolution": "Lowers the resolution of space for a moment when the game would slow down, and raises it again after. The HUD and the menus stay sharp.",
}

## Names of choices: a setting's own, else the shared ones (&""). Any other id reads as it is written.
const CHOICES: Dictionary[StringName, Dictionary] = {
	&"anti_aliasing": {&"fxaa": "FXAA", &"smaa": "SMAA", &"msaa_2x": "MSAA 2x", &"msaa_4x": "MSAA 4x", &"taa": "TAA"},
	&"capital_shadows": {&"near": "Nearby", &"all": "All capital ships", &"far_mesh": "All capital ships, simplified",
			&"craft": "Every ship, fighters too"},
	&"upscaler": {&"native": "Off", &"fsr1": "FSR 1", &"fsr2": "FSR 2"},
	&"upscale_preset": {&"native": "Full (100%)", &"quality": "Quality (67%)", &"balanced": "Balanced (59%)",
			&"performance": "Performance (50%)", &"ultra_performance": "Fastest (33%)", &"custom": "Custom"},
}

## Settings that do nothing unless another setting has one of these values.
const NEEDS: Dictionary[StringName, Dictionary] = {
	&"motion_blur_strength": {&"motion_blur": [true]},
	&"pause_backdrop_loop_s": {&"pause_backdrop": [true]},
	&"upscale_preset": {&"upscaler": [&"bilinear", &"fsr1", &"fsr2"]},
	&"fsr_sharpness": {&"upscaler": [&"fsr1", &"fsr2"]},
	&"anti_aliasing": {&"upscaler": [&"native", &"bilinear", &"fsr1"]},
	&"adaptive_resolution": {&"upscaler": [&"native", &"bilinear", &"fsr1"]},
	&"hud_chase_opacity": {&"show_hud": [true]},
	&"hud_targeting_grid": {&"show_hud": [true]},
	&"hud_velocity_marker": {&"show_hud": [true]},
}


static func text_of(key: StringName) -> String:
	return TEXT.get(key, "")


## A choice as the menu names it.
static func choice_name(key: StringName, choice: StringName) -> String:
	var own: Dictionary = CHOICES.get(key, {})
	return own[choice] if own.has(choice) else String(choice).replace("_", " ").capitalize()


## The setting that keeps `key` from doing anything now, or &"" when it works. `value_of` reads a setting.
static func blocked_by(key: StringName, value_of: Callable) -> StringName:
	var needs: Dictionary = NEEDS.get(key, {})
	for other: StringName in needs:
		if not (needs[other] as Array).has(value_of.call(other)):
			return other
	return &""
