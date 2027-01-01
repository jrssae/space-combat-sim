# Engine light on the big ships

The game draws a big ship's engine light (`src/capital/capital_plumes.gd`), so it follows the thrust: the whole nozzle bright with a tail
behind it under thrust, dark while it coasts. A hull's build gives it three things:

- **A dark nozzle.** Paint the bell and its floor unlit; no emissive texel in the throat (`capital_style`'s default);
  `tools/procgen/tests/test_engine_light.py` checks every built hull with a `throat`, its far mesh too.
- **The bell's shape** in each hardpoint `engines[]` entry: `radius_m` (the tail's size) and `throat` (`cp.throat(half width, half height,
  floor's share of the mouth, depth)`), with `position` in the plane of the mouth and `exhaust` out of it.
- **Its data** in `assets/ships/<id>.tres`: `main_plumes` (true, the default, draws them; false for a hull that shows no engine light, as
  the Sharlin, or whose drive glows without a plume, below), `engine_glow_color` (blue-white on Earth's ships; red only where a still of the show has it),
  `engine_heart_white` (how white the light is at its heart: 1, the default, white; the Warlock's 0.5 leaves its red a pink heart, as in the show's still),
  `main_plume_scale` and `engine_idle_glow` (the level the nozzles keep while the ship coasts, in its `engine_glow_color`: 0, the default,
  for a reaction drive, above 0 for a gravity drive that burns. The light goes with the level's power 1.5, so 0.2, the White Star's, shows
  as a tenth).

`tests/integration/test_capital_plumes.gd` lists the hulls that burn (add the new one) and says what a burning hull still lacks.

The tail leaves the mouth in the mouth's own outline, a rectangle where the `throat` is `square`, ends round and fades out over its length.
`tools/procgen/tests/test_nozzle_outlines.py` compares it with the nozzle the model shows from astern.

## A drive that glows and makes no plume

A gravity drive with no tail (both Vorchans, the Avioki, the Primus, the Minbari Flyer, the Nial, the Drakh raider and carrier, the Xill) keeps its light in the hull's own paint, on faces the
game can dim: a dim glow while the ship coasts, the paint's full light at full thrust, engine by engine, so a turn brightens the side that
pushes and a dead engine goes out. It is one way for every hull, big or small; a new one needs no code:

- **In the generator** set `drive=True` on the `Material` of the faces that glow (`core/mesh.py`), in the style. **Paint them as at full
  thrust**; the game does the dimming. The build puts those faces on a surface named `drive` with the hull's own maps, in the whole mesh, its
  sections, its chunks, and its far mesh, so the paint itself does not change.
  On a far mesh every face that shows a lit texel goes there, also one too small for a texel of its own (`core/far_drive.py`).
- **In the `.tres`** set `main_plumes = false` and `engine_idle_glow = 0.2`: the share of the light a coasting ship keeps. It is taken straight
  (no power 1.5 as on a plume), so full thrust is five times as bright.
- **In the hardpoints** nothing new: a face follows the engine nearest to it (`engines[]`, or a small ship's main `pods[]`), eight at most;
  a gravitic hull with no engine (the Drakh raider) is its own drive, and all of its light follows the ship's thrust.
  A piece that turns takes them in its own frame: stand its engines on its axis (the Xill), or its light would change as it turns.
  A light point that is part of the glow (the Primus's bright hearts) says `drive=True` in `tip_light(...)` and follows its engine too.
- Only light of the drive belongs on such a face: a lamp or a window there would dim with it.
- **A light that follows the ship's beam** instead (the Stormfalcon's bulb): the same `drive=True`, and `"lit_by": "beam"` in the style's
  `surface`. `BeamChargeLight` rests it at 0.55 and raises it while a beam charges and fires; it goes out with the ship's lights.

`DriveLight` (`src/rendering/drive_light.gd`, `assets/shaders/hull_drive.gdshader`) draws it; `CapitalPlumes` or `ThrusterVisuals` gives it the
levels, and only while they change. Where nobody runs the engines (the hangar, the low-attention tier past 10 km) the light rests at the
coasting level, so a dead engine out there shows it too. A broken-off piece has none. As on the White Star, the light follows the thrust ahead,
not braking or a push sideways.

`tests/integration/test_drive_light.gd` says what such a hull still lacks; `test_engine_light.py` finds light left on the `hull` surface at an engine.

## Small craft that burn

A small craft's plumes come from `ThrusterVisuals`, but the light deep in its nozzles is paint, so it needs the drive's surface too, or it
burns while the ship coasts. In the style, give the throat `drive=True, drive_rest=0.0`: full light under thrust, none without. The build
writes the 0 as the surface's `rest`, which holds where nobody runs the engines, and gives the throat a chart of its own in the atlas, so a
thin rim beside it takes up none of the glow. Every civilian that burns is made so; `test_engine_light.py` finds light left on any other
surface at a civilian's nozzle, near and far, and `test_drive_light.gd` flies one of each. The cargo pod craft and
the maintenance bot fly set paths, with no engine to follow: `MotionDriveLight` lights the nozzles that push them on while they speed up and those that
hold them back while they brake (`BotMover.nose_speed_mps`). A new hull with nozzles is checked from its first build, unless the catalogue has it
in a fleet.

## Braking engines

A hull with `retros[]` (`cp.RETRO`) shows a plume at each while it brakes (`CapitalRetros`, `src/capital/capital_retros.gd`): the main engines' plume and
bell light in the mouth's own outline, in `engine_glow_color`, as long and bright as the braking thrust on its side and never more than a main engine's at
full. `cp.throat(..., slot=True)` is an upright mouth with straight sides and round ends; `cp.slot_radius` gives its `radius_m`. They are dark while the ship
coasts and when their section is lost. `state capital.retros` says what burns. One draw call a ship, none while dark. Tests: `test_braking_ovals`.

## Maneuvering jets

A big ship on a gravity drive may show small jets that burn as it turns (`CapitalJets`, `src/capital/capital_jets.gd`). Its build gives each nozzle a
`cp.JET` hardpoint (`jets[]`: `position` in the mouth's plane, `thrust` the push on the ship, `radius_m`, `throat`), and the `.tres` nothing more:
the plumes take `engine_glow_color`. A jet burns with the torque the flight step asks for on the axes it can turn the ship about, is dark while
the ship coasts, and goes out with its section or the ship's power. It adds no thrust. `state capital.jets` says what burns.

## A drive with no light at all

The Shadows' ships, big and small, show no drive light, coasting or at full thrust, near or far: set `dark_drive = true` and
`main_plumes = false` in the `.tres`, leave out `engine_idle_glow`, and paint no `drive` surface. Without `dark_drive` a small craft's nozzles
still light what is near them, and its retros and attitude jets still draw plumes. `test_drive_light.gd` checks every `shadow_` hull.

## A faction's painted bells

`bell_paint` in a faction's profile (`data/factions.json`) is a paint on the outside of its big ships' engine bells: the renegades' dark
red, their capitals' one mark besides the red X's. `src/capital/bell_paint.gd` lays it over the hull by the ship's
true faction: they are red on a disguised renegade too, the tell for a pilot who looks (Q301). The plume keeps the hull's own color.

- A hull such a faction flies names each bell's **housing** in its `engines[]` entry: `cp.housing(radius, length)`, the bell's widest radius
  outside and how far ahead of the mouth it reaches, m. `tests/integration/test_bell_paint.gd` lists those hulls (Omega, Nova, Hyperion).
- The far mesh and the pieces of a broken-up ship go without the paint.
