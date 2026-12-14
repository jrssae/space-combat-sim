class_name FullTests
extends RefCounted
## The full-run switch: long scenario files that rarely change and hold no parity, damping, kernel or thread guard run only when
## `GUT_FULL=1`, which `scripts/run_tests.sh --full` and CI's nightly and manual runs set. The merge gate (`--standard`) and a
## focused run leave them out. Such a file returns `FullTests.skip_reason()` from GUT's `should_skip_script()`.

const ENV: String = "GUT_FULL"


## Whether the full-run files run in this process.
static func enabled() -> bool:
	return OS.get_environment(ENV) == "1"


## GUT's skip verdict for a full-run file: false (run it) when the switch is on, else why it was left out (GUT skips on any String).
static func skip_reason() -> Variant:
	return false if enabled() else "full-run file, left out of the gate (set %s=1 or run scripts/run_tests.sh --full)" % ENV
