# SA-23E Starfury (player fighter, M1)

Overall: a compact central fuselage with four long, strongly swept struts carrying four engine pods at the rear
corners. Front-on it is an X; from above it looks like a swept "W" or batwing. Roughly 9-10 m long, about 13 m
wide across the pods and 8 m tall. The X is wider than tall: struts sit about 30-35° above and below horizontal.

- **Fuselage.** From above, an arrowhead or elongated diamond: a pointed nose that widens to a broad,
  squared-off tail about a third of the span wide. From the side, a wedge: thin at the nose, deep at the rear.
  From the front, a shield or heater-badge shape. It is short compared with the span, about 55 % of the overall
  length.
- **Cockpit.** At the front top of the fuselage. A small faceted window (green-tinted glass) faces forward and
  up; the pilot stands upright behind it. From inside, the forward view must be clear: frame members only at the
  edges, nothing across the middle.
- **Struts.** Four flat, wide beams from the rear half of the fuselage sides, swept back hard (about 45-55° from
  the centreline in plan view) and angled up/down into the X. They are trussed: open lattice with rectangular
  cut-outs and a slight bend. Hazard striping (yellow/black or grey/yellow) runs along them.
- **Engine pods.** At the strut tips, level with or slightly behind the fuselage tail. Each is a short, chunky
  cylinder along the flight axis: a rounded front with a ring-framed intake/thruster face visible from the
  front, and the main engine nozzle at the rear.
- **"Claws".** Behind or outboard of each pod is a cluster of two or three angular vanes, the manoeuvring
  thrusters. They splay aft and outward like pincers and are a signature silhouette element in every view
  (front view: they stick out diagonally past the pods).
- **Guns.** Twin pulse-cannon barrels in a mount under the front of the fuselage.
- **Cockpit view (maintainer reference, a frame from the show).** The pilot looks out through a wide forward
  window set in a heavy, dark, faceted frame. A horizontal bar runs across the top. Angled struts run from the
  upper corners inward and down, so the main pane is a broad trapezoid, with narrower side panes visible at the left
  and right edges. A dark sill or console runs below the window. Lower centre, a translucent **targeting display**
  floats in front of the view: a square grid (about 8x8 cells) with a circular reticle and a diagonal marker,
  reddish-orange in the show. The rest of the view is open space; the frame never crosses the centre.
  Implications: `cockpit_interior` is the frame, struts and sill only. The targeting display is a HUD element
  (M2-T08), drawn in the green line theme per the maintainer's HUD answer.
- **Cockpit view, second reference (maintainer, 2026-11-01, fan art, supersedes the frame above for the interior; the image is kept in the
  ignored `references/` directory and never committed).** Two heavy, deep struts rise from the centre console and lean outward to the upper
  corners, forming a V, with a dark bar across the top and dark curved conduits at the top corners. Their inner faces glow saturated red, with
  cable runs along them. The main opening is the V: narrow at the console, wide at the top. Beyond each strut a large side pane shows
  open space. Low on each side a broad sill of dark ribbed panels runs toward the pilot, with a small round white lamp set in each. In the
  lower centre a flat octagonal display sits in the console, rim lit, tilted up to the pilot, showing a red grid with green ship icons and
  a green target ring; a short row of small red and white indicator lamps sits on the console's edge just above it. Everything else is near black, lit
  only by the red. Proportions, at 4:3: the octagon covers the middle quarter of the width and the lowest third of the height.
  Implications: see M3-T29. The show-frame targeting grid above leaves the cockpit view for the octagon.
  As built (M3-T29), the maintainer's slimmer proportions win over this image, for the view: the struts are about half as wide (about 180 px at the top of a
  1080p frame, 100 px at the octagon) and land on the sides of the octagon, with no console above it, so the opening runs down to the octagon's top edge; the
  bar across the top is 15 px; the sills stand 75 px tall at the frame's bottom outside the screens, each lamp inside that; the indicator row is a thin line of
  lamps on the octagon's top rim, showing assist, guns, running lights and auto-track. No conduits were built at the top corners, to keep those corners open.
- **Colours.** Light grey hull with darker panel lines and greebles; hazard stripes on the struts; dark metal
  pods with lighter bands.

- **Reference model (2026-10-30).** The maintainer added a fan-made 3D-print model of the Starfury (an STL in the
  untracked `references/`, never committed). Its geometry is not copied: we read orthographic renders and
  cross-sections of it, scaled to a 15.4 m claw span, and rebuilt the hull from those measurements.
  - **Overall**: 9.85 m long, 15.4 m across the claws, 7.5 m tall.
  - **Nose**: a hexagonal beak. Its blunt tip is a small hexagon at mid height; flat facets flare back over about
    1 m to the full section (about 1.5 m wide, 2.1 m deep). The deck overhangs it from above, with cheeks either
    side reaching further forward.
  - **Body**: slung between two decks. The upper deck runs across the top from one upper arm to the other, the lower
    deck the same underneath. Under the chin: a keel box along the centre line, and on each side a long gun fairing
    ending in a block with a heavy barrel over a lighter one. On each flank: a block with two forward ports under the
    deck, a pointed teardrop fairing lower down, and a wedge fairing between the upper flank and the deck. The rear
    is a hexagonal panel.
  - **Arms**: each is two plates. The deck plate climbs from the body out to the pod. A brace plate starts at the
    body (at the shoulder for the upper arms, low on the flank for the lower ones) and closes in under the deck
    plate. From about 3 m out they run as one thick beam, with a slot and ladder bays along both edges. Seen from
    the front they rise about 23 degrees. The leading edge is swept about 33 degrees beyond a steeper inboard
    section; the trailing edge has a tooth.
  - **Pods**: 5.6 m lathes on axes at (±5.53, ±2.3). Front to back: a narrow ring face, a groove, a long body
    widening to a 0.93 m radius, a second groove, then a rear housing tapering to the main nozzle's face. Ahead of
    the middle, a dome stands up (down on the lower pods) and a sensor bulb out, both 1.44 m from the axis. Two rings
    of clamps.
  - **Claws**: behind each pod, a plate bent along its length over the pod's outboard flank. It splits about 3 m
    behind the pod centre into an upper and a lower prong, which reach a further 1.7 m. A smaller bent blade sits
    under the arm on the inboard side.

  `starfury_aurora` generator v4 (M3-T26) is built from these measurements (`docs/assets-starfury.md`).

The M1 generator produced a long cylindrical fuselage with cylindrical pods. The maintainer judged that
closer to a Thunderbolt than a Starfury. The rework must hit the silhouette above.
