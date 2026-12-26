// The native brain host (M4-T17, docs/architecture.md 17.13): the AI pilots' brains on the core's rows. The maths lives in
// `brain_maths.rs` and the behaviours in `brain_behaviours.rs` (both engine-free); this class binds the core, keeps one
// slot per pilot, picks nothing itself and hands answers over as packed numbers. The GDScript `AiPilot` is the facade and
// stays the reference. The batch itself is a job over a snapshot of the rows (`brain_step.rs`, M4-T24) that runs on the
// main thread or on the step's worker thread; this class launches it, joins it and keeps what GDScript asks for while
// the brains are away. gdext's `init` derive writes `base: base`, which clippy flags on the struct's `base` field.
#![allow(clippy::redundant_field_names)]
use std::collections::{HashMap, HashSet};
use std::thread::ThreadId;
use std::time::Instant;

use godot::prelude::*;

use crate::brain_behaviours::{Brain, KINDS};
use crate::brain_step::{Done, Job, Snapshot, Work};
use crate::keep_out;
use crate::rows::{Bolts, Rows};
use crate::sim_core::ScsSimCore;
use crate::threads::{StepThread, Threads};
use crate::wreckage::Wreckage;

// The host's parts, one module each: the slots, the step job, the hosted drivers, the debug readers and the test maths.
mod slots;
mod job;
mod hosted;
mod describe;
mod parity;

// `BodyKind` values of the rows that are obstacles (src/ai/body_kind.gd).
pub const KIND_MINE: u8 = 4;
pub const KIND_STATIC: u8 = 5;
// `ContactScan.SENSOR_RANGE_M`: the grid's cell size.
pub const SENSOR_RANGE_M: f64 = 5000.0;

/// `AiProfile` as the facade packs it: the nine weights in tie order, then stickiness, emergency_margin, min_dwell_s,
/// retreat_below, retreat_within_m, cruise_mps, aim_error_deg, fires, slashing, idle_hold, fight_odds.
pub const PROFILE_LEN: usize = KINDS + 11;
/// `RaiderTactics` as the facade packs it, in its field order.
pub const TACTICS_LEN: usize = 14;
/// A batch think's inputs per ship: the slot, the relation row's offset and length in the batch's relations, the
/// selection and the latest attacker (ints); dt, the hull, the latest hit and the latest bolt hit (floats).
pub const BATCH_INTS: usize = 5;
pub const BATCH_FLOATS: usize = 4;
/// A rows batch's inputs per ship (M4-T33): the slot, the relation row's offset and length, the latest attacker and
/// whether the ship is near the player (ints); dt, the latest hit and the latest bolt hit (floats). The hull and the
/// selection come from the ship's row.
pub const ROWS_INTS: usize = 5;
pub const ROWS_FLOATS: usize = 3;

// A change to a hosted driver that arrived while the brains were away (M4-T24): applied at the join, before the next
// launch, which is when today's hits reach the next think too.
enum Pending {
    Host {
        slot: usize,
        body_id: i64,
        ordinal: i64,
        steps: i64,
        since_think_s: f64,
        woken: bool,
        attacker_id: i64,
        hit_s: f64,
        bolt_hit_s: f64,
    },
    Hits {
        slot: i64,
        attacker_id: i64,
        hit_s: f64,
        bolt_hit_s: f64,
    },
    Live {
        slot: i64,
        live: bool,
    },
    Tiered {
        slot: i64,
        on: bool,
    },
}

// A scheduled job's result, parked from its join until `join_step` hands it over: the output, the events, the hosted
// items' slots and the snapshot with the commands it wrote. A single `think` in between leaves it alone, so no tick's
// output or event is lost (fix round 1, I2).
struct Handover {
    out: Vec<f64>,
    events: Vec<i64>,
    hosted_slots: Vec<i64>,
    snapshot: Snapshot,
    from_rows: bool,
    tier: (i64, u64),
}

// What the frame's readers see of a hosted driver while the brains are away: its state as the launch found it.
#[derive(Default, Clone)]
struct HostedView {
    slot: usize,
    thinks: i64,
    dt: f64,
    attack_target: i64,
    out: Vec<f64>,
    steps: i64,
    since_think_s: f64,
    woken: bool,
    near: bool,
}

/// The AI pilots' native brains over the core's rows (or rows loaded from arrays, for the tests).
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsBrains {
    base: Base<RefCounted>,
    core: Option<Gd<ScsSimCore>>,
    own: Rows,
    own_names: Vec<GString>,
    own_bolts: Bolts,
    own_loaded: bool,
    own_version: i64,
    // The brains and the batch's state (M4-T24): here between jobs, in the job while one runs (`work` is None then).
    work: Option<Box<Work>>,
    // The step's thread, the result of a job run on the main thread (delayed, or a single `think`), and the spare snapshot buffer.
    step: Option<StepThread<Job, Done>>,
    done: Option<Done>,
    spare: Option<Snapshot>,
    // Whether the job out was launched for the tick's handover (`launch_batch`, `launch_rows`) rather than by an inline
    // wrapper; the parked result of such a job; what `rows_events` and `hosted_item_slots` read (the last handover's).
    scheduled: bool,
    inline_launch: bool,
    handover: Option<Handover>,
    handed_events: Vec<i64>,
    handed_slots: Vec<i64>,
    // The last handed-over job's tier thinks and their time, ns (M4-T22 fix round 1).
    handed_tier: (i64, u64),
    // The threads a job's pass runs on (`perf_step_threads`, fix round 1, I4): 0 shares the core's pool, 1 is the step's
    // thread alone, more is a pool of the job's own, so the job never queues the main thread's passes behind its chunks.
    step_pool: Threads,
    step_pool_count: i64,
    launched_at: Option<Instant>,
    main_thread: Option<ThreadId>,
    // False from a launch until `join_step` hands the job's results over: the hosted readers see the launch's view until
    // then, whatever an early join brought back, so a reader never sees a think before the tick that applies it.
    handed_over: bool,
    // The jump vortices' no-go volumes (M8-T17), set per event by `VortexKeepOuts`, copied into each launch.
    keep_outs: Vec<keep_out::KeepOut>,
    // The pieces of broken-up big ships, set by `CapitalWrecks` when some come or go, read where they are at each launch.
    pub(crate) wreckage: Wreckage,
    // What the traffic control told its ships (M10-T115), set by `LaneOrders` each tick, copied into each launch.
    lanes: Vec<crate::lane_run::Order>,
    // The stations whose alert is raised (M10-T160, Q178): each one's body id and radius, m, set by `StationAlert` at
    // every poll, copied into each launch.
    station_alerts: Vec<(i64, f64)>,
    // What arrived for the hosted drivers while the brains were away, and what the frame's readers see meanwhile.
    pending: Vec<Pending>,
    mirror: Vec<HostedView>,
    asked: HashSet<usize>,
    describe_cache: HashMap<usize, VarDictionary>,
    path_cache: HashMap<usize, (PackedInt32Array, VarArray)>,
    // Readouts: panicked passes, the last job's run time and the time the main thread waited for it, the deadlines
    // missed (the tick's join had to wait), the joins forced early by a reader or writer (and how many of those waited),
    // and whether the last job ran off the main thread.
    pass_failures: i64,
    // An inline wrapper's job output (its own channel, apart from the handover).
    inline_out: Option<Vec<f64>>,
    step_us: i64,
    wait_us: i64,
    misses: i64,
    early_joins: i64,
    early_waits: i64,
    tick_join: bool,
    off_main: bool,
    warned: bool,
}

#[godot_api]
impl ScsBrains {
    /// The library's version, so a stale build is easy to spot.
    #[func]
    fn version() -> GString {
        GString::from(env!("CARGO_PKG_VERSION"))
    }

    /// Reads the core's rows from now on (their grid is rebuilt whenever the core's rows change).
    #[func]
    fn attach_core(&mut self, core: Gd<ScsSimCore>) -> bool {
        self.own = Rows::default();
        self.own_bolts = Bolts::default();
        self.own_loaded = false;
        let work = self.work();
        work.grid_version = -1;
        self.core = Some(core);
        true
    }

    /// Whether the host reads a core.
    #[func]
    fn on_core(&self) -> bool {
        self.core.is_some()
    }

    /// The nearest-k settings every think picks with (`ai_nearest_k`, `ai_nearest_static_k`).
    #[func]
    fn set_settings(&mut self, nearest_k: i64, static_k: i64) {
        let work = self.work();
        work.nearest_k = nearest_k;
        work.static_k = static_k;
    }

    /// Takes rows from arrays instead of the core (the differential tests): one entry per row, the bases as three
    /// columns a row. Returns false, after logging why, when the arrays do not line up; the host then holds no rows.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn load_rows(
        &mut self,
        ids: PackedInt64Array,
        positions: PackedVector3Array,
        velocities: PackedVector3Array,
        bases: PackedVector3Array,
        radii: PackedFloat64Array,
        kinds: PackedByteArray,
        factions: PackedInt32Array,
        is_ship: PackedByteArray,
        hulls: PackedFloat64Array,
        target_ids: PackedInt64Array,
        reaches: PackedFloat64Array,
        names: PackedStringArray,
    ) -> bool {
        self.core = None;
        self.own = Rows::default();
        self.own_loaded = false;
        let n = ids.len();
        let lined_up = positions.len() == n
            && velocities.len() == n
            && bases.len() == n * 3
            && radii.len() == n
            && kinds.len() == n
            && factions.len() == n
            && is_ship.len() == n
            && hulls.len() == n
            && target_ids.len() == n
            && reaches.len() == n
            && names.len() == n;
        if !lined_up {
            godot_error!("ScsBrains.load_rows: array lengths differ ({n} ids); no rows are kept");
            return false;
        }
        let own = &mut self.own;
        own.ids = ids.as_slice().to_vec();
        own.body_ids = own.ids.clone();
        own.positions = positions.as_slice().to_vec();
        own.velocities = velocities.as_slice().to_vec();
        let b = bases.as_slice();
        own.bases = (0..n)
            .map(|i| {
                let (cx, cy, cz) = (b[i * 3], b[i * 3 + 1], b[i * 3 + 2]);
                Basis {
                    rows: [
                        Vector3::new(cx.x, cy.x, cz.x),
                        Vector3::new(cx.y, cy.y, cz.y),
                        Vector3::new(cx.z, cy.z, cz.z),
                    ],
                }
            })
            .collect();
        own.angular = vec![Vector3::ZERO; n];
        own.radii = radii.as_slice().to_vec();
        own.kinds = kinds.as_slice().to_vec();
        own.faction_ix = factions
            .as_slice()
            .iter()
            .map(|&f| u32::try_from(f).unwrap_or(u32::MAX))
            .collect();
        own.flags = vec![0; n];
        own.hull_ids = vec![0; n];
        own.handles = (1..=n as i64).collect();
        own.rigid = is_ship.as_slice().iter().map(|&b| b == 1).collect();
        own.is_static = own
            .kinds
            .iter()
            .map(|&k| k == KIND_MINE || k == KIND_STATIC)
            .collect();
        own.is_mine = own.kinds.iter().map(|&k| k == KIND_MINE).collect();
        own.hull_fraction = hulls.as_slice().to_vec();
        own.target_ids = target_ids.as_slice().to_vec();
        own.reach = reaches.as_slice().to_vec();
        let mut table = crate::rows::NameTable::default();
        own.name_ids = names
            .as_slice()
            .iter()
            .map(|s| table.intern(&s.to_string().to_lowercase()))
            .collect();
        own.names = Some(std::sync::Arc::new(table));
        own.node_count = n;
        own.index_ids();
        self.own_names = names.as_slice().to_vec();
        self.own_version += 1; // the next job rebuilds its grid and field from these rows
        self.own_loaded = true;
        true
    }

    /// The bolts in flight for loaded rows (the differential tests).
    #[func]
    fn load_bolts(
        &mut self,
        positions: PackedVector3Array,
        velocities: PackedVector3Array,
        factions: PackedInt32Array,
        shooters: PackedInt64Array,
    ) -> bool {
        let n = positions.len();
        if velocities.len() != n || factions.len() != n || shooters.len() != n {
            godot_error!(
                "ScsBrains.load_bolts: array lengths differ ({n} bolts); no bolts are kept"
            );
            self.own_bolts = Bolts::default();
            return false;
        }
        let b = &mut self.own_bolts;
        b.clear();
        b.ids = (0..n as i64).collect();
        b.positions = positions.as_slice().to_vec();
        b.velocities = velocities.as_slice().to_vec();
        b.last_steps = vec![Vector3::ZERO; n];
        b.faction_ix = factions
            .as_slice()
            .iter()
            .map(|&f| u32::try_from(f).unwrap_or(u32::MAX))
            .collect();
        b.shooters = shooters.as_slice().to_vec();
        b.kinds = vec![7; n];
        b.radii = vec![0.0; n];
        self.own_version += 1;
        true
    }
}

impl ScsBrains {
    // The brains and the batch's state, joined first when a job holds them (a reader or writer that cannot wait).
    fn work(&mut self) -> &mut Work {
        if self.work.is_none() && self.step_pending() {
            self.early_joins += 1;
            self.join();
        }
        self.work.get_or_insert_with(|| {
            let mut work = Box::new(Work::default());
            work.grid.cell_m = SENSOR_RANGE_M;
            work.grid_version = -1;
            work
        })
    }

    // The version the next job's grid is keyed on: the core's rows version, or the loaded rows' own count.
    fn rows_version_now(&self) -> i64 {
        match &self.core {
            Some(core) => core.bind().rows_version_now(),
            None => self.own_version,
        }
    }

    fn brain_mut(&mut self, slot: i64) -> Option<&mut Brain> {
        let at = usize::try_from(slot).ok()?;
        self.work().slots.get_mut(at).and_then(Option::as_mut)
    }
}
