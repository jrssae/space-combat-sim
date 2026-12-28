# Architecture: Factions and capital ships, civilians in a fight

### §22.34 A fighting captain keeps clear of civilians

```
native/src/capital_brain/bystanders.rs     `keep_clear`: the course a captain takes in place of its own when that would run it, or swing it, into a civilian
native/src/capital_brain/bystanders/line.rs  the same for a fleet that runs in as one line on orders
src/game/fleet_closing.gd                  the run-in: takes the line's course, slides the whole line aside, asks the civilians in its way to stand aside
native/src/capital_brain.rs                the think: `off_bystanders`, last of all, on the course or on the detour round stations and rocks
```

A captain minds the other capitals ([§22.28](apart.md)), stations, wrecks and rocks. A freighter is none of these. A warship flown by orders is kept off
civilians by `HullRoom` ([jumpgates](../world/jumpgate-and-vortex.md)); one that fights steers by its brain, and this is the brain's own rule. It runs in the
capital brain's think (AI job, 5 Hz, frozen rows, no randomness).

- **The look ahead.** The think flies its own course on for 30 s (longer for a hull that turns or slides slowly) as its helm would: the hull turns at the pace its
  thrusters allow, one that turns about to brake does so, its way bends no faster than its engines push. The hull is its volumes and the sweep of its turning parts, a
  civilian its sphere, flying straight on. The course stands unless the hull comes nearer than 60 m to one, or nearer than it is already.
- **The other course.** Slower, bent up to 55 degrees to any side, slid aside, or slow ahead with a slide (what a wide hull does about somebody close ahead), each with the
  turn as told, half of it, or none yet. The nearest to its own that stays 90 m clear for a minute wins. One that only keeps 20 m for half a minute may win too, at a
  price, and so may a stop: among many civilians it goes on into its fight between them. A turn that waits slides the hull away from whoever is in its sweep, so the wait
  ends by itself.
- **No way free.** It takes the course that stays clear the longest. Somebody no course helps against is left out, so that they do not hide the next one.
- **Its cost.** Nothing without a civilian near. Each heading's turn is flown once for all its courses, a civilian is looked at only once it can be near, and a course is
  kept for up to a second while it does as was expected of it.
- **What stays.** Its target, aim, orders and guns. A changed course is held to §22.28 again and gets its detour round stations and rocks anew.
- **On a detour** it only slows and holds its turn: the line is the one that is free.
- **With no fight** it goes round too, and takes the course it had up again.
- **Who counts.** Civilians of every side (the `civilian` role), but the one it is told to attack, and for raiders every hostile one. Fighters look after themselves.
  A liner or a mining transport is a capital and kept off by §22.28. A civilian that would run into the hull even if that lay still is taken to go round, as its pilot does,
  until it is 10 s off.
- **Not held to it:** a ship on orders, one the player flies, one running into its own jump point.
- **A fleet on its way in** (`FleetClosing`, up to 100 m/s) keeps clear as one line until its captains have the helm. The line's first ship looks ahead for all of
  them, in the same think: the same courses and costs as one ship's, flown by every hull of the line at the pace of the weakest, none faster than told. The line slows, bends or
  slides as a whole and keeps its places; free again, it goes on straight in from where it is.
  Raiders keep clear of their prey too until then. Civilians in its way are asked to stand aside (`HullRoom`), its enemies' are not.
- **Fire** holds for them too: no computer-aimed gun, turret, beam or launcher fires through a craft its side does not hold hostile ([§22.21](carrier-wings.md)).
- **An enemy's civilians without a gun** (`SimCore.set_harmless`: no turret, no gun of their own, no missiles; the shuttles, the tender, the liners) are left alone: no
  captain, gun, launcher or beam of a warship, no pilot and no gun of Babylon 5's grid, near or far, takes one for a target by itself, and no wing is launched at one
  (`Rows::spares`). An order still does: a mission's, a captain's to its fighters, the player's to his wing (`Context::is_sent_at`: the leader's target under ATTACK MY TARGET, or the
  pilot's objective). Raiders and peoples that hunt go after them. An armed freighter is an enemy like any other.
  Nothing waits for them to die either: a pilot keeps them apart from its hostiles (`Lists.spared`), so a wing with no others left flies its patrol, guards, forms up or goes home;
  they raise and hold no station alert, and they are no threat to the cargo pods, a tender, a carrier's course, a jump call or a captain's sitrep (`SimCore.spares`). Only a
  civilian still runs from them.
- **Peoples that hunt** (`hunts` in `data/factions.json`: the Shadows and the Drakh) mind no civilian that is not on their side, on their course or in their line of fire, and attack them
  ([brain](brain.md) "Targets").
- **Tests.** Rust `capital_brain::bystanders::tests` (closing in, crossing ways, a turn with a freighter in its sweep, a slow hull, prey, a detour, no fight, orders,
  a crowd, one already close, one it cannot avoid, and the look ahead against the helm) and `line::tests`; GUT `test_capital_bystanders` (the main scene, a fight and a way in; 1 and 6
  threads, threaded and delayed), `test_warships_spare_civilians`; for pilots and the grid Rust `brain_behaviours::tests::unarmed` and `grid_kernels::tests`, GUT
  `test_pilots_spare_civilians` and `test_station_alert`.
- **Known gaps.** A warship nearly at rest cannot get out of the way of a craft that nobody flies. A shot at a warship may still meet an enemy's civilian on its way.
