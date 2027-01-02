# Architecture: the sound

The sounds, how far they carry, the mix, and the voices as built (§18.32). Part of the
[architecture](../../architecture.md); the page's neighbors are in [missions.md](../missions.md).

### §18.32 The sound pass as built (T18, T19, T28, D60)

```
tools/procgen/assets/sfx_picks.py    the 77 sounds picked by ear, from tools/procgen/sources/sound_picks/ (its README names them)
tools/procgen/assets/sfx_combat.py   the Starfury's gun and its family, weld_arc, main_burst, rcs_burst, mine_detonate
tools/procgen/core/audio.py          fm, hold_and_cut, hold_and_release, shaped_periodic_noise
src/audio/engine_voices.gd           EngineVoices, pure: which pod and jet cluster sounds, the cap, the envelopes
native/src/voice_kernels.rs, voice_rows.rs   ScsSimCore.ships_near(centre, radius): rigid ships near a point, nearest first
```

- **Guns and impacts (T18).** A click, then an FM cluster held flat and cut (`pulse_fire` 105 ms, `raider_fire` 150 ms,
  lower and buzzier). All are designed at the written reference's frequencies and played at a quarter of them (`GUN_PITCH`,
  M3's register). The Python tests pin length, the flat hold, constant pitch and the energy band.
- **Picked sounds (M10-T44).** `sfx_picks` holds the maintainer's 77 picks, most of them clips of the show
  (`docs/third-party.md`, "Content"), for engines, guns, beams, launches, bay doors, jump points, the station, the claw and the
  menus. A hull names its own in `data/ships/catalogue.json`; the station's are `StationGrid`'s; `VortexSound` plays a gate's
  lamps, a jump point opening, held open and closing, and ships passing through; `LaunchSounds` plays the Cobra bays' doors, arm and
  launch; a fighter's missiles are heard as they leave (`MissileRack.launched`).
- **ElevenLabs sounds (M9.6-T15).** `mine_detonate` (a mine blast, played at pitch 1.0 in place of `explosion`) and
  the squelches `radio_open` and `radio_close` (`sfx_ui`) are read from `tools/procgen/sources/elevenlabs_sfx/` and only
  brought to the reference loudness.
- **Engines (T19).** `main_burst` and `rcs_burst` are seamless noise loops with nothing to speak of
  below 300 Hz. The player's ship has a voice per pod at the nozzle that fires harder and one per RCS cluster (jets grouped by
  their side of the centre of mass); every other ship has one voice, in the middle of its pods. `engine_voice_cap` (24) grants the
  player's voices first, then those the player fights, then the nearest in earshot; the frame touches only granted voices.
- **The re-rank (T28).** Four times a second the director asks the core for the ships near the listener and offers them
  until the cap is spent, so its work follows the ships in earshot, not the ships in play. The rows are the tick's, so a
  candidate's node is checked before it is offered. Without a core only the player's voices sound.
- **Our own gun (M10-T87, Q82; approved by the maintainer's A/B).** `tools/procgen/assets/sfx_gun.py` makes the Starfury's
  shot as noise shaped by level maps (`audio.spectral_noise`: 14 bands under 2 kHz, the top 2.5-11 kHz finer), a sparkle of
  short sine grains and a faint ping, fitted with `tools/procgen/core/sound_match.py` (log-mel similarity, the top in the
  middle, loudness envelope correlation, audible length) against the local reference clip. `sfx_combat` builds it as
  `pulse_fire` and its family by `sfx_gun.WEAPONS`: `raider_fire` +3 semitones, `turret_fire`, `gun_light`, `gun_medium`,
  `gun_railgun`, `gun_heavy` pitched down and lengthened; `interceptor_fire` is the old light turret pulse, kept for the
  batteries. `GunSounds` maps a weapon to its shot (particle cannons, beams, missiles: none); `CapitalGuns.shot_fired` and the
  grid's `StationGrid.SOUND_NAME` feed it. In play a ship's (a turret's, a grid mount's) next shot fades its last tail out in
  40 ms (`ShotTails`; `AudioDirector.play_shot(..., owner)`), so each holds at most two voices; on a capital each weapon has a voice of its own, and on the player's own ship three, so a burst's shots overlap and ring out (`CapitalWeaponSounds.gun_owner`); every shot is ±4 % off pitch.
- **Capitals' event sounds (M10-T156).** `CapitalSounds` (`src/audio/capital_sounds.gd`, the director's) plays a hull's
  `launch`, `bay_doors` and `breakup` slots (`HullSounds`): a craft flying free of its bay or cradle (`CarrierDock.launched`),
  at the craft; a roll-up door starting to open or shut (`BayDoorNode.moving`, once a move), at the door; a wreck's section
  blowing (`CapitalWrecks.blast_set_off`), at the blast. The first section's blast is the death's: a hull with a `death`
  sound plays that there and `breakup` from the second on. It hears a capital from `DestructionDirector.capital_watched`.
  A craft that comes home (`docked`) is heard as the hull's `bay_doors`, a little lower. A hangar's or door's next sound fades its last; a
  blast rings out. A hull without a sound for a slot names `none`, which is silent.
- **Capitals' weapons and drives (M10-T44).** `CapitalSounds` owns both; each hull names them in its `sounds` block (`guns`, `engine.main`,
  `main_gun_charge`); `none` is silent.
  - `CapitalWeaponSounds`: a beam from its start to its end (`CapitalBeams.events`, a `BeamEvents`: a ship's emitters of a weapon are one beam,
    a blink under 0.15 s is no end), a missile or torpedo as it leaves (`CapitalGuns.missile_launched`), a mine as it is laid
    (`MineLayers.dropped`), a salvo as one sound. A beam's sound goes along with its ship; one that outlasts its file repeats the file's
    middle (a file under 1 s sounds once: repeated it buzzes), one cut early fades in 0.12 s. At most 5 of the pooled voices: one that matters more takes the least important one's, the player's
    own ship always gets one. A big gun's charge (`CapitalBeams.main_gun_charging`) starts so that its sound ends at the shot. No other sound steals these voices (`ShotVoices.keep`).
  - `CapitalDrives`: one looping voice a ship in the middle of its engines, following the flight step's thrust: the player's own ship, then the
    nearest in earshot, at most 4, taken out of `engine_voice_cap`. A parted ship sounds as its pieces do (`JoinedPieces.heard_as`). Re-ranked four times a second over the ships that name a drive.
  - Readouts: `state audio`, `capital_weapon_voices` and `capital_drives`.
- **How far a sound carries (M10-T358, Q729).** One rule for every sound in the world, `SoundReach`: as loud at 4 km as beside the player,
  even to the ear down to nothing at 8 km (-10 dB at 6 km, -20 dB at 7 km), and no voice beyond. `SoundReach.voice` makes every 3D
  player and `SoundReach.set_level` sets its level; `test_sound_reach.gd` fails for a file in `src/` that makes one itself.
  - The way is measured by `SoundEar` from the camera or the flown ship's hull, whichever is nearer (in a cinematic shot from the camera
    alone), to the source's own hull or, for a vortex, its mouth's rim. So whatever the player's own ship does is at full level at any
    zoom: engines, every gun, launches and recalls, doors, and the jump point it opens or flies through.
  - `ShotVoices`: 24 sounds at once and 8 voices to fade out on. With all taken, a sound gets the least important one's place by rank (`SoundRanks`): the player's
    own, then what the player targets or was hit by in the last 8 s, then the nearest. What gives way fades in 40 ms.
  - `SoundCrowd`: like sounds of other ships at once are each softer (-10 dB for ten, at most -14), so their sum stays as loud as the loudest of them; they are counted against that one,
    so a far fight is as much softer as a far gun. Small guns, capitals'
    weapons, fighters' engines, and drives each count their own.
  - Other ships' sounds play on the bus `World`, inside `SFX`; `SoundDuck` takes it down 4 dB while the player's guns fire, a warning
    sounds, or the radio speaks.
  - The player's own ship plays on the bus `Own`, also inside `SFX`, 10 % louder than mixed: her engines, guns, hits, and drive, and every jump point and jumpgate
    she opens or flies through (`AudioBuses.OWN_GAIN`).
  - Ships that go through a vortex within half a second are one sound, and at most three of these overlap. An opening the player's view leaves for the black
    is heard closing then (`JumpVortex.sound_shut`).
  - A vortex's sounds stop and start by earshot: who comes near later hears the opening where it is by then. Points out of earshot do not use up the
    few that `JumpPointPool` lets sound.
  - `scripts/sound_probe.gd` records a scene of the running game to a WAV, unheard (a raid, wingmen, the gate, the Drakh carrier).
- **Culling (T37)** is §18.26.
- **One loudness reference and the mix (M8-T12).** Every generated sound is written at -20 LUFS (BS.1770 K-weighting, 50 ms
  blocks every 12.5 ms, gated at -70 LUFS and 10 LU under; a loop read circularly), never above -1 dBFS:
  `tools/procgen/core/loudness.py`, `write_sound_set` for all three sets. `SoundMix` (`src/audio/sound_mix.gd`) is the one table
  of levels against it and of the unit sizes; `AudioDirector.play`, `play_ui`/`play_comms`, the engines and the jump vortex add
  its level, and a caller's `volume_db` is only a variation (the grid's kinds, a buoy's smaller blast). `SoundMix.UNIT_SIZE_M` is only how near a
  sound starts to swell, at most to +6 dB. Guns (+4 to +10) and beams (+7) sit over the engines (+4); `SoundMix.most_db` lifts a voice's `max_db`, which caps level and nearness
  together, to its level. Master ends in an
  `AudioEffectHardLimiter` at -0.5 dBFS, the `World` bus in one at -3 dBFS; `state audio` reads `master_peak_db` and `sfx_peak_db`.
- **The engines' steady level (M8-T12).** A voice's envelope only places the sound; a ship's loudness is its group level, one for
  its pods (following its strongest pod's demand, 30 ms attack, 80 ms release) and one for its jets (strongest cluster, 40 ms
  attack, the jets' own release), and each voice plays the group level times its share of the group's power
  (`EngineVoices.gain`). Pods starting, stopping, overlapping or trading load at one throttle move the sound about the ship, not
  its level. Same cost as before: one unit per granted voice, plus one per voiced ship.
