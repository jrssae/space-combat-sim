class_name BenchTests
extends RefCounted
## The cost file switch: files that only measure what something costs a tick on this machine (a median against a budget on the
## wall clock) run only when `GUT_BENCH=1`, which `scripts/bench_quick.sh` sets for the files it lists in `COST_FILES`. The merge
## gate, the full run and a focused run leave them out. Such a file returns `BenchTests.skip_reason()` from GUT's
## `should_skip_script()`.

const ENV: String = "GUT_BENCH"


## Whether the cost files run in this process.
static func enabled() -> bool:
	return OS.get_environment(ENV) == "1"


## GUT's skip verdict for a cost file: false (run it) when the switch is on, else why it was left out (GUT skips on any String).
static func skip_reason() -> Variant:
	return false if enabled() else "cost file, left out of the gate (scripts/bench_quick.sh runs it with %s=1)" % ENV
