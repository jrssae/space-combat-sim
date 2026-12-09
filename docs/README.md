# Reading map

Pick your job, read its files in order. Sizes are tokens (bytes / 4). Pages marked "planned" are written by M9.5 tasks;
until they exist, use the architecture index. Any other topic: `docs/architecture.md` is the index, grep it. Docs are
grepped, never read whole.

## Find your way in the code

1. `docs/architecture/overview.md` (5.3k): the modules, the autoloads, the scene tree, the tick order, `Main`'s members,
   where data lives

## Write a mission

Budget: 30k tokens counting existing files. A mission also reads its own milestone file (about 1k). A new verb or trigger
adds `docs/architecture/missions.md` (41.7k today, grep it; M9.5-T11 cuts it to 8k) and the files it edits.

- `CLAUDE.md` (5.6k)
- `docs/missions/authoring.md` (planned, ~6k)
- `docs/missions/api.md` (planned, ~4k)
- `docs/missions/scenario-schema.md` (4.7k)
- `docs/catalogue/ships.md` (2.1k)
- `tests/fixtures/missions/templates/escort/` (planned, ~3k: script, scenario, dialog, test)

## Add a fighter

1. `docs/howto-faction-fighter.md` (5.1k)
2. `docs/catalogue/ships.md` (2.1k), `docs/catalogue/factions.md` (planned, ~2k)
3. `tools/procgen/README.md` (5k, grep the asset you copy)
4. `docs/assets-fighters.md` (0.3k, an index): the fighter notes are one page per ship under `docs/assets-fighters/`; open only the page of the ship you copy

## Add a capital

1. `docs/howto-capital-ship.md` (9.9k)
2. `docs/catalogue/ships.md` (2.1k)
3. `docs/architecture/capital-ships.md` (26k today, split by M9.5-T30; grep, read the page it names)
4. `tools/procgen/README.md` (grep)

## Fix flight

1. `docs/architecture/flight.md` (4.7k)
2. `docs/architecture/input.md` (9k; grep the command or assist you touch)
3. `docs/architecture/conventions.md` (0.5k)

## Touch native

1. `docs/architecture/native-core.md` (0.2k, the page list)
2. `docs/architecture/native-core/overview.md` (2.5k), then the one page for your kernel
3. `docs/architecture/testing.md` (2.7k): parity recordings in `tests/fixtures/`

## Add a setting

1. `docs/architecture/conventions.md` (0.5k): a `SettingsSchema` entry, a console command
2. `docs/architecture/input.md` (grep "Settings")
3. `docs/architecture/testing.md` (2.7k)

## Fix a platform

1. `docs/architecture/platforms.md` (2.9k)
2. `docs/architecture/testing.md` (2.7k)
3. `docs/research-notes.md` (grep the OS or tool)

## Code size

A function is 60 lines soft, 100 hard. A file's limits are in the M9.5 milestone file (`docs/milestones/m9.5-opus-maintainability.md`, "Size limits").
