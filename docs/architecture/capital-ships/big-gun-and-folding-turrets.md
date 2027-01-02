# The big gun, beams in turn and turrets that fold

Part of [Factions and capital ships](../capital-ships.md). What the Victory (`isa_victory`) brought to the shared code; no code names the hull.

### §22.33 The big gun, beams in turn and turrets that fold

```
src/capital/main_gun.gd            MainGun (a CapitalShip's child): charge, shot, the minute without power, the arcs; when an AI spends it
assets/shaders/main_gun_arc.gdshader  the arcs and the shot: strips turned to the eye that break up into lightning as they fade
native/src/turret_fold.rs          the turrets that fold, engine-free: up and down, and the beam's part in the aim; turret_fold_rows.rs the shell
native/src/beam_kernels.rs         Beam.turn (fires in turn), Beam.ride (a turret's barrel), Beam.kept (its captain holds it), Beam.whole
```

- **Beams in turn.** `turns` on a beam's hardpoint names its group on the ship. No two of a group light up closer together than the
  weapon's cycle shared by the group (`BeamMounts`, `gap_s`; `Beam.turn`), so one is on while the others recharge. Of those ready, the one
  that waited longest goes first; one that cannot bear does not hold the others up.
- **Turrets that fold.** `folds` on a mount with an `arc` ([§22.17](turning-guns.md)): it lies on the hull until its ship fights.
  - All of a ship's turrets rise together, in their model's `deploy_s`, as soon as one has a shot to stop or a target for its beam, or the ship
    has an order. After 12 s with none of these they turn to rest and fold. None turns or fires before it is up.
  - `CapitalGunPair` plays the model's `motion` nodes with the rows' share (`raised`), as `TurretRig` does.
  - **Known gap:** its collision is the raised gun's, folded or not.
- **A beam on such a turret.** A `beam` hardpoint that names its `turret`. The model says whose barrels are whose (`beam_barrels`,
  `interceptor_barrels`). The two share the aim: a shot to stop has it first, the beam's target the rest of the time. Each tick
  `CapitalBeams` asks the guns where the turrets hold their beams (`fold_lines`), and hands back what the beams want (`lead_folds`).
  The beam fires once its barrel points within half a degree of the target, never within 20 degrees of straight off the hull.
- **The big gun** is a beam locked ahead whose `WeaponSpec` has `blackout_s`. Its target is hit as a whole (`Beam.whole`): the damage goes to
  the hull's total, and a section it passes keeps a quarter if the hull outlives it. A hull's `damage_scale` does not touch it.
  - **Build-up:** the pilot's press and the charge as one (`MainGun.build_up`), seen and heard from the press on.
  - **Charge:** `beam_charge_s`, in which the arcs grow from the seats with the role `big_gun_arc` to where they meet (`meet`, the way from the seat).
  - **The light:** the arcs light the hull behind them orange. As the shot fades the lines thin out and jump about, and turn orange as well.
  - **After the shot** the ship is in shock for `blackout_s` ([§22.2](framework-hulls-damage.md)): no thrust, no weapon. `MainGun` puts out its
    lights and its engines' glow, and brings them back over the last 3 s. A repair ends it early. Disabled in the dark a ship stays dark, and so do
    the pieces of one destroyed in it: a hulk's lights die from what was lit then (`CapitalLights.power`, `HulkStages.start`).
  - **An AI captain** fires it only at a capital with `main_gun.least_hull` points left (`capitals.json`; 36 000), and never while its ship
    withdraws (`MainGun.worth_it`): a minute without power would keep it there. It gives a charge up when its target is gone or it turns to
    leave. The brain leaves the gun out of what the ship can do (`CapitalBrainSpec.mounts`), so a ship in the far tier never fires it.
  - **Flown** it is a weapon mode of its own, "big gun", the last of them; the hull's other beams on the trigger burn their charge down
    together, as on any flown hull ([§22.18](flown-capital.md)).
    - **Hold to fire:** the trigger has to be held for the weapon's `hold_s` (`Beam.hold`, 0.6 s); a tap does nothing. A friend in the line does not stop it, as with every weapon on the trigger. The weapon's bar and
      the row HOLD fill with it (`MainGun.shown_share`, `CapitalStatus.main_gun_row`).
    - **No way back:** once set off it charges and fires, whether the pilot lets go, chooses another weapon or opens the ship's menu. Only
      the loss of the gun, or its ship disabled or destroyed, stops it.
    - **One press, one shot:** a trigger still held after the shot, or already down as the mode is chosen, starts nothing (`Hold.spent`,
      `FlownWeapons`).
    - While it is chosen the HUD says what the shot costs, and after it counts the seconds down (`OwnShipOrders.power_text`).
- **Readouts:** `beams.big_guns`.
- **Tests:** Rust `turret_fold::tests`, `beam_kernels::tests::turns`, `damage_store::tests`; GUT `test_isa_victory`, `test_beam_mounts`,
  `test_flown_weapons`, `test_flown_big_gun`, `test_hulk_stages`; Python `test_capital_loadouts`, `test_isa_victory`, `test_isa_victory_layout`.
