//! The step as a job: the batch launched over a snapshot of the rows, on the step's thread or at once, and joined on
//! the main thread, where its commands reach the core.

use std::time::Instant;

use godot::prelude::*;

use crate::brain_step::{self, EVENTS_HEAD, Job, Params};
use crate::threads::{Runner, StepThread};

use super::{BATCH_FLOATS, BATCH_INTS, Handover, ROWS_FLOATS, ROWS_INTS, ScsBrains};

// The step thread's name.
const STEP_THREAD: &str = "scs-sim-step";

#[godot_api(secondary)]
impl ScsBrains {
    /// One think for `slot`: `relations` is the ship's `Factions.Relation` to each faction of the table; then the sim
    /// time, the time since its last think, its hull 0..1, its selection (0 for none), its latest hit and bolt hit (sim
    /// time, -INF for none), its latest attacker, `settings.friendly_fire`, and the frame origin as three doubles. The
    /// perception is picked from the rows inside. Returns `OUT_LEN` numbers, or none when the ship has no row this tick.
    /// A batch of one, run at once.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn think(
        &mut self,
        slot: i64,
        relations: PackedByteArray,
        now_s: f64,
        dt: f64,
        hull_fraction: f64,
        selected_id: i64,
        last_hit_s: f64,
        last_bolt_hit_s: f64,
        last_attacker_id: i64,
        friendly_fire: bool,
        origin_x: f64,
        origin_y: f64,
        origin_z: f64,
    ) -> PackedFloat64Array {
        let ints = PackedInt64Array::from(
            &[
                slot,
                0,
                relations.len() as i64,
                selected_id,
                last_attacker_id,
            ][..],
        );
        let floats =
            PackedFloat64Array::from(&[dt, hull_fraction, last_hit_s, last_bolt_hit_s][..]);
        let version = self.rows_version_now();
        if !self.launch_inline(
            ints,
            floats,
            relations,
            now_s,
            friendly_fire,
            [origin_x, origin_y, origin_z],
            version,
            false,
        ) {
            return PackedFloat64Array::new();
        }
        let out = self.finish_inline();
        if out.first().copied().unwrap_or(0.0) != 0.0 {
            PackedFloat64Array::from(&out[1..])
        } else {
            PackedFloat64Array::new()
        }
    }

    /// Every thinking ship of a tick as one job, across the core's worker threads: per ship `BATCH_INTS`
    /// ints (slot, relation row offset and length in `relations`, selection, latest attacker) and `BATCH_FLOATS` floats (dt,
    /// hull, latest hit, latest bolt hit), the rest as `think` takes it. The job runs over a snapshot of the rows, on the
    /// step's thread when `threaded`, else at once on this thread; `join_step` gives `BATCH_OUT` numbers per ship in the
    /// order given: 1 and `think`'s output, or 0 and zeros when declined (no slot, a slot twice, no row). Each think reads
    /// the frozen rows and writes only its own brain and its output, so the result does not depend on the threads. When the
    /// rows moved since the drivers took their scan (`rows_version`), every ship is declined and holds its last command; a
    /// think that panics declines the whole batch too, its brains kept (`pass_failures`). False, after logging why, when
    /// the arrays do not make whole ships.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn launch_batch(
        &mut self,
        ints: PackedInt64Array,
        floats: PackedFloat64Array,
        relations: PackedByteArray,
        now_s: f64,
        friendly_fire: bool,
        origin_x: f64,
        origin_y: f64,
        origin_z: f64,
        rows_version: i64,
        threaded: bool,
    ) -> bool {
        let n = ints.len() / BATCH_INTS;
        if ints.len() != n * BATCH_INTS || floats.len() != n * BATCH_FLOATS {
            godot_error!(
                "ScsBrains.launch_batch: {} ints and {} floats do not make whole ships; nothing thought",
                ints.len(),
                floats.len()
            );
            return false;
        }
        let iv = ints.as_slice();
        let fv = floats.as_slice();
        let rel = relations.as_slice();
        let work = self.work();
        if work.items.len() < n {
            work.items.resize_with(n, brain_step::Item::default);
        }
        work.events.clear();
        for (k, item) in work.items[..n].iter_mut().enumerate() {
            let i = &iv[k * BATCH_INTS..(k + 1) * BATCH_INTS];
            let f = &fv[k * BATCH_FLOATS..(k + 1) * BATCH_FLOATS];
            let start = usize::try_from(i[1]).unwrap_or(0).min(rel.len());
            let len = usize::try_from(i[2]).unwrap_or(0).min(rel.len() - start);
            item.slot = usize::try_from(i[0]).unwrap_or(usize::MAX);
            item.brain = work.slots.get_mut(item.slot).and_then(Option::take);
            item.relations = (start, start + len);
            item.selected_id = i[3];
            item.last_attacker_id = i[4];
            item.dt = f[0];
            item.hull_fraction = f[1];
            item.last_hit_s = f[2];
            item.last_bolt_hit_s = f[3];
            item.ok = false;
            item.near = false;
        }
        let params = Params {
            n,
            rel: rel.to_vec(),
            now_s,
            friendly_fire,
            origin: [origin_x, origin_y, origin_z],
            rows_version,
            from_rows: false,
            keep_outs: self.keep_outs.clone(),
            wrecks: self.wreckage.rows(),
            lanes: self.lanes.clone(),
            station_alerts: self.station_alerts.clone(),
        };
        self.launch(params, threaded, true);
        true
    }

    /// The rows path of `launch_batch`: per ship `ROWS_INTS` ints and `ROWS_FLOATS` floats, the hull and the
    /// selection read from its row. The hosted drivers are stepped in the job too; at the join each think's command (its
    /// flight numbers and trigger) reaches the core's commands, and `rows_events` holds the counts and the ships whose
    /// drivers have something to do: a first command from the row, a changed trigger, or a wanted target the ship has not
    /// selected. A declined think writes nothing, so its ship flies the row's command on.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn launch_rows(
        &mut self,
        ints: PackedInt64Array,
        floats: PackedFloat64Array,
        relations: PackedByteArray,
        now_s: f64,
        friendly_fire: bool,
        origin_x: f64,
        origin_y: f64,
        origin_z: f64,
        rows_version: i64,
        threaded: bool,
    ) -> bool {
        let n = ints.len() / ROWS_INTS;
        if ints.len() != n * ROWS_INTS || floats.len() != n * ROWS_FLOATS {
            godot_error!(
                "ScsBrains.launch_rows: {} ints and {} floats do not make whole ships; nothing thought",
                ints.len(),
                floats.len()
            );
            return false;
        }
        let iv = ints.as_slice();
        let fv = floats.as_slice();
        let rel = relations.as_slice();
        let work = self.work();
        work.events.clear();
        work.events.resize(EVENTS_HEAD, 0);
        if work.items.len() < n {
            work.items.resize_with(n, brain_step::Item::default);
        }
        for (k, item) in work.items[..n].iter_mut().enumerate() {
            let i = &iv[k * ROWS_INTS..(k + 1) * ROWS_INTS];
            let f = &fv[k * ROWS_FLOATS..(k + 1) * ROWS_FLOATS];
            let start = usize::try_from(i[1]).unwrap_or(0).min(rel.len());
            let len = usize::try_from(i[2]).unwrap_or(0).min(rel.len() - start);
            item.slot = usize::try_from(i[0]).unwrap_or(usize::MAX);
            item.brain = work.slots.get_mut(item.slot).and_then(Option::take);
            item.relations = (start, start + len);
            item.selected_id = 0;
            item.last_attacker_id = i[3];
            item.near = i[4] != 0;
            item.dt = f[0];
            item.hull_fraction = 1.0;
            item.last_hit_s = f[1];
            item.last_bolt_hit_s = f[2];
            item.ok = false;
        }
        let params = Params {
            n,
            rel: rel.to_vec(),
            now_s,
            friendly_fire,
            origin: [origin_x, origin_y, origin_z],
            rows_version,
            from_rows: true,
            keep_outs: self.keep_outs.clone(),
            wrecks: self.wreckage.rows(),
            lanes: self.lanes.clone(),
            station_alerts: self.station_alerts.clone(),
        };
        self.launch(params, threaded, true);
        true
    }

    /// Joins the job out (waits for it when it has not finished: a deadline missed, counted), takes its state back,
    /// applies what arrived meanwhile, hands its commands to the core, and returns its output (`BATCH_OUT` a ship; empty
    /// when no job was out). `rows_events` and `hosted_item_slots` then describe it.
    #[func]
    fn join_step(&mut self) -> PackedFloat64Array {
        self.tick_join = true;
        self.join();
        self.tick_join = false;
        self.handed_over = true;
        let Some(mut handover) = self.handover.take() else {
            // Nothing to hand over (no job was out, or it was lost): no events either, so nothing indexes an empty output.
            self.handed_events.clear();
            self.handed_slots.clear();
            self.handed_tier = (0, 0);
            return PackedFloat64Array::new();
        };
        if handover.from_rows
            && let Some(core) = self.core.as_mut()
        {
            core.bind_mut()
                .take_commands(&mut handover.snapshot.commands, true);
        }
        if let Some(core) = self.core.as_mut() {
            let mut c = core.bind_mut();
            c.take_turret_picks(&handover.snapshot.turrets);
            c.take_capital_answers(&handover.snapshot.capitals);
        }
        self.spare = Some(handover.snapshot);
        self.handed_events = handover.events;
        self.handed_slots = handover.hosted_slots;
        self.handed_tier = handover.tier;
        PackedFloat64Array::from(handover.out.as_slice())
    }

    /// Where a job's pass runs (`perf_step_threads`): 0 the core's pool, 1 the step's thread alone, more a pool of the
    /// job's own with that many threads. Returns the count in use.
    #[func]
    fn set_step_threads(&mut self, count: i64) -> i64 {
        self.step_pool_count = count.max(0);
        if count <= 0 {
            self.step_pool.set_count(1);
            0
        } else {
            self.step_pool.set_count(count as usize) as i64
        }
    }

    #[func]
    fn step_threads_setting(&self) -> i64 {
        self.step_pool_count
    }

    /// Worker threads of the job's own pool running now (0 when the job runs on the step's thread or the core's pool).
    #[func]
    fn step_pool_workers(&self) -> i64 {
        self.step_pool.live_workers()
    }

    /// Whether a job is out (launched and not joined).
    #[func]
    pub(super) fn step_pending(&self) -> bool {
        self.done.is_some() || self.step.as_ref().is_some_and(StepThread::pending)
    }

    /// The last job's run time (its own thread's clock) and how long the last join waited for it, microseconds.
    #[func]
    fn step_us(&self) -> i64 {
        self.step_us
    }

    #[func]
    fn step_wait_us(&self) -> i64 {
        self.wait_us
    }

    /// Ticks whose join found the job still running (waited for, never skipped); joins a reader or writer forced before
    /// the tick's, and how many of those had to wait.
    #[func]
    fn deadline_misses(&self) -> i64 {
        self.misses
    }

    #[func]
    fn early_joins(&self) -> i64 {
        self.early_joins
    }

    #[func]
    fn early_waits(&self) -> i64 {
        self.early_waits
    }

    /// Whether the last joined job ran off the main thread.
    #[func]
    fn step_off_main(&self) -> bool {
        self.off_main
    }

    /// Step threads alive (1 once a threaded job has run, 0 before and after the host goes).
    #[func]
    fn step_threads(&self) -> i64 {
        self.step.as_ref().map_or(0, StepThread::live)
    }
}

impl ScsBrains {
    // The launch itself: the frame's readers' views taken, the rows copied into the spare snapshot, the brains and the
    // batch handed to the job, which runs on the step's thread when asked (else here, its result kept for the join).
    // An inline wrapper's launch (`think`): the batch filled as `launch_batch` or
    // `launch_rows` fill it and run at once, its result kept apart from any scheduled job's.
    #[allow(clippy::too_many_arguments)]
    fn launch_inline(
        &mut self,
        ints: PackedInt64Array,
        floats: PackedFloat64Array,
        relations: PackedByteArray,
        now_s: f64,
        friendly_fire: bool,
        origin: [f64; 3],
        rows_version: i64,
        rows: bool,
    ) -> bool {
        self.inline_launch = true;
        let ok = if rows {
            self.launch_rows(
                ints,
                floats,
                relations,
                now_s,
                friendly_fire,
                origin[0],
                origin[1],
                origin[2],
                rows_version,
                false,
            )
        } else {
            self.launch_batch(
                ints,
                floats,
                relations,
                now_s,
                friendly_fire,
                origin[0],
                origin[1],
                origin[2],
                rows_version,
                false,
            )
        };
        self.inline_launch = false;
        ok
    }

    // An inline wrapper's join: its output; the readers' view stays the handover's while a scheduled result is parked.
    fn finish_inline(&mut self) -> Vec<f64> {
        self.join();
        self.handed_over = self.handover.is_none();
        self.inline_out.take().unwrap_or_default()
    }

    fn launch(&mut self, params: Params, threaded: bool, scheduled: bool) {
        if self.step_pending() {
            self.early_joins += 1;
            self.join();
        }
        let scheduled = scheduled && !self.inline_launch;
        self.scheduled = scheduled;
        // The releases since the last scheduled launch belong to that job's handover; an inline job while one is parked
        // leaves them alone.
        let own_releases = scheduled || self.handover.is_none();
        self.main_thread
            .get_or_insert_with(|| std::thread::current().id());
        self.refresh_views();
        let work = self.work.take().expect("joined above");
        let mut snapshot = self.spare.take().unwrap_or_default();
        let own_pool = self.step_pool_count > 0;
        let runner = match self.core.clone() {
            Some(mut core) => {
                let mut c = core.bind_mut();
                c.snapshot_into(&mut snapshot, own_releases);
                if own_pool {
                    self.step_pool.runner()
                } else {
                    c.worker_threads().runner()
                }
            }
            None => {
                snapshot.rows.clone_from(&self.own);
                snapshot.bolts.clone_from(&self.own_bolts);
                snapshot.body_rows.clear();
                snapshot.body_rows.extend(
                    self.own
                        .body_ids
                        .iter()
                        .enumerate()
                        .map(|(r, &b)| (b, r as u32)),
                );
                snapshot.touched.clear();
                snapshot.commands.clear();
                snapshot.turrets.clear();
                snapshot.capitals.clear();
                snapshot.rows_version = self.own_version;
                if own_pool {
                    self.step_pool.runner()
                } else {
                    Runner::default()
                }
            }
        };
        let job = Job {
            work,
            snapshot,
            params,
            runner,
        };
        self.launched_at = Some(Instant::now());
        self.handed_over = false;
        if threaded {
            let step = self
                .step
                .get_or_insert_with(|| StepThread::start(STEP_THREAD, brain_step::run));
            if let Err(job) = step.launch(job) {
                self.done = Some(brain_step::run(job));
            }
        } else {
            self.done = Some(brain_step::run(job));
        }
    }

    // The join: the job's result taken (waited for when it still runs), the state back, what arrived meanwhile applied,
    // the commands into the core, the snapshot kept as the next spare. The output, or nothing when no job was out.
    pub(super) fn join(&mut self) {
        let waited = Instant::now();
        let done = match self.done.take() {
            Some(done) => Some(done),
            None => match self.step.as_mut() {
                Some(step) if step.pending() => {
                    let ready = step.try_take();
                    if ready.is_some() {
                        ready
                    } else {
                        if self.tick_join {
                            self.misses += 1;
                        } else {
                            self.early_waits += 1;
                        }
                        step.take()
                    }
                }
                _ => None,
            },
        };
        let Some(mut done) = done else {
            if self.step.as_ref().is_some_and(|s| !s.alive()) && self.work.is_none() {
                godot_error!(
                    "ScsBrains: the step thread died under a job; every brain and hosted driver is lost (the pilots rebuild their slots)"
                );
            }
            return;
        };
        self.wait_us = waited.elapsed().as_micros() as i64;
        self.step_us = done.run_us;
        self.off_main = self.main_thread.is_some_and(|main| done.thread != main);
        if done.work.failed {
            done.work.failed = false;
            if !self.warned {
                self.warned = true;
                godot_warn!(
                    "ScsBrains: a think panicked; the tick's thinks are held, their brains kept"
                );
            }
            self.pass_failures += 1;
        }
        for change in std::mem::take(&mut self.pending) {
            Self::apply(&mut done.work, &change);
        }
        let events = std::mem::take(&mut done.work.events);
        let hosted_slots = std::mem::take(&mut done.work.hosted_slots);
        let tier = (done.work.tier_thinks, done.work.tier_think_ns);
        self.work = Some(done.work);
        if self.scheduled {
            // Parked until the tick's `join_step`: the commands, the output and the events land together then.
            self.handover = Some(Handover {
                out: done.out,
                events,
                hosted_slots,
                snapshot: done.snapshot,
                from_rows: done.from_rows,
                tier,
            });
            return;
        }
        if done.from_rows
            && let Some(core) = self.core.as_mut()
        {
            let filter = self.handover.is_none();
            core.bind_mut()
                .take_commands(&mut done.snapshot.commands, filter);
        }
        if let Some(core) = self.core.as_mut() {
            let mut c = core.bind_mut();
            c.take_turret_picks(&done.snapshot.turrets);
            c.take_capital_answers(&done.snapshot.capitals);
        }
        self.spare = Some(done.snapshot);
        self.handed_events = events;
        self.handed_slots = hosted_slots;
        self.handed_tier = tier;
        self.inline_out = Some(done.out);
    }
}
