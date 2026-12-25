extends HangarRecallCase
## The Omega's whole strike of 32 through its one bay, recalled together and sent out again, three times over.


# A full-run file: runs with GUT_FULL=1 (`scripts/run_tests.sh --full`, CI's nightly and manual runs), skipped in the gate.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func test_all_its_fighters_come_home_at_rest_three_times_over() -> void:
	await _start(&"ea_omega")
	await _rounds(3, 0.0, false, 400.0)


func test_all_its_fighters_come_home_on_its_mains_and_through_hard_turns() -> void:
	await _start(&"ea_omega")
	await _rounds(3, 1.0, true, 700.0)
