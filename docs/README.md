# Reading map

Pick your job, read its files in order. Sizes are tokens (bytes / 4). Pages marked "planned" are written by M9.5 tasks;
until they exist, use the architecture index. Any other topic: `docs/architecture.md` is the index, grep it. Docs are
grepped, never read whole.

## Work as an agent

`docs/agent-workflow.md` (5.1k, grep the section): locks, scratch copies and staged checks, commits in a shared checkout,
milestone files, GPU runs, screenshots, STL fidelity, cinematic shots, dependencies, Windows and macOS, the command list.

## Find your way in the code

1. `docs/architecture/overview.md` (5.1k): the modules, the autoloads, the scene tree, the tick order, how hosts reach the game,
   where data lives
2. Look up a decision id a comment cites (`D62`, `D9.5`, `D12.4`): `grep D62 docs/architecture/decisions.md` (one line, with the
   page that defines it); a milestone's Q answers are under `docs/architecture/decisions/`.

## Plan the campaign

1. `docs/campaign/README.md` (2.8k): the decisions, the threads, what must be built first
2. The season's page: `docs/campaign/season-1.md` (1.7k), `docs/campaign/season-2.md` (1.9k), `docs/campaign/later-seasons.md` (0.9k, open)
3. `docs/campaign/free-flight.md` (1.7k): exploration, and every star system with its milestone
4. A milestone number that does not fit the roadmap: `docs/history/milestone-numbers.md` (0.9k) maps the old numbers

## Write a mission

Budget: 30k tokens counting existing files. A mission also reads its own milestone file (about 1k). A new verb or trigger
adds `docs/architecture/missions.md` (5.6k, the mission framework and "Adding a verb or trigger") and the files it edits.

- `CLAUDE.md` (1.9k)
- `docs/missions/authoring.md` (5.3k)
- `docs/missions/api.md` (3.1k)
- `docs/missions/scenario-schema.md` (5.3k)
- `docs/missions/fleets.md` (2.3k): whole fleets as data
- `docs/catalogue/ships.md` (2.8k)
- `docs/catalogue/ai-profiles.md` (0.7k)
- `docs/catalogue/factions.md` (0.7k)
- `tests/fixtures/missions/templates/escort/` (2.0k: script, scenario, dialog, test)

## Add a fighter

1. `docs/howto-faction-fighter.md` (5.1k); its sheen check `docs/howto-sheen-check.md` (1.0k), required
2. `docs/catalogue/ships.md` (2.8k), `docs/catalogue/factions.md` (0.7k)
3. `tools/procgen/README.md` (5k, grep the asset you copy)
4. `docs/assets-fighters.md` (0.3k, an index): the fighter notes are one page per ship under `docs/assets-fighters/`; open only the page of the ship you copy

## Add a capital

1. `docs/howto-capital-ship.md` (9.6k); its pitfalls page `docs/howto-capital-ship-pitfalls.md` (1.3k); the sheen check `docs/howto-sheen-check.md` (1.0k), required
2. `docs/catalogue/ships.md` (2.8k)
3. `docs/architecture/capital-ships.md` (0.8k hub; pages in `capital-ships/`: framework, hulls and damage 9.8k, weapons 10.0k, brain 2.9k, carrier launch 2.5k, docking 2.2k; grep, read the page it names)
4. `tools/procgen/README.md` (grep)

## Fix flight

1. `docs/architecture/flight.md` (4.7k)
2. `docs/architecture/input.md` (9.1k; grep the command or assist you touch)
3. `docs/architecture/conventions.md` (0.5k)

## Touch native

1. `docs/architecture/native-core.md` (0.2k, the page list)
2. `docs/architecture/native-core/overview.md` (2.5k), then the one page for your kernel
3. `docs/architecture/testing.md` (3.2k): parity recordings in `tests/fixtures/`

## Add a setting

1. `docs/architecture/conventions.md` (0.5k): a `SettingsSchema` entry, a console command
2. `docs/architecture/input.md` (grep "Settings")
3. `docs/architecture/testing.md` (3.2k)

## Fix a platform

1. `docs/architecture/platforms.md` (3.5k)
2. `docs/architecture/testing.md` (3.2k)
3. `docs/research-notes.md` (grep the OS or tool)

## Code size

A function is 60 lines soft, 100 hard. A file's limits are in the M9.5 milestone file (`docs/milestones/m9.5-opus-maintainability.md`, "Size limits").
