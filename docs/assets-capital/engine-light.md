# Engine light on the big ships

The game draws a big ship's engine light (`src/capital/capital_plumes.gd`), so it follows the thrust: the whole nozzle bright with a tail
behind it under thrust, dark while it coasts. A hull's build gives it three things:

- **A dark nozzle.** Paint the bell and its floor unlit; no emissive texel in the throat (`capital_style`'s default);
  `tools/procgen/tests/test_engine_light.py` checks every built hull with a `throat`, its far mesh too.
- **The bell's shape** in each hardpoint `engines[]` entry: `radius_m` (the tail's size) and `throat` (`cp.throat(half width, half height,
  floor's share of the mouth, depth)`), with `position` in the plane of the mouth and `exhaust` out of it.
- **Its data** in `assets/ships/<id>.tres`: `main_plumes` (true, the default, draws them; false for a hull that shows no engine light, as
  the Sharlin, or still paints its own), `engine_glow_color` (blue-white on Earth's ships; red only where a still of the show has it),
  `main_plume_scale` and `engine_idle_glow` (the level the nozzles keep while the ship coasts, in its `engine_glow_color`: 0, the default,
  for a reaction drive, above 0 for a gravity drive that burns. The light goes with the level's power 1.5, so 0.2, the White Star's, shows
  as a tenth).

`tests/integration/test_capital_plumes.gd` lists the hulls that burn (add the new one) and says what a burning hull still lacks.

The tail ends round and fades out over its length, the same on every big ship.

## A faction's painted bells

`bell_paint` in a faction's profile (`data/factions.json`) is a paint on the outside of its big ships' engine bells: the renegades' dark
red, their capitals' one mark besides the red X's. `src/capital/bell_paint.gd` lays it over the hull by the ship's
true faction: they are red on a disguised renegade too, the tell for a pilot who looks (Q301). The plume keeps the hull's own color.

- A hull such a faction flies names each bell's **housing** in its `engines[]` entry: `cp.housing(radius, length)`, the bell's widest radius
  outside and how far ahead of the mouth it reaches, m. `tests/integration/test_bell_paint.gd` lists those hulls (Omega, Nova, Hyperion).
- The far mesh and the pieces of a broken-up ship go without the paint.
