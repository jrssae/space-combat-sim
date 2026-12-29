# Capital-ship pitfalls, with their evidence

The pitfalls of `docs/howto-capital-ship.md` (its section 15), each with what it cost. The Omega's are from M10-T68, the
station's from M7-T19, the game-side ones from the strike carrier's move onto the capital framework (M10-T122). Add a pitfall
here when a build or a review finds one.

## The asset

- **Patching a hull after the reference changed.** 9 rounds; the stern's mismatch went from 0.83 to 0.80 in round 8.
- **Whole-ship scores pass while detail is missing.** 4 rounds passed IoU >= 0.90 with the face, sides and rear details
  missing; the maintainer asked "Are you evaluating against the Agamemnon?"
- **A harness a box can fool.** Fill limits calibrated on box proxies; the best box at 0.599 against 0.6.
- **Self-judged sheets.** The builder's own sheets passed what the reviewer and the maintainer then rejected.
- **A balloon of a hull.** Smooth normals across 49 290 corner vertices; 3 262 after splitting hard corners.
- **Pattern in the atlas.** 0.93 m a texel on a 1.7 km hull; blurry blocks at 50 m.
- **A tile of soft rectangles.** Magnified-pixel look and a 16 m weave at 300 m, whatever its resolution.
- **Raised plates and diagonal strips the show lacks.** Removed in Q109 after the build.
- **A name-board ratio for tone.** Misleading; the maintainer judges tone by eye.
- **Turrets drawn twice and off the model.** Each of the Omega's twelve gun houses carried a generated turret 4.6 m low inside
  the measured house, with a 23 m barrel the Agamemnon lacks; the aft ring pointed forward against the reference. The
  maintainer found it in the showcase (2026-12-03).
- **A drum lattice that stood still.** The lattice on the Omega's drum's fore face (1 188 faces) was measured with the collars and
  filed in the fixed magazine, so it stayed put while the drum turned; the maintainer saw it in the showcase (2026-12-03).
- **Late gates.** The 100-Omega bench found a GDScript ram check costing 10.6 ms; the catalogue page went stale; two
  capital-gun tests broke on CI.
- **Sparkles.** What `scripts/sparkle_probe.sh` (`tools/refview/sparkle.py`) names: `glint` and `lit face` are thin edges, which
  `SparkleGuardEffect` calms on screen; `paint, maps` and `glint, maps` are the atlas at small sizes (thin charts, too little gutter),
  fixed in the build; `cracks` are open sky, so look there first.
- **Flashes.** Plates that light up white for a few frames as the ship turns: `scripts/flash_probe.sh <out> <name> <ship type>` flies a
  ship by hand and films every frame. With `plan=sun off=space` it holds the ship still and leads the sun round it, which shows what
  every maneuver does, as the chase camera is fixed to the ship (`FLASH_ROUND="240 220"` sets the circle). `tools/refview/flashes.py`
  lists what is bright for a few frames only; the cure is in `architecture/performance/sky-and-upscaling.md`, "White flashes on distant hulls".
- **Engines that blink.** `flash_probe.sh` with `plan=thrust` flies turns, taps and reversals under thrust and notes for every frame the thrust the
  flight step gives and the level each engine shows; `film=0` keeps the numbers only and needs no GPU. In play, the console's
  `thrustlog` saves the last 15 s of the same numbers right after a flash was seen.
- **A white flash with a black middle.** One infinite pixel, spread by the glow. Under MSAA an edge pixel's varyings and UVs may lie far outside
  their range, so clamp them before `exp()`, `pow()` or a division. `scripts/pixel_probe.sh ship=<type> exec="aa msaa_4x"` starts
  the engines over and over and names the render pass; in play, the console's `pixelwatch` does.
- **Unaccounted memory.** A black emissive map bound for 10.7 MB; band maps missing from the manifest budget.
- **Badly framed close-ups.** Edge-on slabs and recesses where the plates should show.
- **Slow hull tests.** 19 minutes on CI, past the shard limit, until the hull was built once a module.
- **Wrong credit.** The reference's author was first named wrong; ask.
- **Cracks between sections.** On Babylon 5 (M7-T19, station sections and near-only detail) the importer does not hold a
  section's border still (up to half its border vertices gone at coarser levels), so each section carries a 6 m skirt in its
  cut planes (`sections.SKIRT_M`, 9 480 triangles on Babylon 5). Budget for it.
- **Sections that buy nothing yet.** On Babylon 5's 40 k-triangle hull, slicing left GPU time unchanged and raised draw calls
  near the station from 15 to 18 up to 41 to 44 (M7-T19); the sections were the base later detail was built on. Measure
  before and after, and claim no gain you have not measured.

## The game side (the strike carrier, M10-T122)

- **A flip that never ended.** The helm's flip to brake ended at 0.5 m/s of error, but the seek under it coasts below 1 m/s:
  the bow stayed on its burn heading for good. Both now read one threshold (`capital_helm::FLIP_EXIT_MPS`).
- **Turning onto the error, not the order.** Told to come about and run, the hull turned onto its velocity error instead of
  the heading it was given. The need to slow is measured along the ordered heading, and new orders end a flip.
- **One engine and no side thrust.** A pure flip-to-brake hull could not hold a 12 m/s weave, recover from a shove or line
  up on a gate; 2 m/s2 of side thrust fixed all three (Q155). Retros stayed off.
- **A parity recording broken by a better rule.** The helm's recorded case kept the old flip rule; the new one is keyed on
  a flag only the recording leaves off. Check `test_capital_helm_parity.gd` after any helm change.
- **Tests that depended on the arrival's attitude.** A hull that turns about to brake arrives at any angle: tests wait for
  the helm to settle (`StrikeCarrierCase._settle`), or count from the moment the helm is told to come about.
- **A scuttled carrier killed by its own jump point.** A point whose opener is disabled collapses on whoever is in its
  mouth: a hulk test moves the carrier clear first.
- **A marker reading `STRIKE_CARRIER CARRIER 4`.** The pool's class name reached the HUD; the pool sets
  `targetable.class_label`.
- **A showcase hull that drifted.** The line-up entry built a box in its place; a real `CapitalShip` is held on its course.
- **A number drawn from the node name.** The complement's launch count changed with the node's name (`CORSAIR_3`); it is
  drawn from the display name, read once when the fighters come aboard.
- **A far carrier that never launched.** 40 km from the player a capital is parked for the low-attention tier and its
  children stop ticking, while its native brain still reports threats: place a test's capital near the player.
- **A new class the play copy does not know.** A commit that adds a `class_name` needs `--import` in the main checkout
  before the maintainer plays, as a native change needs the library rebuilt.
