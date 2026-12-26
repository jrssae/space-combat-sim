### 15.18 The tender's welder

Part of [architecture.md](../../architecture.md); the ship is in [its own page](../../assets-civilian/ships/ea-construction-tender.md).

```
data/ships/welder.json                 every number: which hulls carry one and where, reach, pace, how far bars show, who waits
src/combat/weld_work.gd                WeldWork: the place nearest the tool, whether it can be mended, the points it gets back
src/combat/weld_arc.gd                 WeldArc: what is seen and heard of it: arc, glare, light, spatter, sound
src/game/tender_welder.gd              TenderWelder: runs it for the player's ship, finds the damaged ships; provider `welder`
src/game/patient_hold.gd               PatientHold: a damaged ship the computer flies lies still for it
src/hud/repair_marks.gd                RepairMarks: the hull bars under damaged ships
native/src/damage_store/mending.rs     mending a hull or a section from outside
```

- **Fire held welds** (`PlayerControls`, any binding of `fire`). The welder works on the hull nearest its tool within `reach_m` (5 m), measured to the hit
  shapes. With no hull there it burns a small flame.
- **Who.** Any ship that is not an enemy, near enough to be in play. An enemy, a wreck, a hulk, a station and the tender itself get nothing.
- **How fast.** A one-piece hull goes from nothing to whole in `small_s` (20 s) up to `small_radius_m`, a larger one in `large_s` (120 s): each at a steady share
  of its full hull a second. Once whole, its drive and turrets work again.
- **A capital** is mended by the section the tool is at, `section_s` (180 s) from nothing to whole. The living turrets, engines and bays on it are mended with
  it. A lost section and what stood on it stay lost, and hold back their share of the hull's points. The hull rises with the section as its hits lowered it;
  at a whole section the work goes to what the hull still misses.
- **Healing's limit** ([§22.26](../capital-ships/healing.md)) does not bind it: like any repair it lifts the lowest hull the ship remembers.
- **The bars.** Only the tender's pilot sees them: one under each damaged ship within `seen_m` (10 km), just below its outline, by the same `ShipLife` as every
  hull bar ([§15.17](fight-readouts.md)). Gray: the welder can do nothing for it. Within 1.5 km of a capital each hurt section has its own
  bar and name. The ship selected keeps the bar of its target box. A ship that keeps silent shows only within the sensors.
- **A damaged ship waits** for the tender within `wait_m` (400 m) of its hull if the computer flies it, and flies on past `wait_release_m`, once it is whole, or
  when a fight comes near (`fight_m`, or its own). A ship that docks, jumps or is told where to go by someone else does not.
- **Coming close is safe.** The tender's `ram_safe_dv_mps` is 4: touching a hull at under 4 m/s costs neither anything, and the brake stops it within reach from
  3 m/s.

**Tests.** Rust `damage_store::tests::mending`; `test_weld_work`, `test_repair_marks`, `test_tender_welder` (in the world: pace, reach, an enemy, a
capital's section, a ship that waits, a nudge, the brake, who sees the bars); `test_sfx_combat.py` (the sound).
