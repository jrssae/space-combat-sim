# Architecture: Factions and capital ships, stations and wrecks

### §22.25 Capital ships round stations and wrecks

```
native/src/capital_brain/stations.rs       the detour round the stations, wrecks and jumpgates ahead, and the stop in front of one
native/src/capital_brain/points.rs         the jump points as `stations` sees them, and whom each leaves alone
native/src/capital_brain.rs                `steer_clear`: that detour, then the one round rocks (§22.22) on top of it; `goes_m`, how far the brain goes
src/capital/capital_ship.gd                `set_course(heading, velocity, close_in)`: `close_in` flies close to a station on purpose
```

A station is kilometers of hull that stays where it is, so every capital that steers by its brain or by `set_course` orders passes it with room.
Worked out in the capital brain's think (AI job, 5 Hz, frozen rows), like the detour round rocks, and flown by the helm in the same way.

- **What counts.** Every hull with a surface whose body does not fly (Babylon 5's frame and its drum), and the wreck of a capital, led by its drift. A
  turning drum counts as the round it sweeps. The four arms of a jumpgate count as a station's hull does (`gate_rows.rs`, a row a gate, told by
  `GateArms`), the way between them being free as far as the ship's room allows. Living ships steer themselves, but for a
  station built as a capital hull (`Mooring`, §22.35), whose body does not fly either.
  The box round an asteroid field too dense for the hull counts too (§22.22).
- **Jump points** count from their announcement until they fold, a gate's too: three rounds about the funnel's axis, a little wider than its wall. Their walls
  kill whoever flies through them ([jumpgate and vortex](../world/jumpgate-and-vortex.md)). They come from the pilots' keep-outs (`VortexKeepOuts`), which leave alone the opener and
  the ships it carries. So a captain that hunts a ship to its jump point follows it no further than it can still stop or turn off.
- **Room.** The ship's own sphere and 60 m, however it lies; a line it already flies may come 10 % nearer. A ship that starts nearer (a launch, a
  fight at the hull) keeps 70, 45 or 25 % of it, whichever it has. Nearer than half of it, it lies against the hull: it does not turn, which would
  swing its bow or stern into it, but slides off at 10 m/s with its bow as told.
- **How far ahead.** A quarter turn and a slide past the station's girth on the mains, 30 to 240 s (an Omega about 10 km at 60 m/s, a Nova 4.5 km).
- **Which side.** When its way comes too near: the clear line in the smallest cone round it (6 to 145 degrees, 8 bearings), nearest to how it flies.
  Each line is judged from where the ship will be once its mains have turned and burned it onto it. It keeps that line until its own way is clear with 15 % to
  spare, or lies more than 110 degrees off.
- **Too near to turn in time,** a hull with retros slows first, its bow on its way; slow, it turns, then burns.
- **Stopping.** When it fights or leaves from a place before or at the station, it goes round nothing. It comes no faster than its retros can stop with room, and
  keeps its bow on its way until its side thrusters could stop it. An Omega therefore shows a station its flank later than it would a ship.
- **Drift.** With its way clear but its motion still at the station, it turns its mains onto the change, unless its
  hull as it is told to lie sheds that in time.
- **Who may come close.** Docking ships, liners and traffic at the station and the gate, and the ship the player flies (`close_in`). A move for a clear
  shot (§22.23) checks its own way, all but the jump points, and while a captain's guns are held it is only stopped in time, not led round.
- **Cost.** The think per capital and tick: nothing measurable away from a station, 2 to 3 µs more beside Babylon 5.
- **Tests.** Rust `capital_brain::stations::tests`; GUT `test_capital_stations` (a Nova against a dozen Starfuries beside Babylon 5, three seeds: one ram in
  each before, none now; a strike carrier, a Nova and an Omega on a course through its middle; 1 and 6 threads, threaded and delayed), `test_capital_jump_points`
  (a Primus after an Omega that jumps; 1 and 6 threads).
- **Known gaps.** A captain opens its point only where no capital is, but does not see one that flies up close behind it, too fast to stop: a friend 1 km astern
  can still be lost to it. A hull with weak side thrusters keeps the sideways drift of its detour for minutes after it, as after a rock.
