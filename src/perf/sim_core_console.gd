class_name SimCoreConsole
extends RefCounted
## The native core's console (architecture §6.4): provider `core`, registered by the `SimCore` that owns it.


static func register(sim: SimCore) -> void:
	DebugConsole.registry.register_provider(&"core", ConsoleVars.new({
		&"path": {"get": sim.path, "doc": "native: the core feeds the scan, the hit sweep, the flight step and the ram broad phase (every world since M4-T42); none without the library"},
		&"rows": {"get": sim.rows, "doc": "Rows in the core: bodies, static rows and rows added after the tick's first sync"},
		&"bodies": {"get": func() -> int: return int(sim.core.node_count()) if sim.core != null else 0, "doc": "Body rows (active markers and hulls)"},
		&"statics": {"get": func() -> int: return int(sim.core.static_count()) if sim.core != null else 0, "doc": "Static rows (rocks, mines)"},
		&"bolts": {"get": func() -> int: return int(sim.core.bolt_count()) if sim.core != null else 0, "doc": "Bolt rows as of the last bolt sync"},
		&"syncs": {"get": func() -> int: return int(sim.core.syncs()) if sim.core != null else 0, "doc": "First syncs so far"},
		&"sync_us": {"get": func() -> int: return sim.sync_us, "unit": "us", "doc": "The last tick's first sync (bodies, statics, bolts); wall clock"},
		&"bolts_us": {"get": func() -> int: return sim.bolts_us, "unit": "us", "doc": "The last tick's bolt sync (the hit resolver's); wall clock"},
		&"core_sync_us": {"get": func() -> int: return sim.core_sync_us, "unit": "us", "doc": "The native sync_in call's share of sync_us (the bodies, statics and tier rows into the rows); wall clock"},
		&"snapshot_us": {"get": func() -> int: return sim.snapshot_us, "unit": "us", "doc": "The last snapshot call (the scan's rows handed to GDScript); wall clock"},
		&"select_us": {"get": func() -> int: return sim.select_us, "unit": "us", "doc": "The last select call (the broadcast scan's rows); wall clock"},
		&"sync_calls": {"get": func() -> int: return sim.engine_calls()[0], "doc": "Engine calls the last closed tick's syncs made (they grow with the rows)"},
		&"fallback_calls": {"get": func() -> int: return sim.engine_calls()[1], "doc": "The flight step's reads of the physics server in the last closed tick, for ships the core had no row for (0 outside launch ticks). The kernels themselves hold no engine type: native/src/kernels.rs"},
		&"attribute_reads": {"get": func() -> int: return int(sim.core.attribute_reads()) if sim.core != null else 0, "doc": "Bodies whose faction, name, kind and radius were read (once per activation, not per tick)"},
		&"touched": {"get": func() -> int: return int(sim.core.touched_count()) if sim.core != null else 0, "doc": "Bodies touched since the last sync point and not read again yet"},
		&"threads": {"get": func() -> int: return int(sim.core.threads()) if sim.core != null else 0, "doc": "Worker threads the per-ship passes (the brains, the flight step) run on (perf_threads; M4-T18)"},
		&"parallel_passes": {"get": func() -> int: return int(sim.core.parallel_passes()) if sim.core != null else 0, "doc": "Passes that ran across the threads so far (a pass below its parallel_min stays on the main thread)"},
		&"parallel_min": {"get": func() -> int: return int(sim.core.parallel_min()) if sim.core != null else 0,
				"set": func(value: Variant) -> void: if sim.core != null: sim.core.set_parallel_min(int(value)),
				"type": TYPE_INT, "doc": "The fewest thinks the brains' pass runs in parallel with (settable for the benches that chose it)"},
		&"flight_parallel_min": {"get": func() -> int: return int(sim.core.flight_parallel_min()) if sim.core != null else 0,
				"set": func(value: Variant) -> void: if sim.core != null: sim.core.set_flight_parallel_min(int(value)),
				"type": TYPE_INT, "doc": "The fewest ships the flight step's pass runs in parallel with"},
		&"batch_us": {"get": func() -> int: return sim.brain_batch().call_us if sim.brain_batch() != null else 0, "unit": "us", "doc": "The last tick's one native call for every native think (BrainBatch); wall clock"},
		&"live_workers": {"get": func() -> int: return int(sim.core.live_workers()) if sim.core != null else 0, "doc": "Worker threads running now (0 with one thread: a pool is joined before the next starts)"},
		&"batch_ships": {"get": func() -> int: return sim.brain_batch().ships if sim.brain_batch() != null else 0, "doc": "Ships the last tick's brain batch carried"},
		&"step_mode": {"get": func() -> String: return String(Settings.get_value(&"sim_step")), "doc": "Where the AI step runs (sim_step, M4-T24): threaded (the worker thread, one tick behind) or delayed (the main thread, one tick behind)"},
		&"step_launched": {"get": func() -> bool: return sim.brain_batch() != null and sim.brain_batch().step_launched(), "doc": "A tick's job is out (launched, not yet joined; M4-T24)"},
		&"step_us": {"get": func() -> int: return int(sim.brain_host().step_us()) if sim.brain_host() != null else 0, "unit": "us", "doc": "The last job's own run time (the brains' batch on its thread; M4-T24); wall clock"},
		&"step_wait_us": {"get": func() -> int: return int(sim.brain_host().step_wait_us()) if sim.brain_host() != null else 0, "unit": "us", "doc": "How long the last join waited for the job (0 when it had finished; M4-T24); wall clock"},
		&"join_us": {"get": func() -> int: return sim.brain_batch().join_us if sim.brain_batch() != null else 0, "unit": "us", "doc": "The last tick's join and handover (the wait, the commands into the rows, the drivers' events; M4-T24); wall clock"},
		&"step_misses": {"get": func() -> int: return int(sim.brain_host().deadline_misses()) if sim.brain_host() != null else 0, "doc": "Ticks whose join found the job still running and waited for it (a missed deadline, never skipped; M4-T24)"},
		&"step_early_joins": {"get": func() -> int: return int(sim.brain_host().early_joins()) if sim.brain_host() != null else 0, "doc": "Joins forced before the tick's by a reader or writer of the brains that could not wait (a new pilot's slot, a ship leaving; M4-T24)"},
		&"step_early_waits": {"get": func() -> int: return int(sim.brain_host().early_waits()) if sim.brain_host() != null else 0, "doc": "Early joins that found the job still running and waited for it (M4-T24)"},
		&"step_off_main": {"get": func() -> bool: return sim.brain_host() != null and bool(sim.brain_host().step_off_main()), "doc": "The last joined job ran off the main thread (M4-T24)"},
		&"step_threads": {"get": func() -> int: return int(sim.brain_host().step_threads()) if sim.brain_host() != null else 0, "doc": "Step worker threads alive (1 once a threaded job ran; M4-T24)"},
		&"step_pool": {"get": func() -> int: return int(sim.brain_host().step_threads_setting()) if sim.brain_host() != null else 0, "doc": "Where the job's pass runs (perf_step_threads): 1 the step's thread alone, n its own pool of n, 0 the core's pool (M4-T24)"},
		&"step_pool_workers": {"get": func() -> int: return int(sim.brain_host().step_pool_workers()) if sim.brain_host() != null else 0, "doc": "Worker threads of the job's own pool running now (M4-T24)"},
		&"step_stale": {"get": func() -> int: return sim.brain_batch().stale_total if sim.brain_batch() != null else 0, "doc": "Results dropped at the handover because the ship was parked or re-piloted while its job ran (M4-T24)"},
		&"owned_bolts": {"get": sim.owned_bolts, "doc": "Bolt rows the core owns now (M4-T35)"},
		&"cannons": {"get": sim.cannon_count, "doc": "Cannons firing through the kernel (M4-T35)"},
		&"cannon_us": {"get": func() -> int: return sim.cannon_us, "unit": "us", "doc": "The last tick's cannon step (every gate, the shots handed back); wall clock"},
		&"bolt_step_us": {"get": func() -> int: return sim.bolt_step_us, "unit": "us", "doc": "The last tick's bolt step (expiry and the move of every owned bolt); wall clock"},
		&"shots": {"get": func() -> int: return sim.shots_last_tick, "doc": "Shots the kernel fired in the last tick"},
		&"expired": {"get": func() -> int: return sim.expired_last_tick, "doc": "Owned bolts that expired in the last tick"},
		&"bolt_draws": {"get": func() -> int: return sim.drawn_bolts(), "doc": "Bolt instances the multimesh drew in the last frame (M4-T35)"},
		&"watched_selections": {"get": func() -> int: return sim.watched_selections(), "doc": "AI targeting controllers whose selection check runs on the core (M4-T35)"},
		&"selection_clears": {"get": func() -> int: return sim.selection_clears_last_tick, "doc": "Selections the core's check cleared in the last tick"},
		&"turrets": {"get": sim.turret_count, "doc": "Defensive turrets mounted on the core (M5-T21)"},
		&"turret_shots": {"get": func() -> int: return sim.turrets.shots_last_tick if sim.turrets != null else 0, "doc": "Shots the turrets fired in the last tick (M5-T21)"},
		&"turret_shots_total": {"get": func() -> int: return int(sim.core.turret_readouts()[0]) if sim.core != null else 0, "doc": "Shots the turrets fired so far (M5-T21)"},
		&"turret_us": {"get": func() -> int: return sim.turrets.step_us if sim.turrets != null else 0, "unit": "us", "doc": "The last tick's turret step (aim, gate, shots, handed back); wall clock"},
		&"turret_picks_stale": {"get": func() -> int: return int(sim.core.turret_readouts()[2]) if sim.core != null else 0, "doc": "Turret picks dropped at the AI job's join because the mount was rebound meanwhile (M5-T21)"},
		&"attackers": {"get": func() -> int: return int(sim.core.attacker_count()) if sim.core != null else 0, "doc": "Attacker and victim pairs the turrets remember (each for 30 s after a hit; M5-T21)"},
		&"gravity_rows": {"get": func() -> PackedInt64Array: return _gravity_rows(sim), "doc": "Movers the frame's pull reached in the last tick (M6-T07): ships, tier rows, bolts; zeros where nothing pulls"},
		&"gravity_us": {"get": func() -> int: return _gravity_us(sim), "unit": "us", "doc": "The last tick's pull on the tier's rows and the bolts, worked out in one batch each (the ships' share is inside the flight step); wall clock"},
	}), sim)


# Movers the frame's pull reached in the last tick: `[ships, tier rows, bolts]`.
static func _gravity_rows(sim: SimCore) -> PackedInt64Array:
	if sim.core == null:
		return PackedInt64Array([0, 0, 0])
	return (sim.core.gravity_readouts() as PackedInt64Array).slice(0, 3)


# The last tick's cost of the tier's and the bolts' pull, microseconds (a readout, wall clock).
static func _gravity_us(sim: SimCore) -> int:
	if sim.core == null:
		return 0
	var r: PackedInt64Array = sim.core.gravity_readouts()
	return int(r[3] + r[4])
