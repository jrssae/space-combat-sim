# Architecture: Factions and capital ships, parts with two poses

### §22.31 Parts with two poses, and emitters whose beams meet (M10-T36)

Tests: `test_capital_poses`, `test_beam_focus`, Rust `rotors::tests`.

- **Parts with two poses.** A piece whose manifest entry has `swing {closed_deg, move_s}` in place of a spin is a
  `CapitalPosedPart`: modeled open, it closes round its `axis` through its `pivot` by `closed_deg` (up to 180, either way) in
  `move_s` seconds. It is a row of the same core call as a drum, with bounds, so body, hit surface, near and far mesh, far shots and
  wreck share its one turn, near and in the tier. `CapitalPoses` (`ship.poses`, null without such parts) decides twice a second:
  closed while the ship fights (its brain engages, its pilot fires, or it is hit) until `poses.calm_s` (`capitals.json`) after,
  while a craft is at its dock, and while anyone holds it with `hold_closed(who, on)`. A capital has no docking of its own yet:
  whoever adds it calls that. Without power the parts stay as they are; `reset()` (pool, respawn) opens them at once.
  One turn round one joint: no slide, no second joint. The generators' crossing check still sweeps such a piece all the way round.
- **Emitters that meet.** `hardpoints.json` may list `emitters` (`name`, `section`, `position`, `forward`; two or more, on the
  hull that does not turn) and one `meeting_point` (`name`, `position`); one without the other is refused. `BeamFocus`
  (`ship.beam_focus`) holds them. It fires nothing: that is the weapon's.
- **What a hull brings.** For moving parts, `PieceSpec(name, atlas, pivot, axis, closed_deg, move_s)` per part and its sections on
  that piece. For the emitters, hardpoints of kind `emitter` and `CapitalSpec.meeting_point`. For two paints, a sheen with
  `variant_share` 0.2 and its second colors (`docs/assets-capital/shared.md`): the display name picks, so a ship keeps its
  paint, on its moving parts too. No script. A broken swing or focus stops the build with a warning that names the entry.
