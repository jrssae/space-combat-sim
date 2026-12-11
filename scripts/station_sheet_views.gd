class_name StationSheetViews
extends RefCounted
## The station look sheet's camera views and their named sets, kept apart from the node that photographs them.

## Each view: a name, then the camera and its aim in the station frame of docs/assets-station.md (z aft from the bow tip, x to
## starboard, y up) and the field of view; or a `far` distance in km for `far view station`.
## A view with `glint` [point, normal] in the station frame turns the key star so its mirror image off that surface meets the camera:
## the sun's specular highlight across the plating (metal, not plastic).
const VIEWS: Array[Dictionary] = [
	{"name": "bay_50m", "at": Vector3(300.0, -55.0, 1085.0), "aim": Vector3(243.0, 0.0, 1150.0), "fov": 62.0},
	{"name": "bay_glint_50m", "at": Vector3(292.0, 22.0, 1110.0), "aim": Vector3(243.0, 0.0, 1150.0), "fov": 62.0,
			"glint": [Vector3(243.0, 0.0, 1170.0), Vector3(1.0, 0.0, 0.0)]},
	{"name": "bay_head_60m", "at": Vector3(345.0, 45.0, 615.0), "aim": Vector3(300.0, 0.0, 720.0), "fov": 62.0},
	{"name": "bay_doors_50m", "at": Vector3(287.0, 16.0, 1118.0), "aim": Vector3(239.0, 0.0, 1160.0), "fov": 62.0},
	{"name": "aperture_50m", "at": Vector3(40.0, -45.0, 420.0), "aim": Vector3(0.0, 0.0, 495.0), "fov": 62.0},
	{"name": "aperture_150m", "at": Vector3(150.0, -110.0, 340.0), "aim": Vector3(0.0, 0.0, 500.0), "fov": 60.0},
	{"name": "band_200m", "at": Vector3(560.0, -300.0, 1860.0), "aim": Vector3(0.0, 0.0, 2150.0), "fov": 60.0},
	{"name": "band_glint_50m", "at": Vector3(395.0, 240.0, 1990.0), "aim": Vector3(361.0, 208.0, 2040.0), "fov": 62.0,
			"glint": [Vector3(361.0, 208.0, 2060.0), Vector3(0.866, 0.5, 0.0)]},
	{"name": "grazing_1km", "at": Vector3(760.0, 330.0, 600.0), "aim": Vector3(0.0, 120.0, 3200.0), "fov": 50.0,
			"glint": [Vector3(295.0, 295.0, 2600.0), Vector3(0.707, 0.707, 0.0)]},
	{"name": "1km", "at": Vector3(700.0, 380.0, 700.0), "aim": Vector3(0.0, 0.0, 1500.0), "fov": 55.0},
	{"name": "10km", "far": 10.0},
	{"name": "100km", "far": 100.0},
]
## M7-T25's `t25` (the main docking bay rebuilt to the STL with an 80 m mouth: bow on, three-quarter, the mouth close and inside, the
## doors open onto the black void, the lower hatch, the ring), `t25tunnel` (the mouth close up: its red-lit grey plating) and
## `t32` (the cargo bay in the same metal: outside its throat, inside looking in and out), `t25seq` (live: a civilian docks through the opening doors, then
## one undocks; each frame taken when the traffic reaches a stage). M7-T19's sets (`views=<set>`): `t19` the cost views (from a Cobra bay, the aperture, 1 km, 10 km, 1 000 km), `fly` a pass along
## the station's underside about 200 m off the hull from the bow to the reactor (section joins and levels of detail), `doors` the
## Cobra-bay doors close up (the near-only props); M7-T05's `t05` (the docking bay), `cargo`, `strip` and `markers` (every hardpoint
## as a ball); M7-T21's `t21` (the creased arm and the roofed cargo bay); M7-T22's `t22` (the spine and command section). The
## default set is T04's look sheet.
const VIEW_SETS: Dictionary = {
	# M7-T18's final A/B sheet: today (the lights off) and the lights as approved, from a Cobra bay, the bow's docking ring, the Cobra
	# arms, 1 km and 10 km, and the night side (the key star off).
	"t18final": [
		{"name": "bay_50m_today", "at": Vector3(300.0, -55.0, 1085.0), "aim": Vector3(243.0, 0.0, 1150.0), "fov": 62.0, "lights": "off"},
		{"name": "bay_50m_new", "at": Vector3(300.0, -55.0, 1085.0), "aim": Vector3(243.0, 0.0, 1150.0), "fov": 62.0, "lights": "on"},
		{"name": "bow_today", "at": Vector3(330.0, 70.0, 130.0), "aim": Vector3(0.0, 10.0, 500.0), "fov": 45.0, "lights": "off"},
		{"name": "bow_new", "at": Vector3(330.0, 70.0, 130.0), "aim": Vector3(0.0, 10.0, 500.0), "fov": 45.0, "lights": "on"},
		{"name": "arms_today", "at": Vector3(640.0, -120.0, 1180.0), "aim": Vector3(0.0, 0.0, 1060.0), "fov": 62.0, "lights": "off"},
		{"name": "arms_new", "at": Vector3(640.0, -120.0, 1180.0), "aim": Vector3(0.0, 0.0, 1060.0), "fov": 62.0, "lights": "on"},
		{"name": "1km_today", "at": Vector3(700.0, 380.0, 700.0), "aim": Vector3(0.0, 0.0, 1500.0), "fov": 55.0, "lights": "off"},
		{"name": "1km_new", "at": Vector3(700.0, 380.0, 700.0), "aim": Vector3(0.0, 0.0, 1500.0), "fov": 55.0, "lights": "on"},
		{"name": "10km_today", "far": 10.0, "lights": "off"},
		{"name": "10km_new", "far": 10.0, "lights": "on"},
		{"name": "night_arms_today", "at": Vector3(640.0, -120.0, 1180.0), "aim": Vector3(0.0, 0.0, 1060.0), "fov": 62.0, "lights": "off",
				"night": true},
		{"name": "night_arms_new", "at": Vector3(640.0, -120.0, 1180.0), "aim": Vector3(0.0, 0.0, 1060.0), "fov": 62.0, "lights": "on",
				"night": true},
		{"name": "night_1km_today", "at": Vector3(700.0, 380.0, 700.0), "aim": Vector3(0.0, 0.0, 1500.0), "fov": 55.0, "lights": "off",
				"night": true},
		{"name": "night_1km_new", "at": Vector3(700.0, 380.0, 700.0), "aim": Vector3(0.0, 0.0, 1500.0), "fov": 55.0, "lights": "on",
				"night": true},
	],
	"t19": [
		{"name": "bay_50m", "at": Vector3(300.0, -55.0, 1085.0), "aim": Vector3(243.0, 0.0, 1150.0), "fov": 62.0},
		{"name": "aperture_50m", "at": Vector3(40.0, -45.0, 420.0), "aim": Vector3(0.0, 0.0, 495.0), "fov": 62.0},
		{"name": "1km", "at": Vector3(700.0, 380.0, 700.0), "aim": Vector3(0.0, 0.0, 1500.0), "fov": 55.0},
		{"name": "10km", "far": 10.0},
		{"name": "1000km", "far": 1000.0},
	],
	"doors": [
		{"name": "bay_doors_50m", "at": Vector3(287.0, 16.0, 1118.0), "aim": Vector3(239.0, 0.0, 1160.0), "fov": 62.0},
		{"name": "bay_doors_20m", "at": Vector3(262.0, 4.0, 1140.0), "aim": Vector3(239.0, 0.0, 1160.0), "fov": 62.0},
		{"name": "bay_doors_300m", "at": Vector3(520.0, -120.0, 1000.0), "aim": Vector3(243.0, 0.0, 1150.0), "fov": 50.0},
	],
	# M7-T05: the docking bay beside the maintainer's six references (bow on, the mouth from the side and close, the tunnel looking
	# in, the inner airlock, the lower hatch), lit from aft where the light would flood the tunnel; then every hardpoint as a marker.
	"t05": [
		{"name": "bay_bow_on", "at": Vector3(0.0, 10.0, -170.0), "aim": Vector3(0.0, 0.0, 470.0), "fov": 38.0},
		{"name": "bay_bow_on_lit_aft", "at": Vector3(0.0, 10.0, -170.0), "aim": Vector3(0.0, 0.0, 470.0), "fov": 38.0, "sun": "aft"},
		{"name": "bay_mouth_side", "at": Vector3(-115.0, 25.0, 370.0), "aim": Vector3(0.0, -5.0, 462.0), "fov": 55.0},
		{"name": "bay_mouth_close", "at": Vector3(18.0, 8.0, 392.0), "aim": Vector3(0.0, 0.0, 470.0), "fov": 62.0, "sun": "aft"},
		{"name": "bay_tunnel_in", "at": Vector3(0.0, 4.0, 470.0), "aim": Vector3(0.0, 0.0, 640.0), "fov": 72.0, "sun": "aft"},
		{"name": "bay_airlock", "at": Vector3(0.0, 0.0, 598.0), "aim": Vector3(0.0, 0.0, 640.0), "fov": 72.0, "sun": "aft"},
		{"name": "bay_lower_hatch", "at": Vector3(70.0, -190.0, 330.0), "aim": Vector3(0.0, -70.0, 468.0), "fov": 55.0},
	],
	# M7-T05 phase B: the cargo bay (zero-gravity) between the forks, and a strip at 50 m round the places Q2 asks to hold up close
	# (a door open to show the launch hall, the doors closed, the command section's windows and compartments).
	"cargo": [
		{"name": "cargo_bay_high", "at": Vector3(95.0, 470.0, 340.0), "aim": Vector3(0.0, 335.0, 455.0), "fov": 58.0},
		{"name": "cargo_bay_slot", "at": Vector3(18.0, 372.0, 250.0), "aim": Vector3(0.0, 345.0, 460.0), "fov": 60.0, "sun": "aft"},
		{"name": "cargo_bay_hold", "at": Vector3(260.0, 520.0, -900.0), "aim": Vector3(0.0, 340.0, 200.0), "fov": 50.0},
	],
	"strip": [
		{"name": "strip_door_open_45m", "at": Vector3(38.0, 272.0, 1050.0), "aim": Vector3(0.0, 232.0, 1102.0), "fov": 62.0,
				"open_door": 3},
		{"name": "strip_hall_through_door", "at": Vector3(4.0, 262.0, 1085.0), "aim": Vector3(0.0, 212.0, 1101.5), "fov": 72.0,
				"open_door": 3},
		{"name": "strip_doors_50m", "at": Vector3(-48.0, 282.0, 1030.0), "aim": Vector3(0.0, 238.0, 1105.0), "fov": 62.0},
		{"name": "strip_windows_50m", "at": Vector3(215.0, 432.0, 820.0), "aim": Vector3(165.0, 424.0, 870.0), "fov": 62.0},
		{"name": "strip_compartment_50m", "at": Vector3(45.0, 500.0, 735.0), "aim": Vector3(0.0, 452.0, 780.0), "fov": 62.0},
		{"name": "strip_main_docking_bay_50m", "at": Vector3(30.0, 15.0, 400.0), "aim": Vector3(0.0, 0.0, 465.0), "fov": 62.0},
		{"name": "strip_cargo_bay_50m", "at": Vector3(14.0, 350.0, 375.0), "aim": Vector3(0.0, 340.0, 460.0), "fov": 62.0},
	],
	# M8-T02: the sawtooth Cobra-bay doors from outside: door 3 shut, half open and open, then the row caught mid-ripple.
	"t02": [
		{"name": "door_closed", "at": Vector3(4.0, 259.0, 1110.0), "aim": Vector3(0.0, 236.5, 1101.5), "fov": 60.0, "up": Vector3(0.0, 0.0, -1.0),
				"doors": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]},
		{"name": "door_half", "at": Vector3(4.0, 259.0, 1110.0), "aim": Vector3(0.0, 236.5, 1101.5), "fov": 60.0, "up": Vector3(0.0, 0.0, -1.0),
				"doors": [0.0, 0.0, 0.5, 0.0, 0.0, 0.0]},
		{"name": "door_open", "at": Vector3(4.0, 259.0, 1110.0), "aim": Vector3(0.0, 236.5, 1101.5), "fov": 60.0, "up": Vector3(0.0, 0.0, -1.0),
				"doors": [0.0, 0.0, 1.0, 0.0, 0.0, 0.0]},
		{"name": "row_ripple", "at": Vector3(58.0, 298.0, 1113.0), "aim": Vector3(0.0, 236.5, 1113.0), "fov": 60.0,
				"doors": [1.0, 0.8, 0.6, 0.4, 0.2, 0.0]},
	],
	# M7-T21: the Cobra arm's creased section and its door strip between the creases, a door open onto the halls, and the roofed
	# cargo bay from outside and looking in down its throat.
	"t21": [
		{"name": "arm_doors_50m", "at": Vector3(-48.0, 282.0, 1030.0), "aim": Vector3(0.0, 238.0, 1105.0), "fov": 62.0},
		{"name": "arm_side", "at": Vector3(95.0, 270.0, 1060.0), "aim": Vector3(10.0, 228.0, 1120.0), "fov": 55.0},
		{"name": "arm_door_open_45m", "at": Vector3(38.0, 272.0, 1050.0), "aim": Vector3(0.0, 232.0, 1102.0), "fov": 62.0,
				"open_door": 3},
		{"name": "arm_halls_through_door", "at": Vector3(4.0, 262.0, 1085.0), "aim": Vector3(0.0, 212.0, 1101.5), "fov": 72.0,
				"open_door": 3},
		{"name": "cargo_bay_outside", "at": Vector3(120.0, 450.0, 250.0), "aim": Vector3(0.0, 340.0, 440.0), "fov": 55.0},
		{"name": "cargo_bay_throat", "at": Vector3(10.0, 352.0, 300.0), "aim": Vector3(0.0, 340.0, 470.0), "fov": 58.0, "sun": "aft"},
		{"name": "cargo_bay_inside", "at": Vector3(0.0, 345.0, 425.0), "aim": Vector3(-20.0, 334.0, 485.0), "fov": 78.0, "sun": "aft"},
	],
	# M7-T22: the spine and the command section rebuilt to the STL's sections, at 50 m and 1 km, and the bow's prongs.
	"t22": [
		{"name": "command_beam_50m", "at": Vector3(165.0, 478.0, 1085.0), "aim": Vector3(127.0, 430.0, 1140.0), "fov": 62.0},
		{"name": "command_dome_50m", "at": Vector3(45.0, 492.0, 1050.0), "aim": Vector3(0.0, 440.0, 1115.0), "fov": 62.0},
		{"name": "command_body_50m", "at": Vector3(170.0, 395.0, 760.0), "aim": Vector3(105.0, 385.0, 820.0), "fov": 62.0},
		{"name": "command_under_200m", "at": Vector3(260.0, 250.0, 980.0), "aim": Vector3(60.0, 360.0, 1130.0), "fov": 55.0},
		{"name": "command_1km", "at": Vector3(850.0, 760.0, 350.0), "aim": Vector3(0.0, 400.0, 1100.0), "fov": 50.0},
		{"name": "bow_50m", "at": Vector3(150.0, 372.0, 140.0), "aim": Vector3(95.0, 335.0, 210.0), "fov": 62.0},
		{"name": "bow_300m", "at": Vector3(330.0, 470.0, -200.0), "aim": Vector3(80.0, 335.0, 280.0), "fov": 55.0},
		{"name": "spine_deck_50m", "at": Vector3(170.0, 500.0, 1450.0), "aim": Vector3(90.0, 470.0, 1520.0), "fov": 62.0},
		{"name": "spine_radiator_50m", "at": Vector3(190.0, 560.0, 1945.0), "aim": Vector3(110.0, 500.0, 2000.0), "fov": 62.0},
		{"name": "spine_green_zone_50m", "at": Vector3(215.0, 470.0, 2600.0), "aim": Vector3(125.0, 420.0, 2660.0), "fov": 62.0},
		{"name": "spine_cargo_300m", "at": Vector3(520.0, 700.0, 3200.0), "aim": Vector3(0.0, 470.0, 3450.0), "fov": 55.0},
		{"name": "spine_1km", "at": Vector3(900.0, 950.0, 1700.0), "aim": Vector3(0.0, 420.0, 2900.0), "fov": 50.0},
		{"name": "spine_aft_1km", "at": Vector3(900.0, 950.0, 4400.0), "aim": Vector3(0.0, 400.0, 5500.0), "fov": 50.0},
		{"name": "spine_hub_50m", "at": Vector3(190.0, 520.0, 5600.0), "aim": Vector3(100.0, 450.0, 5670.0), "fov": 62.0},
	],
	"t25": [
		{"name": "bay_bow_on", "at": Vector3(0.0, 12.0, -260.0), "aim": Vector3(0.0, 0.0, 480.0), "fov": 42.0},
		{"name": "bay_bow_on_lit_aft", "at": Vector3(0.0, 12.0, -260.0), "aim": Vector3(0.0, 0.0, 480.0), "fov": 42.0, "sun": "aft"},
		{"name": "bay_three_quarter", "at": Vector3(-170.0, 70.0, 260.0), "aim": Vector3(0.0, 0.0, 490.0), "fov": 55.0},
		{"name": "bay_mouth_close", "at": Vector3(28.0, 10.0, 405.0), "aim": Vector3(0.0, 0.0, 505.0), "fov": 62.0, "sun": "aft"},
		{"name": "bay_mouth_in", "at": Vector3(0.0, 4.0, 470.0), "aim": Vector3(0.0, 0.0, 552.0), "fov": 72.0, "sun": "aft"},
		{"name": "bay_doors_open", "at": Vector3(0.0, 4.0, 470.0), "aim": Vector3(0.0, 0.0, 552.0), "fov": 72.0, "sun": "aft",
				"airlock": "open"},
		{"name": "bay_lower_hatch", "at": Vector3(70.0, -190.0, 330.0), "aim": Vector3(0.0, -75.0, 485.0), "fov": 55.0},
		{"name": "bay_ring_side", "at": Vector3(190.0, -70.0, 400.0), "aim": Vector3(0.0, 0.0, 500.0), "fov": 55.0},
	],
	# The mouth from outside, then close up (the show's red-lit grey plating, the doors closed): approaching it, half way down it,
	# and at the inner doors.
	"t25tunnel": [
		{"name": "tunnel_mouth_outside", "at": Vector3(75.0, 32.0, 270.0), "aim": Vector3(0.0, 0.0, 500.0), "fov": 45.0},
		{"name": "tunnel_approach", "at": Vector3(14.0, 7.0, 395.0), "aim": Vector3(0.0, 0.0, 530.0), "fov": 62.0},
		{"name": "tunnel_mid", "at": Vector3(8.0, 4.0, 512.0), "aim": Vector3(-6.0, 0.0, 553.0), "fov": 74.0},
		{"name": "tunnel_doors", "at": Vector3(5.0, 3.0, 538.0), "aim": Vector3(0.0, 0.0, 553.0), "fov": 78.0},
		{"name": "tunnel_mid_looking_out", "at": Vector3(-6.0, 3.0, 535.0), "aim": Vector3(6.0, 0.0, 470.0), "fov": 74.0},
	],
	# M7-T32: the cargo bay in the docking bay's red-lit grey metal: outside its throat down the slot, inside looking in, inside
	# looking out.
	"t32": [
		{"name": "cargo_outside_mouth", "at": Vector3(22.0, 356.0, 300.0), "aim": Vector3(0.0, 340.0, 470.0), "fov": 55.0},
		{"name": "cargo_inside_looking_in", "at": Vector3(18.0, 346.0, 446.0), "aim": Vector3(-40.0, 333.0, 489.0), "fov": 80.0},
		{"name": "cargo_inside_looking_out", "at": Vector3(-30.0, 347.0, 486.0), "aim": Vector3(8.0, 338.0, 410.0), "fov": 80.0},
	],
	# M7-T24: the station's surfaces at the views a player sees them fullscreen: the launch cinematics' outside shots (up the arm
	# toward the sphere, out across the drum), the Cobra bay and its arm's head, the docking sphere and its bay, a band, the spine over
	# the sphere, 1 km (and grazing), 10 km. Shot once per texture set (`detail=low|high`).
	"t24": [
		{"name": "launch_up_the_arm", "at": Vector3(268.0, -24.0, 1190.0), "aim": Vector3(236.0, 40.0, 760.0), "fov": 60.0},
		{"name": "launch_across_drum", "at": Vector3(300.0, 40.0, 1150.0), "aim": Vector3(120.0, 250.0, 1600.0), "fov": 60.0},
		{"name": "bay_50m", "at": Vector3(300.0, -55.0, 1085.0), "aim": Vector3(243.0, 0.0, 1150.0), "fov": 62.0},
		{"name": "bay_head_60m", "at": Vector3(345.0, 45.0, 615.0), "aim": Vector3(300.0, 0.0, 720.0), "fov": 62.0},
		{"name": "sphere_80m", "at": Vector3(150.0, -300.0, 640.0), "aim": Vector3(60.0, -240.0, 760.0), "fov": 62.0},
		{"name": "aperture_150m", "at": Vector3(150.0, -110.0, 340.0), "aim": Vector3(0.0, 0.0, 500.0), "fov": 60.0},
		{"name": "band_200m", "at": Vector3(560.0, -300.0, 1860.0), "aim": Vector3(0.0, 0.0, 2150.0), "fov": 60.0},
		{"name": "spine_100m", "at": Vector3(150.0, 520.0, 900.0), "aim": Vector3(0.0, 420.0, 1100.0), "fov": 60.0},
		{"name": "grazing_1km", "at": Vector3(760.0, 330.0, 600.0), "aim": Vector3(0.0, 120.0, 3200.0), "fov": 50.0},
		{"name": "1km", "at": Vector3(700.0, 380.0, 700.0), "aim": Vector3(0.0, 0.0, 1500.0), "fov": 55.0},
		{"name": "10km", "far": 10.0},
	],
	# M7-T24's final A/B sheet: the launch cinematics' outside views, a Cobra bay, the main docking bay, the cargo bay, the main body's
	# windows from below, 1 km and 10 km.
	"t24final": [
		{"name": "launch_up_the_arm", "at": Vector3(300.0, -70.0, 1240.0), "aim": Vector3(250.0, 50.0, 820.0), "fov": 60.0},
		{"name": "launch_across_drum", "at": Vector3(300.0, 40.0, 1150.0), "aim": Vector3(120.0, 250.0, 1600.0), "fov": 60.0},
		{"name": "bay_50m", "at": Vector3(300.0, -55.0, 1085.0), "aim": Vector3(243.0, 0.0, 1150.0), "fov": 62.0},
		{"name": "docking_bay_150m", "at": Vector3(150.0, -110.0, 340.0), "aim": Vector3(0.0, 0.0, 500.0), "fov": 60.0},
		{"name": "cargo_outside_mouth", "at": Vector3(22.0, 356.0, 300.0), "aim": Vector3(0.0, 340.0, 470.0), "fov": 55.0},
		{"name": "drum_below_behind", "at": Vector3(-1100.0, -1250.0, 4600.0), "aim": Vector3(0.0, 0.0, 2300.0), "fov": 50.0,
				"up": Vector3(0.0, -1.0, 0.0)},
		{"name": "1km", "at": Vector3(700.0, 380.0, 700.0), "aim": Vector3(0.0, 0.0, 1500.0), "fov": 55.0},
		{"name": "10km", "far": 10.0},
	],
	# M7-T24's drum pattern: its full length from below and behind looking forward (the angle of the maintainer's "station from
	# below"), the same from about 2 km three-quarter, and the green zone close from below.
	"t24drum": [
		{"name": "drum_below_behind", "at": Vector3(-1100.0, -1250.0, 4600.0), "aim": Vector3(0.0, 0.0, 2300.0), "fov": 50.0,
				"up": Vector3(0.0, -1.0, 0.0)},
		{"name": "drum_2km", "at": Vector3(300.0, -1800.0, 1800.0), "aim": Vector3(0.0, 0.0, 3200.0), "fov": 65.0},
		{"name": "drum_below_close", "at": Vector3(-260.0, -700.0, 4350.0), "aim": Vector3(0.0, -200.0, 3400.0), "fov": 50.0},
		{"name": "green_150m", "at": Vector3(150.0, -470.0, 2950.0), "aim": Vector3(0.0, -334.0, 3150.0), "fov": 60.0},
		{"name": "green_1km", "at": Vector3(950.0, -520.0, 3300.0), "aim": Vector3(0.0, -60.0, 3600.0), "fov": 50.0},
		{"name": "green_3km", "at": Vector3(2700.0, -1300.0, 3000.0), "aim": Vector3(0.0, 0.0, 3500.0), "fov": 40.0},
		{"name": "vane_400m", "at": Vector3(950.0, -700.0, 4500.0), "aim": Vector3(535.0, -800.0, 4805.0), "fov": 55.0},
		{"name": "aft_1km", "at": Vector3(900.0, -500.0, 6700.0), "aim": Vector3(0.0, 0.0, 6200.0), "fov": 60.0},
	],
	# M7-T24's second checkpoint: the drum, sphere and spine from the side at the angle of the maintainer's "station side, purple and
	# grey", the sphere from its side and close, the spine from above.
	"t24side": [
		{"name": "side_main", "at": Vector3(2100.0, 650.0, 500.0), "aim": Vector3(0.0, 60.0, 2300.0), "fov": 45.0},
		{"name": "sphere_side", "at": Vector3(950.0, 260.0, 380.0), "aim": Vector3(0.0, 0.0, 760.0), "fov": 50.0},
		{"name": "spine_600m", "at": Vector3(650.0, 800.0, 700.0), "aim": Vector3(0.0, 420.0, 1350.0), "fov": 55.0},
		{"name": "grid_arm_head", "at": Vector3(430.0, 130.0, 610.0), "aim": Vector3(300.0, 0.0, 745.0), "fov": 50.0},
		{"name": "sphere_below_ahead", "at": Vector3(560.0, -640.0, 180.0), "aim": Vector3(0.0, -80.0, 660.0), "fov": 45.0},
		{"name": "collar_panel_close", "at": Vector3(-58.0, -282.0, 552.0), "aim": Vector3(-41.4, -208.0, 606.0), "fov": 50.0},
		{"name": "grid_bow_quarter", "at": Vector3(-420.0, 330.0, 250.0), "aim": Vector3(0.0, 60.0, 760.0), "fov": 60.0},
	],
	# Live (the drum turning, the traffic flying): a civilian docks and one undocks, seen from beside the lane outside the mouth.
	"t25seq": [
		{"name": "seq_1_approach", "live": true, "run": "traffic dock near", "depth_ge": -260.0},
		{"name": "seq_2_doors_open", "live": true, "depth_ge": -75.0},
		{"name": "seq_3_entering", "live": true, "depth_ge": 0.0},
		{"name": "seq_4_inside_closing", "live": true, "doors_closing_le": 0.5},
		{"name": "seq_5_docked_shut", "live": true, "docked": true},
		{"name": "seq_6_undock_opening", "live": true, "run": "traffic undock", "doors_opening_ge": 0.6},
		{"name": "seq_7_emerging", "live": true, "depth_le": -40.0},
		{"name": "seq_8_out_shut", "live": true, "doors_shut_after": true},
	],
	"markers": [
		{"name": "markers_side", "at": Vector3(-3600.0, 1300.0, 3200.0), "aim": Vector3(0.0, 0.0, 3500.0), "fov": 62.0, "markers": 40.0},
		{"name": "markers_aft", "at": Vector3(-1700.0, 1000.0, 6900.0), "aim": Vector3(0.0, 100.0, 5000.0), "fov": 62.0, "markers": 28.0},
		{"name": "markers_bow_above", "at": Vector3(950.0, 1250.0, 150.0), "aim": Vector3(0.0, 250.0, 1000.0), "fov": 55.0, "markers": 14.0},
		{"name": "markers_bow_below", "at": Vector3(1000.0, -1100.0, 300.0), "aim": Vector3(0.0, -50.0, 1050.0), "fov": 58.0,
				"markers": 14.0},
		{"name": "markers_bow_front", "at": Vector3(380.0, 230.0, -420.0), "aim": Vector3(0.0, 120.0, 520.0), "fov": 55.0, "markers": 9.0},
	],
	"fly": [
		{"name": "fly_01_bow", "at": Vector3(60.0, -540.0, 200.0), "aim": Vector3(0.0, 0.0, 900.0), "fov": 62.0},
		{"name": "fly_02_sphere", "at": Vector3(60.0, -560.0, 800.0), "aim": Vector3(0.0, 0.0, 1500.0), "fov": 62.0},
		{"name": "fly_03_waist", "at": Vector3(60.0, -540.0, 1300.0), "aim": Vector3(0.0, 0.0, 2000.0), "fov": 62.0},
		{"name": "fly_04_ring", "at": Vector3(60.0, -620.0, 1750.0), "aim": Vector3(0.0, 0.0, 2500.0), "fov": 62.0},
		{"name": "fly_05_green", "at": Vector3(60.0, -540.0, 2600.0), "aim": Vector3(0.0, 0.0, 3300.0), "fov": 62.0},
		{"name": "fly_06_green", "at": Vector3(60.0, -545.0, 3500.0), "aim": Vector3(0.0, 0.0, 4200.0), "fov": 62.0},
		{"name": "fly_07_green", "at": Vector3(60.0, -540.0, 4300.0), "aim": Vector3(0.0, 0.0, 5000.0), "fov": 62.0},
		{"name": "fly_08_aft_band", "at": Vector3(60.0, -620.0, 5000.0), "aim": Vector3(0.0, 0.0, 5700.0), "fov": 62.0},
		{"name": "fly_09_hub", "at": Vector3(60.0, -550.0, 5650.0), "aim": Vector3(0.0, 0.0, 6350.0), "fov": 62.0},
		{"name": "fly_10_truss", "at": Vector3(60.0, -320.0, 6500.0), "aim": Vector3(0.0, 0.0, 7200.0), "fov": 62.0},
		{"name": "fly_11_shaft", "at": Vector3(60.0, -330.0, 7250.0), "aim": Vector3(0.0, 0.0, 7900.0), "fov": 62.0},
		{"name": "fly_12_reactor", "at": Vector3(60.0, -380.0, 7800.0), "aim": Vector3(0.0, 0.0, 8100.0), "fov": 62.0},
	],
}
