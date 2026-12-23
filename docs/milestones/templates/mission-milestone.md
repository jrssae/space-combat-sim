# Mission milestone template

Copy this file to `docs/milestones/m<NN>-<mission-id>.md`, fill every `<...>`, and delete the guidance lines in italics.
Task detail goes in `docs/milestones/m<NN>/T<nn>.md` (at most 30 lines each). The file format rules are in
`docs/agent-workflow.md`, "Milestone files". Before writing the mission itself, read the "Write a mission" list in
`docs/README.md` (or run the `write-mission` skill).

---

# M<NN>: <Mission name>

Status: planned. Branch: `m<nn>`. Roadmap row: `docs/roadmap.md`; writing this file sets that row to `planned` in the same commit.

## Goal

<Two or three sentences: what the player does, where, and what the mission teaches or tells.>

## Beat sheet (agreed with the maintainer)

*Ask the maintainer to agree the beats before any task starts; record the date. Each beat is one line: what happens, who is
there, what the player must do, how it can fail.*

| # | Beat | Actors | Player goal | Fails when |
|---|---|---|---|---|
| 1 | <...> | <...> | <...> | <...> |

## Planning questions

| # | Question | Answer |
|---|---|---|
| Q1 | <...> | <maintainer, date> |

## New mechanics

*Anything the mission needs that `docs/missions/api.md`, `docs/missions/scenario-schema.md` and the catalogue pages do not
have yet. Each one is its own task, done before the mission script, following `docs/architecture/missions.md` "Adding a verb
or trigger". New ship models are their own tasks too (`docs/howto-faction-fighter.md`, `docs/howto-capital-ship.md`).
Write "none" when there are none.*

- <verb, trigger, scenario key, model, ...>

## Acceptance criteria

| # | Criterion | Kind |
|---|---|---|
| AC1 | The mission plays start to end along every beat; its objectives, dialog and closing lines match the beat sheet | H |
| AC2 | `scripts/mission_check.sh <id>` passes (lint, dry run, skip run, the mission's own test) | A |
| AC3 | Seeded balance runs: <N> seeds, the player's side wins <range> of them in the balance harness (`tests/fixtures/balance_tests.gd`, listed in `tests/balance_suite.txt`); no seed ends in a stuck state | A |
| AC4 | New mechanics each have their own tests, and the generated docs (`api.md`, `scenario-schema.md`, catalogue pages) are regenerated with their sync tests green | A |
| AC5 | The guide has what this mission had to find out: every pitfall or missing fact met while writing it is now in `docs/missions/authoring.md` (or the page it belongs to) | A |
| AC6 | Platforms: every supported platform's CI green on every push; each platform's full run green once on the merge candidate | A |
| AC7 | The play-test list below is checked by the maintainer | H |
| AC8 | The mission is in a public release, and the outside playtesters have been asked to fly it (`docs/campaign/README.md`, "Closing a mission") | H |

## Working rules

- Start from a template in `tests/fixtures/missions/templates/` (copy and rename; never edit the template in place).
- Mission tests extend `MissionTestCase`; journals for fixed seeds are part of the test.
- <mission-specific rules>

## Task breakdown (ordered)

| Task | Title | Depends on | Model | Done when | Status |
|---|---|---|---|---|---|
| T01 | Beat sheet and questions agreed with the maintainer | - | controller | Beat sheet dated | not started |
| T02 | New mechanics: <one task per mechanic> | T01 | <...> | Own tests; docs regenerated | not started |
| T03 | Scenario and dialog files from the template | T01 | <...> | Lint clean | not started |
| T04 | Mission script along the beats | T02, T03 | <...> | Dry run and skip run pass | not started |
| T05 | The mission's own test (`MissionTestCase`) | T04 | <...> | Test green; journals recorded | not started |
| T06 | Seeded balance runs and tuning | T05 | <...> | AC3 | not started |
| T07 | Guide update: what this mission had to find out | T04 | <...> | AC5 | not started |
| T08 | Play-test list and close-out (full runs, `scripts/distro_smoke.sh all`, `scripts/proton_smoke.sh`) | T06, T07 | controller | AC6, AC7 | not started |
| T09 | Merge to `main`, public release, outside playtesters asked | T08, the maintainer's acceptance | controller | AC8 | not started |

## Play-test list (H)

- [ ] <Each beat plays as agreed; the cut/camera rules hold (no same angle after a cut)>
- [ ] <Failure paths end the mission with the right closing line>
- [ ] <Keyboard and pad both work for every new action>

## Order

<Which tasks can run two at a time; which wait.>
