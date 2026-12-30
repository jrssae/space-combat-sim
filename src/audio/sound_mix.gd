class_name SoundMix
extends RefCounted
## The game's mix (M8-T12, roadmap M7-5): how loud each sound plays against the others. Every generated sound is written at
## one loudness reference (`REFERENCE_LUFS`, `tools/procgen/core/loudness.py`), so these levels are the only place one effect
## is set louder than another. A caller's own `volume_db` is a variation on top (a heavier gun, a buoy's smaller blast).
##
## Levels are in dB against the reference, heard at the effect's unit size (`UNIT_SIZE_M`); the comment on each row gives the
## loudness that makes (reference + level). The engines' rows are a whole ship at full thrust (`EngineVoices.gain`).

const REFERENCE_LUFS: float = -20.0

const LEVEL_DB: Dictionary[StringName, float] = {
	&"explosion": 8.0,  # -12: the loudest thing in a fight
	&"explosion_capital": 8.0,  # -12: a capital going up, no louder than a fighter's blast and heard from farther (`capital_blast`)
	&"mine_detonate": 8.0,  # -12: as loud as the blast it replaces
	&"jump_point_open": 6.0,  # -14: a jump point opening, heard from far off
	&"jump_point_close": 6.0,  # -14
	&"jump_point_held_open": 0.0,  # -20: the bed under the ships that pass
	&"jumpgate_lights": 3.0,  # -17
	&"hyperspace_enter": 4.0,  # -16: a ship goes through
	&"hyperspace_leave": 4.0,  # -16
	&"main_burst": 4.0,  # -16: a ship's pods at full thrust, the bed the rest sits on
	&"pulse_fire": 2.0,  # -18: the Starfury's guns, the player's own most of the time
	&"raider_fire": 1.0,  # -19
	&"turret_fire": 1.0,  # -19: defensive turrets on civilians and capitals
	&"gun_light": 1.0,  # -19: capital and grid guns, each louder by its size (`GunSounds.VOLUME_DB`, the grid's `SOUND_DB`)
	&"gun_medium": 1.0,  # -19
	&"gun_railgun": 1.0,  # -19
	&"gun_heavy": 1.0,  # -19
	&"interceptor_fire": 1.0,  # -19: the interceptor batteries (the grid varies it)
	&"hit_hull": 1.0,  # -19
	&"rcs_burst": -1.0,  # -21: a ship's jets, under the pods
	&"weld_arc": -2.0,  # -22: the player's own welder, for minutes on end
	&"claw_grip": 1.0,  # -19: the player's own tender takes hold of a hull, and lets go
	&"claw_release": 1.0,  # -19
	&"warning_beep": 6.0,  # -14: hull low, must cut through a fight
	&"target_blip": 1.0,  # -19
	&"ui_move": -3.5,  # -23.5: a patter while the focus moves, under the other menu sounds
	&"ui_accept": 3.0,  # -17
	&"ui_back": 3.0,  # -17
	&"radio_open": -1.0,  # -21: the squelches frame a line, never cover it
	&"radio_close": -1.0,  # -21
	# The engines picked for each hull, as `main_burst`; the jets as `rcs_burst`.
	&"engine_capital_burning": 4.0,
	&"engine_falkosi": 4.0,
	&"engine_frazi": 4.0,
	&"engine_freighter": 4.0,
	&"engine_gravitic_large": 4.0,
	&"engine_gravitic_medium": 4.0,
	&"engine_gravitic_small": 4.0,
	&"engine_minbari_fighter": 4.0,
	&"engine_raider_fighter": 4.0,
	&"engine_sentri": 4.0,
	&"engine_shadow_battlecrab": 4.0,
	&"engine_shadow_fighter": 4.0,
	&"engine_shuttle": 4.0,
	&"engine_sky_serpent_vorlon_fighter": 4.0,
	&"engine_starfury": 4.0,
	&"engine_victory": 4.0,
	&"engine_whitestar": 4.0,
	&"engine_maneuvering_jets": -1.0,
	# The guns, beams and launchers picked for each hull, as the guns above.
	&"drakh_beam": 1.0,
	&"drakh_pulse_gun": 1.0,
	&"drazi_beam": 1.0,
	&"earth_beam": 1.0,
	&"exile_heavy_plasma_gun": 1.0,
	&"exile_light_gun": 1.0,
	&"frazi_gun": 1.0,
	&"freighter_turret_gun": 1.0,
	&"hyperion_heavy_plasma_gun": 1.0,
	&"mass_driver_charge": 1.0,
	&"minbari_fighter_gun": 1.0,
	&"missile_launch": 1.0,
	&"narn_heavy_laser": 1.0,
	&"narn_particle_gun": 1.0,
	&"nova_pulse_gun": 1.0,
	&"omega_heavy_gun": 1.0,
	&"primus_gun": 1.0,
	&"raider_fighter_gun": 1.0,
	&"shadow_fighter_gun": 1.0,
	&"shadow_scout_gun": 1.0,
	&"shadow_slicer_beam": 1.0,
	&"sharlin_beam": 1.0,
	&"sky_serpent_gun": 1.0,
	&"station_grid_heavy_gun": 1.0,
	&"station_grid_light_gun": 1.0,
	&"victory_fusion_beam": 1.0,
	&"victory_main_gun_charge": 1.0,
	&"vorchan_gun": 1.0,
	&"vorlon_fighter_gun": 1.0,
	&"vorlon_lightning_beam": 1.0,
	&"warlock_beam": 1.0,
	&"warlock_railgun": 1.0,
	&"whitestar_neutron_laser": 1.0,
	&"whitestar_pulse_gun": 1.0,
	&"xill_gun": 1.0,
	&"victory_main_gun_fire": 6.0,
	# Bays: a capital's hangar and the station's Cobra bays.
	&"hangar_fighter_launch": 1.0,
	&"hangar_bay_doors": 1.0,
	&"cobra_bay_doors_open": 1.0,
	&"cobra_bay_fighter_launch": 1.0,
	&"cobra_bay_arm_retracts": 1.0,
	&"cobra_bay_doors_close": 1.0,
}

## Distance at which a 3D sound plays at its level (inverse distance beyond it, `max_db` 3 dB nearer).
const UNIT_SIZE_M: Dictionary[StringName, float] = {
	&"shot": 60.0,  # the pooled voices: guns, hits, explosions
	# A capital going up, on a pooled voice: at its level about a strike carrier's far radius out (174 m), so at 3 km it is
	# as loud as a fighter's blast at 1 km; a raider carrier stands off 2.5 km.
	&"capital_blast": 180.0,
	&"pod": 25.0,
	&"rcs": 15.0,
	&"weld": 8.0,
	&"jump_point": 120.0,
	&"capital_weapon": 120.0,  # a capital's beam, missile, torpedo or mine; the player's own ship's from its chase camera
	&"capital_drive": 120.0,  # a capital's engines at the least: a bigger hull is heard from farther
}
## A capital's drive plays at its level this share of the hull's radius away.
const DRIVE_PER_RADIUS: float = 0.35

## The pooled sounds that carry farther than a shot, each with its kind in `UNIT_SIZE_M`.
const VOICE_KIND: Dictionary[StringName, StringName] = {&"explosion_capital": &"capital_blast"}

## The Master bus's limiter ceiling: the mix never clips however many sounds pile up.
const LIMITER_CEILING_DB: float = -0.5


## A sound's level against the reference; 0 for a sound the table does not list.
static func level_db(sound: StringName) -> float:
	return LEVEL_DB.get(sound, 0.0)


## The unit size of `kind` (`UNIT_SIZE_M`) on `ship`: a drive's grows with its hull, and the player's `own` ship is heard at its level from
## the chase camera, which stands a long way off a big hull.
static func capital_unit_size_m(kind: StringName, ship: CapitalShip, own: bool) -> float:
	var size: float = UNIT_SIZE_M[kind]
	if own and ship.pilot != null:
		return maxf(size, ship.pilot.get_chase_offset().length())
	return maxf(size, DRIVE_PER_RADIUS * ship.damageable.bounding_radius) if kind == &"capital_drive" else size


## The unit size a pooled voice plays `sound` at: a shot's, but for the sounds of `VOICE_KIND`.
static func voice_unit_size_m(sound: StringName) -> float:
	return UNIT_SIZE_M[VOICE_KIND.get(sound, &"shot")]
