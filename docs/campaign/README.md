# The campaign

Twenty hours or more of missions that move through the seasons of the show with one pilot, and a free flight worth playing on
its own ([free-flight.md](free-flight.md)). Agreed with the maintainer on 2026-12-23. The order of the milestones is in [the
roadmap](../roadmap.md); **every mission is its own milestone**, because each needs its own testing, and its file is written
from these pages when it is planned (`docs/milestones/templates/mission-milestone.md`).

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

## What the campaign needs built first (M34)

The game today keeps a rank and a buoy-course rating (`src/game/career.gd`), "Load game" is grayed out, and nobody's relations change
with time (`data/factions.json` is one fixed table).

- **Save:** campaign progress, recorded facts and choices, the wing's roster with its dead, rank, unlocked ships, discoveries.
- **Calendar:** a date per mission. Faction relations, who owns each system and who flies where are data per date, read by the missions,
  the star map, the encounters and the gate traffic.
- **Ranks (proposed):** a ladder up to captain in place of today's three.
- **Unlocks:** which ships the career may fly ([free-flight.md](free-flight.md)). Today every ship is open.
- **Mission verbs:** scan a ship or debris, offer a choice, record and read a fact, change one ship's side during a mission, damage a ship
  without destroying it (today a spawn is `invulnerable` or not).
- **Screens:** briefing, debriefing, the still-camera scenes, a news broadcast with a scrolling headline (our own layout and wording), a
  pilot's log.
- **Music:** none exists today and none was planned. An original score that follows the action.
- **Player options:** difficulty, subtitle size, reduced flashes, rumble. None exists today.

To answer before M34 is planned:

- [ ] TODO What replaying an old mission does to the save: rewind the campaign to it, overwrite only its facts, or stand apart.
- [ ] TODO One pilot or several saves, and whether a checkpoint survives quitting (today only the debriefing's retry has one).
- [ ] TODO The named wingmen: who they are, how many, and who takes a dead one's place. Today they are Alpha 2 to Alpha 4.
- [ ] TODO Whether the tutorial still makes a rookie squadron leader at once (`src/mission/tutorial_rules.gd`), if rank opens
  ships.
- [ ] TODO Who writes the score, and how. The project's rules cover generated assets and listed sounds, not music.
- [ ] TODO Which of M13.5's look tasks (the red docking tunnel, the engine plumes) and M10.5's graphics experiments come before
  M35 (the first mission), since each mission is finished to its final quality before the next.

## Closing a season (M43, M50, M52, M53, M54)

Each season ends with a milestone that adds no mission. It takes what no single mission can test (proposed):

- the season played from its first mission to its last on one save, with every recorded choice and loss read where it matters;
- the difficulty, length and pacing of the missions beside each other;
- the transition: the closing and opening scenes, rank, the calendar moved on, and with it the star map, relations, traffic and free flight;
- the menus' still scenes for the new season.

## Graphics and speed

Graphics work belongs to M10.5's experiments and to each season's polish. The weak spots seen in the renders of December 2026: the
nebula is smooth blobs, hulls go flat on their dark side, wreck pieces look hollow.

- **Wanted (proposed):** a detailed sky per system, sky reflections and shadows on near ships, volumetric explosions, battle damage that
  shows on the hull, more planet detail.
- **Room for it:** two capitals in view cost 0.79 ms of GPU time at 1920x1080 on the RX 6950 XT (`docs/architecture/rendering.md`,
  "Contact shadows"); 60 fps allows 16.7 ms. The limit is the processor: M10.5's capture at 500 ships on oscar had the main thread full
  and 14 of 16 threads idle. So M10.5 lands before the big battles of season 3.
- TODO: agree on the target frame rate and the machine for each detail level.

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

The three files are by Badhaircut55, CC BY-NC-SA, says the maintainer (2026-12-23):
[thing:4359903](https://www.thingiverse.com/thing:4359903), [thing:4381122](https://www.thingiverse.com/thing:4381122) and
[thing:4341517](https://www.thingiverse.com/thing:4341517). The site refuses automated visits, so nobody has checked which page is which
file, or the license's version. Do that before a file enters `assets/source/`; it then gets its rows in
`docs/third-party.md`.

## Ways considered

- **One milestone per mission, or season packs.** One per mission, the maintainer's decision: there is too much to test in each one to
  pack them. The framework (M34) and the end of each season are milestones of their own.
- **Full branching, a fixed story, or one fork.** See "How the story works". The maintainer wants to come back to it at the choices.
- **Walking around the station, or still scenes.** Still scenes: no character models or animation, and the halls exist already.
