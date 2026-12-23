# The campaign

Twenty hours or more of missions that move through the seasons of the show with one pilot, and a free flight worth playing on
its own ([free-flight.md](free-flight.md)). Agreed with the maintainer on 2026-12-23. The order of the milestones is in [the
roadmap](../roadmap.md); **every mission is its own milestone**, because each needs its own testing, and its file is written
from these pages when it is planned (`docs/milestones/templates/mission-milestone.md`). So is every star system made by hand.

In every page here, a line marked **(proposed)** is Claude's suggestion that the maintainer has not objected to but has not decided
either. Everything unmarked is the maintainer's decision. `TODO` lines are still open.

## Pages

- [Season 1](season-1.md): ten missions, settled but for its open items.
- [Season 2](season-2.md): twelve missions, a first agreed draft.
- [Seasons 3, 4, 5 and after](later-seasons.md): to be worked out; holds the missions already asked for.
- [Free flight](free-flight.md): exploration, hyperspace, the star map.

## The quality bar

The game should feel like a big commercial title: lived in and true to the feel of the show. That is a bar for quality, not a plan to
sell it (`DISCLAIMER.md`). No ray tracing. Missions are built and polished **in order**, each to its final quality before the next.
That is why the look (M12), the framework (M13) and the player's experience around a mission (M14) come before the first one.

## Decisions

| Topic | Decision |
|---|---|
| Player | One original pilot through every season, from rookie to command |
| End | After season 5's events, working with the new Interstellar Alliance against the Drakh |
| Choices | Full branching is the ideal. How it works is settled mission by mission, where a choice matters, starting with season 2's refugees |
| Show characters | Named as the people who give the orders, never heard or seen directly. Everyone who speaks is original |
| Voices | A known gap for the foreseeable future. All dialog is written; subtitles carry it |
| Between missions | Still-camera scenes (the Cobra hall, a briefing room, the pilot's locker), no walking. Similar places stand behind the main menu and the other menus |
| Wingmen | Named wingmen can die for good. Replaying the mission can save them |
| Free flight | The same pilot, ranks and ships as the campaign, in any season reached. It never changes the story |
| Releases | A public release and a few outside playtesters after each finished mission, not once a season |
| The Rangers' ship | The Minbari Flyer (M10-T58) |

## How the story works

- **History is fixed, the pilot's place in it is not (proposed).** Wars start and stations fall on their dates. The player decides
  whom they saved, whom they obeyed and which side they stood on.
- **Missions named after an episode** are original missions set during that event: the pilot has a job of their own, with new scenes and
  dialog. They are not copies of the episode's scenes, and hold no footage, music, logos or likenesses (`DISCLAIMER.md`).
- **Every mission writes down what happened** (choices, losses, who was helped), from mission 1 on, so that a later mission can read it
  even if that mission has not been designed yet.
- **One true fork (proposed).** The refugee decision leads to a choice of sides, with separate civil war missions for each side that
  rejoin for season 5. Every other choice changes allies, wingmen, dialog and difficulty, not the list of missions. Three full forks
  would already mean eight versions of every later mission.
- **Season 1 teaches duty, season 2 questions it (proposed).** In season 1 disobeying fails the mission. Season 2 ends with the first
  order the player may refuse.

## Threads

- **What you saw.** An unknown contact in hyperspace (season 1, mission 6). You report it and nobody believes you, but the report is
  kept. Season 2 brings the Rangers, and in season 3 they pick you for Zagros VII and your first White Star. You serve them in secret
  while still in Earthforce.
- **The jamming evidence.** Found in season 1, mission 10, then confiscated and never mentioned again (proposed). A refugee claims to
  have proof of it at the end of season 2.
- **Lt. Cmdr. Maren Okafor (proposed)**, the tutorial's instructor, stays loyal to Earth, and you meet across the lines.
- **The freighter captain (proposed)** of season 1, mission 2 comes back as a smuggler, a refugee runner and at last a lifeline.
- **The destroyer you bring home (proposed)** in "The disabled destroyer" stands beside you in "Severed Dreams".

## What the campaign needs built first (M13)

The game today keeps a rank and a buoy-course rating (`src/game/career.gd`), "Load game" is grayed out, and nobody's relations change
with time (`data/factions.json` is one fixed table).

- **Save:** campaign progress, recorded facts and choices, the wing's roster with its dead, rank, unlocked ships, discoveries.
- **Calendar:** a date per mission. Faction relations, who owns each system and who flies where are data per date, read by the missions,
  the star map, the encounters and the gate traffic.
- **Ranks (proposed):** a ladder up to captain in place of today's three. The promotion to squadron leader is
  [M13.5-T01](../milestones/m13.5/T01.md).
- **Unlocks:** which ships the career may fly ([free-flight.md](free-flight.md)). Today every ship is open.
- **Mission verbs:** scan a ship or debris, offer a choice, record and read a fact, change one ship's side during a mission, damage a ship
  without destroying it (today a spawn is `invulnerable` or not).

To answer before M13 is planned:

- [ ] TODO What replaying an old mission does to the save: rewind the campaign to it, overwrite only its facts, or stand apart.
- [ ] TODO One pilot or several saves, and whether a checkpoint survives quitting (today only the debriefing's retry has one).
- [ ] TODO The named wingmen: who they are, how many, and who takes a dead one's place. Today they are Alpha 2 to Alpha 4.
- [ ] TODO Whether the tutorial still makes a rookie squadron leader at once (`src/mission/tutorial_rules.gd`), if rank opens
  ships.

## Screens and options (M14)

- **Screens:** briefing, debriefing, the still-camera scenes between missions and behind the menus, a news broadcast with a scrolling
  headline (our own layout and wording), a pilot's log.
- **Player options:** difficulty, subtitle size, reduced flashes, rumble. None exists today.
- **From M13.5:** the New game screen's flybys, the menus' wording, the keyboard layout
  ([its file](../milestones/m13.5-fit-and-finish.md), T06 to T08). The flybys and the still scenes share the menus' background: settle them
  together.

## Music and sound (M20)

- **Music:** none exists today. An original score that follows the action, first in missions 1 to 5, then in each later mission
  as it is built.
- **Sound:** one mix with the music in it.
- [ ] TODO Who writes the score, and how. The project's rules cover generated assets and listed sounds, not music.

## Closing a mission

When the maintainer accepts a mission and it is merged into `main`, the game gets a **public release**, and a **few outside playtesters**
fly it (2026-12-23). By then its makers know it too well to judge how hard or how clear it is.

- Their notes are fixed in the next release; they do not hold up the next mission (proposed).
- [ ] TODO Who they are, how they report, and how the versions are numbered.

## Closing a season (M28, M48, M64, M79, M89)

Each season ends with a milestone that adds no mission. It takes what no single mission can test (proposed):

- the season played from its first mission to its last on one save, with every recorded choice and loss read where it matters;
- the difficulty, length and pacing of the missions beside each other, with the playtesters' notes from their releases;
- the transition: the closing and opening scenes, rank, the calendar moved on, and with it the star map, relations, traffic and free flight;
- the menus' still scenes for the new season.

The next season's page is agreed before the last mission of a season starts (proposed). For season 2 it has to be: the refugee decision
(M47) cannot be written before it is known what it changes in season 3.

## Graphics and speed (M10.5, M12)

M10.5 sets the frame rate and the detail levels, and tries out techniques; M12 builds the look on that. The weak spots seen in the renders
of December 2026: the nebula is smooth blobs, hulls go flat on their dark side, wreck pieces look hollow (M10-T164 closes their edges).

- **Wanted (proposed):** detailed skies, sky reflections and shadows on near ships, volumetric explosions, battle damage that shows on
  the hull, better planets. The engine plumes and the deep red docking tunnel come from M13.5 (T03, T02).
- **Planets and skies in two steps:** M12 does those of season 1, Epsilon Eridani and Gamma Leporis, which its ten missions show.
  M29 makes them for any system.
- **Room for it:** two capitals in view cost 0.79 ms of GPU time at 1920x1080 on the RX 6950 XT (`docs/architecture/rendering.md`,
  "Contact shadows"); 60 fps allows 16.7 ms. The limit is the processor: M10.5's capture at 500 ships on oscar had the main thread full
  and 14 of 16 threads idle.
- [ ] TODO The target frame rate and the machine for each detail level (M10.5).

## Models still missing

M10 builds every hull in its table. These are not in it. **(proposed)** The mission that needs a model builds it, so that M10's list
does not grow.

| Model | For | Source |
|---|---|---|
| Varn exile ship | Season 1, mission 9: the enemy | `references/Varn_exile_RuHarus_Full.STL` |
| Earthforce One | Season 1, mission 10: seen from far away in the broadcast | `references/EA_Earth_force_one.stl` |
| Skydancer survey shuttle | Season 1, mission 6: the crippled ship | `references/EA_Sky_dancer_shuttle.stl` |
| A Centauri liner | Season 1, mission 8 | none yet; the Brezebel transport can stand in (proposed) |
| The mining colony, a station | Season 1, mission 7 | none yet |
| Whoever took the patrol | Season 2, mission 5 | none yet |
| The Primus with a mass driver | Season 2, mission 11 | `references/Centauri_Primus_w_mass_driver.stl` (M10-T27 builds the plain ship) |

The first three files are by Badhaircut55, CC BY-NC-SA, says the maintainer (2026-12-23):
[thing:4359903](https://www.thingiverse.com/thing:4359903), [thing:4381122](https://www.thingiverse.com/thing:4381122) and
[thing:4341517](https://www.thingiverse.com/thing:4341517). The site refuses automated visits, so nobody has checked which page is which
file, or the license's version. Do that before a file enters `assets/source/`; it then gets its rows in
`docs/third-party.md`.

## Ways considered

- **One milestone per mission, or season packs.** One per mission, the maintainer's decision: there is too much to test in each one to
  pack them. The framework (M13) and the end of each season are milestones of their own.
- **Full branching, a fixed story, or one fork.** See "How the story works". The maintainer wants to come back to it at the choices.
- **Walking around the station, or still scenes.** Still scenes: no character models or animation, and the halls exist already.
