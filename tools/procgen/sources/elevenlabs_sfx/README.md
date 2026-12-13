# ElevenLabs sound effects (source files)

The only sounds in the game that are not synthesized by code. They are generated with ElevenLabs Sound Effects (model
`eleven_text_to_sound_v3`, prompt influence 0.5, one take picked by the maintainer), converted once with ffmpeg to mono
16-bit 48 kHz WAV with no other processing, and committed here. `tools/procgen/assets/sfx_combat.py` and `sfx_ui.py` read
them and bring each to the reference loudness (`tools/procgen/core/loudness.py`). Credit: `docs/third-party.md`, "Content".

`.gdignore` keeps Godot from importing this folder; the game plays the built copies in `assets/generated/`.

Every prompt starts "In the TV series Babylon 5," and the rest follows each entry. Cuts are in the file already.

## hit_hull.wav (2.0 s)

- Plays when a bolt hits a hull.
- Prompt: a pulse cannon bolt striking the armored hull of any vessel and glancing off. Short, sharp impact of a plasma weapon
  on metal, no explosion. One hit only.
- Generation `W6fGH7HWU1x9xIqTtG1k` (take v5).

## warning_beep.wav (0.48 s)

- Plays, repeating, while the player's hull is below 25 %.
- Prompt: a cockpit alarm in a damaged Earth Alliance Starfury warning the pilot that the hull is about to fail. Urgent
  electronic beep that cuts through the noise of battle.
- Generation `tErY1VfSKXh6DGK3VbFD` (take v4).

## target_blip.wav (0.48 s)

- Plays when a new target is selected.
- Prompt: a soft electronic blip from an Earth Alliance Starfury's targeting computer as the pilot locks onto a new target.
  Very short, clean, unobtrusive.
- Generation `Lb1VYpOxnqIABRAWCYzS` (take v3).

## radio_open.wav (0.18 s)

- Plays when a comms line starts.
- Prompt: the comm channel opening on an Earth Alliance military radio: a click, then a short burst of static squelch. No
  voice, no speech, no words. Short, thin, radio quality.
- Generation `bfWb0om7AKyOQTqa8uYe` (take v7), cut to 0-180 ms.

## radio_close.wav (0.09 s)

- Plays when a comms line ends.
- Prompt: the comm channel closing on an Earth Alliance military radio: a short burst of static squelch ending in a click. No
  voice, no speech, no words. Short, thin, radio quality.
- Generation `bfWb0om7AKyOQTqa8uYe` (the same take as `radio_open`, v7), cut to 335-425 ms.

## grid_light_pulse.wav (1.0 s)

- Plays when a light pulse turret of the Babylon 5 defense grid fires (capital light guns keep `gun_light`).
- Prompt: a light pulse turret of the Babylon 5 station's defense grid firing a single orange teardrop-shaped bolt at an
  attacking fighter. Quick and punchy, one of a dozen turrets around the station. One shot only, no echo.
- Generation `6yj7mkpMNCLeIUTC78xQ` (take v1).

## mine_detonate.wav (1.5 s)

- Plays when a mine explodes.
- Prompt: any proximity mine in a minefield detonating against a ship that strayed too close. Rugged, military hardware. One
  detonation only.
- Generation `nTu2r4nMiRV6WBlzusbv` (take v1), cut to 1.5 s with a fade from 0.9 s.
