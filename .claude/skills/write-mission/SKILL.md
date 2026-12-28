---
name: write-mission
description: Use when asked to write, add or change a mission (scenario JSON, mission script, dialog, test) in this repo. Gives the reading list, the template-first steps and the mission_check gate.
---

# Write a mission

Do not read the whole codebase. The guide is the contract; this skill only orders the work.

## Read, in this order

1. `CLAUDE.md` (already in context; it still counts in the budget)
2. `docs/missions/authoring.md`
3. `docs/missions/api.md`
4. `docs/missions/scenario-schema.md`; `docs/missions/fleets.md` for whole fleets
5. `docs/catalogue/ships.md`
6. `docs/catalogue/ai-profiles.md` and `docs/catalogue/factions.md` (profile and faction ids)
7. `tests/fixtures/missions/templates/escort/` (script, scenario, dialog, test)

`docs/README.md` ("Write a mission") holds the budget and the same list. Read "Adding a verb or trigger" in
`docs/architecture/missions.md` only when you add a verb or a trigger. Read the mission's own milestone file for its beats and lines.

## Steps

1. Ask the maintainer for the beats and the lines first if the milestone file does not give them.
2. Copy the nearest template (`escort/` or `defend_point/`) to its places and rename the id: the exact file map and the
   fields to change are in `authoring.md` "Start from a template".
3. Edit the scenario, then the script (`m` verbs from `api.md`, helpers in `MissionKit`), then the dialog.
   Give every objective something to lead to (`authoring.md`, "Every objective leads somewhere").
4. Write `tests/integration/test_<id>.gd` as a `MissionTestCase` (the template's test is the model).
5. Gate: `scripts/mission_check.sh --fast <id>` while iterating, then `scripts/mission_check.sh <id>` once, ending in PASS.

## Locks

Every Godot run goes through `scripts/godot_lock.sh` with `SCS_LOCK_LABEL=<task id>` set; `mission_check.sh` already does it.
Never rebuild a shared asset for a baseline.

## Stop and ask the maintainer

- The mission needs an `m` verb or trigger kind that `api.md` does not list.
- It needs a new model, ship or faction (those are their own tasks).
- A line, briefing or objective would name a control, or the beats leave a branch open.

Never commit franchise assets; all content is original.
