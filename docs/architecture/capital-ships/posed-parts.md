# Architecture: Factions and capital ships, parts with two poses

### §22.31 Parts with two poses, and emitters whose beams meet (M10-T36)

Tests: `test_vorlon_destroyer`, `test_capital_poses`, `test_opening_hull`, `test_ea_mining_transport`, `test_beam_focus`, Rust `rotors::tests`.

- **Parts with two poses.** A piece whose manifest entry has `swing {closed_deg, move_s}` in place of a spin is a
  `CapitalPosedPart`: modeled open, it closes round its `axis` through its `pivot` by `closed_deg` (up to 180, either way) in
  `move_s` seconds. It is a row of the same core call as a drum, with bounds, so body, hit surface, near and far mesh, far shots and
  wreck share its one turn, near and in the tier. `CapitalPoses` (`ship.poses`, null without such parts) decides twice a second:
  closed while the ship fights (`CapitalFight`: its brain engages, its pilot fires, or it is hit) until `poses.calm_s` (`capitals.json`) after,
  while a craft is at its dock, and while anyone holds it with `hold_closed(who, on)`. A capital has no docking of its own yet:
  whoever adds it calls that. Without power the parts stay as they are; `reset()` (pool, respawn) opens them at once.
  One turn round one joint, or one slide along one line. The generators' crossing check still sweeps a turning piece all the way round.
- **A part that draws in** (the Vorlon transport's petals). `closed_width` in its swing (above 0, at most 1): the picture is drawn narrower along the turn
  axis as it closes, evenly over the way, near and far mesh, far shots, and wreck alike (`Rotor::drawn`, `CapitalPosedPart.draw_turn`). A body cannot be scaled, so the hit
  shapes come in two sets and change to the narrow one the moment the part is told to close, and back once it is told to open.
- **A hull that opens by order** (the mining transport). A swing `{open_m, move_s}` is modeled closed and slides `open_m` along its `axis`.
  Such a ship flies closed: `ship.poses.order_open(true)` opens it once it lies still (under `poses.still_mps`), `order_open(false)` shuts
  it, and so do the holders above and a brain that sends it anywhere (`LEAVING`). Until it is shut `ship.stands_open()` holds:
  `hulk_command` empties every flight command, the player's too; it neither jumps (`CapitalRetreat.STANDS_OPEN`, `JumpPointPool`) nor takes a craft on its
  collars (`ShipDock.closed_reason`). A piece with `runs_open` turns at its `spin_rad_s` only then (`capital_set_rotor_spin`), and
  lights of role `hold` burn only then (`CapitalBayLamps`). Console: `capital parts open`, `close`, `free`. A pilot has HOLD in the comms menu and fire
  ([§22.18](flown-capital.md)); no brain orders it yet. `poses.holds` gives the clear room in it (`CapitalPoses.hold_room`), which a mission reads with
  `m.hold_of(name)`: how far open, what is ordered, a point, a radius and the widest thing that fits in between the pins. It catches nothing yet.
  Rocks for a mission that does are at most 60 m across, so they pass the pins, which stay as they are.
- **Emitters that meet.** `hardpoints.json` may list `emitters` (`name`, `section`, `position`, `forward`; two or more, on the
  hull that does not turn) and one `meeting_point` (`name`, `position`); one without the other is refused. `BeamFocus`
  (`ship.beam_focus`) holds them. It fires nothing: that is the weapon's.
- **Their beams** (`CapitalGather`, `ship.gather`; null unless the hull has a focus and its beam's spec a `beam_gather_width_m`). Looked at twice a second with the brains, near and in the tier (drawn only near).
  They stand from each emitter to the meeting point while the ship means to fire (its brain engages, a beam charges or burns) and the
  shield's `hold_s` after: the warning of the shot. With a row in `bow_shields.json` they are the shield too (`BowShield.join_capital`): it covers the ship's
  posed parts and stops its healing. An emitter's section shot off takes its beam along; none, or no power, and there is no shield. `keep(true)`
  holds them up without a shot, `keep(false)` down, `free_again()` ends either; a pilot who holds the trigger does the first ([flown capital](flown-capital.md)). Console: `capital gather [on|off|free]`.
- **What a hull brings.** For moving parts, `PieceSpec(name, atlas, pivot, axis, closed_deg, move_s)` per part (`open_m` for
  a slide, `runs_open` for what turns in a hold, `fixed` for what never moves and can break off a ship that flies on, `CapitalRotor.come_off`, such as
  [the mass driver](mass-driver.md); `CapitalSpec.indoors` puts the hold's walls on the interior layer) and its sections on that piece. For the emitters, hardpoints of kind `emitter` and `CapitalSpec.meeting_point`. For two paints, a sheen with
  `variant_share` 0.2 and its second colors (`docs/assets-capital/shared.md`): the display name picks, so a ship keeps its
  paint, on its moving parts too. No script. A broken swing or focus stops the build with a warning that names the entry.
