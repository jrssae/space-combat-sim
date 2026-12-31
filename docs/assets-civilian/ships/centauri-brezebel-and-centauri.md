# `centauri_brezebel` and the `centauri` style (T15)

`tools/procgen/assets/centauri_brezebel.py`, `tools/procgen/styles/centauri.py`.

As built (M5-T15); the parts are in `tools/procgen/parts/centauri.py`. M10-T97 [rebuilt the fittings](centauri-brezebel.md) from
the reference; the lens hull is unchanged. Numbers the design references leave open were
measured off the STL's shells and sections. Authored frame: y from the box centre, the hull's centre plane at
`CENTRE_Y` -0.105 (heights below are above that plane), z from the nose.

| Part | As built |
|---|---|
| Bow | a smooth `section_loft` of ellipses from z 0.02 (a small cap) to z 19: half-width W and half-height H from a quarter ellipse (W = 19.56 s, H = 4.375 s, s = sqrt(1 - ((17 - z) / 17)^2)), straight on behind z 17 (W 19.56 - 0.1402 (z - 17), H 4.375 - 0.0389 (z - 17)); 64 points a ring, 33 stations dense at the nose. The `trim_light` band is the rim's 9 degrees either side of the centre plane, bow only. The rear face between the inner walls is a flat `hull_dark` panel |
| Arms | one smooth `section_loft` per arm from z 19 to 59.4 through the same ellipses outboard of the flat inner wall at x 10.67 (33 points); the wall is `hull_dark` up to z 25.4 (the bay). From z 58.3 the section shrinks towards the wall's middle by (1 - t^2.5)^(1/2.5), t = (z - 58.3) / 1.7, to a flat tip face at z 59.4 holding a `propulsion.nozzle` (throat 0.85, exit 1.2, 0.6 m long) at x 12.0 whose exit is the reference's tip at z 60. A `hull_dark` rail box x 10.39 to 10.75, y -0.64 to 0, z 18.6 to 58.8 |
| Engine bay | `hull_dark` boxes: the block x ±7.40, ±2.89 about the centre plane, z 18.8 to 25.43; low side boxes x 7.40 to 10.75, ±0.90, z 19.0 to 25.28; engine mounts x 2.2 to 5.6, ±1.53, z 25.3 to 28.7. Twelve `rcs` blocks x 7.43 to 9.34, 0.635 to 1.955 above and below, 1.29 m long at z 20.11, 22.0 and 23.85. The main engine: a `lathe` drum (radius 1.2 from z 25.3, 1.58 from 26.4 to 29.5, a 1.62 ring at 29.8 to 30.1, 1.25 to 30.47) and a `propulsion.nozzle` (throat 0.85, exit 1.2, 0.9 m) to z 31.37 |
| Dorsal fitting | a `section_loft` along y through horizontal rectangles (y, half-width, z front, z back): (0.9, 4.90, 1.30, 10.88), (3.95, 3.86, 2.30, 11.58), (4.2, 2.80, 2.42, 11.45), the front raked back 18 degrees; five `window` boxes 0.6 by 1.2 m, 0.95 m apart, centred 2.95 m up on the raked front and standing 0.08 m proud of it; a `hull_dark` turret ring 2.4 m across from y 4.12 to 4.3 at z 7.0, the turret's mount |
| Arm fairings | a smooth `section_loft` per arm, upper and lower halves alike, through stations (z, x in, x out, peak): (22.1, 11.13, 18.48, 3.865), (24, 11.04, 18.32, 3.765), (27, 10.86, 18.0, 3.565), (30, 10.83, 17.58, 3.305), (33, 10.85, 17.1, 3.015), (36, 11.01, 16.43, 2.645), (38, 11.25, 15.89, 2.335), (40, 11.56, 15.25, 1.995), (41.5, 12.06, 14.49, 1.585), (42.6, 12.7, 13.6, 1.0); the top at u of the way out is peak times 0.80, 0.885, 0.964, 1.0, 0.997, 0.972, 0.927, 0.868, 0.792, 0.686, 0.548, 0.40, 0 at u 0, 0.03, 0.1, 0.2 ... 0.9, 0.97, 1. Only the part outside the arm shows: the lip at z 22.1 and up to 1 m of bulge |
| Tip fins | a `section_loft` along y through thin chamfered sections (h, leading edge z, trailing edge z): (1.0, 44.40, 57.15), (2.1, 44.38, 56.22), (2.6, 44.92, 55.78), (3.1, 45.52, 55.32), (4.1, 46.68, 54.72), (5.1, 47.58, 54.08), (6.1, 48.12, 53.48), (7.1, 48.28, 52.88), (8.1, 48.12, 52.22), (9.1, 47.72, 51.62), (9.6, 47.42, 51.32), (10.1, 46.88, 50.98), (10.6, 46.02, 50.68), (10.9, 44.42, 50.48), (11.1, 43.18, 50.38), (11.3, 42.18, 50.28), (11.5, 41.62, 50.12), (11.9, 41.42, 49.88), (12.3, 41.48, 49.62), (12.4, 41.58, 49.48), (12.53, 42.0, 49.2). Inner face x 10.785 - 0.178 (h - 3.105), outer 12.145 - 0.272 (h - 3.105) (the mean of the model's port and starboard fins). The top 0.65 m is the gold cap; a gold light 0.28 m across stands on each upper hook's tip (h 12.58, z 41.95). The lower fins mirror the upper ones in the centre plane |

| Level | Spacing | Splats (seed 42) |
|---|---|---|
| LOD0 | 0.26 m | 67 230 (`bow` 34 128, `arm_l` and `arm_r` 16 551 each; budget 55 000 to 85 000) |
| LOD1 (the chunks) | 0.52 m | 16 774 (24.9 %) |
| LOD2 | 1.04 m | 4 198 (6.2 %) |
| LOD3 | 2.08 m | 1 060 (1.6 %) |

The turret model: a `hull_dark` flange 1.5 m across and 0.15 m tall, a stalk 0.64 m across up to 0.8 m, a teardrop pod
2.2 m across lying fore and aft on its axis 1.75 m up (a round front from z -1.2, widest at z -0.1, tapering to a point at
z 1.9), twin barrels at x ±0.45 on the pod's axis with the muzzles 2.6 m ahead of the turning axis, and two gold collars
on each barrel (where it leaves the pod, and near the muzzle); 2 080 splats at 0.11 m.

## Shared-guide records

### Mesh and texture budget

| Hull | Length | Triangles | Texel | Atlas fill | Turret triangles |
|---|---:|---:|---:|---:|---:|
| `centauri_brezebel` | 60 m | 16 810 | 5.8 cm | 0.72 | 2 572 |

Per-hull test caps: 25,000 triangles; 6 cm maximum texel.

### Hardpoint map from the shared guide

| Hull | Pods (`l`, `r`): main / retro | RCS | Cockpit camera | Port / starboard light | Chunks |
|---|---|---|---|---|---|
| Brezebel | main: the arm tips, (±12.0, 0, 60.0), radius 1.2, in the middle of the arm's flat tip face (z 59.4, x 10.67 to 13.2; T15: at x 12.2 the bell would stand out of it); retro: a small nozzle on the fairings' axis where it leaves the bow's rim, its mouth at (±14.6, 0, 4.9), radius 0.5, firing forward clear of the hull (T15 review: at the fairing's front, z 22.1, it sat 2.6 m inside the arm and the depth proxy hid its plume) | the twelve blocks on the engine bay's walls (their top or bottom faces, exhausting up or down), the four fins' outer faces near their tips (outboard) | inside the middle window's pane, 0.05 m behind the face, (0, 2.93, 2.02) (M10-T97: behind the row it saw the panes' glowing backs) | the bow's widest points (±19.6, 0, 17.0) | `bow` (bow, dorsal fitting, engine bay, main engine), `arm_l`, `arm_r` (arm, fairing, fins) |

### Thrust-line note

The Brezebel’s thrust line is on its centre plane (y -0.105 in the box-centred frame).

The centre drum glows but is cosmetic: it is not an engine pod.

### Fidelity compare command

```
.venv/bin/python3 -I tools/refview/compare.py references/Centauri_Brezebel_Transport.stl centauri_brezebel --length 60 --right=+y --up=+z --aft=+x
```

### Fidelity scores from the shared guide

| Ship | Part | Top IoU | Side IoU | Front IoU | Length | Width | Height | Date |
|---|---|---|---|---|---|---|---|---|
| `centauri_brezebel` | whole ship (best shift x -0.15 m, the model's fins sit 0.2 m to port; unshifted 0.972, 0.983, 0.945) | 0.965 | 0.983 | 0.970 | 1.000 | 1.000 | 0.999 | 2026-11-07 |

### Turret positions

| Hull | Turrets |
|---|---|
| Brezebel (1) | `dorsal` (0, +4.3, 7.0), on the dorsal fitting's turret ring |

### Surface layout (M5-T40)

- **Read.** Smooth, glossy hull with no proud detail. Its plating runs fore and aft in long strakes whose plates butt at
  uneven stations, each plate a slightly different violet and gloss; the Centauri fighter's wings are plated across in
  strips, with thin trim lines. The pale rim band and the emblems are paint.
- **Layout.** Bow: A two strake lines a side and one frame; B every 3.25 m strake with uneven butt joints, two rounded
  hatches; C the plates toned and their gloss varied. Arms and fairings the same. Fins: seams across the blade every
  2.5 m and one along it.

### Open question carried from the shared guide

- The Brezebel's violet (#4C3C8E) is painted as written and may read dark on its shadow side; T16's GPU check decides,
  and a lift goes to the maintainer first.

### Open question carried from the shared guide

- The Brezebel's retros fire forward from small nozzles on the bow's rim at (±14.6, 0, 4.9), on the fairings' axis, rather than from the
  fairings' fronts the design first named (inside the arm, where the depth proxy hid the plume); judge where the retro
  plumes show.
