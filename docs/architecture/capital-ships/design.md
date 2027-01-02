# Architecture: Factions and capital ships, design

Part of [Factions and capital ships](../capital-ships.md): M10's design for capital ships in the game, their sections,
blasts, hulks and break-up, their weapons and AI, and the ancients' mechanics (D12.4 to D12.11), moved from the milestone
file on 2026-12-14 (T127). The other §22 pages say how each part was built. D12.1 and D12.2 are in
[the asset pipeline](../assets.md), D12.3 in [AI and wingmen](../ai.md).

### D12.4 Capital ships in the game

- A capital-scale `ShipSpec` (mass, inertia, thrust from the engine hardpoints, slow turn rates, `can_open_jump_point`,
  the sections) flown through the native flight step; a `RigidBody3D` with zero damping (`DAMP_MODE_REPLACE`), forces
  re-applied every tick; compound collision from the manifest; rotating sections as `AnimatableBody3D` (the Omega's drum).
- Hit volumes per section in the native core, so the hit sweep, the rams and the turrets' line of fire see the real
  shape; `Targetable` kind `CAPITAL`, a broadcast range; the low-attention tier carries capitals and hulks as rows.
- Jump capability per class (Q22).
- Propulsion per hull (Q51): `reaction` hulls brake on retros where they have them, else flip and burn; `gravitic` hulls push
  along any axis at a fraction of their forward thrust and never flip. Broadcast range by class (Q51).

### D12.5 Sections and subsystems

- A hit lands on the section its hit volume belongs to (M4's `DamageZones`, M7's section damage). A section lost takes
  what it holds with it: its weapons stop, an engine section's thrust share is gone, a hangar's bays stop launching, a
  bridge lost cuts control, a reactor lost cuts power in stages.
- The ship is **disabled** (D12.7) when power or control is gone and no explosive section has blown; it is **destroyed**
  (D12.8) when a reactor, magazine or fuel section blows.
- Subsystems are targetable (Q17).
- **Rules (T03, Q53; T65, Q72).** No armor. Sections share the hull by a template per role (docs/assets-capital.md, "Weapons and loadouts (T03)").
  Only the part a shot hits takes its damage: a subsystem (a mount, an engine, a bay, the bridge or reactor section) takes the
  full damage and the hull half; any other hit lowers its section and the hull; a lost section's hits go to the hull. A
  magazine, fuel or reactor section at 0 blows (destroyed), a hulk or not. The bridge at 0, the reactor at or below 10 % (Q78)
  or the hull below 10 % makes a hulk with no power (Vorlon and Shadow ships explode instead); a docking with it aborts. Mounts have their own points (light 300 to beam emitter 2 500), engines and
  bays 1 500 each (placeholders); each dies with its section. Stations take the same (Babylon 5 included, always
  destructible). *(Before T65: a reactor shut down first and blew after another 50 %, a lost bridge left last orders at half
  rate of fire, and a lost section passed half on to the nearest live one.)*

### D12.6 The blast model

- One native kernel for every blast: mines, missiles, torpedoes, explosive sections and every ship's death. A blast has an
  energy and a radius; the damage to a hull falls smoothly to zero at the radius, measured from the blast's center to the
  hull's nearest hit volume, and the same falloff gives the push on nearby bodies. T09 pins T03's curve in tests.
- A ship's death is a blast scaled by its class and what is aboard (Q18), replacing the placeholders M4 left on
  `HitInfo` (1e5 J a kilogram of hull, four bounding radii; §17.14) and the mines' flat 200 points. M4-T23's far flashes
  read the same energy.
- Run in the tick on the main thread like the hit sweep, identical with 1 and 6 threads.
- **Numbers (T03, Q53).** Each source has a center damage `D0` and a radius `R` from a table by class and section kind
  (docs/assets-capital.md, "Weapons and loadouts (T03)"): falloff `(1 - (d/R)^2)^2`, damage to the nearest section; push `dv = I0 f(d) A / m`, capped at
  50 m/s; the flashes' energy `5e6 J x D0`. `R` is the fireball times 1.2: a fighter's death hurts within 30 m (60 at the center), an Omega's
  reactor out to about 1 km, a dreadnought's at most 1.26 km (7 500 at the center). The table lives in `data/capitals/capitals.json`;
  the manifest's `sections[].blast_energy_j` becomes a lookup by class and kind.

### D12.7 Disabled hulks

- A disabled ship loses power, control and thrust in stages, stops fighting and drifts on its last motion. Its brain is
  released; it stays `Targetable` and its sections can still be hit.
- In the tier it is a `FLAG_HULK` row (§17.14), never removed for being idle; there is no cap on hulks. `scuttle()` makes one silently; the ancients explode instead (`hulks.never_hulk`).
- A jump point it held collapses (M6-T23's rule); an explosive section hit later blows it up (D12.8).

### D12.8 Staged break-up

- A capital's death is a plan, not one effect: secondary blasts walk from the explosive section outward, sections come
  apart as chunks on their own motion (M3's `StagedWreck` and `BreakupPlan`, generalized from the Starfury to sections),
  fires and venting, the reactor's blast last; each blast is a D12.6 blast and a far flash.
- Explosions pooled with shared meshes and materials (M4's review item L10).

### D12.9 Weapons

Settled in T03 (Q53). Kinds, numbers, every hull's loadout, mines and the balance fights: docs/assets-capital.md, "Weapons and loadouts (T03)"; the data is
`data/capitals/loadouts.json` (hull tasks build their mounts to its counts, T12 to T16 read its numbers).

- **Kinds, each one native row kind:** light, medium, heavy and fixed bolts (M5's turret rows, §18.10, new mount kinds);
  pulsed beams (one tick, first hull on the line) and sustained beams (each tick for a few seconds, sweeping) as beam
  rows with no node per shot, drawn in one batch per kind (M4-T20 measured about 20 us a beam through a `Projectile`);
  missiles and torpedoes on M4-T20's guidance path; interceptors (the grid battery, §20.3); two mine kinds (Q20).
  Each faction's show weapons are `WeaponSpec`s of these kinds with their own numbers and at most one trait, `kinetic`
  (an interceptor needs 2 pulses).
- **No armor.** Fighter numbers stay as M5 left them. Hull points from 5 000 (Sunhawk) through 30 000 (Omega), 75 000 (Victory)
  and 90 000 (Sharlin) to 120 000 (Vorlon heavy cruiser); anti-capital damage set so equal capitals take 4 to 8 min; anti-fighter guns at fighter scale.
- **Interceptors** (Q9) on the Omega 6, Warlock 12, Hyperion 2, Victory 15, and at half rate the Nova 4 and the Stormfalcon 1:
  4 pulses a second, 1.5 km reach, hostile shots that will meet their hull or a covered friend's; a pulse stops a
  bolt or missile, 2 a heavy or kinetic bolt, 3 a torpedo (a weapon may set its own `toughness`); never beams, blasts or rams. They fire first.
- **Mines:** `mine_prox` in scenario minefields for every younger faction; in battle only the G'Quan's energy mines,
  dropped astern. Radar shows a hostile mine within 1 km.
- Every kind's per-tick work is in the native core, threads identical, parity recordings green. M4's stand-ins
  and their counters (L11) are gone (T45).

### D12.10 Capital AI and carriers

Settled in T03 (Q16, Q17, Q53).

- **The `capital` brain** is native and runs in the AI job one tick behind like every brain, its commands applied at the
  join against the pilot's stamp. It absorbs T07's GDScript `CapitalHelm` (about 52 us a tick for one capital): the helm
  (reaction with retros or a flip; gravitic) runs every tick in Rust, the brain thinks at 5 Hz staggered; budget about
  8 us a tick a capital, threads identical, parity recordings for the helm.
- **States.** Approach; Engage: hold 0.7 x the main weapon's range and take the attitude that maximizes mount dps times
  bearing (broadside for turret ships, bow-on for fixed bow guns or a hull that asks for it (Q197), belly-on for the Xill, without passes); Screen: an
  escort holds 0.8 to 1.2 km off its charge; Launch: a carrier launches on a hostile within 15 km; before a jump it docks its
  fighters, or in a fight has them form up and follow it through; Withdraw at hull under 30 %, reactor under 50 % or every main engine lost: through its own point, else a friendly
  point within 20 km, else a gate, else it fights on (a disabled ship cannot); Hold on orders (the player's: M10-T168).
- **Targets:** `threat x value / time_to_kill` with doctrine weights per faction (`capitals.json`). Anti-capital mounts
  take the brain's target; anti-fighter mounts pick their own on the turret rows, without the grid's "never first".
  Subsystems (Q17; the maintainer, 2026-11-25): heavy weapons and beams aim at the closest part of the target, but take a
  vital spot when one is available (standing, inside one of their arcs, with a clear line that meets the target on it): the
  target's mounts bearing on it when outgunned (enemy dps over 1.5x its own), a withdrawing target's engines under the Centauri
  and Drazi "cripple" doctrine, then its reactor, magazine and bridge; re-picked at each think.
- **Fighters' attack runs:** approach along the direction least covered by the target's arcs (beams weighed most),
  re-planned every 2 s; fire on the run in from 1 500 m at a subsystem (mounts covering the approach, interceptors, engines,
  bays; torpedo craft the reactor), then circle 350 to 700 m off the skin in darts and bursts of fire; abort at half the
  squadron lost, regroup at 5 km. Raiders leave a warship alone unless it shoots at them (Q465); what they do to a civilian is in [brain.md](brain.md) "Raiders' runs".
- **Carriers** launch their faction's fighters (Q53's counts) from their bays and tubes through the ship pool, replacing
  M4's stand-in launches; M7's launch sequence for AI ships is reused where it fits. Recovery into their bays as the raider carrier's (Q73, T17).

### D12.11 The ancients' and special mechanics

Settled with the maintainer in T04 (Q297, Q298). Every number is a starting point that balance testing (T90) may move.

- **Healing.** Who: the Shadows' and the Vorlons' ships and fighters (organic hulls), and at half their rate the White Star, the Victory, the Drakh
  carrier and the Drakh raider (Q307). Everyone else never heals.
  - A damaged section not hit for 10 s heals. The whole ship heals 0.1 % of its full hull a second (0.05 % for the semi-organic), shared among its quiet
    wounds, never to more than 30 % of the full hull above the lowest the hull has ever been (Q313), nor above full.
  - A destroyed section, beam mouth, engine, bay or turret stays destroyed. A Vorlon ship does not heal while its shield is up (Q235).
  - Shown by a pale part of the hull bar (what can still heal), a pulse on the section in its wireframe (the target's and the pilot's own), and a dull gray patch on the hull that
    closes. Never violet veins (Q224) or a rippling skin (Q223), which mean other things.
  - A computer-flown ship that has begun to withdraw keeps withdrawing, even when healing lifts it back over the limit. It comes back after a repair, or once
    healed above half its hull while its allies still fight (Q308), if it can open its own jump point; a carrier with the fighters that got away with it.
- **Shock.** A Shadow ship that loses a section drifts and holds its fire for 8 s.
- **Minbari stealth.** The Sharlin, the Nial and the Flyer cannot be locked from farther than this (the range the HUD shows):

  | Target | From a warship | From a fighter |
  |---|---|---|
  | Sharlin | 6 km | 3 km |
  | Nial, Flyer | 3 km | 1.2 km |

  - Without a lock: the contact, a dashed box, its range and `NO LOCK` stay, and wing orders still work. There is no lead marker, auto-track, choice of a
    part or closing speed, nor a name if it is not identified yet. The player's guns still fire, by eye; a computer-flown ship holds its fire.
    Missiles fly straight on and home only within 1 km. Mines need no lock.
  - **Allies extend the range:** any friend with the lock gives it to the whole side, until 5 s after the last one loses it; for ships with sections
    only, not the Nial or the Flyer. The HUD says who gives the lock, and tells the one who does.
  - Friends and neutrals see the ship as usual. Player and computer follow the same rule, and a stealthy ship does not broadcast its identity to enemies.
  - A computer-flown attacker without a lock closes to 0.9 of the lock distance, or it would stand off out of reach and never fire.
- **No stealth or jamming for the Shadows, the Vorlons or the White Star** (Q298).
- **Telepaths** freeze a Shadow ship only where a mission says so, for a time it sets.
- **Settled in rows of their own:** the battlecrab's transit and beams (Q223), its shot at a jump point (Q224), the Vorlon beams, shield and
  jumps (Q228, Q229, Q235), the Shadow and Vorlon fighters and the Drakh raider (Q280 to Q282).
- Fixed input to T04 (Q44): Shadow ships shimmer in and out of hyperspace; no jump points, no gates.
- Fixed whatever T04 decides: per-tick work in the native core, threads identical, gameplay through `FlightCommand` and
  `CombatCommand`, no wall clock.

D12.12 (the player at a capital's helm) came with free flight (M10-T168); docking with one to take its helm moved to M52 (`docs/roadmap.md`).
