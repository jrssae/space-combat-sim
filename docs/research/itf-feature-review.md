# ITF review: ideas and sounds for Space Combat Sim

ITF (Into The Fire, https://gitlab.com/croxis/itf) is another Godot Babylon 5 game. First review 2026-11-27; updated
2026-12-14 from commit `53f8e8f` (2026-12-12), which adds jump gates, hyperspace, Raider waves, turrets, consoles, star
systems and a long design document. Nothing was copied from it. File names below are in ITF's repository
(`references/itf` here, not tracked).

## Short answer

- **Sounds:** none can be used.
- **Best ideas:** fleet doctrine (M13.5-T05), orders with a status (M13.5-T05 Q4), a reduce-flashes setting and friend or
  foe by shape (both new, M13.5), hyperspace navigation by beacons and beams (M28).
- **AI:** nothing to adopt. Our pilots are well ahead.

## Sounds

ITF's `LICENSE` is MIT and covers its own work; it cannot relicense other people's audio. `CREDITS.md` names a source for
one sound only. There are no per-folder notes for `music/` or `sfx/`.

| File | What it is | Source and license | Use it? |
|---|---|---|---|
| `music/Season-3-Edited-Titles.ogg` | Season 3 main titles, 54 s | Official show score: its tags name Christopher Franke, "The Music of Babylon 5", 1996. Not in `CREDITS.md` | **No**: franchise audio |
| `music/Combat Sim - Main Theme Extended.ogg` | title music, 6 min | Tags name Christopher Franke. Not in `CREDITS.md` | **No**: franchise audio |
| `music/Christopher Franke - Battle Themes Track 1.ogg` | battle music, 11 min | Tags: Franke, "Babylon 5 Space Sim OST", © 2002 Sonic Images | **No**: copyrighted score |
| `sfx/starfurybolt.wav` | Starfury gun, 1 s | "StarFury sound effects from the B5 X3 mod": a fan mod, no license given, may hold show audio | **No**: unknown license |
| `sfx/jump1.wav` | gate opening and open-gate loop, 10 s | Added 2026-12-03 with the gate; no credit names it (the two gate credits cover the model and vortex textures) | **No**: unknown license |

One would have fit: `jump1.wav` starts with the gate's flashes, loops while the gate is open, fades as it closes and
carries 40 km. We have only a one-shot `jump_in`. The idea is free to take: make our own open-gate loop in
`tools/procgen` (M27, jumpgate travel). We already use generated sounds and seven ElevenLabs ones
(`docs/third-party.md`); we have no music.

## Ideas worth doing

### 1. Faction doctrine and fleet-level behavior (M13.5-T05)

Data per faction: patrol strength, threat response, retreat threshold, interception range, carrier reserve. A fleet
director assigns patrols, intercepts, escorts and launches, and says why in one line. ITF now flies patrols and
intercepts from doctrine; its design document proposes a chain of command, with lessons taken from X4 that are worth
copying as rules:

- every order gets a leash to its anchor, so groups do not drift apart;
- a defend order triggers on a threat, not only on damage taken;
- survival rules (retreat) sit above orders;
- closing a parent order closes its child orders.

### 2. Orders with a status and reassignment (M13.5-T05, its Q4)

Orders as data: objective, target, issuer, priority, state (claimed, completed, failed with a reason), and
reassignment. ITF now has the base of it, an objective board where orders are posted, claimed, released and completed.
Our wing orders and capital orders (M10-T77) already give and acknowledge orders; what is new is the state and the report
back.

### 3. A reduce-flashes setting (new task, M13.5)

ITF has one setting that dims every flashing effect (gate, jump point, cockpit, hyperspace lightning); its lightning
also never flashes three times in a second. We flash on jump points and explosions and `SettingsSchema` has no such
entry. Small, and it is a photosensitivity matter. M28's hyperspace would use it too.

### 4. Friend or foe by shape, not only color (new task, M13.5)

ITF marks hostile ships with a different shape as well as red. Our target brackets and radar dots differ by color (the
target box also prints the transponder's answer). Small; helps color-blind players.

### 5. Hyperspace navigation (M28)

M28 already plans currents, beacons and lock. ITF has a first working version to fly and compare:

- each system's gate has a point in hyperspace with a nav beacon; fly within 15 km and the gate opens you out;
- "tachyon beams" join beacons: pick one up and you detect the beacons at both ends; drift off and they fade to ghosts;
- hyperspace dulls sensors and hides ships by eye beyond 3 km;
- the background is a sky shader that never holds still, with near cloud banks on the high setting.

## Smaller or later ideas

| Idea | Where it would fit |
|---|---|
| EM and neutrino signatures, so engines and guns give you away; quiet running; uncertain contacts | M10-T04 (ancients' mechanics) or M28; no task of its own |
| Crew stations: helm, sensors, command, player or NPC gunners | M11 (the player at a capital's helm) covers the first step; the rest has no milestone |
| Deck control as a playable console (clearances, launch queue) | no milestone; the automatic side is M10-T115 |
| Pilot roster across missions: kills, losses, promotion, grounding | M13.5-T01 saves the rank; a roster has no milestone |
| Device, axis and dead-zone page while setting up controls | M13.5-T08 (keyboard cleanup) |
| More ships to fly, each handling differently | M11; cockpit views M10-T103 |
| Defend the station against growing waves; lost at hull 0 | M21 (Severed Dreams) or M32 (mission types) |
| Eclipses, rings, tidally locked moons | M26 |
| Head-tracked cockpit, VR | no milestone |
| Mod manifests | no milestone; not needed until we support mods |

## Already have

| ITF feature | Ours |
|---|---|
| Raider waves | `src/game/wave_director.gd` |
| Lead indicator | the HUD's lead reticle (`src/hud/hud_frame.gd`) |
| Subsystem targeting | M10-T18 |
| Commander's priority target | wing "attack my target" (`src/ai/wing.gd`), capital orders (M10-T77, in progress) |
| Jump requests and docking clearance | one traffic control (M10-T115, in progress) |
| Carrier launches, ready room | carrier hangars (M10-T17, in progress), Cobra bay launches (M7) |
| Capital flip-and-burn | `src/capital/capital_propulsion.gd` |
| NPCs hold fire when something is in the way | `src/ai/fire_lane.gd` |
| A collapsing jump point destroys ships | M10 D12 (M6-T23's rule) |
| Nebula sky, star system at true scale | M6 |

## Individual-craft AI

ITF's pilots now fight: nearest hostile within the doctrine's range, lead the target, hold fire unless the line is clear,
retreat on low hull, orders wait while fighting. That is far simpler than ours (scored behaviors, attack runs, evasion,
temperament, formations, native batched path: `src/ai/ai_pilot.gd` and the `behaviour_*.gd` files). Keep our utility
pilot; do not take its behavior trees. Its one transferable point, visual authoring of mission behaviors, is worth a look
only if scripting them becomes costly.

## Do not port

- Networking (excluded by request).
- Its sensor formula and flight model (ours go further).
