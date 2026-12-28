# Architecture: Coding conventions

## 13. Coding conventions

- GDScript 4, **statically typed everywhere** (`var x: float`, typed arrays, return types). Enable
  `debug/gdscript/warnings/untyped_declaration = error` and treat warnings as errors in CI
  (`--check-only` is per-file; the import step surfaces parse errors).
- A table that drops its freed nodes has `Variant` keys (`Dictionary[Variant, float]`): with an object type as key, `erase` of a freed
  one is an error and the entry stays (`test_freed_keys`).
- One class per file, `class_name` in PascalCase matching the file name in snake_case
  (`flight_model.gd` -> `FlightModel`). Commit `.uid` files.
- Private members prefixed `_`. Constants `UPPER_SNAKE`. Signals are past-tense events (`assist_toggled`,
  `projectile_fired`, `target_changed`); connect in `_ready`, never in `_process`.
- Pure logic classes extend `RefCounted` and take plain data in/out. Nodes do not compute physics or parse input.
- No `get_node("../..")` upward reaches; parents pass dependencies down via exported `NodePath`s or setters.
- Physics in `_physics_process`, visuals in `_process`. Never apply forces from `_process`.
- Time comes from the `delta` argument or `SimClock`, never from `Time.get_ticks_*` or OS clocks (time warp
  later depends on it).
- Positions that may be far away (spawn points, waypoints, celestial bodies) are `UniversePos`, never `Vector3`.
  `Vector3` is for `World`-local positions only.
- The native brains read every speed against the World's rest: hand them one through `WorldFrame.against_rest` (GDScript) or
  `row_commands::against_rest` (Rust), and send no rest speed beside it.
- JSON files, and `[x, y, z]` in them, are read through `JsonFile`; the caller says what the values mean and which are wrong.
- Tunables live in `Resource`s (`ShipSpec`) or `Settings`, not as literals in node scripts. A new setting is a
  `SettingsSchema` entry (type, default, range), so the console can list, check and save it automatically.
- Every new subsystem registers its console commands and a state provider in `_ready` (owner = `self`, unregister
  in `_exit_tree`). Command names are `lower_snake`; keys are read-only unless writing them is useful; prefer a
  writable key over a new command. Never expose state by reflection.
- Comments explain *why*; the sign conventions in §5.2 are documented at the top of `flight_model.gd`.
- Python: `ruff`-clean (default rules), type hints, `argparse` CLI, `--seed`, pure functions; no Blender
  dependency; every asset module implements the `build(ctx) -> AssetOutputs` contract.
- Commits: imperative subject, task id prefix when applicable (`M1-T08: flight model and assist`).
