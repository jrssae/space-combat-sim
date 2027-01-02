// The native simulation core (M4-T15, docs/architecture.md 17.13): one store of rows for every simulated entity, filled
// from the engine at the tick's sync points and read by every native kernel.
// gdext's `init` derive writes `base: base`, which clippy flags on the struct's `base` field.
#![allow(clippy::redundant_field_names)]
use std::collections::HashMap;
use std::sync::Arc;

use godot::classes::{Node, Node3D, Object, RigidBody3D};
use godot::prelude::*;

use crate::row_commands::{IdMap, IdSet};
use crate::rows::NameTable;
use crate::threads::{self, Pass, Threads};

pub use crate::rows::{
    Bolts, FLAG_HULL, FLAG_HULL_ACTIVE, FLAG_LATE, FLAG_RIGID, FLAG_SHELTERED, FLAG_TIER, Rows,
};

// The core's parts, one module each: the members, the sync points, the engine reads, the names, the readers' views, the
// hit columns and the events.
mod members;
mod sync_points;
mod reads;
mod names;
mod views;
mod hits;
mod events;
mod fights;
mod stealth;

// `BodyKind` (src/ai/body_kind.gd) in value order, then the projectile kinds the core adds (`SimCore.KIND_*`).
const KIND_NAMES: [&str; 10] = [
    "ship", "capital", "turret", "missile", "mine", "static", "prop", "bolt", "beam", "intercept",
];
pub const KIND_SHIP: u8 = 0;
pub const KIND_MINE: u8 = 4;
pub const KIND_STATIC: u8 = 5;
pub const KIND_BOLT: u8 = 7;
pub const KIND_BEAM: u8 = 8;
/// An interceptor battery's pulse (M7-T41, `grid_kernels::KIND_INTERCEPT`): it never lands on a hull.
pub const KIND_INTERCEPT: u8 = crate::grid_kernels::KIND_INTERCEPT;

// The script properties the core reads, as StringNames made once: a name built per read costs as much as the read.
struct Names {
    velocity: StringName,
    faction: StringName,
    kind: StringName,
    bounding_radius: StringName,
    display_name: StringName,
    hull: StringName,
    destroyed: StringName,
    hp: StringName,
    max_hp: StringName,
    targeting: StringName,
    system: StringName,
    selected_id: StringName,
    broadcast_range_m: StringName,
    anchored_group: StringName,
}

impl Names {
    fn new() -> Self {
        Self {
            velocity: StringName::from("velocity"),
            faction: StringName::from("faction"),
            kind: StringName::from("kind"),
            bounding_radius: StringName::from("bounding_radius"),
            display_name: StringName::from("display_name"),
            hull: StringName::from("hull"),
            destroyed: StringName::from("destroyed"),
            hp: StringName::from("hp"),
            max_hp: StringName::from("max_hp"),
            targeting: StringName::from("targeting"),
            system: StringName::from("system"),
            selected_id: StringName::from("_selected_id"),
            broadcast_range_m: StringName::from("broadcast_range_m"),
            anchored_group: StringName::from("world_anchored"),
        }
    }
}

// What a body's components say about it, read when it turns active (or is touched), not every tick.
#[derive(Clone)]
struct Attrs {
    faction_ix: u32,
    // The display name and its lowered form, as ids of the core's two name tables (M5-T35; 0 for no name).
    name_id: u32,
    key_id: u32,
    kind: u8,
    radius: f64,
    destroyed: bool,
    reach: f64,
    // The hull's health object and the ship's targeting system, read every tick for the brains' contacts (M4-T17); none
    // for a body without them.
    health: Option<Gd<Object>>,
    targeting: Option<Gd<Object>>,
    // The hull 0..1 and the selection as the events last gave them (M4-T35: `note_hull`, `note_selection`), read live when
    // the attributes are.
    hull_fraction: f64,
    target_id: i64,
    // The role (M5-T16): civilian when `set_civilian` named the body, read with the other attributes.
    role: u8,
    // Inside a station (M7-T62, `set_sheltered`): its row flies, but takes `FLAG_SHELTERED` in place of an active hull.
    sheltered: bool,
    // Disabled (M10-T14, `set_disabled`): its row takes `FLAG_DISABLED`.
    disabled: bool,
    // The faction index plus one its transponder broadcasts while the ship is disguised (M10-T02, `set_disguise`), else 0.
    disguise: u32,
    // Tied to the World's anchor (`WorldFrame.ANCHORED_GROUP`: a buoy, the station, a gate; a navigation point on one) with no rigid
    // body: its marker's velocity is against the anchor, and its row takes the anchor's own on top.
    anchored: bool,
}

// One `Targetable` (or, for a body without one, one `Damageable`) of the tree, with the body it marks.
struct Member {
    key: i64,
    body: Gd<Node3D>,
    body_id: i64,
    marker: Option<Gd<Node3D>>,
    hull: Option<Gd<Node>>,
    rigid: Option<Gd<RigidBody3D>>,
    attrs: Option<Attrs>,
    // The sync this member was last a row of, and how often it has turned active (its handle's generation).
    active_at: u64,
    generation: u32,
    // The place of the body's first hull in the `damageable` group: the order the resolvers walk hulls in (-1 with none).
    hull_rank: i64,
    // The member's place in `slot_of`, which outlives `set_members`.
    slot: u32,
    // The body's RID (invalid for a body with no rigid body) and whether it was active at the last check (M4-T35: with the
    // event columns on, checked again only when touched).
    rid: Rid,
    active: bool,
    active_known: bool,
}

// What one read of a body gives: its pose, motion and flags.
struct Read {
    position: Vector3,
    basis: Basis,
    velocity: Vector3,
    angular: Vector3,
    flags: u32,
    hull_fraction: f64,
    target_id: i64,
}

/// One store of rows for every simulated entity, filled once per tick from the engine (`sync_in`, then `sync_bolts` for
/// the bolts after they moved) and read by every native kernel, so no kernel loads a copy of its own or calls the
/// engine. The bodies are the registry's (M4-T09): known once (`set_members`), read through the nodes' own getters so
/// every value is the one GDScript reads, their faction, name, kind and radius read when they turn active or are touched.
/// A row has a handle that changes each time its body turns active, so a ship back from the pool is a new row to anyone
/// holding the old handle. `shift` moves the node and bolt rows by a rebase; the static rows come again from
/// `StaticRows` at the next sync. Engine calls are counted: the sync's grow with the rows, the kernels make none.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsSimCore {
    base: Base<RefCounted>,
    names: Option<Names>,
    markers: Vec<Member>,
    hulls: Vec<Member>,
    marker_at: IdMap<usize>,
    // A member's slot by its key, kept across `set_members` with its generation; a member that left the groups gives its
    // slot back (M4-T21), and the slot's generation count goes on when another member takes it, so no old handle names
    // the new row.
    slot_of: IdMap<(u32, u32)>,
    slot_generation: Vec<u32>,
    free_slots: Vec<u32>,
    touched: IdSet,
    // Bodies a resync found parked since the tick's first sync: their rows stay until the next sync, but nothing aims at them.
    parked_since_sync: IdSet,
    seen: IdSet,
    syncs: u64,
    attribute_reads: i64,
    static_ids: Vec<i64>,
    static_positions: Vec<Vector3>,
    static_radii: Vec<f64>,
    static_factions: Vec<u32>,
    static_kinds: Vec<u8>,
    // The rocks and mines as ready rows (M5-T35), built when they are set and copied in whole at each sync, with their
    // `(id, place)` pairs sorted for the rows' id lookup.
    static_block: Rows,
    static_sorted: Vec<(i64, u32)>,
    // Whether the rows hold that block as it is now (not between `set_statics` and the next first sync).
    statics_current: bool,
    /// Every faction the core has seen, in first-sight order; rows carry an index into it.
    pub factions: Vec<StringName>,
    /// How they regard each other; who works over several ticks keeps the table it began with.
    pub(crate) relations: std::sync::Arc<crate::relations::Relations>,
    /// The scan's rows and the bolts, as of the last sync point.
    pub rows: Rows,
    pub bolts: Bolts,
    /// Each row's display name as an id of `display_names` (0 for none), beside the rows (the names are engine strings
    /// the worker threads must not share, M4-T18).
    pub row_name_ids: Vec<u32>,
    // The display names by id (id 1 first), each with its lowered form's id in `name_table`, and the ids by name.
    display_names: Vec<GString>,
    display_keys: Vec<u32>,
    display_ids: HashMap<String, u32>,
    // The lowered names the rows' `name_ids` stand for; `names_shared` is the copy the rows and the jobs' snapshots hold,
    // made again when a name was added.
    name_table: NameTable,
    names_shared: Arc<NameTable>,
    names_stale: bool,
    // Each row's hull rank (its member's), beside the rows: what orders `hull_rows`.
    row_ranks: Vec<i64>,
    // Every member by its body, sorted by body: `(body id, place)`, a place past the markers being a hull's (M5-T35, L9).
    members_by_body: Vec<(i64, u32)>,
    // Lists the lookups are built in, kept between syncs.
    id_scratch: Vec<(i64, u32)>,
    hull_scratch: Vec<(i64, u32)>,
    // The scan's faction and name columns as last handed out, and the row columns they were made from.
    scan_cache: ScanCache,
    /// The rows with an active hull, in the `damageable` group's order: what the sweep and the ram phase walk.
    pub hull_rows: Vec<u32>,
    // The rows the hit sweep tests (M4-T22): the hull rows, then every low-attention tier row (a sphere with no body), so a
    // near ship's bolt hits a tier ship. The ram phase and the weapon kernels keep to the hull rows.
    pub sweep_rows: Vec<u32>,
    row_of_id: IdMap<u32>,
    row_of_handle: IdMap<u32>,
    pub(crate) sync_reads: i64,
    fallback_reads: i64,
    last_calls: [i64; 2],
    pub(crate) tick: i64,
    open: bool,
    // Grows whenever the rows change under a scan taken from them: each sync, resync and shift (M4-T16).
    rows_version: i64,
    // Reads of the brains' columns that found no value where a body had the object (a renamed property): counted and
    // warned about once (M4-T17).
    column_read_failures: i64,
    // The worker threads the kernels' per-ship passes run on (M4-T18).
    threads: Threads,
    // The native pilots' last commands by body, written by the brains' batch and flown by the flight step (M4-T33).
    pub row_commands: crate::row_commands::CommandMap,
    // The core owns its bolts (M4-T35): the owned rows stay across the sync points and the kernels step them; the ids it
    // hands out count down from -1, so no instance id is ever one.
    pub(crate) next_bolt_id: i64,
    // The core's state from events (M4-T35b): activity, hull and selection kept in the attributes and written to the rows
    // at the sync points.
    activity_dirty: bool,
    /// Each row's body RID (invalid for a body with none), beside the rows (M4-T35: the ram stage's contact read).
    pub row_rids: Vec<Rid>,
    /// The ships' accelerations from their own forces this tick, by body, as the flight step wrote them (M4-T35: the ram
    /// tracker's accel column; `force / mass` in 32 bits, as `Ship.applied_force() / ship.mass`).
    pub accels: IdMap<Vector3>,
    // The AI targeting controllers whose selection check runs here (M4-T35): body id and sensor range; and every body's
    // selection as the events last gave it (or as its attributes read it).
    selection_watch: Vec<(i64, f64)>,
    latest_target: IdMap<i64>,
    // Bodies whose row command GDScript released since the step's last launch (M4-T24): dropped from the job's commands
    // at the join.
    pub(crate) released: Vec<i64>,
    // The low-attention tier (M4-T21): its rows, the fighter types they fly as, the pull each row feels this tick, the beat's period in
    // ticks, each row's display name beside the engine-free table, the next handle and ordinal, the beat's scratch and the
    // step's readouts.
    pub(crate) tier: crate::tier::TierRows,
    pub(crate) tier_types: Vec<crate::tier::Type>,
    pub(crate) tier_pull: Vec<Vector3>,
    pub(crate) tier_period: i64,
    // How the rows are drawn (`tier_draw_rows.rs`): the camera (World-local), the looks by class, the last frame's instances
    // and the multimeshes they go to.
    pub(crate) tier_eye: Vector3,
    pub(crate) tier_looks: Vec<crate::tier_draw::Look>,
    pub(crate) tier_batches: crate::tier_draw::Batches,
    pub(crate) tier_meshes: Vec<Option<crate::tier_draw_rows::BatchMesh>>,
    pub(crate) tier_name_ids: Vec<u32>,
    pub(crate) next_tier_handle: i64,
    pub(crate) next_tier_ordinal: i64,
    pub(crate) tier_scratch: Vec<(Vector3, Vector3)>,
    pub(crate) tier_step_us: i64,
    pub(crate) tier_beats: i64,
    pub(crate) tier_promotions: i64,
    // The tier's fire (M4-T22): the seed every roll draws from, the fighters' hits rolled since GDScript took them, and the
    // shots and hits rolled so far.
    pub(crate) tier_seed: u64,
    // The sim clock's tick count at this tick's sync (M10-T11 fix), when GDScript gives it: the beats and seeded rolls use it.
    pub(crate) sim_tick: Option<i64>,
    pub(crate) tier_hits: crate::tier_fire::Hits,
    pub(crate) tier_shots_total: i64,
    pub(crate) tier_hits_total: i64,
    // The rammer and target pairs in contact at the last check, so a ram lands once, when they first touch (fix round 1).
    pub(crate) tier_ram_pairs: std::collections::HashSet<(i64, i64)>,
    pub(crate) tier_ram_scratch: std::collections::HashSet<(i64, i64)>,
    // The defensive turrets (M5-T21): mounts on the ships' rows and the attacker memory.
    pub(crate) turrets: crate::turret_rows::TurretState,
    // The capital ships' helms and brains (M10-T16): stepped here, thought in the AI job.
    pub(crate) capitals: crate::capital_brain_rows::CapitalTable,
    // Promotions moved clear of a rock or mine they overlapped (M4-T23).
    pub(crate) tier_cleared: i64,
    // The last first sync's wall-clock parts, microseconds (readouts only, M5-T35): the tier's step, the bodies, the
    // statics, the tier's rows, the lookups.
    sync_parts: [i64; 5],
    // The World's free-falling frame (M6-T04, D64): its star system, its anchor and the tick's gravity sample.
    pub(crate) frame: crate::frame::Frame,
    // Gravity on the tier's rows and the bolts (M6-T07): the bolts' pull this tick, the kernel-axes scratch both use, and the
    // last tick's readouts (rows that took a pull, and the wall-clock cost of working it out).
    pub(crate) bolt_pull: Vec<Vector3>,
    pub(crate) pull_scratch: Vec<crate::ephemeris::V3>,
    pub(crate) ships_pulled: i64,
    pub(crate) tier_pulled: i64,
    pub(crate) bolts_pulled: i64,
    pub(crate) tier_pull_us: i64,
    pub(crate) bolt_pull_us: i64,
    // The big hulls' surfaces by body id (M7-T06, `surface_rows.rs`), shared with the rows and the AI job's copy.
    pub(crate) surfaces: Arc<crate::rows::Surfaces>,
    pub(crate) shapes: crate::surface_rows::Shapes,
    // The capitals' turning pieces (`rotor_rows.rs`): their turns, near and in the tier.
    pub(crate) rotors: crate::rotors::Rotors,
    // The navigation markers' bodies by id (M7-T27, `set_navigation`): their rows take `ROLE_NAV`.
    pub(crate) nav_bodies: std::collections::HashSet<i64>,
    // The ships sheltered inside a station by id (M7-T62, `set_sheltered`): their rows take `FLAG_SHELTERED`.
    pub(crate) sheltered: std::collections::HashSet<i64>,
    // The disabled ships by id (M10-T14, `set_disabled`): their rows take `FLAG_DISABLED`.
    pub(crate) disabled: std::collections::HashSet<i64>,
    // The small civilian craft's live parts, shared with the AI job, and who the far tier's guns last shot at (`prey_rows.rs`).
    pub(crate) crafts: Arc<crate::prey::Crafts>,
    pub(crate) shots_at: crate::prey::ShotsAt,
    // The jumpgates' bodies and their arms (`gate_rows.rs`).
    pub(crate) gates: crate::gate_rows::Gates,
    // The ships broadcasting another faction's transponder, by body id (M10-T02, `set_disguise`): the faction index to show.
    pub(crate) disguised: std::collections::HashMap<i64, u32>,
    // The stealthy ships by body id with their levels (`set_stealth`), how near a warship and a fighter lock each level, and the
    // locks the sides share (`sim_core/stealth.rs`).
    stealthy: IdMap<u8>,
    lock_ranges_m: [[f64; 2]; 2],
    lock_uses: [f64; 2],
    sights: Vec<(i64, f64)>,
    shared_locks: crate::stealth::Locks,
}

#[godot_api]
impl ScsSimCore {
    /// The library's version, so a stale build is easy to spot.
    #[func]
    fn version() -> GString {
        GString::from(env!("CARGO_PKG_VERSION"))
    }

    /// A count that grows whenever the rows change (a sync, a resync of touched bodies, a rebase's shift), so a scan taken
    /// from them knows when its indices no longer name the same values (the pilot kernels, M4-T16).
    #[func]
    fn rows_version(&self) -> i64 {
        self.rows_version
    }

    /// Reads of the brains' columns (a hull's `hp` and `max_hp`, a targeting system's `_selected_id`) that found no value
    /// where the body had the object (M4-T17); 0 unless a property was renamed. The first one is also warned about.
    #[func]
    fn column_read_failures(&self) -> i64 {
        self.column_read_failures
    }

    /// Runs the per-ship passes on `count` threads from the next pass on (`perf_threads`, M4-T18): 0 or less means the
    /// machine's performance cores, 1 the calling thread alone. Returns the count in use.
    #[func]
    fn set_threads(&mut self, count: i64) -> i64 {
        let wanted = if count <= 0 {
            threads::performance_cores()
        } else {
            count as usize
        };
        self.threads.set_count(wanted) as i64
    }

    /// The threads the per-ship passes use.
    #[func]
    fn threads(&self) -> i64 {
        self.threads.count() as i64
    }

    /// The machine's performance cores, what `set_threads(0)` uses.
    #[func]
    fn performance_cores(&self) -> i64 {
        threads::performance_cores() as i64
    }

    /// Passes that ran in parallel since the core was made (a readout; a single-threaded core never adds to it).
    #[func]
    fn parallel_passes(&self) -> i64 {
        self.threads.parallel_passes()
    }

    /// Parallel passes of one kind: 0 the brains, 1 the flight step.
    #[func]
    fn parallel_passes_of(&self, pass: i64) -> i64 {
        self.threads.parallel_passes_of(if pass == 1 {
            Pass::Flight
        } else {
            Pass::Brains
        })
    }

    /// Worker threads running now: 0 with one thread, once the last pool's workers have been joined.
    #[func]
    fn live_workers(&self) -> i64 {
        self.threads.live_workers()
    }

    /// The fewest thinks the brains' pass runs in parallel with, and setting it (the benches that chose the default).
    #[func]
    fn parallel_min(&self) -> i64 {
        self.threads.min_items(Pass::Brains) as i64
    }

    #[func]
    fn set_parallel_min(&mut self, items: i64) {
        self.threads
            .set_min_items(Pass::Brains, items.max(0) as usize);
    }

    /// The same for the flight step's pass.
    #[func]
    fn flight_parallel_min(&self) -> i64 {
        self.threads.min_items(Pass::Flight) as i64
    }

    #[func]
    fn set_flight_parallel_min(&mut self, items: i64) {
        self.threads
            .set_min_items(Pass::Flight, items.max(0) as usize);
    }

    /// A 64-bit digest of every row's state and every bolt (positions, velocities, bases, spins, flags, hulls, the
    /// selections as rows), with no instance id in it, so two runs of one seeded fight compare tick by tick (M4-T18).
    #[func]
    fn rows_digest(&self) -> i64 {
        let mut d = Digest::default();
        let r = &self.rows;
        for i in 0..r.body_ids.len() {
            for v in [r.positions[i], r.velocities[i], r.angular[i]] {
                d.vector(v);
            }
            for row in r.bases[i].rows {
                d.vector(row);
            }
            d.word(u64::from(r.flags[i]));
            d.word(r.hull_fraction[i].to_bits());
            let target = r.target_ids.get(i).copied().unwrap_or(-1);
            d.word(i64::from(if target > 0 { r.row_of_id(target) } else { -1 }) as u64);
        }
        for i in 0..self.bolts.positions.len() {
            d.vector(self.bolts.positions[i]);
            d.vector(self.bolts.velocities[i]);
        }
        d.0 as i64
    }
}

// `HullHealth.fraction`'s clamp (`clampf`; a NaN stays NaN either way).
fn clamp01(v: f64) -> f64 {
    v.clamp(0.0, 1.0)
}

// The scan's two columns of engine strings as `snapshot` last made them, with the rows' columns they came from.
#[derive(Default)]
struct ScanCache {
    valid: bool,
    faction_ix: Vec<u32>,
    name_ids: Vec<u32>,
    factions: Option<Array<StringName>>,
    names: PackedStringArray,
    builds: i64,
}

// `BodyKind.from_variant` (plus the core's projectile kinds): a value in range, or a name in any case; else a ship.
pub fn kind_of(value: &Variant) -> u8 {
    match value.get_type() {
        VariantType::INT => {
            let v = value.to::<i64>();
            if (0..KIND_NAMES.len() as i64).contains(&v) {
                v as u8
            } else {
                KIND_SHIP
            }
        }
        VariantType::STRING | VariantType::STRING_NAME => {
            let name = value.stringify().to_string().to_lowercase();
            KIND_NAMES
                .iter()
                .position(|k| *k == name)
                .map_or(KIND_SHIP, |p| p as u8)
        }
        _ => KIND_SHIP,
    }
}

// A `Color` property as four floats; opaque white when the property is not a colour.
pub fn color_of(value: &Variant) -> [f32; 4] {
    match value.try_to::<Color>() {
        Ok(c) => [c.r, c.g, c.b, c.a],
        Err(_) => [1.0, 1.0, 1.0, 1.0],
    }
}

// `BodyKind.is_static`: rocks and mines.
pub fn is_static_kind(kind: u8) -> bool {
    kind == KIND_MINE || kind == KIND_STATIC
}

// FNV-1a over 64-bit words: the hash of `rows_digest` and of the capitals' guns' `digest`.
pub(crate) struct Digest(pub(crate) u64);

impl Default for Digest {
    fn default() -> Self {
        Self(0xcbf2_9ce4_8422_2325)
    }
}

impl Digest {
    pub(crate) fn word(&mut self, w: u64) {
        for b in w.to_le_bytes() {
            self.0 ^= u64::from(b);
            self.0 = self.0.wrapping_mul(0x0100_0000_01b3);
        }
    }

    fn vector(&mut self, v: Vector3) {
        self.word(u64::from(v.x.to_bits()));
        self.word(u64::from(v.y.to_bits()));
        self.word(u64::from(v.z.to_bits()));
    }
}
