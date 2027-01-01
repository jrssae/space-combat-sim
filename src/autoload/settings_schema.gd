class_name SettingsSchema
extends RefCounted
## Pure description of every user setting: type, default, range or choices (architecture §6.4).
## Parses console text and validates values; knows nothing about files or the scene tree.
## A new setting is one entry in ENTRIES, so the console can list, check and save it automatically.

const TYPE_ENUM := -1  # pseudo type for string settings restricted to `choices`

## The groups the settings menu lists entries under (M5-T03, D57), in the order it shows them. Every entry names one in `category`.
const CATEGORIES: Array[StringName] = [&"flight", &"controls", &"camera", &"hud", &"graphics", &"audio", &"game"]
## The five pages the start screen's and the pause menu's Settings list opens (M5-T45), in the order shown. Each takes whole
## categories; a menu entry's category falls in exactly one group (a test fails when one falls in none). `pages` are pages of
## their own the group's page links to, above its settings (`MenuScreens.mapping`).
const GROUPS: Array[Dictionary] = [
	{"id": &"gameplay", "title": "Gameplay", "categories": [&"game", &"flight"],
		"help": "Encounters, friendly fire, ram damage, and the flight start."},
	{"id": &"controls", "title": "Controls", "categories": [&"controls"],
		"help": "Controller, keyboard, and mouse mapping, mouse sensitivity, inversion, deadzones, and hold times.",
		"pages": [
			{"id": &"pad", "title": "Controller mapping",
				"help": "What each button, stick, and trigger does. Change a binding, pick a profile, or name the controller you have."},
			{"id": &"keys", "title": "Keyboard and mouse mapping",
				"help": "What each key and mouse button does. Change a binding or pick a profile."}]},
	{"id": &"camera_hud", "title": "Camera & HUD", "categories": [&"camera", &"hud"],
		"help": "The default view, the camera feel, and what the HUD shows."},
	{"id": &"video", "title": "Video", "categories": [&"graphics"],
		"help": "The menus' text size, rendering quality, and effects."},
	{"id": &"audio", "title": "Audio", "categories": [&"audio"],
		"help": "Volumes and voices."},
]
## Menu fields an entry may carry besides its type, default, range and `doc`: `category` (required), `label` (the menu's
## name for it), `menu: false` (console-only: debug switches, tuning knobs, text a pad cannot edit), `step` (what one D-pad
## press moves a number), `percent: true` (a number the menu shows in per cent, 1 as 100 %), `exp: true` (the slider's travel and
## the D-pad's steps grow with the value, for a range of many times its default; `min` is a multiple of `step`, above 0), `unit`
## (shown after a number, such as `s`) and `reset_with` (a console-only entry the page's Defaults puts back together with the
## entry named). `arg` names the command-line option (after `--`) that sets the entry for one run: `<arg>=<value>`.

const ENTRIES: Dictionary = {
	&"pad_layout": {"type": TYPE_ENUM, "default": &"auto", "choices": [&"auto", &"xbox360", &"xbox_one", &"switch", &"playstation", &"generic"],
		"category": &"controls", "label": "Controller layout", "menu": false,
		"doc": "Which pad the button names and face-button positions follow: auto (guessed from the pad's name and GUID), xbox360, xbox_one, switch, playstation or generic. The Controller mapping page's first row cycles it (M10-T63)"},
	&"control_profile": {"type": TYPE_STRING, "default": "default", "pattern": "^[a-z0-9_]{1,32}$",
		"category": &"controls", "label": "Control profile", "menu": false,
		"doc": "Control profile applied at start-up and on change (console: controls list)"},
	&"mouse_sensitivity": {"type": TYPE_FLOAT, "default": 1.0, "min": 0.1, "max": 12.0,
		"category": &"controls", "label": "Mouse sensitivity", "step": 0.05, "percent": true, "exp": true,
		"doc": "How far the ship and the free look turn for the same mouse movement; higher is more sensitive"},
	&"mouse_look_ratio": {"type": TYPE_FLOAT, "default": 1.0, "min": 0.005, "max": 70.0,
		"category": &"controls", "label": "Free look's share of the mouse sensitivity", "menu": false, "reset_with": &"mouse_sensitivity",
		"doc": "The free look's mouse sensitivity as a multiple of mouse_sensitivity; other than 1 only when an older settings file had tuned the two apart"},
	&"invert_y": {"type": TYPE_BOOL, "default": false,
		"category": &"controls", "label": "Invert pitch (the ship)",
		"doc": "Turns the ship's nose the other way up and down, by the right stick and the mouse. Off: pull back and the nose goes up. On: pull back and it goes down. The free look has its own switch"},
	&"invert_look_y": {"type": TYPE_BOOL, "default": false,
		"category": &"controls", "label": "Invert free look (the camera)",
		"doc": "Turns the camera the other way up and down while you look around, by the right stick and the mouse; the ship is not affected. Off: push forward and the view goes up. On: push forward and it goes down"},
	&"stick_deadzone": {"type": TYPE_FLOAT, "default": 0.15, "min": 0.0, "max": 0.30,
		"category": &"controls", "label": "Stick deadzone", "step": 0.01, "percent": true,
		"doc": "Radial stick deadzone, rescaled so full deflection still reaches 1"},
	&"trigger_deadzone": {"type": TYPE_FLOAT, "default": 0.05, "min": 0.0, "max": 0.20,
		"category": &"controls", "label": "Trigger deadzone", "step": 0.01, "percent": true,
		"doc": "Trigger deadzone applied after rest calibration"},
	&"target_hold_s": {"type": TYPE_FLOAT, "default": 0.35, "min": 0.15, "max": 1.0,
		"category": &"controls", "label": "Target button hold time", "step": 0.05, "unit": "s",
		"doc": "Hold a target button this long to open the target menu; a shorter tap selects the nearest enemy"},
	&"interact_hold_s": {"type": TYPE_FLOAT, "default": 2.0, "min": 0.5, "max": 5.0,
		"category": &"controls", "label": "Interaction hold time", "step": 0.25, "unit": "s",
		"doc": "Hold the auto-track button this long to act on the targeted gate or bay; a tap still toggles auto-track"},
	&"assist_default": {"type": TYPE_BOOL, "default": true,
		"category": &"flight", "label": "Flight assist at start",
		"doc": "Flight assist state at spawn"},
	&"fuel_unlimited": {"type": TYPE_BOOL, "default": true,
		"category": &"flight", "label": "Unlimited fuel",
		"doc": "Reaction mass is never drawn down (the fuel gauge stays full); off = a finite tank that can run dry"},
	&"encounters_civilian": {"type": TYPE_BOOL, "default": true,
		"category": &"game", "label": "Civilian traffic",
		"doc": "Free flight from the menu has neutral ships passing through, and the station's docking queues and gate runs; the Free flight page remembers its choice here (M8-T28)"},
	&"encounters_allied": {"type": TYPE_BOOL, "default": true,
		"category": &"game", "label": "Allied patrols",
		"doc": "Free flight from the menu has allied Starfury patrols passing through; the Free flight page remembers its choice here (M8-T28)"},
	&"encounters_enemy": {"type": TYPE_BOOL, "default": true,
		"category": &"game", "label": "Enemy encounters",
		"doc": "Free flight from the menu has raids, with their carriers; the Free flight page remembers its choice here. All three switches off is an empty sky (M8-T28)"},
	&"free_flight_ship": {"type": TYPE_STRING, "default": "starfury_aurora", "pattern": "^[a-z0-9_]{1,64}$",
		"category": &"game", "label": "Free flight ship", "menu": false,
		"doc": "The ship free flight starts in: the Free flight page's Ship row and the pause menu's Change ship keep their choice here (`FreeFlightShips`); a ship not in that list flies the Starfury (M10-T98)"},
	&"free_flight_liveries": {"type": TYPE_STRING, "default": "", "pattern": "^([a-z0-9_]{1,64}=[a-z0-9_]{1,64}(,[a-z0-9_]{1,64}=[a-z0-9_]{1,64})*)?$",
		"category": &"game", "label": "Free flight liveries", "menu": false,
		"doc": "The livery picked in the ship list for each free-flight ship that has several, as hull=livery pairs (`FreeFlightLivery`); a Starfury's or Thunderbolt's is the wing the player leads; a ship not named here, or a livery it does not have, wears its usual one"},
	&"encounter_interval_s": {"type": TYPE_FLOAT, "default": 120.0, "min": 20.0, "max": 600.0,
		"category": &"game", "label": "Time between encounters", "step": 10.0, "unit": "s",
		"doc": "Sim seconds between free-flight encounters on average (each comes half an interval early to half late); read when encounters start (M5-T17)"},
	&"encounter_max_ships": {"type": TYPE_INT, "default": 60, "min": 4, "max": 80,
		"category": &"game", "label": "Encounter ship limit", "step": 2,
		"doc": "Most encounter ships in play at once, besides the player and their wing: an encounter that would pass it comes smaller, or waits when fewer than three fit; live"},
	&"friendly_fire": {"type": TYPE_BOOL, "default": true,
		"category": &"game", "label": "Friendly fire",
		"doc": "Bolts hurt any ship but their shooter, allies and the player included; off = only hostile ships (and buoys) take hits"},
	&"ram_damage": {"type": TYPE_BOOL, "default": true,
		"category": &"game", "label": "Ram damage",
		"doc": "Collisions hurt by the velocity change they cause (rams); off = ships still bounce but take no damage"},
	&"camera_default": {"type": TYPE_ENUM, "default": &"chase", "choices": [&"chase", &"cockpit"],
		"category": &"camera", "label": "Camera at start",
		"doc": "Camera mode at spawn"},
	&"chase_distance": {"type": TYPE_ENUM, "default": &"normal", "choices": [&"nearer", &"normal", &"farther"],
		"category": &"camera", "label": "Chase camera distance",
		"doc": "How far behind the ship the chase camera sits, in every ship"},
	&"camera_chase_smoothing_s": {"type": TYPE_FLOAT, "default": 0.0, "min": 0.0, "max": 0.5,
		"category": &"camera", "label": "Chase camera lag", "step": 0.05, "unit": "s",
		"doc": "Chase camera orientation lag, s; 0 = rigid mount locked to the ship"},
	&"pause_backdrop": {"type": TYPE_BOOL, "default": true,
		"category": &"camera", "label": "Moving camera while paused",
		"doc": "A slow figure-8 camera around your ship behind the pause menu; off = the frozen frame (M5-T42)"},
	&"pause_backdrop_loop_s": {"type": TYPE_FLOAT, "default": 30.0, "min": 10.0, "max": 120.0,
		"category": &"camera", "label": "Pause camera loop time", "step": 5.0, "unit": "s",
		"doc": "Seconds one loop of the pause menu's camera move takes (M5-T42)"},
	&"menu_text_size": {"type": TYPE_INT, "default": 24, "min": 18, "max": 36,
		"category": &"graphics", "label": "Menu and HUD text size", "step": 1, "arg": "--menu-text-size",
		"doc": "Size of the text in the menus and on the HUD: the font size in pixels of the menus' text; titles, headings and small lines grow and shrink with it, and so does the HUD's text, as much larger or smaller than at the default as the menus' is. On the command line, for one run: -- --menu-text-size=28; live"},
	&"particle_density": {"type": TYPE_FLOAT, "default": 1.0, "min": 0.0, "max": 1.0,
		"category": &"graphics", "label": "Spark and debris density", "step": 0.05, "percent": true,
		"doc": "How much of each spark and debris burst is thrown, 0 (none) to 1 (full); 0 costs nothing per frame (M3-T23)"},
	&"master_volume": {"type": TYPE_FLOAT, "default": 1.0, "min": 0.0, "max": 1.0,
		"category": &"audio", "label": "Master volume", "step": 0.05, "percent": true,
		"doc": "Gain of the Master audio bus, 0 (silent) to 1 (full); every other bus plays through it"},
	&"sfx_volume": {"type": TYPE_FLOAT, "default": 0.8, "min": 0.0, "max": 1.0,
		"category": &"audio", "label": "Effects volume", "step": 0.05, "percent": true,
		"doc": "Gain of the SFX audio bus, 0 (silent) to 1 (full)"},
	&"ui_volume": {"type": TYPE_FLOAT, "default": 0.8, "min": 0.0, "max": 1.0,
		"category": &"audio", "label": "Menu volume", "step": 0.05, "percent": true,
		"doc": "Gain of the UI audio bus (menu sounds), 0 (silent) to 1 (full)"},
	&"comms_volume": {"type": TYPE_FLOAT, "default": 0.8, "min": 0.0, "max": 1.0,
		"category": &"audio", "label": "Radio volume", "step": 0.05, "percent": true,
		"doc": "Gain of the Comms audio bus (radio chatter and its open and close clicks), 0 (silent) to 1 (full)"},
	&"engine_voice_cap": {"type": TYPE_INT, "default": 24, "min": 8, "max": 64,
		"category": &"audio", "label": "Engine voices", "step": 4,
		"doc": "Most engine voices heard at once (M5-T19): your own pods and RCS clusters first, then the nearest ships' pods; at least 8, so your Starfury always fits"},
	&"lens_flare": {"type": TYPE_BOOL, "default": true,
		"category": &"graphics", "label": "Lens flare",
		"doc": "Lens flare and glare from the star, hidden behind hulls (M3-T25)"},
	&"motion_blur": {"type": TYPE_BOOL, "default": true,
		"category": &"graphics", "label": "Motion blur",
		"doc": "Smear the stars and hulls on fast turns; off asks the renderer for nothing (M3-T25)"},
	&"motion_blur_strength": {"type": TYPE_FLOAT, "default": 0.5, "min": 0.0, "max": 1.0,
		"category": &"graphics", "label": "Motion blur strength", "step": 0.05, "percent": true,
		"doc": "How much of each frame's motion the blur smears, 0 (none) to 1 (the whole frame) (M3-T25)"},
	&"sparkle_guard": {"type": TYPE_BOOL, "default": true,
		"category": &"graphics", "label": "Calm distant hulls",
		"doc": "Take the blinking single bright pixels off hulls seen from a distance; lamps, bolts and stars keep their light"},
	&"shader_warmup": {"type": TYPE_BOOL, "default": true,
		"category": &"graphics", "label": "Shader warm-up", "menu": false,
		"doc": "Compile the menu's shaders before it shows and the scenario's behind the loading screen, so its first shots do not freeze (M9-T22); off only to measure without it"},
	&"chase_bolt_scale": {"type": TYPE_FLOAT, "default": 3.0, "min": 1.0, "max": 10.0,
		"category": &"camera", "label": "Bolt size in the chase view", "step": 0.5,
		"doc": "How much larger bolts are drawn in the chase view (the cockpit view always draws them true size)"},
	&"debug_text_size": {"type": TYPE_FLOAT, "default": 22.0, "min": 8.0, "max": 64.0,
		"category": &"hud", "label": "Debug text size", "menu": false, "step": 2.0,
		"doc": "Font size in pixels of the debug overlay text (1080p; it does not scale with the window)"},
	&"show_overlay": {"type": TYPE_BOOL, "default": false, "saved": false, "arg": "--show-overlay",
		"category": &"hud", "label": "Debug overlay", "menu": false,
		"doc": "Show the debug overlay, for this run only (also F3, or -- --show-overlay)"},
	&"scenario": {"type": TYPE_ENUM, "default": &"combat_sandbox", "choices": [&"combat_sandbox", &"free_flight", &"instructor_route", &"dogfight",
			&"ship_showcase", &"belt_showcase", &"station_launch", &"station_showcase", &"station_season_1", &"liner_dock",
			&"mass_driver_showcase"],
		"category": &"game", "label": "Scenario", "menu": false,
		"doc": "The scenario the game loads: the wave sandbox, free flight with the nav buoys, the instructor's route, the dogfight, the nine civilian hulls parked in view (M5-T16), the escort-sized asteroid belt ahead (M5-T29), a launch from Babylon 5's Cobra bay Alpha 3 with your wing (M7-T08), or that launch into the station's showcase with its traffic and the exterior tour (M7-T12), or the same with the station's season 1 defense grid, or a Primus with a mass driver beside an asteroid field over Epsilon III"},
	&"skip_front_end": {"type": TYPE_BOOL, "default": false,
		"category": &"game", "label": "Skip the front end", "menu": false,
		"doc": "Start straight in the scenario setting, without the front end (headless, console-script and --scenario= runs always do)"},
	&"target_menu_blur": {"type": TYPE_FLOAT, "default": 0.35, "min": 0.0, "max": 1.0,
		"category": &"hud", "label": "Target menu focus blur", "step": 0.05, "percent": true,
		"doc": "How far the view and HUD go out of focus while a radial menu is open (0 is off)"},
	&"show_hud": {"type": TYPE_BOOL, "default": true,
		"category": &"hud", "label": "Show HUD",
		"doc": "Show the combat HUD (target box, lead reticle, radar, gauges)"},
	&"hud_targeting_grid": {"type": TYPE_BOOL, "default": false,
		"category": &"hud", "label": "Targeting grid in the chase view",
		"doc": "Show the targeting grid in the chase view too (in the cockpit view it is on the console's octagon)"},
	&"hud_chase_opacity": {"type": TYPE_FLOAT, "default": 0.7, "min": 0.1, "max": 1.0,
		"category": &"hud", "label": "Gauge opacity in the chase view", "step": 0.05, "percent": true,
		"doc": "How opaque the corner gauges are in the chase view (the cockpit view always draws them fully)"},
	&"cockpit_light_energy": {"type": TYPE_FLOAT, "default": 1.0, "min": 0.0, "max": 8.0,  # M4-T30b (Q37): a subtler red cabin
		"category": &"graphics", "label": "Cockpit lamp", "menu": false, "step": 0.4,
		"doc": "Brightness of the cabin lamp that lights the cockpit frame in the first-person view (applies on the next spawn)"},
	&"hull_sheen": {"type": TYPE_FLOAT, "default": 0.25, "min": 0.0, "max": 1.0,
		"category": &"graphics", "label": "Hull sheen", "menu": false, "step": 0.05,
		"doc": "A clear coat over every ship's paint: the key star's highlight and a faint reflection of the nebula; 0 is flat paint (live)"},
	&"cabin_glow_level": {"type": TYPE_FLOAT, "default": 0.3, "min": 0.0, "max": 2.0,
		"category": &"graphics", "label": "Cabin glow", "menu": false, "step": 0.1,
		"doc": "How much red the cockpit glow adds in the canopy, seen from outside"},
	&"cabin_glow_view_m": {"type": TYPE_FLOAT, "default": 150.0, "min": 1.0, "max": 2000.0,
		"category": &"graphics", "label": "Cabin glow range", "menu": false, "step": 50.0,
		"doc": "How far off the cockpit glow can be seen, m (it fades over the last fifth)"},
	&"running_light_min_px": {"type": TYPE_FLOAT, "default": 1.0, "min": 0.5, "max": 12.0,
		"category": &"graphics", "label": "Running light size", "menu": false, "step": 0.5,
		"doc": "A running light is never smaller than this on screen, radius in pixels; past that it dims by the inverse square instead"},
	&"hud_velocity_marker": {"type": TYPE_BOOL, "default": false,
		"category": &"hud", "label": "Velocity marker in the world",
		"doc": "Also draw the prograde / retrograde marker in the world (it is only on screen when you fly near your nose); the drift sphere is always drawn"},
	# M6-T08
	&"hud_altitude_radii": {"type": TYPE_FLOAT, "default": 1.0, "min": 0.0, "max": 10.0,
		"category": &"hud", "label": "Altitude shown within", "menu": false, "step": 0.1,
		"doc": "The HUD shows the altitude while a body is the reference, or while the ship is within this many of the body's radii from its surface (M6-T08, Q6)"},
	&"reference_place_range_km": {"type": TYPE_FLOAT, "default": 1000.0, "min": 1.0, "max": 10000.0,
		"category": &"game", "label": "Station reference range", "menu": false, "step": 100,
		"doc": "How far the place the World falls with (the station) is heard as the HUD's reference, km, as a gate's broadcast is; beyond it the dominant body is the reference (M6-T08, Q6)"},
	&"physics_jitter_fix": {"type": TYPE_FLOAT, "default": 0.5, "min": 0.0, "max": 2.0,
		"category": &"graphics", "label": "Physics jitter fix", "menu": false, "step": 0.1,
		"doc": "Debug switch: Godot's physics jitter fix (Engine.physics_jitter_fix); 0 turns the frame-time smoothing off"},
	&"show_fps": {"type": TYPE_BOOL, "default": false,
		"category": &"hud", "label": "FPS counter", "menu": false,
		"doc": "Show the console FPS counter"},
	&"console_enabled": {"type": TYPE_BOOL, "default": true,
		"category": &"game", "label": "Debug console", "menu": false,
		"doc": "Allow the ` key to open the debug console"},
	&"console_pause_on_open": {"type": TYPE_BOOL, "default": false,
		"category": &"game", "label": "Pause when the console opens", "menu": false,
		"doc": "Pause the game while the console is open"},
	&"ai_think_rate": {"type": TYPE_BOOL, "default": true,
		"category": &"game", "label": "AI think rate", "menu": false,
		"doc": "AI ships far from the player think at ai_think_far_hz and hold their last command between (M4-T04); off = every AI ship thinks every tick"},
	&"ai_think_near_m": {"type": TYPE_FLOAT, "default": 2000.0, "min": 0.0, "max": 100000.0,
		"category": &"game", "label": "AI near distance", "menu": false, "step": 1000,
		"doc": "AI ships within this distance of the player think every tick; farther ones (and every one with no player alive) think at ai_think_far_hz"},
	&"ai_think_far_hz": {"type": TYPE_FLOAT, "default": 20.0, "min": 1.0, "max": 60.0,
		"category": &"game", "label": "AI far think rate", "menu": false, "step": 1,
		"doc": "How often a far AI ship thinks, Hz, on staggered physics ticks (20 = every third tick at 60 Hz)"},
	&"ai_nearest_k": {"type": TYPE_INT, "default": 12, "min": 0, "max": 64,
		"category": &"game", "label": "AI nearest contacts", "menu": false, "step": 1,
		"doc": "An AI ship scores, avoids and checks its fire lane against its nearest this many contacts (M4-T04); when that cuts any, the nearest hostile ship, its target, wing, objective and latest attacker are kept too; 0 = every contact"},
	# M4-T09
	&"ai_nearest_static_k": {"type": TYPE_INT, "default": 4, "min": 0, "max": 32,
		"category": &"game", "label": "AI nearest rocks", "menu": false, "step": 1,
		"doc": "An AI ship avoids its nearest this many rocks and mines within 5 km (M4-T09); they are never among its contacts; 0 = none"},
	# M4-T11, by size on screen since M7-T26
	&"far_ship_dot_px": {"type": TYPE_FLOAT, "default": 2.0, "min": 0.5, "max": 16.0,
		"category": &"graphics", "label": "Far ship dot size", "menu": false, "step": 0.5,
		"doc": "An AI ship whose bounding radius covers fewer pixels than this is drawn as a dot: no hull, plumes or markers (M4-T11, M7-T26); nearer it keeps its mesh, whose own levels of detail thin it out; it shows its mesh again a tenth inside"},
	# M4-T18
	&"perf_threads": {"type": TYPE_INT, "default": 0, "min": 0, "max": 64,
		"category": &"game", "label": "Native threads", "menu": false, "step": 1,
		"doc": "Worker threads for the native core's per-ship passes, the brains and the flight step (M4-T18): 0 = as many threads as the machine has performance cores, 1 = the main thread alone; outputs are the same bits whatever the count; live"},
	# M4-T30a
	&"ambient_level": {"type": TYPE_FLOAT, "default": 0.1, "min": 0.0, "max": 2.0,
		"category": &"graphics", "label": "Ambient light", "step": 0.1,
		"doc": "The environment's ambient light, white at this energy: what the textured meshes and every other lit surface get on every side (M4-T30a, live)"},  # 0.1 since M5-T39: the show's darker shadows
	# M5-T40
	&"texture_detail": {"type": TYPE_ENUM, "default": &"high", "choices": [&"low", &"high"],
		"category": &"graphics", "label": "Texture detail",
		"doc": "Which texture set the ships and the station wear (M5-T40, M7-T24): high = the full surface (seams, hatches, ribs, plating toned plate by plate, the station's raised panels; the default), low = the major seams alone, at the same resolution. The meshes are the same. A hull with one set ignores it; live (hulls already in the scene swap their maps)"},
	# M4-T38
	&"anti_aliasing": {"type": TYPE_ENUM, "default": &"smaa", "choices": [&"off", &"fxaa", &"smaa", &"msaa_2x", &"msaa_4x", &"taa"],
		"category": &"graphics", "label": "Anti-aliasing",
		"doc": "Anti-aliasing of the 3D view (M4-T38): off, fxaa, smaa (edge detection, the default), msaa_2x or msaa_4x (geometry edges only), taa (temporal: the smoothest edges, but thin moving things soften and the bolts draw opaque so they carry their motion); live"},
	&"contact_shadows": {"type": TYPE_BOOL, "default": false,
		"category": &"graphics", "label": "Contact shadows",
		"doc": "Screen-space contact shadows from the star (Godot 4.8): small shadows where craft and hull details meet the surface they stand on, past what the shadow map catches; only what is on screen casts one; live"},
	&"capital_shadows": {"type": TYPE_ENUM, "default": &"near", "choices": [&"off", &"near", &"all", &"far_mesh", &"craft"],
		"category": &"graphics", "label": "Capital ship shadows",
		"doc": "Which ships cast the star's shadow, beside Babylon 5: off = none (for a slow graphics card), near = the capital ships close enough to be drawn in full, on themselves and on each other (the default), all = the far capitals too, far_mesh = every capital, but by a simpler shape (the cheap form), craft = all and the small craft; live"},
	# M4-T21
	&"tier_radius_m": {"type": TYPE_FLOAT, "default": 10000.0, "min": 0.0, "max": 200000.0,
		"category": &"game", "label": "Tier radius", "menu": false, "step": 2000,
		"doc": "AI fighters and capitals farther than this from the player leave Jolt and the scene's processing and fly as native core rows at tier_hz (the low-attention tier, M4-T21); within it they are promoted back onto their bodies exactly; demotion happens 10 % beyond it. 0 = off, every ship in Jolt; live. On at 10000 since M4-T23 (tier ships drawn, on the radar and targetable)"},
	&"tier_hz": {"type": TYPE_FLOAT, "default": 20.0, "min": 1.0, "max": 60.0,
		"category": &"game", "label": "Tier rate", "menu": false, "step": 1,
		"doc": "How often a low-attention tier row's forces are recomputed from its held command (M4-T21); its pose still advances every tick; live"},
	# M4-T22
	&"tier_brain_hz": {"type": TYPE_FLOAT, "default": 3.0, "min": 1.0, "max": 20.0,
		"category": &"game", "label": "Tier brain rate", "menu": false, "step": 0.2,
		"doc": "How often a low-attention tier fighter's brain thinks, on the same contacts as the near brains inside the AI step (M4-T22; 3 since fix round 2: the cheapest rate in the section's 2 to 5 Hz whose fights still match full fidelity, since at 2 the raiders lose half their hits); its command is held between thinks; live"},
	# M4-T24
	&"sim_step": {"type": TYPE_ENUM, "default": &"threaded", "choices": [&"delayed", &"threaded"],
		"category": &"game", "label": "Simulation step", "menu": false,
		"doc": "Where the AI step (the native brains' batch: perception, thinks, avoidance, the hosted drivers' think rate, the commands into the rows) runs (M4-T24, Q53): threaded = on a worker thread from -9, its results handed over one tick later, so the frame and the player's input never wait on it; delayed = the same one-tick handover on the main thread (the threaded step's reference, bit for bit); live. M4-T37 removed the single-thread inline step (Q67)"},
	&"perf_step_threads": {"type": TYPE_INT, "default": 1, "min": 0, "max": 64,
		"category": &"game", "label": "AI step threads", "menu": false, "step": 1,
		"doc": "Threads the AI step's job runs its brains' pass on (M4-T24): 1 = the step's worker thread alone (the default: the job never queues the main thread's passes behind its chunks), n = a pool of its own with n threads, 0 = the core's pool (perf_threads), shared with the main thread's passes; live"},
	&"physics_max_steps_per_frame": {"type": TYPE_INT, "default": 3, "min": 1, "max": 8,
		"category": &"game", "label": "Catch-up ticks", "menu": false, "step": 1,
		"doc": "Physics ticks one frame may run to catch up (Engine.max_physics_steps_per_frame; Godot's default is 8): past the cap a slow tick lowers the simulation rate instead of the frame rate (M4-T24, refactor finding 15); live"},
	# M4-T40
	&"upscaler": {"type": TYPE_ENUM, "default": &"native", "choices": [&"native", &"bilinear", &"fsr1", &"fsr2"],
		"category": &"graphics", "label": "Upscaler",
		"doc": "How the 3D view is rendered and enlarged to the window (M4-T40): native (the window's own size, the default: FSR 2.2 measured dearer than native on the RX 6950 XT), bilinear, fsr1 (FSR 1.0, spatial, with fsr_sharpness) or fsr2 (FSR 2.2, temporal, its own anti-aliasing: anti_aliasing is held off while it is on). The HUD stays at the window's size; no frame generation; live"},
	&"upscale_preset": {"type": TYPE_ENUM, "default": &"quality", "choices": [&"native", &"quality", &"balanced", &"performance", &"ultra_performance", &"custom"],
		"category": &"graphics", "label": "Render resolution",
		"doc": "The 3D view's internal resolution for bilinear, fsr1 and fsr2 (M4-T40): native 1.0, quality 0.67 (the default), balanced 0.59, performance 0.5, ultra_performance 0.33 of the window's height, or custom (upscale_custom_scale); ignored when upscaler is native; live"},
	&"upscale_custom_scale": {"type": TYPE_FLOAT, "default": 0.75, "min": 0.33, "max": 1.0,
		"category": &"graphics", "label": "Custom render scale", "menu": false, "step": 0.01,
		"doc": "The 3D view's share of the window's height when upscale_preset is custom (M4-T40); live"},
	&"fsr_sharpness": {"type": TYPE_FLOAT, "default": 0.2, "min": 0.0, "max": 2.0,
		"category": &"graphics", "label": "FSR softness", "step": 0.1,
		"doc": "FSR's sharpening, for fsr1 and fsr2 (M4-T40): Godot's scale, 0 the sharpest, 2 the softest; live"},
	# M9-T23
	&"adaptive_resolution": {"type": TYPE_BOOL, "default": true,
		"category": &"graphics", "label": "Adaptive resolution",
		"doc": "The 3D view's render scale drops, down to half the window's height, when frames miss the display's frame time (at most 60 Hz's), and comes back with headroom (M9-T23, Q11): FSR 1.0 under native, the player's upscaler under a bilinear or fsr1 preset, held under fsr2. A fast GPU stays at its preset; the HUD stays at the window's size; live"},
}

## Keys that were renamed: old name -> current name. `Settings.revert` reads a saved file's old key when the current
## one is absent, and the next `save` writes only the current name.
## (The D-pad yaw ramp, `yaw_ramp_s` and before it `roll_ramp_s`, went with M3-T15: the stick yaws now. `revert` reads
## only schema keys, so a saved file's old line is ignored and dropped on the next `save`.)
const RENAMED: Dictionary = {}

## Settings that became several: a saved value of the old key loads into each new one (M8-T28). The old key may live on for part of
## what it did: `invert_y` turned the free look too, so a file from before `invert_look_y` keeps the look it had.
const SPLIT: Dictionary = {&"encounters": [&"encounters_civilian", &"encounters_allied", &"encounters_enemy"],
		&"invert_y": [&"invert_look_y"]}

## Settings removed with the old paths (M4-T37, Q67) or the old stations: `Settings.revert` reads only schema keys, so a saved file that still
## holds one of these loads without it, and the next `save` drops it.
const RETIRED: Array[StringName] = [&"perf_native_weapons", &"perf_native_brains", &"perf_native_commands",
		&"perf_native_driver_step", &"perf_native_flight", &"perf_batch_owns_ships", &"perf_native_sweep_cells",
		&"perf_ram_contact_columns", &"perf_ram_sweep_cull", &"perf_native_ram_contacts", &"perf_targeting_on_read",
		&"collision_layers", &"far_ship_interpolation_off", &"ship_contact_monitor", &"perf_core_event_columns",
		&"perf_core_body_direct", &"perf_native_selection_check", &"perf_native_bolt_sync", &"perf_native_bolt_rows",
		&"perf_native", &"perf_native_core", &"station_model"]

## Choices removed from a setting: key -> {old choice -> what a saved file's old choice loads as} (M4-T37: the inline step).
const RETIRED_VALUES: Dictionary = {&"sim_step": {&"inline": &"threaded"}}

## Defaults that have changed: key -> [the version of the defaults that changed it, the old default]. A file holds every setting, chosen or
## not, so in one from before that version the old default loads as the new one. A file saved since keeps it: there it was chosen.
const DEFAULTS_VERSION: int = 1
const OLD_DEFAULTS: Dictionary = {&"encounter_max_ships": [1, 24]}

const _TRUE_WORDS: PackedStringArray = ["true", "on", "1", "yes"]
const _FALSE_WORDS: PackedStringArray = ["false", "off", "0", "no"]


func keys() -> Array[StringName]:
	var out: Array[StringName] = []
	for key: StringName in ENTRIES.keys():
		out.append(key)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


func has_key(key: StringName) -> bool:
	return ENTRIES.has(key)


## `value` as a saved file's `key` loads: a removed choice (see `RETIRED_VALUES`) becomes its replacement, anything else stays.
func retired_value(key: StringName, value: Variant) -> Variant:
	var removed: Dictionary = RETIRED_VALUES.get(key, {})
	if (typeof(value) == TYPE_STRING or typeof(value) == TYPE_STRING_NAME) and removed.has(StringName(value)):
		return removed[StringName(value)]
	return value


## `value` as `key` loads from a file saved with version `saved` of the defaults (see `OLD_DEFAULTS`).
func current_default(key: StringName, value: Variant, saved: int) -> Variant:
	var old: Array = OLD_DEFAULTS.get(key, [])
	return get_default(key) if not old.is_empty() and saved < int(old[0]) and value == old[1] else value


## What a saved file that measured something another way loads as, by today's keys: the two mouse settings from before
## `mouse_sensitivity`, so that both keep their feel. `saved` holds the file's values by key; empty when it has nothing to convert.
func converted(saved: Dictionary) -> Dictionary:
	if saved.has(&"mouse_sensitivity") or not (saved.has(MouseFeel.OLD_FULL_RATE) or saved.has(MouseFeel.OLD_LOOK_GAIN)):
		return {}
	return MouseFeel.from_old_settings(saved.get(MouseFeel.OLD_FULL_RATE), saved.get(MouseFeel.OLD_LOOK_GAIN))


## Former names of `key` (see `RENAMED`).
func old_names(key: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for old: StringName in RENAMED.keys():
		if RENAMED[old] == key:
			out.append(old)
	for old: StringName in SPLIT.keys():
		if (SPLIT[old] as Array).has(key):
			out.append(old)
	return out


func get_entry(key: StringName) -> Dictionary:
	return ENTRIES.get(key, {})


## The group `key` is listed under in the settings menu.
func category_of(key: StringName) -> StringName:
	return StringName(get_entry(key).get("category", &""))


## False for the entries that stay console-only.
func is_menu(key: StringName) -> bool:
	return bool(get_entry(key).get("menu", true))


## The menu's name for `key`; the key itself, spaced out, when the entry gives none.
func label_of(key: StringName) -> String:
	return String(get_entry(key).get("label", String(key).replace("_", " ").capitalize()))


## The console-only keys the settings page's Defaults puts back together with `key` (`reset_with`).
func reset_with(key: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for other: StringName in ENTRIES.keys():
		if get_entry(other).get("reset_with", &"") == key:
			out.append(other)
	return out


## What one D-pad press moves a number setting: the entry's `step`, else a twentieth of the range (a whole number for ints).
func step_of(key: StringName) -> float:
	var entry: Dictionary = get_entry(key)
	if entry.has("step"):
		return float(entry["step"])
	var type: int = get_type(key)
	if type != TYPE_FLOAT and type != TYPE_INT:
		return 0.0
	var step: float = (float(entry["max"]) - float(entry["min"])) / 20.0
	return maxf(1.0, roundf(step)) if type == TYPE_INT else step


## The keys the menu lists (all of them, or those of one `category`), in the order ENTRIES declares them.
func menu_keys(category: StringName = &"") -> Array[StringName]:
	var out: Array[StringName] = []
	for key: StringName in ENTRIES.keys():
		if is_menu(key) and (category == &"" or category_of(key) == category):
			out.append(key)
	return out


func get_type(key: StringName) -> int:
	return int(get_entry(key).get("type", TYPE_NIL))


func get_default(key: StringName) -> Variant:
	return get_entry(key).get("default")


func get_choices(key: StringName) -> Array:
	return get_entry(key).get("choices", [])


## False for an entry that lives for one run: never written to the file, and a value found there is ignored.
func is_saved(key: StringName) -> bool:
	return bool(get_entry(key).get("saved", true))


## The settings the command-line options in `args` ask for: key -> the text given. A bool's bare option means on.
func from_args(args: PackedStringArray) -> Dictionary[StringName, String]:
	var out: Dictionary[StringName, String] = {}
	for key: StringName in ENTRIES.keys():
		var option: String = String(get_entry(key).get("arg", ""))
		for arg: String in args:
			if not option.is_empty() and arg.begins_with(option + "="):
				out[key] = arg.trim_prefix(option + "=")
			elif arg == option and get_type(key) == TYPE_BOOL:
				out[key] = "on"
	return out


## Human-readable type/range, e.g. "float 0.0..0.3" or "enum chase|cockpit".
func describe(key: StringName) -> String:
	var entry: Dictionary = get_entry(key)
	if entry.is_empty():
		return "unknown"
	match int(entry["type"]):
		TYPE_BOOL:
			return "bool"
		TYPE_FLOAT:
			return "float %s..%s" % [entry["min"], entry["max"]]
		TYPE_INT:
			return "int %s..%s" % [entry["min"], entry["max"]]
		TYPE_ENUM:
			return "enum " + "|".join(PackedStringArray(entry["choices"]))
		TYPE_STRING:
			return "string " + String(entry["pattern"])
	return type_string(int(entry["type"]))


## Validates (and coerces where lossless, e.g. int -> float) a typed value.
## Returns {"ok": bool, "value": Variant, "error": String}.
func validate(key: StringName, value: Variant) -> Dictionary:
	var entry: Dictionary = get_entry(key)
	if entry.is_empty():
		return _fail("unknown setting '%s'" % key)
	match int(entry["type"]):
		TYPE_BOOL:
			if typeof(value) != TYPE_BOOL:
				return _fail("%s expects a bool, got %s" % [key, type_string(typeof(value))])
			return _ok(value)
		TYPE_FLOAT:
			if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
				return _fail("%s expects a float, got %s" % [key, type_string(typeof(value))])
			var f: float = float(value)
			if is_nan(f) or f < float(entry["min"]) or f > float(entry["max"]):
				return _fail("%s must be in %s..%s, got %s" % [key, entry["min"], entry["max"], f])
			return _ok(f)
		TYPE_INT:
			if typeof(value) != TYPE_INT and not (typeof(value) == TYPE_FLOAT and float(value) == floorf(float(value))):
				return _fail("%s expects a whole number, got %s" % [key, str(value)])
			var i: int = int(value)
			if i < int(entry["min"]) or i > int(entry["max"]):
				return _fail("%s must be in %s..%s, got %s" % [key, entry["min"], entry["max"], i])
			return _ok(i)
		TYPE_ENUM:
			if typeof(value) != TYPE_STRING and typeof(value) != TYPE_STRING_NAME:
				return _fail("%s expects one of %s" % [key, describe(key).trim_prefix("enum ")])
			var name := StringName(value)
			if not (entry["choices"] as Array).has(name):
				return _fail("%s expects one of %s, got '%s'" % [key, describe(key).trim_prefix("enum "), name])
			return _ok(name)
		TYPE_STRING:
			if typeof(value) != TYPE_STRING and typeof(value) != TYPE_STRING_NAME:
				return _fail("%s expects text, got %s" % [key, type_string(typeof(value))])
			var text := String(value)
			var pattern := RegEx.create_from_string(String(entry["pattern"]))
			if pattern.search(text) == null:
				return _fail("%s must match %s, got '%s'" % [key, entry["pattern"], text])
			return _ok(text)
	return _fail("%s has an unsupported schema type" % key)


## Parses console/config text into a typed value, then validates it.
func parse(key: StringName, text: String) -> Dictionary:
	var entry: Dictionary = get_entry(key)
	if entry.is_empty():
		return _fail("unknown setting '%s'" % key)
	var t := text.strip_edges()
	match int(entry["type"]):
		TYPE_BOOL:
			var lower := t.to_lower()
			if _TRUE_WORDS.has(lower):
				return _ok(true)
			if _FALSE_WORDS.has(lower):
				return _ok(false)
			return _fail("%s expects true/false/on/off/1/0, got '%s'" % [key, t])
		TYPE_FLOAT:
			if not t.is_valid_float():
				return _fail("%s expects a number, got '%s'" % [key, t])
			return validate(key, t.to_float())
		TYPE_INT:
			if not t.is_valid_int():
				return _fail("%s expects a whole number, got '%s'" % [key, t])
			return validate(key, t.to_int())
		TYPE_ENUM:
			return validate(key, StringName(t.to_lower()))
		TYPE_STRING:
			return validate(key, t)
	return _fail("%s has an unsupported schema type" % key)


func _ok(value: Variant) -> Dictionary:
	return {"ok": true, "value": value, "error": ""}


func _fail(message: String) -> Dictionary:
	return {"ok": false, "value": null, "error": message}


## The group a category belongs to (an id of `GROUPS`), or &"" when it falls in none.
static func group_of_category(category: StringName) -> StringName:
	for group: Dictionary in GROUPS:
		if (group["categories"] as Array).has(category):
			return group["id"]
	return &""


## The pages the group `group_id` links to (`{id, title, help}`), empty for a group with settings alone.
static func pages_of_group(group_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for group: Dictionary in GROUPS:
		if group["id"] == group_id:
			out.assign(group.get("pages", []))
	return out


## The categories of the group `group_id`, in the order the group lists them; empty for an unknown group.
static func categories_of_group(group_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for group: Dictionary in GROUPS:
		if group["id"] == group_id:
			out.assign(group["categories"])
	return out
