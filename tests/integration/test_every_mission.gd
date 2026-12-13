extends MissionTestCase
## Every mission `MissionCatalog` lists and every template (`MissionTestCase.TEMPLATE_DIR`), played two ways so a new mission
## is checked without a test of its own: a dry run of its script alone (every step skipped) ends in success with no error, and
## a skip run in the real Main (`mission goto` its last step, then `mission skip`) ends in success at the debrief with no pool
## run dry (a spawn past a pool is an error).

## A seed no mission test uses, so these runs see a draw the others do not.
const SEED: int = 4242
## Wall-clock ceilings per mission, generous: a guard against a run that hangs, not a benchmark.
const DRY_RUN_MS: int = 2000
const SKIP_RUN_MS: int = 60000


## Set by `scripts/mission_check.sh <id>` so the runs below check that mission alone (comma-separated ids).
const ONLY_ENV: String = "SCS_MISSIONS"


static func _mission_ids() -> Array:
	return MissionCatalog.entries().map(func(entry: Dictionary) -> StringName: return entry["id"]) + template_ids()


# The missions the dry and skip runs check: every listed one, or those `ONLY_ENV` names.
static func _checked_ids() -> Array:
	var only: PackedStringArray = OS.get_environment(ONLY_ENV).split(",", false)
	if only.is_empty():
		return _mission_ids()
	return _mission_ids().filter(func(id: StringName) -> bool: return only.has(String(id)))


func test_there_are_missions_to_check() -> void:
	var ids: Array = _mission_ids()
	assert_true(ids.has(&"tutorial") and ids.has(&"civilian_escort"), str(ids))
	assert_true(ids.has(&"escort") and ids.has(&"defend_point"), "the templates: %s" % str(ids))


func test_a_dry_run_skips_every_step_to_success(id: StringName = use_parameters(_checked_ids())) -> void:
	var started: int = Time.get_ticks_msec()
	var m: MissionApi = dry_run(id, SEED)
	var took: int = Time.get_ticks_msec() - started
	assert_true(m.has_ended(), "%s ended: %s" % [id, m.journal])
	assert_true(bool(m.result.get("success", false)), "%s: %s" % [id, m.result])
	assert_push_error_count(0, "%s: no error" % id)
	assert_lt(took, DRY_RUN_MS, "%s: %d ms" % [id, took])
	gut.p("dry run %s: %d ms" % [id, took])


func test_a_skip_run_reaches_the_debrief_in_success(id: StringName = use_parameters(_checked_ids())) -> void:
	var started: int = Time.get_ticks_msec()
	await fly(id, SEED)
	await skip_to_end()
	var took: int = Time.get_ticks_msec() - started
	assert_ended(true)
	assert_eq(Game.flow.state, GameFlow.State.DEBRIEF, id)
	assert_true(bool(Game.flow.last_result.get("success", false)), "%s: the debrief shows a success" % id)
	assert_push_error_count(0, "%s: no error, no pool ran dry" % id)
	assert_lt(took, SKIP_RUN_MS, "%s: %d ms" % [id, took])
	gut.p("skip run %s: %d ms" % [id, took])
