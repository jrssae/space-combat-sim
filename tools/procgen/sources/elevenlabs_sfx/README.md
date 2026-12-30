# ElevenLabs sound effects (source files)

Three sounds of the game, generated with ElevenLabs Sound Effects (model
`eleven_text_to_sound_v3`, prompt influence 0.5, one take picked by the maintainer), converted once with ffmpeg to mono
16-bit 48 kHz WAV with no other processing. `tools/procgen/assets/sfx_combat.py` and `sfx_ui.py` read
them and bring each to the reference loudness (`tools/procgen/core/loudness.py`). Credit: `docs/third-party.md`, "Content".

`.gdignore` keeps Godot from importing this folder; the game plays the built copies in `assets/generated/`.

Every prompt starts "In the TV series Babylon 5," and the rest follows each entry. Cuts are in the file already.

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

## mine_detonate.wav (1.5 s)

- Plays when a mine explodes.
- Prompt: any proximity mine in a minefield detonating against a ship that strayed too close. Rugged, military hardware. One
  detonation only.
- Generation `nTu2r4nMiRV6WBlzusbv` (take v1), cut to 1.5 s with a fade from 0.9 s.
