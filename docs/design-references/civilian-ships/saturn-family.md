# Saturn family references

The four Saturn STL models are one family built from the same parts. On screen this is the Earth Alliance freighter the
fan wiki calls the "Achilles" type: a disc-shaped bridge, a truss, a banded cylinder and cargo pods. The wiki notes
that these ships were assembled from a few reconfigurable parts, and that the tubular sections were first built for
the tanker in "Midnight on the Firing Line". "Saturn" is the fan models' name, not one from the show.

All four files share one frame: file +y is aft (disc at -y, engine at +y) and file z is up, so the mapping is
`--right=-x --up=+z --aft=+y`. Up is read from the captures: in "Achilles.jpg" and "Raiders01.jpg" the pods hang
below the banded cylinder. The models are mirror-symmetric, so the choice only decides which side is the top.

**The family is modular (Q16).** Every Saturn is one **lead ship** plus cargo. The lead ship is the same on all five
variants: the antenna, the command disc (the control section), the forward truss with its drum frame, and the engine
section. The cargo is one or two **cargo sections**, each **100 m long**: a transport section holds four pods on their
arms round a hull cylinder, a tank section three tanks. The Saturn 3 carries three of the same pods in a group
instead. A section is measured from half a pod gap ahead of its first pods to half a gap behind its last, so sections
laid end to end keep the pods evenly spaced, as the Saturn 8 model does. Each ship's length is the lead ship plus its
cargo:

| Variant | Cargo | Length | Model |
|---|---|---|---|
| `saturn_4_transport` | one transport section | 158.5 m | `EA_Saturn_4_transport.stl` |
| `saturn_4_tanker` | one tank section | 158.5 m | none; half the Saturn 8 tanker, from the same parts |
| `saturn_8_transport` | two transport sections | 258.5 m | `EA_Saturn_8_transport.stl` |
| `saturn_8_tanker` | two tank sections | 258.5 m | `EA_Saturn_Fuel_tanker.stl` |
| `saturn_3_freighter` | three pods in a group | 96.8 m | `EA_Saturn_3_Freighter.stl` |

**Scale.** With the Saturn 4 model at 100 m overall (T11's first reading), its four pods and one pod gap measure
63.10 m. Q16 makes that 100 m, so the family is 1.585 times larger: 0.09746 m per file unit of
`EA_Saturn_4_transport.stl`. Every size below is at that scale. The other models agree within a few per cent once
their lead ship is matched to the Saturn 4's. The tanker's tanks are then exactly the Saturn 4's hull cylinder and its
rows 96.9 m apart (we use 100 m, so its junction grows 3 m); the whole tanker model is 255.1 m long. The Saturn 8 model
is 266.2 m, its sections 103.5 m apart and its pods 30.8 x 15.8 x 43.6 m against the shared 31.1 x 17.3 x 43.0 m. The
Saturn 3 model, scaled the same way, is 91.1 m long without an engine.

Below, y is measured from the spine axis, the line through the disc, the hull cylinder and the engine; z is metres aft
of the nose tip.

**Lead ship** (the same on every variant):

| Part | Size and place |
|---|---|
| Nose antenna | a 3.8 m spike in front of a 7.2 m dish that faces forward, z 0 to 5.5, on a short boom 4.4 m below the axis |
| Command disc (the control section) | a lens 28.3 m across with an elliptic section, 6.0 m thick at the centre, 4.6 m at 9 m out, 3.7 m at 11 m and about 1.3 m 0.3 m in from the rim (T12 fix round, off the sections), centred on the axis at z 19.1 (z 4.9 to 32.6). Its aft quarter is cut square at z 29.6, leaving a neck 11.5 m wide and 4.6 to 3.0 m deep that tapers in its last 0.8 m and ends at z 32.6, with a 1.3 m keel block under its end. A ring of 12 radial fins stands on each face between 2.5 m and 7.3 m from the centre, the top ones about 1.4 m proud near the hub and 1.0 m further out, the bottom ones 1.0 m. A wedge 2.8 m thick sits in each cut corner. The antenna's dish hangs from a steep strut, a wider shallow bar and a plate under the disc (z 6 to 12). |
| Forward and aft frames | (T12 fix round, member by member off the sections; x from the centre line, y from the spine axis) from the neck's end to the drum frame: an upper tube a side (x ±2.95) rising from y 2.9 to 5.35; an upper beam a side (0.95 x 1.15 m, x ±3.06) that forks at z 37 into two bars (x ±2.1 and ±4.2) falling to y 0.1 at z 42.2; a centre beam (y -2.1 to -2.45) forking into two bars (x ±1.0) rising to y 0.1 at z 42.2; a lower bar falling from y -3.05 to -4.75 into the truss drum's narrower neck. A cross of thin plates stands ahead of the top drum, and beside it a box (2.6 x 2.0 x 2.7 m at x ±3.46, y 5.16) and an upright plate. The aft frame, from the drum frame to the first cylinder's front dome (z 61.7), is the forward one's mirror image about z 46.05 (z' = 92.1 - z). On the Saturn 3 a truss of three longerons runs on from the drum frame to its engine instead. |
| Drum frame | at z 41.9 to 50.1, drums 8.2 m long, axes along z: one 3.2 m across, 5.55 m above the axis; two 3.2 m across at x ±9.27, 10.55 m below; and a 4.0 m drum 5.18 m below the axis with a 2.4 m neck at each end. Two frames, 1.0 m thick at z 43.9 and 48.25, hold them: a plate 3.2 m wide from the lower drum up to the top drum, and a band 1.4 m wide out to each lower drum (a Y seen from ahead). |
| Engine section | 22.6 m long: a 9.6 m collar, four propellant tanks 3.8 m across round a 5.1 m central tank, U-shaped feed pipes to the throat, and a bell with a 6.3 m exit on the axis. On the transports and tankers its collar starts 1.3 m inside the last cylinder's aft dome. |

**Transport section** (100 m; z here is from the section's start):

| Part | Size and place |
|---|---|
| Hull cylinder | 17.53 m across, z 12.35 to 87.83 (75.5 m), shallow domes 5.9 m deep at both ends, a ring of radial brackets on the front dome where a truss lands |
| Transport pods | four, two pairs at z 3.49 to 46.51 and 53.49 to 96.51 (a 6.97 m gap; half a gap at each end of the section), x ±22.03 to ±53.09, 15.90 m below to 1.32 m above the axis (centre 7.29 m below). Each pod is a flat hexagonal prism 31.06 m wide, 17.22 m tall and 43.03 m long at its end bands. Its section is a kite pointed inboard and outboard: tallest 9.84 m from the inboard face, with flat end faces 7.74 m tall inboard and 4.73 m tall outboard; between the bands the body is the same kite 0.8 m smaller (6.1 / 15.6 / 3.8 m; T12 fix round, off the sections). Both end faces are recessed behind a 1.58 m frame with ladder ribs inside, and the raised band is 3.65 m long at each end. |
| Cargo arms | one under each pod's middle, at z 22.06 to 28.02 and 72.06 to 78.02: 13.0 m long (x ±9.52 to ±22.52), 6.0 m wide along z and 4.5 m deep (5.96 to 10.43 m below the axis), from the cylinder's lower flank, each with a diagonal brace from higher up the cylinder's flank to the arm's tip |
| Pod rails | a rod 2.74 m across along each pod's inboard edge, at x ±20.25 and 7.92 m below the axis, z 4.31 to 45.70 and 54.31 to 95.70 (centred on the pod), with a 4.5 x 5.8 x 2.4 m block at each end |

From behind the transport is a shallow W, the cylinder on top (8.6 m above the axis) and a pod slung on each side;
106.2 m across the pods and 24.6 m tall.

**Tank section** (100 m): three tanks, each the hull cylinder above (17.53 x 75.5 m, z 12.35 to 87.83 in the section).
One runs on the spine axis and two hang below and outboard, centres at x ±16.51 and 13.53 m below the axis, braced to
the spine tank; from behind they form an inverted triangle 50.5 m wide and 30.8 m tall.

**Colours**, shared by the family; per-variant trim follows in each ship's section.

| Where | sRGB | Read from |
|---|---|---|
| Plating: disc, truss, drums, arms, rails, engine section | cool grey #A4A7AA, recesses #4F5256 | Achilles.jpg (the disc's face), Epsilon.JPG (the disc's rim) |
| Hull cylinders and tanks: bands about one diameter wide, alternating | red #A8322C and off-white #DADCDE; the red reads maroon #6B2B24 in shadow | Achilles.jpg, Red Star 9.jpg, Raiders01.jpg |
| Pods | grey #8A8D90 with panel patches #72757A; end frames and ribs #4F5256 | Red Star 9.jpg, Dionysus.JPG, Valjean.JPG |
| Disc's top face | a rust-red ring #9A5248 between the rim and the hub, dark radial fins #3B3735, a white hub #E2E3E4 | Epsilon.JPG |
| Windows | small warm-white windows #F2E6C8 in a band round the disc's rim | not readable in any capture; our choice |
| Engine glow | blue-white #DCE8FF | Valjean.JPG |

**Texture (M5-T27, the `ea_civilian` pack).** Read from the same captures: the Saturns are clean, working paint, not
weathered hulks. Achilles.jpg and Red Star 9.jpg show long plates with fine dark seams on the disc and the cylinders, the
pods ribbed fore and aft with a light patchwork of greys; Epsilon.JPG shows the disc's rim and the bands sharp-edged and
evenly painted. So: long plates with thin dark seams and a few hatches, a light plate-to-plate tint, edges worn to dark
primer rather than bare metal, faint grime and short streaks aft of the seams, flat paint. The rim windows glow warm
white, the engine throat blue-white (Valjean.JPG). No markings or lettering beyond the bands.

No capture shows weapons, and the wiki lists "None" for the Achilles. The turrets below are Q14's, placed to cover the
hull's quarters. The drum frame's drums are the only turret-like mounts in the models; they stay RCS clusters. Every
variant has the lead ship's two turrets (Q32, 2026-11-07, replacing Q19's `dorsal_fwd` on the disc's top hub):
`flank_l` and `flank_r` on the disc rim's widest point at (∓14.43, 0, 19.1), up ∓x outboard, each on a slim post (0.8 m radius, the turret's base overhangs it) sunk 1.2 m into
the rim, so the command section is covered above, below and to both sides; the belly seen from astern stays a blind spot
on purpose. The cargo sections' turrets are dorsal (Q19): the ventral mounts first proposed (`ventral_fwd`, `ventral_aft`)
are dropped.

Sources, checked 2026-11-02:
https://babylon5.fandom.com/wiki/%22Achilles%22_Type_Freighter,
https://babylon5.fandom.com/wiki/File:Achilles.jpg, https://babylon5.fandom.com/wiki/File:Red_Star_9.jpg,
https://babylon5.fandom.com/wiki/File:Dionysus.JPG, https://babylon5.fandom.com/wiki/File:Valjean.JPG,
https://babylon5.fandom.com/wiki/File:Epsilon.JPG (the cargo ship Epsilon on "List of Transports"),
https://babylon5.fandom.com/wiki/File:Raiders01.jpg (on "Raiders"). "File:Tanker 12.JPG" on the same wiki is a
smaller tanker of another design and was not used. `references/EA_cargo_pod.stl` is a different pod (a block with twin
cylinders and docking clamps), not the Saturn pod; it was rendered and set aside.

#### Saturn 4 transport (158.5 m)

`EA_Saturn_4_transport.stl`. Lead ship and one transport section; 158.5 m long, 106.2 m across the pods, 24.6 m tall.

| Part | z | Place |
|---|---|---|
| Antenna | 0 to 5.5 | |
| Command disc | 4.9 to 32.6 | centre 19.1 |
| Forward frame | 31.4 to 42.2 | |
| Aft frame | 49.9 to 61.3 | into the first cylinder's front dome brackets (61.05 on) |
| Drum frame | 41.9 to 50.1 | |
| Transport section | 49.3 to 149.3 | |
| Hull cylinder | 61.7 to 137.2 | |
| Pod pair 1 | 52.8 to 95.8 | arms 71.4 to 77.4 |
| Pod pair 2 | 102.8 to 145.8 | arms 121.4 to 127.4 |
| Engine section | 135.9 to 158.5 | bell exit at z 158.5 |

- Pod trim: a red stripe (#A8322C) along each pod's top edge and a yellow and black hazard band (#D6AE2A, #262626)
  along its flank, as on Red Star 9 and Dionysus.
- Turrets (3, Q19, Q32): the two flanks, and `dorsal_aft` on the cylinder's top over the aft arm pair at (0, +9.3, 124.4), up
  +y, for the rear and the flanks above the pods.

#### Saturn 4 tanker (158.5 m)

No model: half the Saturn 8 tanker, built from the same parts (Q16). Lead ship and one tank section; 158.5 m long,
50.5 m wide, 30.8 m tall.

| Part | z | Place |
|---|---|---|
| Antenna, disc, forward truss, drum frame | 0 to 61.7 | as the Saturn 4 transport |
| Tank section | 49.3 to 149.3 | |
| Spine tank | 61.7 to 137.2 | on the axis |
| Lower tanks | 61.7 to 137.2 | x ±16.51, 13.53 m below the axis |
| Engine section | 135.9 to 158.5 | on the spine tank's aft dome |

- Colours: tanks in the family's red and off-white bands (the tubular sections the wiki says were built for a tanker).
- Turrets (3, Q19, Q32): the two flanks, and `dorsal_aft` on the spine tank's top at (0, +9.3, 124.4), up +y.

#### Saturn 8 transport (258.5 m)

`EA_Saturn_8_transport.stl`. Lead ship and two transport sections (200 m of cargo); 258.5 m long, 106.2 m across,
24.6 m tall. The model shows the same layout: two hull cylinders with a junction between them, four pod pairs evenly
spaced along the cargo, each pod on its own arm. Its cylinders show two seams each, about a fifth of their length in
from each end. Its engine ends in a crown of short nozzles; the generator uses the shared bell.

| Part | z | Place |
|---|---|---|
| Antenna, disc, forward truss, drum frame | 0 to 61.7 | as the Saturn 4 transport |
| Transport section 1 | 49.3 to 149.3 | |
| Hull cylinder 1 | 61.7 to 137.2 | |
| Pod pairs 1 and 2 | 52.8 to 95.8, 102.8 to 145.8 | arms 71.4 to 77.4, 121.4 to 127.4 |
| Junction | 137.2 to 161.7 (24.5 m) | a hexagonal module 13.3 m across and 10.6 m long centred at z 149.4 on the axis, held by struts from both domes |
| Transport section 2 | 149.3 to 249.3 | |
| Hull cylinder 2 | 161.7 to 237.2 | |
| Pod pairs 3 and 4 | 152.8 to 195.8, 202.8 to 245.8 | arms 171.4 to 177.4, 221.4 to 227.4 |
| Engine section | 235.9 to 258.5 | |

- All eight pods sit 6.97 m apart, across the junction too, as in the model.
- Pod trim as on the Saturn 4 transport.
- Turrets (3, Q19, Q32): the two flanks, and `dorsal_mid` on top of the junction module (0, +7.2, 149.4), up +y, which sees
  fore and aft over the pods.

#### Saturn 8 tanker (258.5 m)

`EA_Saturn_Fuel_tanker.stl` (the id was `saturn_fuel_tanker` before Q16). Lead ship and two tank sections; 258.5 m
long, 50.5 m wide, 30.8 m tall. In the model each junction module has two recessed panels on each face.

| Part | z | Place |
|---|---|---|
| Antenna, disc, forward truss, drum frame | 0 to 61.7 | as the Saturn 4 transport |
| Tank section 1 | 49.3 to 149.3 | spine tank and two lower tanks at 61.7 to 137.2 |
| Junction | 137.2 to 161.7 (24.5 m) | three hexagonal modules 18.3 x 16.8 x 19.1 m centred at z 149.4, one on each tank's axis, each with a neck 9.0 m across to the tank at either side; plates join the three |
| Tank section 2 | 149.3 to 249.3 | tanks at 161.7 to 237.2 |
| Engine section | 235.9 to 258.5 | |

- Colours: tanks banded as on the Saturn 4 tanker, junction modules in the plating grey with #4F5256 recesses.
- Turrets (3, Q19, Q32): the two flanks, and `dorsal_mid` on the top junction module (0, +9.0, 149.4), up +y.

#### Saturn 3 freighter (96.8 m)

`EA_Saturn_3_Freighter.stl`. Lead ship and three transport pods in a group; 96.8 m long, 94.7 m wide, 35.9 m tall.

- The model: a disc, truss and drum frame like the Saturn 4's, then a cross-beam and three pods. Scaled so its disc
  matches the Saturn 4's, its drum frame lands within 1 m of the Saturn 4's, which confirms the scale. It has its own
  antenna (a ball on a curved boom under the disc's front edge; the generator uses the shared dish) and no engine at
  all.
- Pods: three, turned 90 degrees against the transports'. Their long axis runs across the ship and the kite section
  points fore and aft, short side forward; the hexagonal end frames face port and starboard. One pod sits on top on
  the centre line and two below, side by side; the top pod rests over the inner halves of the lower two.
- The model's pods are smaller than the shared pod. Measured over their end frames at the family scale, each is
  34.6 m across, 15.8 m tall and 31.1 m deep (the body alone 32.6 x 15.0 x 30.4 m; the frames stand about 1 m proud
  of each end). The shared pod, turned, is 43.0 x 17.3 x 31.1 m, 24 % wider and 10 % taller. Over the frames the
  model is 77.1 m across and its stack 32.1 m tall; with the shared pods the Saturn 3 is 93.1 m across and 35.9 m
  tall.
- Each pod sits on a mounting block (6.3 x 4.4 x 13.4 m, with vent grilles) on its front face, the lower ones on a
  cross-beam behind the drum frame and the top one on a strut from the drum frame's top drum.
- The model has no engine. Q20 puts a slim engine on the centre line between the two lower pods, directly under the top
  pod: the shared engine section at 0.583 of its size (a 5.6 m collar in the 7.0 m gap, 13.2 m long), its bell's exit
  1.5 m behind the pods' aft faces so the exhaust clears them. The forward truss runs on along the axis from the drum
  frame through the stack to a plate on the engine's front. To make room the stack rides about 4.7 m higher on the axis
  than in the model (the lower pods' tops, over the frames) and the lower pods stand 7.0 m apart (4.2 m between their
  end frames in the model): the truss and the engine pass between them and under the top pod.

| Part | z | Place |
|---|---|---|
| Antenna, disc, forward truss, drum frame | 0 to 50.1 | as the Saturn 4 transport; the truss continues to the engine at z 83.6 |
| Cross-beam | 48.5 to 50.1 | x ±28.2, 9.1 to 4.7 m below the axis |
| Pod blocks | 51.0 to 64.4 | on the pods' centres |
| Lower pods | 64.2 to 95.3 | centres x ±25.02 and 5.46 m below the axis (x ±3.5 to ±46.5, 14.10 m below to 3.17 m above) |
| Top pod | 64.2 to 95.3 | centre 13.16 m above the axis (4.52 to 21.79 m above), x ±21.5 |
| Engine section (slim, Q20) | 83.6 to 96.8 | on the axis between the lower pods and under the top pod; the bell's exit 1.5 m behind the pods |

- Pod trim: rust-red tops (#8E4A3F) as on Epsilon.JPG.
- Turrets (2, Q19, Q20, Q32): the two flanks only; the aft turret is dropped.
