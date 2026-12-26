class_name CombatCommand
extends RefCounted
## Weapons and targeting requests for one physics tick; written by the player or an AI (architecture §6.2).

var fire: bool = false  ## held
## The fire button went down on this tick: it switches a pilot's beams on, or off again. Edge.
var fire_pressed: bool = false
## The fire button came up again within the time of a tap: what a tap-or-hold trigger (a Vorlon ship's) fires on. Edge.
var fire_tapped: bool = false
## The fire button has been down for longer than a tap, and still is: such a trigger holds the shield up. Held.
var fire_held: bool = false
## The controls are out of the pilot's hands (a jump, a dock, a cinematic): what the pilot switched on goes off.
var hands_off: bool = false
var weapon_next: bool = false  ## edge
var target_next: bool = false  ## edge
## A tap of the target button (M5-T25): the nearest enemy, or the 2nd nearest when the nearest is selected. Edge.
var target_nearest: bool = false
var target_prev: bool = false  ## edge
var target_ahead: bool = false  ## edge
## The next subsystem of the targeted capital (M10-T18, Q17). Edge.
var subsystem_next: bool = false


## A command with everything let go and switched off, for a ship taken out of its pilot's hands.
static func let_go() -> CombatCommand:
	var out := CombatCommand.new()
	out.hands_off = true
	return out


func to_dict() -> Dictionary:
	return {"fire": fire, "fire_pressed": fire_pressed, "fire_tapped": fire_tapped, "fire_held": fire_held, "hands_off": hands_off, "weapon_next": weapon_next, "target_next": target_next, "target_prev": target_prev, "target_ahead": target_ahead,
			"target_nearest": target_nearest, "subsystem_next": subsystem_next}
