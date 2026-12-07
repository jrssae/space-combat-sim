# Station assets: References and scale

## Sources

All gitignored, never committed, never traced.

| File | What it is | Used for |
|---|---|---|
| `references/EA Babylon 5 Station.stl` | fan-made 3D-print model, one closed solid, 332 271 triangles | every proportion on this page |
| `references/Babylon 5 station scematic.jpg` | Andy Crook's blueprint: side, top, front, rear and iso line drawings | layout check, vane and arm count, panel lines |
| `references/babylon 5 station side front.jpg` | CG model render on a grey card: top, side, front and rear | colours in soft light, red trim, cargo modules |
| `references/Babylon 5 details.avif` | Lawrence Miller's blueprint sheets (profile and top views with lettered keys, the Blue section detail, a cut-away) | part names, "Cobra Bay Launch Arms, 4", which parts turn |
| `references/T40 seam references/babylon 5 station colors.jpg` | show CG still, credited "PTEN/Warner Bros 1996-8", lit from the upper left | the primary colour source |
| `references/T40 seam references/babylon 5 docking sphere close up.jpg` | fan render (RJB/Mallacore on Andy Crook's model) of the bow from below and ahead | the docking aperture, bow spine, lights |
| `references/T40 seam references/babylon 5 docking sphere to body close up.jpg` | fan render (F. Passaro) of one Cobra arm on the docking sphere | the Cobra hatches, markings, plating |
| `references/T40 seam references/babylon 5 station rear reactor close up.jpg`, `... close up 2.jpg`, `... 3.jpg`, `... 4.jpg` | untextured renders of the reactor, shaft, torus disc and truss spine | the aft end's detail |
| `references/maintenance bot.webp` | a MaintBot model sheet (top, side, front, iso) | T11's bot |

Views and crops made for this task are in `references/screenshots/M7-T01 station references/` (gitignored): the STL's
orthographic set (`stl_view_*.png`, `stl_silhouette_*.png`, `stl_sections.png`), zooms of the bow, the vanes and the aft end
(`stl_zoom_*.png`), the side and top views with every section boundary marked (`sections_annotated_port.png`,
`sections_annotated_top.png`), and crops of the blueprint keys and the Cobra hatches.

## STL conventions and scale

- File units are unknown (print units). The long axis is the file's **x**, 2 370.85 units; y spans 329.17 and z 890.80.
- The **bow is at file +x** (x = +1 060.19), the reactor at file -x (x = -1 310.66). Up is file **+z**: the cargo modules and
  the dorsal spine sit on +z.
- The drum's axis is the file's x axis: y and z are symmetric about 0, so the box centre in the cross plane is the axis.
- Mapping into the ship frame (x starboard, y up, z aft from the bow tip): `--right=-y --up=+z --aft=-x`.
- Scaled to the game's 8 000 m: **3.3743 m per unit**. Every number below is in metres at that scale, in the ship frame,
  z measured aft from the bow tip, x and y about the drum axis. The game's frame (D72) has the bow at -Z; the generator then
  centres on its visible surface's centroid as every asset does.

```
.venv/bin/python3 -I tools/refview/refview.py "references/EA Babylon 5 Station.stl" --name b5_station \
    --length 8000 --right=-y --up=+z --aft=-x
```

## Overall size

| | Metres | Set by |
|---|---|---|
| Length | 8 000 | bow spike tip (z 0) to the reactor's aft face (z 8 000) |
| Width (span) | 1 111 (x ±555) | the vane booms' mounts |
| Height | 3 006 (y ±1 503) | the vane tips |
| Body without vanes and booms | 834 wide, y -417 to +565 | the drum's bands (r 417) and the cargo modules' tops |

The stand-in `b5_station` used a drum 890 m across (1/9 of the length). The STL's widest drum band is 834 m across and the
long middle 660 m: about 1/10 and 1/12 of the length.

## Sections, bow to stern

r is the radius from the drum axis. "Turns" is the reading of the references (next section); the maintainer confirms it.

| # | Section | z start | z end | Size | Turns? |
|---|---|---|---|---|---|
| 1 | Bow spike (fork) | 0 | 560 | a flat fork on top of the bow: tip at y 310 to 330, top rising to y 380 at z 450; two prongs, the slot between them x ±50 from z 0 to 420, outer edges x ±60 at the tip widening to ±180 at z 500. A pylon at z 490 to 560 drops from it to the aperture ring | no (frame) |
| 2 | Docking aperture | 470 | 560 | a ring round the axis: toothed outer rim r 133 to 157, the door disc r 110 with a cross-shaped door (four leaves, arms about 40 m wide) at z 485 | ring: frame (the pylon holds it); doors: see below |
| 3 | Docking sphere ("Blue Section Command Sphere") | 560 | 935 | sphere, r 180 at z 590, widest r 277 at z 790, r 250 at z 935 | yes |
| 4 | Waist | 935 | 1 330 | a core r 185 to 190 between the two bodies, with exposed frame and pipes | yes |
| 5 | Cobra-bay arms, four | 620 | 1 420 | at 0, 90, 180 and 270 degrees (top, starboard, bottom, port). Head z 620 to 1 000 on the sphere: outer face r 284 at z 650, r 324 at z 800, r 274 at z 950, two forward prongs at z 620 to 700. Hatch section z 1 000 to 1 300: outer face r 243, inner r 203, 94 m wide. An ellipsoid knob at the aft root, z 1 340 to 1 420, r 240 to 298 | yes |
| 6 | Forward body | 1 330 | 1 690 | barrel r 272 at z 1 340, widest r 329 at z 1 540, r 303 at z 1 640; a ribbed rim at its front (z 1 330 to 1 400). Four small pods at the arm angles, z 1 450 to 1 650, outer r 350 to 368 | yes |
| 7 | Ring | 1 690 | 1 790 | toothed ring r 344 to 408 | yes |
| 8 | Forward band ("Red section") | 1 790 | 2 340 | cylinder r 417 with rounded front shoulder (r 408 at z 1 790), step down to r 385 at z 2 340 | yes |
| 9 | Green zone | 2 340 | 4 800 | cylinder r 330; a slightly wider band r 346.5 at z 3 340 to 3 800; raised stringers (r 337) along its length, seen from below at x 0, ±220 and ±320 | yes |
| 10 | Aft band | 4 800 | 5 460 | cylinder r 417 (r 352 at z 4 790, full by z 4 840), rounded aft shoulder to r 382 at z 5 440 | yes |
| 11 | Neck | 5 460 | 5 560 | r 295: the gap between the turning drum and the stationary hub | bearing |
| 12 | Hub drum | 5 560 | 5 790 | cylinder r 347, the booms' roots on its flanks (x ±445 to ±488) | no |
| 13 | Cone and delta fins | 5 790 | 6 360 | cone r 335 down to r 90; two flat delta fins, y ±33 thick, tips at x ±522 (z 5 770 to 5 940), roots meeting the cone at z 6 330; four strut tubes inside the cone's flanks | no |
| 14 | Truss spine | 6 360 | 7 120 | open box truss r 104 (longerons, bars, clamps; reactor close-ups 2 to 4) | no |
| 15 | Torus disc ("Generator Torus Housing") | 7 120 | 7 300 | disc r 256 (z 7 160 to 7 280), face r 205 at z 7 140; radial ribs on the face, blocky teeth round the rim | no |
| 16 | Shaft | 7 300 | 7 760 | cylinder r 79 with exposed machinery in recessed bays | no |
| 17 | Reactor | 7 760 | 8 000 | drum r 168 to 172; aft face a torus of bulging pipe sections round a flat central disc, ribbed shell with chevron grilles and railings; aft cap r 98 at z 7 990 | no |

Frame parts that run along the drum:

| Part | z | Size | Turns? |
|---|---|---|---|
| Dorsal spine ("Brown section") | 0 to 6 360 | one continuous structure over the top. Bow: x ±165 at z 700 to 1 300, top y 435 to 465, underside y 342 to 364 over the sphere. A ramp z 1 300 to 1 750 rises to y 548. Over the forward band: a ribbed radiator block z 1 725 to 2 085 (fins every 23 m, top y 553), x ±100. Over the green zone: x ±60 to ±90, underside y 417. A second radiator block z 5 070 to 5 340. Over the hub it sits at y 472, then slopes down the cone's top to the truss at z 6 360 | no |
| Cargo modules | 2 834 to 4 321 | six boxes on the spine, 213 m long at a 254.6 m pitch (z 2 834, 3 089, 3 344, 3 598, 3 853, 4 108 to +213), x ±108, y 437 to 560 | no |
| Observation dome | 1 050 to 1 180 | a dome in a trapezoid hatch on the spine's top, x ±70 | no |
| Vane booms, two | 4 118 to 5 800 | thin rails at x ±535 to ±540 (the starboard one x 482 to 555), 40 to 60 m deep, ±65 at each vane mount. The front tip curves in to x ±482 at z 4 118; a dogleg at z 5 420 to 5 550 brings them in to x ±445 to ±488; they join the hub drum and the delta fins | no |
| Vanes ("Fusion Reactor Ionization Vanes, 6"), twelve blades | centres z 4 362, 4 805, 5 247 | three per boom, each with a blade up and one down (6 per boom, 12 in all, the blueprint's "6" counts pairs). Flat plates about 4 m thick in the y-z plane at x ±535, with a 25 m edge frame. Root at about \|y\| 100, tip at \|y\| 1 503. Chord: 175 m at \|y\| 150, 255 m at 300 (widest), 212 at 600, 167 at 900, 102 at 1 200, 88 at 1 450; a V notch in the tip | no |

Clearances between the turning drum and the frame, which T04, T06 and Q9 need:
- Dorsal spine underside to the drum's bands (r 417): **9 m**. To the green zone (r 330): about 87 m.
- Spine underside to the top Cobra arm's head (z 700 to 900): 18 to 40 m; to its hatch section: about 67 m.
- Vane booms to the drum's bands: about 118 m (x 535 against r 417).
- Q9's spin of 0.148 rad/s gives 62 m/s at r 417 and 49 m/s at r 330 (Q9 wrote 66 m/s for the stand-in's r 446).

## What turns and where the Cobra bays are

The STL is one solid, so it does not say which parts turn. The other references do:

- Lawrence Miller's Blue section sheet labels "rotation compensators, used to control spin", "inertia panels, used to maintain
  structural integrity and synchronize speed", "the 4 scanners are coordinated to match the rotation of the station", and
  "elevators from inner Blue section to habitat area of Green section". The cut-away brackets the drum as Green zone, Red
  section and Blue section, with the Brown section over the top as a separate structure. "Blast deflectors, used when rotation
  section is jettisoned from support spine" names the dorsal spine as the support that does not turn.
- The profile key lists "Cobra Bay Launch Arms, 4" and the top key "Cobra Launch Bay Support Arm, 4".
- Passaro's close-up shows one arm with a row of seven numbered, hazard-striped hatches between two DANGER stencils.

So the references read as: **the frame** is the reactor, shaft, torus disc, truss spine, cone, delta fins, hub drum, vane
booms with their vanes, the dorsal spine with its cargo modules and radiators, the bow spike and the aperture's outer ring.
**The drum** is everything from the docking sphere to the aft band (sections 3 to 10), including the four Cobra arms.

**This contradicts the planner's reading.** `docs/design-references.md` and Q3 put the Cobra bays on "the arms of the
stationary command section", two arms on the sides. In the references there are **four** arms, at 90 degree spacing, on the
docking sphere and waist (z 620 to 1 420), and they belong to the Blue section, which turns with the drum. The hatches face
radially outward, so a fighter leaves outward and spin flings it clear. Q3's own fallback covers this ("if the references say
the bays turn with the drum, released with the drum's surface speed"): at the hatch section's r 243 that is 36 m/s at
0.148 rad/s. **The maintainer decides**; the Q table stays as answered until then.

Smaller corrections to the planner's description:
- The "thin antenna masts extending far above and below" in the front view are the vanes seen edge-on, not masts.
- The vanes sit on two booms beside the aft drum, not on a hub funnel; the hub is a short drum and a cone behind the drum.
- The drum is about 1/10 of the length across at its bands, 1/12 in the middle, not 1/9.
- The docking aperture's door: the bow spike's pylon holds the aperture's outer ring, so the ring is frame. Whether the door
  disc inside turns with the drum (the show's turning docking bay) is open for the maintainer; it matters only for Q8's traffic.
