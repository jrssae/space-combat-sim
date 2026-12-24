#!/usr/bin/env bash
# M10-T202: what the capital ships' own shadows cost, timed. Start it on a quiet machine: no other game, tests, imports or asset builds.
#
#   reports/M10-T202/run_timed.sh             every set, in the order below
#   reports/M10-T202/run_timed.sh main paused only these sets
#   reports/M10-T202/run_timed.sh --list      what it would run and how long that takes; runs nothing
#
# Sets: main (100 to 2 000 ships, no Babylon 5, off/on/off/on, seed 1), paused (500, 1 000 and 2 000 ships frozen, every form beside
# its own `off` on the very same picture, many times over), close (18 and 36 capitals filling the view), station (Babylon 5 left
# standing), craft (small craft cast too), cheap (near, far_mesh, 10 km reach, 4 096 map), main2 (main with seed 2, on before off, so a
# steady drift cancels). In all but main every pair of runs is turned round the second time.
#
# It waits up to 20 minutes for a quiet machine, then stops; a run others disturbed is thrown away and done again. It may be stopped and
# started again: finished runs are kept, and refused if the code or the settings are not the same any more.
# Results: reports/M10-T202/timed/table.md, written anew after every run; logs and pictures beside it.
# Environment: COPY, COUNTS, PAUSED_COUNTS, STATION_COUNTS, CRAFT_COUNTS, CHEAP_COUNT, WARMUP, WINDOW, ROUNDS, OUT, BUSY_LIMIT (cores), BUSY_WAIT_S.
exec python3 -I "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/timed.py" "$@"
