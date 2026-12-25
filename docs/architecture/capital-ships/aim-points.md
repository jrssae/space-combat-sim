# Architecture: Factions and capital ships, where capitals aim

### §22.30 Aim points and the guns the helm aims (Q198, Q288)

```
native/src/solid_point.rs            where a hull is solid (`ScsSimCore.solid_points`), engine-free
src/capital/capital_aim_points.gd    CapitalAimPoints: a point to aim at for each section, nozzle, bay and mount, once per hull type
native/src/capital_brain/aim.rs      which part to aim at (the rule is in [§22.10](brain.md))
native/src/capital_brain/attitude.rs `bow_to`, `over`: the bow's heading for guns locked ahead
```

- **Solid points.** What a brain hands on is always a point inside the target's collision (`BrainPoint::aim`, `BrainMount::aim`), for the
  middle of a part can be open space. A section: the middle of its largest volume, or the mean of its convex hull's corners when that middle is
  outside the hull. A nozzle, a bay's mouth or a mount: the nearest spot 1 m under the skin (half way into a plate thinner than that).
  `CapitalAimPoints` works them out when the first ship of a type joins; `capital_set_aims` hands them to the brain's table. A turret that turns as
  a body of its own is taken at rest.
- **Guns locked ahead aim with the bow.** While a gun or beam locked ahead works, the bow goes to solid hull (`attitude::bow_to`), in approach, in a
  fight and on a screen: the target's middle when that lies in a volume at least 20 m thick every way (`solid_in_the_middle`: the Omega, the
  Nova, the Primus), for most hull lies round a line there; else the standing section nearest the middle that is as thick (`aim::solid_middle`:
  the Hyperion's bridge, for its middle is an open truss), the nearest of all on a hull of thin parts. Without such a gun, the target's middle.
- **An order onto a part** turns the bow, and so those guns, onto that part.
- **Not the nearest part,** which the brain names for the guns that turn: with the bow on it, a fleet's guns did about an eighth less damage, since shots
  near a hull's end pass it more often.
- **The strongest gun first.** The heading lays the line of the strongest gun or beam locked ahead on the point, not the bow's
  (`attitude::locked_height`, `over`; equals: the middle of their lines): its height over the ship's middle pitches the hull (the Avioki's,
  123 m low, 1.7 degrees up at 4.2 km). A line within 10 m of the middle (the White Star's, 4 m) changes nothing: the part it is laid on is at
  least that thick either way. Lost guns no longer count.
- **On target.** A beam that turns fires once it lies within half a degree of its order's point; one locked ahead, and a fixed gun, when its line really
  meets the hull.

Tests: `test_capital_solid_aim` (every built capital's points against the physics engine's shapes; an open hull from abeam and at an angle; guns and beams
on the ends of a broadside hull), `test_capital_brain_threads` (1 and 6 threads), `solid_point.rs`'s own.
