# What M10 learned about speed

Collected 2026-12-24, when the maintainer put further performance tests in M10 on hold: "add what you learned to the m10.5 notes. we'll do
additional tuning there". Nothing here is a decision. Machine: thesius (RX 6950 XT, i5-13600KF), 1920x1080, vsync off, 3D scale 1.00, Godot 4.8,
unless a line says otherwise. **Every number was taken while other work ran**, so read them as rough, apart from the paused pairs in section 2,
which repeat to 0.04 ms or better.

## 1. With real ships, a big battle is held up by the CPU, not the graphics card

M4's targets were met with boxes for capitals. `bench battle <n> hull=mix` (M10-T202) flies a seeded mix of all 32 finished ship types instead:
20 % capitals, three fighters to a civilian, guns firing, hulls invulnerable, hangars empty, Babylon 5 away.

| Ships | FPS | GPU ms | Speed of the simulation (1.00 is real time) |
|---|---|---|---|
| 100 | 86 to 93 | 1.8 to 1.9 | 1.00 |
| 500 | 25 | 2.5 | 0.99 |
| 1 000 | 17 | 3.4 | 0.83 |
| 1 000, paused | about 135 | 2.9 | - |
| 2 000 | 9 to 10.5 | 4.1 | 0.45 to 0.52 |

500 and 1 000 flew with every capital casting a shadow, which is about 0.5 ms of their GPU time; the paused row and 2 000 are without.

M4's boxes gave 65 to 71 FPS at 1 000. The two fleets differ in more than hulls (types, civilians, no box guns), so the gap is not the price of the
hulls alone.

- **The graphics card has room at every count.** It draws 1 000 ships in 3 ms, and the same battle paused runs at about 135 FPS.
- **The simulation tick is the wall.** At 2 000 ships a frame holds three ticks and takes 95 to 112 ms, so roughly 30 ms a tick (worked out, not measured).
- **Known parts of that tick (means):** AI 2.5 to 3.2 ms, hits 1.4 to 1.5 ms, rams 0.8 ms. That is about 5 ms. **Where the other 25 ms go is not
  measured.** Finding that out comes first; T13's Tracy capture is the tool. Suspects from M10-T68's 100 Omegas (tick 9.3 ms): flight 5.3 ms and
  physics 1.6 ms.
- **Single slow ticks:** the AI's 99th percentile is 10 to 16 ms at 2 000 ships, five times its mean.
- **Memory is no problem:** 1.35 GB for the game at 2 000 ships, 1.48 GB at 1 000 in the paused run (all forms of shadow used).

## 2. Capital ships casting shadows (M10-T202, a trial, off by default)

One paused battle of 1 000 ships, the setting switched back and forth on the same picture (25 blocks off, 5 of each form):

| `capital_shadows` | GPU ms | More than off | Shadow triangles | Draws |
|---|---|---|---|---|
| `off` | 2.92 | - | 0 | 0 |
| `near`: capitals within about 10 km | 3.07 | +0.15 | 1.7 M | 150 |
| `far_mesh`: the simple mesh casts | 3.15 | +0.23 | 2.3 M | 103 |
| `all`: every capital | 3.41 | +0.49 | 4.5 M | 239 |
| `all`, reach 10 km instead of 20 | 3.34 | +0.42 | 3.8 M | 185 |
| `all`, 4 096 atlas instead of 8 192 | 3.40 | +0.48 | 4.5 M | 239 |
| `craft`: small craft too | 3.45 | +0.53 | 4.9 M | 318 |

- At 2 000 flying ships `all` adds about 1.0 ms (4.13 to 5.12). Render CPU: within the noise.
- The card ran at 0.9 to 1.4 of its 2.7 GHz, so these are upper bounds here. They say nothing about oscar or the Mac.
- **A fault found afterward:** the trial's build left the shadow map at the engine's 4 096 until something changed its size. The flying runs, and the first round of
  the paused one, are therefore at 4 096, not 8 192; the later paused rounds are right and differ by 0.01 to 0.02 ms. Fixed before the commit.
- `near` costs a third of `all`, but a shadow goes when its ship passes 10 to 11 km. A smaller atlas saves nothing; a shorter reach saves little.
- Both the far mesh and the body cast while one fades into the other (Vorchan: 183 000 shadow triangles instead of 166 000); under 0.02 ms.
- **For the presets (T05):** cheap enough for High. Low needs oscar's own number.

**Not measured:** a quiet machine; 100 to 700 ships in pairs; 1 500; a close fleet filling the view; beside Babylon 5; the Mac; oscar. The script for all
of that (96 runs, about two hours unattended) is kept in `experiments/m10-t202/`. It was tried in shortened form only. It expects a scratch copy
with the two patches of M10-T202 at `reports/scratch/t202`; once they are on the branch, point it at a fresh copy.

## 3. Far capitals (M10-T133)

Ships in the low-attention tier now draw their far mesh, with sections, guns, marks and lamps, one batch per class.

| Far capitals | GPU ms before | after | Draws before | after | Script us before | after |
|---|---|---|---|---|---|---|
| 60 | 1.13 | 0.83 | 8 | 54 | 45 | 99 |
| 200 | 1.81 | 1.53 | 8 | 58 | 67 | 197 |
| 1 000 | 8.98 | 4.92 | 8 | 69 | 195 | 865 |

- The script's share now grows with the ships (0.9 ms a frame at 1 000). It is the next thing to move into the native core, and T25 (ships drawn
  straight from the core) would take it over.
- One mesh detail level is picked for a whole class. T09 (batches filled on the GPU) would pick per ship.
- 200 real capital bodies in one scene ask for more shader instance variables than Godot's buffer holds. The tier hides the limit; any plan that
  keeps more full bodies (T07, T16) meets it.
- A fleet of 60 arriving at once: worst frame 14 to 16 ms, was 18 to 27.

## 4. Drums and turning guns in the native core (M10-T105)

100 Omegas in play, headless, medians a tick over several runs on a busy machine:

| Part | Before | After |
|---|---|---|
| Drums | 230 to 331 us | 241 to 305 us |
| Capital flight step | 546 to 875 us | 559 to 738 us |
| Of it the native turn | - | 11 to 18 us |

**No measurable gain.** The turn itself is nearly free now; what is left is writing each pose to its body and picture on the main thread, one engine call at a
time. Work of that kind gains from fewer or batched engine writes, not from moving the arithmetic. Not measured: a quiet machine, 100 of them in the tier, a
Primus fleet.

## 5. How to measure (paid for in M10)

- **Read GPU ms and render CPU ms, not FPS, when the CPU is the limit.** At 1 000 ships a frame got 5.5 ms longer with shadows on; 0.5 ms of that was
  shadows, the rest noise in the tick.
- **Pause the battle and switch the setting back and forth** (`FULLSCREEN_PAUSE_AT`). The same picture hundreds of times is good to 0.04 ms, even on a busy
  machine. Separate runs do not.
- **"Bigger than the spread of two runs" is not proof:** with no real effect at all, that rule still reports a cost in 22 % of cases (simulated).
- **Check that the bench started.** A refused console line used to leave an empty scene at 300 FPS that looked like a good run.
- **The load average lies in both directions:** the bench's own threads count, and it lags. One build of 100 Omegas read 65, 58 and 31 FPS at load 3, 3.5 and
  6.6 (M10-T68).
- The card's clock moves with the load, which moves GPU ms by up to 1.6 times between runs of the same scene (M10-T133). Note the clock.

## 6. Left for M10.5

1. Split the tick at 500, 1 000 and 2 000 mixed ships, and take the largest part first.
2. The AI's slow single ticks.
3. T202's timed runs, on every machine, then a value of `capital_shadows` for each preset.
4. The far tier's per-ship script.
5. The engine writes of drums and gun pairs, batched.
6. From M10 (the maintainer, 2026-12-24): **M10-T47**, a fleet action of several factions in view with the tick inside the 60 Hz budget, or a report with options
   for what does not fit; **M10-T45's measuring half**, M4's targets measured again with real ships; T105's and T167's benches (100 Omegas, a Nova fleet).
