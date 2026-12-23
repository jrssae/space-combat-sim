# M10-T173 The approved design: commanding your own capital

Task: [T173](T173.md). The maintainer approved it on 2026-12-23 (Q207). It is what the build tasks [T175](T175.md) to [T180](T180.md) follow. The
pictures named here are in `reports/M10-T173/` (not in the repo), drawn by its script over an old Nova screenshot.

**The wing menu has no button of its own.** Y (pad) and G (keyboard) stay free on a capital for a later fleet menu, or a bridge view: wings are
ordered through the comms menu's WINGS entry, or by the keyboard's wing keys 1 to 4 and 6 for all wings that are out.

## The menu, page by page

One slice per entry, and only what the hull can do (as Q171). The first entry is lit when a page opens, so A without pointing takes it.

### Your ship (the first ring) - `01_your_ship_omega.png`, `08_your_ship_vorchan_2.png`

| Entry | Second line | Shown when | What A does |
|---|---|---|---|
| TURRETS | the order they are under | the hull has a weapon that fires on its own | opens the turret page |
| WINGS | `2 of 4 out` | the hangar takes fighters | opens the wing ring |
| JUMP POINT | `open it`, `drive 42 s`, `open 90 s` | `can_open_jump_point` | opens the point; with the point open, opens its page |
| MINES | `make 8 safe`, `make 8 live`, `none laid` | the hull lays mines | switches them at once |
| the selected station or ally | `your target` | Babylon 5, or an allied capital that takes orders, is selected | opens its page as it is today |

At most five entries. What each hull gets:

| Hull | TURRETS (weapons that obey) | WINGS | JUMP POINT | MINES |
|---|---|---|---|---|
| Omega | 12 pulse, 4 plasma, 4 beams that do not face the bow | 4 of 8 | yes | |
| Nova | 6 swivel pulse | 2 of 12 | no | |
| Hyperion | 2 plasma, 4 light pulse | 1 of 6 | yes | |
| Avioki | 4 light lasers | | yes | |
| Vorchan | 6 light particle | | no | yes |
| Vorchan II | 6 light particle | | yes | yes |
| Strike carrier | | later, see 7 | yes | |
| Asimov | nothing of its own: the menu opens the selected station or ally, or says there is nothing to order | | | |

The turret counts come from this machine's generated hardpoints, sorted by the rule in `FlownWeapons`. The Hyperion's file is
from 14 December and may be older than the code. Interceptors are counted apart.

### Turrets - `02_turrets.png`

| Entry | Effect |
|---|---|
| ON MY TARGET | Every gun that bears fires at the hostile you have selected, and at the part of it you picked. The order follows your selection. |
| CEASE FIRE | Every weapon that fires on its own holds. Turrets keep tracking, so they fire at once when released. |
| AT WILL | As today: each gun picks its own target. |

### Wings - `03_wings.png`, `09_more_wings_than_a_ring.png`

ALL WINGS first, then each wing by callsign with its fighters left and its order. A hull with one wing (the Hyperion) skips this
ring. The ring holds ALL and seven wings; with more it shows ALL, six wings and MORE, as the target menu does (Q176). No hull has more than four today.

### One wing's orders - `04_wing_orders_out.png`, `05_wing_orders_aboard.png`, `06_all_wings.png`

| Entry | Offered when | Effect |
|---|---|---|
| ATTACK | out, or aboard (launches) | Attacks the hostile you have selected and follows your selection. |
| FORM UP | out | Breaks off and flies in formation beside the ship. This is T174's order for a jump. |
| AT WILL | out, or aboard (launches) | Hunts whatever it perceives, as hangar fighters do today. |
| DEFEND SHIP | out, or aboard (launches) | Engages hostiles near the ship and does not chase beyond a set distance. |
| RECALL | out | Comes home and docks. |
| LAUNCH | in ALL WINGS, when some are aboard | Launches them to defend the ship. |

- With every wing aboard, ALL WINGS shows the launch page.
- Attack, form up, at will and defend are places 1 to 4, the same as the fighter wing's ring and the flight keys. The launch
  page puts DEFEND SHIP first, as the safe default.
- HOLD POSITION is left out: a wing parked in space has little use for a carrier. There is room for it.

### Jump point - `07_jump_point_open.png`

GO THROUGH (`13 of 16 formed up`) and CLOSE IT. You can also fly in by hand.

## Buttons and presses

Pointing the stick is not counted. The game is paused while a ring is open, as today; the direct keys act live.

| Order | Pad | Presses | Keyboard | Presses |
|---|---|---|---|---|
| Turrets: on my target, cease fire, at will | D-pad Right, A, A | 3 | F, 1, then 1 to 3 | 3 |
| One wing: any order | D-pad Right, A, A, A | 4 | F, 2, then 2 to 5, then 1 to 5 | 4 |
| All wings out: attack, form up, at will, defend | D-pad Right, A, A, A | 4 | 1, 2, 3, 4 | 1 |
| All wings out: recall | D-pad Right, A, A, A | 4 | 6 | 1 |
| The Hyperion's single wing | D-pad Right, A, A | 3 | F, 2, then 1 to 5 | 3 |
| Open the jump point | D-pad Right, A | 2 | F, 3 (2 without wings) | 2 |
| Go through, or close it | D-pad Right, A, A | 3 | F, 3, then 1 or 2 | 3 |
| Mines safe or live | D-pad Right, A | 2 | F, then its place | 2 |
| Babylon 5 or an ally | one press more than today | 3 or 4 | the same | 3 or 4 |

**Clashes with today's bindings**

- Keys 1, 2, 3, 4 and 6 are the wing keys and keep their meaning. 5 stays lights, 9 stays subsystem, 7 and 8 stay unused on a capital.
- In a ring, RECALL is place 5 while its flight key is 6. DOCK has the same mismatch in a fighter today.
- The tutorial's control checks (`data/checks/controls.json`) use the camera and wing actions in a Starfury. They are untouched.
- With Babylon 5 or an ally selected, the comms button now shows your ship first. In a fighter nothing changes.
- `m1_classic` keeps Ctrl for comms and needs no new action, since no new binding is made.

## What the orders do, and when they end

| Subject | With no order | An order ends when |
|---|---|---|
| Turrets | AT WILL, as today | you give another, or take another ship or respawn (back to AT WILL) |
| Interceptors | always on | never |
| A wing aboard | stays aboard | you launch it |
| A wing out | DEFEND SHIP | you give another, or it docks |
| Mines | live once at a safe distance | you make them safe; that also holds for mines laid later |

**The open points in T173.md, settled**

- **Which turrets obey: all of them, as one group.** The core already divides the work. With a warship as the target, the
  anti-fighter guns stay on fighters; with a fighter as the target, every gun that bears fires at it (Q101). Separate groups would double the
  turret page for a choice the guns already make well.
- **Do interceptors ever cease fire? No.** They fire only at incoming shots, so holding them gains nothing and can lose the
  ship. The HUD shows them as ON during a cease fire. (The maintainer agreed.)
- **Does an order lapse when its target dies? No.** ON MY TARGET and ATTACK follow your selection, as an ally's attack order does.
  With no hostile selected, turrets fire at will and a wing defends the ship; the HUD says so in amber. The wing part is new:
  a fighter wing told to attack engages nothing once the target is gone.
- **Cease fire during a shot.** A burst already begun finishes (under a second or so). A beam stops at once.
- **What a wing does alone.** A fighter under 20 % hull still comes home by itself. The hangar launches nothing on its own and
  does not recall everyone after a quiet spell, as an AI carrier does: on your ship you decide.
- **DEFEND SHIP needs distances scaled to the hull.** Today a covering fighter engages within 2 km of its leader's centre and
  turns back at 3 km. The Omega is 1.7 km long, so both should count from the hull instead. FORM UP needs the same: formation places are 40 m
  apart from the leader's centre, which is inside the hull.
- **A lost wing** stays on the HUD as LOST and leaves the ring.

**Mines**

- **The blast hurts everyone,** the layer and its friends included. Only a hostile triggers a mine, but any hull that touches one
  sets it off, except its own ship in the first 6 s.
- **Safe distance: 1.5 times the blast radius from the layer's hull.** That is 90 m for the Vorchan's guided mine (60 m blast) and
  450 m for an energy mine (300 m). It is a second condition beside today's 60 s dormancy, and applies to AI ships too. Once live, a mine
  stays live if you come back.
- **MAKE SAFE** stops the trigger, the homing and an energy mine's fuse. A homing mine stops where it is. A touch, a shot or
  another blast still sets a safe mine off, because the charge is still there.
- **A mine out of reach still obeys.** The order goes by radio to every mine this ship laid, however far. A range limit would need its
  own display, and a ship has at most 12 guided mines in play. If the ship dies, its mines stay as they were.

**Jump point**

- Opening it calls the wings, by T174's rule: with hostiles near they form up; with none near they dock.
- **You judge when to leave.** T174's "about to be destroyed" estimate is for AI ships. GO THROUGH goes at once, and the HUD counts
  who has formed up. Whoever is close enough follows; T174 settles how long the point holds behind you.
- The point must stay open while you wait. It is opened for only 4 s now and the AI's own jump code extends it, so the player's needs the same. Proposed: 120 s at most.
- CLOSE IT gives the wings their earlier orders back. **Opening empties the drive,** so closing costs a full recharge; the entry's detail line should say so.
- Leaving the point's hold range collapses it, which kills whatever is in the funnel. The HUD row should turn amber before that.
- Where it leads, for now: in free flight out and back to the same place with the wings that followed, as a gate jump does; a mission is free to end on it.

## The HUD - `10_hud_on_my_target.png`, `11_hud_cease_fire.png`, `12_hud_states.png`

The ship's orders take the wing roster's place at the top left, with its bars, text size and spacing. That place is empty on a
capital, and the comms panel, objectives and radar stay clear of it.

- **TURRETS**: the bar is the share still working; then the order and a count (`5 OF 6 BEARING`, `12 OF 20 ENGAGED`). Amber for a cease fire or a target order with nothing selected.
- **INTERCEPTORS**: the bar and ON.
- **One row per wing**: fighters left, then the order or state (ABOARD, LAUNCHING 5 OF 12, RECALLED, LOST).
- **MINES** once some are laid; **JUMP POINT** while it is open or its drive recharges.
- A line under the status line confirms each order for a few seconds, as a wing's reply does.

## Room for later

- **Later hulls** need no menu work: entries come from their weapons, hangar, jump drive and mine layers.
- **Allied capitals** can gain the TURRETS and per-wing pages from the same builder, because a page takes the ship it is for.
- **A fleet** would sit above it: first which ship, then these pages.
- **The strike carrier** launches its raiders by its own logic, without the hangar the others use. Its WINGS entry waits until that is joined up.
