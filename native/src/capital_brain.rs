//! The `capital` brain (M10-T16, D12.10, Q16, Q17, Q70): what a capital ship does in a fight, thought at 5 Hz staggered in
//! the AI job one tick behind (on the job's frozen rows), its answers applied at the join against the entry's stamp. The helm
//! it steers (`capital_helm`) runs every tick on the main thread; the brain only moves its heading and velocity.
//!
//! - **States.** Approach a hostile capital until 0.7 x its main weapon's range; Engage: hold that range with the attitude
//!   that brings the most mount dps to bear (`attitude`); Screen: an escort holds 0.8 to 1.2 km off its charge; Withdraw at
//!   hull under 30 %, reactor under 50 % or every main engine lost (GDScript finds the exit: its own point, a friendly point,
//!   a gate; none and it fights on), and goes on withdrawing even when its hull heals; Hold on orders (the helm is the
//!   caller's). A carrier counts the hostiles within reach for its hangar (`launch`); its launches change nothing for its helm.
//! - **Targets** (`targets`): `threat x value / time_to_kill` with the faction's doctrine weights; anti-capital mounts take
//!   it, with a subsystem to aim at when outgunned or when a withdrawing target is to be crippled.
//! - **The player's orders** (M10-T77, Q101): a target its orders name (and the kind of part to aim at there) comes before its
//!   own pick; told to attack with no such target, it takes the hostile nearest to itself; an ordered jump sends it out as a
//!   withdraw does.
//! - **A station** (`station_target`) is a target like any warship, but fought from off the point aimed at on its skin; one whose guns
//!   have hit the ship, at one of those guns. A warship that hit it comes before it.
//! - **Civilians** (`bystanders`): a captain that steers itself does not run into them, nor swing its bow or stern into them.
//! - **Rocks** (`rocks`, Q148): whatever course the helm is to fly, the brain's or the caller's, is bent round the rocks
//!   ahead into a detour the helm flies until the next think.
//! - **Asteroid fields** (`fields`): it goes in and through; one too dense for its hull it goes round whole, and to its edge when it is
//!   bound inside.
//! - **In gun range** (`steady`) it keeps its bow where its fight wants it and brakes on its thrusters.
//! - **A clear shot** (`clear_shot`, Q239): with a friendly capital or station in its line for a few seconds, it slides or climbs
//!   to the nearest place with a clear one while it fights.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness:
//! the same frozen rows give the same answers on any thread.
use std::sync::Arc;

use godot::builtin::{Basis, Vector3};

use crate::brain_maths::hash_int;
use crate::capital_helm::{Helm, HelmSpec};
use crate::kernels::contact::{Grid, Query};
use crate::prey;
use crate::relations::{HOSTILE, Relations};
use crate::rows::{FLAG_DISABLED, FLAG_HULK, FLAG_SHELTERED, Rows, seen_ix};
use crate::station_target::{self, place};
use crate::stealth;
use crate::turret_kernels::AimPoint;
use crate::v3::{add, clampf, dist_sq, distance, div_s, dot, length, maxf, minf, normalized, scale, sub};

mod aim;
pub mod apart;
pub mod attitude;
pub mod clear_shot;
pub mod fields;
mod bends;
pub mod bystanders;
mod gaps;
mod launch;
pub mod points;
pub mod on_post;
pub mod retreat;
pub mod rocks;
pub mod stations;
pub mod steady;
mod targets;

/// A capital fights a hull's vital part from out before it: it comes round to within `FRONT_RAD` of straight out, and stays there up to
/// `FRONT_KEEP_RAD` (3 and 6 degrees: a wider way in lets it settle under the edge of the hull, out of the guns' sight).
const FRONT_RAD: f64 = 0.052_359_9;
const FRONT_KEEP_RAD: f64 = 0.104_719_8;
/// Coming round it goes on until it is this share of its stand-off out, so it fights from as far as one that came straight on.
const FRONT_NEAR: f64 = 0.9;
/// The brain's states (`STATE_NAMES`).
pub const STATE_IDLE: u8 = 0;
pub const STATE_APPROACH: u8 = 1;
pub const STATE_ENGAGE: u8 = 2;
pub const STATE_SCREEN: u8 = 3;
pub const STATE_WITHDRAW: u8 = 4;
pub const STATE_HOLD: u8 = 5;
pub const STATE_NAMES: [&str; 6] = ["idle", "approach", "engage", "screen", "withdraw", "hold"];

/// Who steers: the brain, or the caller's orders (`set_course`, the console, a mission).
pub const MODE_AUTO: u8 = 0;
pub const MODE_HELD: u8 = 1;

/// A mount's shape (`BrainMount.kind`) and role (`role`, as the gun rows number them: af, dual, ac, pd). The turret and fixed
/// shapes are GDScript's numbering (`CapitalBrainSpec`); the brain weighs them by their cones alone.
#[allow(dead_code)]
pub const MOUNT_TURRET: u8 = 0;
#[allow(dead_code)]
pub const MOUNT_FIXED: u8 = 1;
pub const MOUNT_LAUNCHER: u8 = 2;
pub const MOUNT_BEAM: u8 = 3;
#[allow(dead_code)] // GDScript's number for an interceptor; the brain reads its role
pub const MOUNT_PD: u8 = 4;
/// A gun locked ahead on a hinge: it tilts onto its target by itself, so the bow is never pitched for it (`attitude::locked_height`).
pub const MOUNT_HINGED: u8 = 5;
pub const ROLE_AF: u8 = 0;
pub const ROLE_DUAL: u8 = 1;
pub const ROLE_AC: u8 = 2;
pub const ROLE_PD: u8 = 3;

/// A part's kind (`BrainPoint.kind`): an engine's nozzle, a bay's mouth, the vital sections (reactor, bridge, magazine) and
/// every other section of the hull.
pub const POINT_ENGINE: u8 = 0;
pub const POINT_BAY: u8 = 1;
pub const POINT_REACTOR: u8 = 2;
pub const POINT_BRIDGE: u8 = 3;
pub const POINT_MAGAZINE: u8 = 4;
pub const POINT_SECTION: u8 = 5;

/// The kind of part an attack order aims at (`Status.ordered_part`, M10-T77; `CapitalSubsystems`' kinds): none (the brain's
/// own aim), the bridge, the reactor, the engines, the bays, the turrets (fixed guns and interceptors with them), the beams
/// and the missile launchers.
pub const PART_NONE: u8 = 0;
pub const PART_BRIDGE: u8 = 1;
pub const PART_REACTOR: u8 = 2;
pub const PART_ENGINES: u8 = 3;
pub const PART_BAYS: u8 = 4;
pub const PART_TURRETS: u8 = 5;
pub const PART_BEAMS: u8 = 6;
pub const PART_MISSILES: u8 = 7;

/// What the withdraw's exit search found (`Status.exit`): not asked yet, an exit to fly to, or none (it fights on).
pub const EXIT_UNKNOWN: u8 = 0;
pub const EXIT_FOUND: u8 = 1;
pub const EXIT_NONE: u8 = 2;
/// Its own point is open ahead of its bow: it runs through it at the speed it has and more.
pub const EXIT_AHEAD: u8 = 3;

/// An answer's events for GDScript (`Answer.events`): its order changed, it wants an exit to withdraw through.
pub const EVENT_ORDER: u8 = 1;
pub const EVENT_WITHDRAW: u8 = 2;
/// A carrier's count of hostiles within its launch reach changed (M10-T17).
pub const EVENT_THREAT: u8 = 4;

// `BodyKind.CAPITAL`.
const KIND_CAPITAL: u8 = 1;
// A row with a surface of its own is a big hull (`ROLE_SURFACE`, the station's frame and drum, every capital).
const ROLE_SURFACE: u8 = 2;

/// A weapon mount as the brain weighs it, in its hull's frame (rotating pieces at rest): where it sits, the axis its cone
/// is round and that cone's half angle's cosine, its nominal dps and reach, its shape and role, and whether it works.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct BrainMount {
    pub at: Vector3,
    /// Where to aim to hit it: solid hull at its base.
    pub aim: Vector3,
    pub axis: Vector3,
    pub cos_half: f32,
    pub dps: f64,
    pub range_m: f64,
    pub kind: u8,
    pub role: u8,
    pub works: bool,
    /// A launcher that stands with no round left: no weapon any more, though still a part to shoot at.
    pub dry: bool,
}

impl BrainMount {
    /// Whether it counts against a capital: anything but an interceptor, and only while it works and has
    /// something to fire.
    pub fn fights(&self) -> bool {
        self.works && !self.dry && self.role != ROLE_PD && self.dps > 0.0
    }
}

/// A part the brain or an attacker aims at, in its hull's frame: its place, kind, whether it still stands, and the half
/// extents of the box it fills (a section's box; a nozzle's or mouth's size), with the point to aim at, inside its collision.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct BrainPoint {
    pub at: Vector3,
    pub aim: Vector3,
    pub kind: u8,
    pub works: bool,
    pub half: Vector3,
}

/// The faction's doctrine (`capitals.json`, `capital_brain.doctrine`): how much threat and value weigh in a target's score,
/// and whether it cripples a withdrawing target's engines (the Centauri, the Drazi).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Doctrine {
    pub threat_w: f64,
    pub value_w: f64,
    pub cripple: bool,
}

impl Default for Doctrine {
    fn default() -> Self {
        Doctrine {
            threat_w: 1.0,
            value_w: 1.0,
            cripple: false,
        }
    }
}

/// The numbers every capital brain shares (`capitals.json`, `capital_brain`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Tuning {
    /// Thinks a second (5): each capital on its own beat.
    pub think_hz: f64,
    /// Engage holds this share of the main weapon's range (0.7).
    pub engage_share: f64,
    /// How fast it closes or opens, m/s, and over how long it meets a range error, s.
    pub approach_mps: f64,
    /// The pace to a way out, one its fighters keep up with round the turns before it; and the most it opens out from a target with.
    pub leave_mps: f64,
    pub arrive_s: f64,
    /// How far it looks for targets, m.
    pub sensor_m: f64,
    /// An escort's band off its charge, m (0.8 to 1.2 km).
    pub screen_min_m: f64,
    pub screen_max_m: f64,
    /// Withdraw below these hull and reactor shares.
    pub withdraw_hull: f64,
    pub withdraw_reactor: f64,
    /// Outgunned when the target's dps is over this times its own: its heavy weapons go for the mounts bearing on it.
    pub outgunned_ratio: f64,
    /// A held target's score is worth this much more, so a near tie does not swap targets.
    pub keep_bonus: f64,
    /// A new attitude must bring this much more dps to bear than the held one.
    pub attitude_margin: f64,
    /// A carrier counts the hostiles within this for its hangar, m (15 km, M10-T17).
    pub launch_m: f64,
    /// It moves for a clear shot after its line was blocked this long, s, and at most this far, m (0: never).
    pub clear_shot_wait_s: f64,
    pub clear_shot_most_m: f64,
    /// Capitals keep this much room between their hulls, m (0: they mind no other).
    pub apart_m: f64,
    /// The fighters' attack runs on a capital (`RunTuning`).
    pub runs: RunTuning,
    /// The raiders' numbers.
    pub raiders: prey::Tuning,
}

impl Tuning {
    /// How far off its target (row `j`) the capital of row `r` wants to fight: nearer than its guns reach where it needs its own
    /// lock. Its approach, its fight and its move for a clear shot all ask here, so a rule that brings a ship nearer belongs here
    /// and nowhere else.
    pub fn stand_range_m(&self, spec: &CapitalSpec, rows: &Rows, r: usize, j: usize) -> f64 {
        minf(self.gun_stand_m(spec), stealth::stand_off_m(rows, r, j))
    }

    /// Where the capital of row `r` is bound for in its fight with row `j`, aimed at `aim`, and how far off that it stops: off the
    /// point it aims at; round to the front of a hull with a vital part first, where a ship that `engages` already has more room.
    pub fn bound_for(&self, spec: &CapitalSpec, rows: &Rows, r: usize, j: usize, aim: Option<Vector3>, engages: bool) -> (Vector3, f64) {
        let stand_m = self.stand_range_m(spec, rows, r, j);
        let (off_rad, near_m) = if engages { (FRONT_KEEP_RAD, 0.0) } else { (FRONT_RAD, FRONT_NEAR * stand_m) };
        match station_target::front(rows, j, rows.positions[r], stand_m, near_m, off_rad) {
            Some(at) => (at, 0.0),
            None => (place(rows, j, aim), stand_m),
        }
    }

    /// How far off a target that needs no lock of its own it wants to fight, m.
    pub fn gun_stand_m(&self, spec: &CapitalSpec) -> f64 {
        self.engage_share * spec.main_range_m()
    }
}

/// The fighters' attack runs on a capital (`capitals.json`, `capital_brain.fighter_runs`): they fire from `fire_from_m` down
/// to `fire_to_m` off the point they aim at, open to `open_m` off the hull, re-plan the way in every `replan_s` and regroup
/// `regroup_m` off it once their squadron aborts.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RunTuning {
    pub fire_from_m: f64,
    pub fire_to_m: f64,
    pub open_m: f64,
    pub replan_s: f64,
    pub regroup_m: f64,
}

impl Default for RunTuning {
    fn default() -> Self {
        RunTuning {
            fire_from_m: 1500.0,
            fire_to_m: 400.0,
            open_m: 3000.0,
            replan_s: 2.0,
            regroup_m: 5000.0,
        }
    }
}

impl Default for Tuning {
    fn default() -> Self {
        Tuning {
            think_hz: 5.0,
            engage_share: 0.7,
            approach_mps: 40.0,
            leave_mps: 40.0,
            arrive_s: 30.0,
            sensor_m: 30000.0,
            screen_min_m: 800.0,
            screen_max_m: 1200.0,
            withdraw_hull: 0.3,
            withdraw_reactor: 0.5,
            outgunned_ratio: 1.5,
            keep_bonus: 1.25,
            attitude_margin: 1.1,
            launch_m: 15000.0,
            clear_shot_wait_s: 3.0,
            clear_shot_most_m: 9000.0,
            apart_m: 150.0,
            runs: RunTuning::default(),
            raiders: prey::Tuning::default(),
        }
    }
}

/// A capital as its brain knows it, set once when it joins (its mounts' and points' `works` change per event).
#[derive(Clone, Debug, Default)]
pub struct CapitalSpec {
    pub body: i64,
    pub helm: HelmSpec,
    pub hull_max: f64,
    /// Its class's worth as a target (a cruiser 1, a dreadnought 4).
    pub value: f64,
    pub doctrine: Doctrine,
    /// It has bays: it counts threats for its hangar (M10-T17).
    pub carrier: bool,
    /// It fights bow-on while a weapon locked dead ahead still works (`attitude::bow_on`), whatever bears more elsewhere.
    pub bow_on: bool,
    /// A liner or a hauler: raiders prey on it, while they leave every other capital alone.
    pub civilian: bool,
    /// Its people hunt: it attacks every craft not on its side within this, m, civilians too, and minds none of them (0: it does not).
    pub hunts_m: f64,
    pub mounts: Vec<BrainMount>,
    pub points: Vec<BrainPoint>,
    /// Its very middle lies in thick solid hull: a good place to lay a line on.
    pub solid: bool,
}

impl CapitalSpec {
    /// Its live anti-capital dps (every working mount but the interceptors).
    pub fn dps(&self) -> f64 {
        self.mounts.iter().filter(|m| m.fights()).map(|m| m.dps).sum()
    }

    /// The reach of its main weapon: the range whose guns and beams give the most dps (anti-fighter guns and guided rounds
    /// left out: a missile's reach is no range to hold); 3 km without.
    pub fn main_range_m(&self) -> f64 {
        let main = |m: &&BrainMount| m.fights() && m.role != ROLE_AF && m.kind != MOUNT_LAUNCHER;
        let mut best = (0.0, 3000.0);
        for m in self.mounts.iter().filter(main) {
            let total: f64 = self
                .mounts
                .iter()
                .filter(main)
                .filter(|o| o.range_m == m.range_m)
                .map(|o| o.dps)
                .sum();
            if total > best.0 || (total == best.0 && m.range_m > best.1) {
                best = (total, m.range_m);
            }
        }
        best.1
    }
}

/// What changes per event: the reactor's share, the engines left, who steers, the charge it escorts (0 none) and the
/// withdraw's exit (`EXIT_*`, its place in universe coordinates).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Status {
    pub reactor: f64,
    pub engines_live: u32,
    pub engines_total: u32,
    pub mode: u8,
    pub charge: i64,
    pub exit: u8,
    pub exit_at: [f64; 3],
    /// Its orders lead close to a station on purpose (a docking, a traffic slot, a departure): it does not steer round one.
    pub close_in: bool,
    /// The player's orders (M10-T77, Q101): the body to attack (0 none) and the kind of part to aim at there (`PART_*`), whether
    /// it attacks the hostile nearest to itself while that body is none or no hostile, and a jump out (it withdraws whatever its
    /// state).
    pub ordered: i64,
    pub ordered_part: u8,
    pub ordered_attack: bool,
    pub ordered_out: bool,
    /// Its captain breaks off: it will not live through this fight (`CapitalRetreat`). A ship that runs does it at `run_mps`.
    pub break_off: bool,
    pub run_mps: f64,
    /// Its place in a fleet that runs in as a line, on orders.
    pub line: Option<bystanders::line::Line>,
}

impl Default for Status {
    fn default() -> Self {
        Status {
            reactor: 1.0,
            engines_live: 0,
            engines_total: 0,
            mode: MODE_AUTO,
            charge: 0,
            exit: EXIT_UNKNOWN,
            exit_at: [0.0; 3],
            close_in: false,
            ordered: 0,
            ordered_part: PART_NONE,
            ordered_attack: false,
            ordered_out: false,
            break_off: false,
            run_mps: 150.0,
            line: None,
        }
    }
}

/// What the brain keeps between thinks.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Memory {
    pub state: u8,
    /// The body it fights (0 none) and the point its heavy weapons aim at there (none: the centre).
    pub target: i64,
    pub aim: Option<Vector3>,
    /// The attitude it holds toward its target: an index of `DIRECTIONS` in its own frame.
    pub attitude: u8,
    /// Its mounts' bearings, one bit per direction (`attitude::bearings`), worked out at its first think with a surface.
    pub bearings: Vec<u32>,
    /// It asked for a withdraw's exit already.
    pub withdraw_asked: bool,
    /// It began to withdraw because of its damage, and goes on whatever heals, until it is repaired (`capital_repaired`).
    pub leaving: bool,
    pub thinks: i64,
    /// The age of its last think, so a second job in the same tick (a single think) does not think it again.
    pub thought_at: i64,
    /// The course it held before its fight (heading, velocity against the World's rest), taken up again once it has no target.
    pub cruise: Option<(Vector3, Vector3)>,
    /// A carrier's hostile fighters and warships within its launch reach at its last think (M10-T17).
    pub threat_fighters: u32,
    pub threat_warships: u32,
    /// The course its last think took to keep clear of a civilian (`bystanders`).
    pub gives_way: Option<bystanders::GivesWay>,
    /// Its line of fire, blocked or clear, and the move it makes for a clear one.
    pub clear: clear_shot::ClearShot,
}

/// The helm's course a think gives: the bow's heading, the velocity held (World frame) and the way the top should face (zero:
/// the roll left alone), and whether the hull brakes on its thrusters alone rather than turn about (`steady`).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Course {
    pub heading: Vector3,
    pub velocity: Vector3,
    pub up: Vector3,
    pub steady: bool,
}

impl Course {
    fn bow(heading: Vector3, velocity: Vector3) -> Course {
        Course {
            heading,
            velocity,
            up: Vector3::ZERO,
            steady: false,
        }
    }
}

/// One capital in the job: its stamp, spec, status, memory and the place in the stagger.
#[derive(Clone, Debug, Default)]
pub struct Entry {
    pub stamp: u32,
    pub ordinal: i64,
    /// Ticks its helm has flown since it joined: the beat its thinks keep (the same in every run, whatever the core's clock).
    pub age: i64,
    pub spec: Arc<CapitalSpec>,
    pub status: Status,
    pub memory: Memory,
    /// Its helm as the launch found it (the main thread steps it every tick).
    pub helm: Helm,
}

/// A think's answer: what the join writes back to the entry whose stamp it still is.
#[derive(Clone, Debug, PartialEq)]
pub struct Answer {
    pub body: i64,
    pub stamp: u32,
    pub memory: Memory,
    /// The helm's course; none on orders (`MODE_HELD`) or with nothing to steer.
    pub helm: Option<Course>,
    /// The way round the rocks ahead of the course it will fly (World frame), on orders too; none when its way is clear. The
    /// helm flies it until its tick count passes `detour_until`, two beats on, unless the next think renews or ends it.
    pub detour: Option<Course>,
    pub detour_until: i64,
    pub order: i64,
    pub order_aim: Option<Vector3>,
    /// The order's target comes from an order the ship was given, not from its own pick.
    pub ordered: bool,
    pub events: u8,
}

/// The brains' part of a job (M10-T16): every capital as the launch found it, the relations by the core's faction indices
/// (`Relations`: 0 friendly, 1 neutral, 2 hostile), the World's rest velocity the job's rows had taken off, and the
/// answers.
#[derive(Clone, Default)]
pub struct CapitalJob {
    pub entries: Vec<Entry>,
    pub relations: Arc<Relations>,
    pub tuning: Tuning,
    pub rest: Vector3,
    pub answers: Vec<Answer>,
    /// The raiders' faction index, which never attacks a warship (D12.10); none while the core has not seen them.
    pub raiders_ix: Option<u32>,
    /// `settings.friendly_fire`: while on, guns hold for friends (`friend_lane`), so a captain keeps its line clear.
    pub friendly_fire: bool,
    /// The asteroid fields, whole.
    pub fields: Vec<fields::Field>,
    /// The jumpgates' arms, a row a gate, and the jump points that stand or form.
    pub gates: Arc<Rows>,
    pub points: points::Points,
    /// The stations' working guns, and who was hit by whom lately (victim, attacker): where an attacked station is fired at.
    pub guns: Vec<AimPoint>,
    pub struck_by: Vec<(i64, i64)>,
    /// How long the job's capital thinks took, ns (a readout the shell writes; the kernel never reads a clock).
    pub think_ns: u64,
}

impl CapitalJob {
    pub fn clear(&mut self) {
        self.entries.clear();
        self.answers.clear();
    }

    /// The entry of body `body`, by a search of the few capitals.
    pub fn entry_of(&self, body: i64) -> Option<&Entry> {
        self.entries.iter().find(|e| e.spec.body == body)
    }

    // Whether an observer of faction `own` sees row `j` as hostile.
    fn hostile(&self, rows: &Rows, own: u32, j: usize) -> bool {
        self.relations.of(own, seen_ix(rows.flags[j], rows.faction_ix[j], own)) == HOSTILE
    }
}

/// Whether row `j` is a big hull worth a capital's heavy weapons: a capital, or a station's own hull (not a rotor, which is
/// named by its hull).
pub fn is_warship_row(rows: &Rows, j: usize) -> bool {
    if rows.is_civilian(j) {
        return false;
    }
    if rows.kinds.get(j).copied() == Some(KIND_CAPITAL) {
        return true;
    }
    rows.role(j) == ROLE_SURFACE && rows.surface(j).is_some_and(|s| s.named_by == 0)
}

/// Thinks every capital whose beat this tick is, in entry order, and leaves the answers in `job.answers`. `row_of` is the
/// row a kernel may read for a body (-1 none); `origin` the World's place in universe coordinates; `grid` the rows' broad
/// phase, for the rocks ahead.
pub fn think_all<F: Fn(i64) -> i64>(job: &mut CapitalJob, rows: &Rows, row_of: F, origin: [f64; 3], grid: &Grid) {
    job.answers.clear();
    let mut query = Query::default();
    let period = (60.0 / job.tuning.think_hz.max(0.1)).round().max(1.0) as i64;
    for k in 0..job.entries.len() {
        let e = &job.entries[k];
        if (e.age + e.ordinal).rem_euclid(period) != 0 || (e.memory.thinks > 0 && e.memory.thought_at == e.age) {
            continue;
        }
        let Ok(r) = usize::try_from(row_of(e.spec.body)) else {
            continue; // out of the rows (parked, pooled, a tier row): it keeps its last answer
        };
        if r >= rows.positions.len() {
            continue;
        }
        let mut answer = think_one(job, k, rows, &row_of, r, origin, period as f64 / 60.0);
        if job.entries[k].helm.post.is_some() {
            job.answers.push(answer); // it goes nowhere, so nothing is in its way
            continue;
        }
        if let (Some(c), MODE_AUTO) = (answer.helm, job.entries[k].status.mode) {
            answer.helm = Some(apart::keep(job, k, rows, &row_of, r, answer.memory.state, c));
        }
        steer_clear(job, k, rows, &row_of, grid, &mut query, r, origin, period, &mut answer);
        if let Some(course) = off_bystanders(job, k, rows, &row_of, r, &mut answer) {
            answer.helm = Some(apart::keep(job, k, rows, &row_of, r, answer.memory.state, course));
            answer.detour = None;
            steer_clear(job, k, rows, &row_of, grid, &mut query, r, origin, period, &mut answer);
            if answer.detour.is_some() {
                off_bystanders(job, k, rows, &row_of, r, &mut answer);
            }
        }
        answer.memory.gives_way = answer.memory.gives_way.or_else(|| bystanders::line::keep_clear(job, k, rows, &row_of));
        job.answers.push(answer);
    }
}

// One capital's think: the state, the target and the helm's course.
fn think_one<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    k: usize,
    rows: &Rows,
    row_of: &F,
    r: usize,
    origin: [f64; 3],
    period_s: f64,
) -> Answer {
    let e = &job.entries[k];
    let spec = &e.spec;
    let t = &job.tuning;
    let mut memory = e.memory.clone();
    memory.thinks += 1;
    memory.gives_way = None;
    memory.thought_at = e.age;
    let mut answer = Answer {
        body: spec.body,
        stamp: e.stamp,
        memory: Memory::default(),
        helm: None,
        detour: None,
        detour_until: 0,
        order: 0,
        order_aim: None,
        ordered: false,
        events: 0,
    };
    // A hulk thinks nothing and gives no orders: its weapons are dead and its helm is gone (D12.7).
    if rows.flags[r] & (FLAG_DISABLED | FLAG_HULK) != 0 || rows.hull_fraction[r] == 0.0 {
        memory.state = STATE_IDLE;
        memory.target = 0;
        memory.aim = None;
        memory.threat_fighters = 0;
        memory.threat_warships = 0;
        answer.events = order_events(&e.memory, &memory) | threat_events(&e.memory, &memory);
        answer.memory = memory;
        return answer;
    }
    if memory.bearings.is_empty() && let Some(surface) = rows.surface(r) {
        memory.bearings = attitude::bearings(spec, Some(surface));
    }
    let own_ix = rows.faction_ix[r];
    (memory.threat_fighters, memory.threat_warships) = launch::threats(job, spec, rows, row_of, r, own_ix);
    let ordered = targets::ordered(job, spec, &e.status, &memory, rows, row_of, r, own_ix);
    answer.ordered = ordered.is_some();
    let pick = ordered.or_else(|| targets::choose(job, spec, &memory, rows, row_of, r, own_ix));
    memory.target = pick.map_or(0, |p| p.body);
    // No part to choose and no hull to lay the guns on without a lock.
    let locked = pick.filter(|p| stealth::locks(rows, r, p.row));
    memory.aim = locked.and_then(|p| p.aim);
    if let Some(post) = &e.helm.post {
        return on_post::think(job, e, post, rows, row_of, r, pick, memory, answer);
    }
    let bow_at = locked.and_then(|p| p.bow);
    let position = rows.positions[r];
    let basis = rows.bases[r];
    let own_v = add(rows.velocities[r], job.rest);
    // The state: orders first, then a withdraw, an escort's screen, a fight, else it holds its course.
    let disarmed = retreat::disarmed(spec);
    let due = withdraw_due(&e.status, rows.hull_fraction[r], t) || e.status.break_off || disarmed;
    let can_leave = e.status.exit != EXIT_NONE || disarmed; // with nothing to fight with it runs, way out or none
    memory.leaving &= can_leave; // no way out: it fights on, and only new damage sends it out later
    let wants_out = e.status.ordered_out || due || memory.leaving;
    memory.state = if e.status.mode == MODE_HELD {
        STATE_HOLD
    } else if wants_out && can_leave {
        STATE_WITHDRAW
    } else if e.status.charge != 0 && usize::try_from(row_of(e.status.charge)).is_ok_and(|c| is_afloat(rows, c)) {
        STATE_SCREEN
    } else if let Some(p) = pick {
        let engages = e.memory.state == STATE_ENGAGE;
        let (_, hold) = t.bound_for(spec, rows, r, p.row, memory.aim, engages);
        let near = if engages { 1.3 } else { 1.15 };
        if p.range_m > hold * near {
            STATE_APPROACH
        } else {
            STATE_ENGAGE
        }
    } else {
        STATE_IDLE
    };
    memory.leaving |= memory.state == STATE_WITHDRAW && due; // not on an order alone, which can be taken back
    if memory.state == STATE_WITHDRAW && !memory.withdraw_asked {
        memory.withdraw_asked = true;
        answer.events |= EVENT_WITHDRAW;
    }
    let target_row = pick.map(|p| p.row);
    let bow_on = matches!(memory.state, STATE_APPROACH | STATE_ENGAGE) && attitude::bow_on(spec);
    let attitude = target_row.map(|j| {
        let to_target = sub(place(rows, j, memory.aim), position);
        let bow_to = attitude::bow_to(spec, rows, r, j, bow_at);
        if bow_on {
            return attitude::ahead(spec, &basis, bow_to, sub(rows.velocities[j], rows.velocities[r]));
        }
        attitude::choose(spec, &memory, &basis, to_target, bow_to, memory.attitude, t)
    });
    if let Some((index, _, _)) = attitude {
        memory.attitude = index;
    }
    // Into a fight it remembers its course, and out of it takes it up again.
    let fighting = !matches!(memory.state, STATE_IDLE | STATE_HOLD);
    if fighting && memory.cruise.is_none() {
        memory.cruise = Some((e.helm.heading, sub(e.helm.velocity, job.rest)));
    }
    // A friend in its line for a few seconds: a move across it, while it fights and steers itself.
    let shot = match (attitude, target_row) {
        (Some((_, heading, _)), Some(j)) if matches!(memory.state, STATE_APPROACH | STATE_ENGAGE) => {
            clear_shot::step(job, k, rows, row_of, r, j, heading, &mut memory, period_s)
        }
        _ => {
            memory.clear = Default::default();
            None
        }
    };
    // The helm's course in the World frame (the rows' velocities are against the World's rest).
    answer.helm = match memory.state {
        STATE_HOLD => None,
        STATE_WITHDRAW if e.status.exit == EXIT_FOUND => {
            let way = sub(place_of(e.status.exit_at, origin), position);
            let d = f64::from(length(way));
            let dir = if d > 1.0 { div_s(way, d as f32) } else { attitude::nose(&basis) };
            let speed = clampf(d / t.arrive_s, 0.0, t.leave_mps);
            Some(Course::bow(dir, add(job.rest, scale(dir, speed as f32))))
        }
        STATE_WITHDRAW if e.status.exit == EXIT_AHEAD => {
            let goal = [0, 1, 2].map(|k| (e.status.exit_at[k] - origin[k]) as f32);
            let dir = attitude::unit_or(sub(Vector3::new(goal[0], goal[1], goal[2]), position), attitude::nose(&basis));
            Some(retreat::through(dir, own_v, job.rest, e.status.run_mps))
        }
        // No point open for it yet: it runs from its enemies.
        STATE_WITHDRAW => Some(retreat::course(retreat::away(job, spec, rows, row_of, r), &basis, own_v, job.rest, e.status.run_mps)),
        STATE_SCREEN => Some(screen_course(job, k, rows, row_of, r, target_row, memory.aim, bow_at, &basis, t)),
        STATE_APPROACH | STATE_ENGAGE => {
            let j = target_row.unwrap_or(r);
            let (at, hold) = t.bound_for(spec, rows, r, j, memory.aim, memory.state == STATE_ENGAGE);
            let way = sub(at, position);
            let d = f64::from(length(way)).max(1e-3);
            let dir = div_s(way, d as f32);
            let closing = if memory.state == STATE_APPROACH {
                t.approach_mps
            } else {
                clampf((d - hold) / t.arrive_s, -t.approach_mps, t.approach_mps)
            };
            // No faster than its thrusters stop it in, its bow held as it lies now and as its fight wants it.
            let fights = attitude.map_or(dir, |(_, heading, _)| heading);
            let brake = minf(steady::brakes(&spec.helm, dir, dir), steady::brakes(&spec.helm, fights, dir));
            let closing = minf(closing, steady::pace(&spec.helm, t.approach_mps, d, hold, steady::guns_m(spec, hold), brake));
            let steady = shot.is_none_or(|m| m.bow.is_none()) && steady::holds(job, k, rows, row_of, r, j, at);
            // A move for a clear shot goes round what stands in its line rather than closing on it.
            let (base, closing, across) = shot.map_or((targets::drift(rows, j, t), closing, Vector3::ZERO), |m| (m.base, m.closing, m.velocity));
            let mut wanted = add(base, add(scale(dir, closing as f32), across));
            // Opening out from one that comes after it stays at a walk: each going by the other's speed, both would gain speed for ever.
            let away = -f64::from(dot(wanted, dir));
            if memory.state == STATE_ENGAGE && shot.is_none() && away > t.leave_mps {
                wanted = add(wanted, scale(dir, (away - t.leave_mps) as f32));
            }
            let velocity = add(wanted, job.rest);
            match (memory.state, attitude) {
                _ if shot.is_some_and(|m| m.bow.is_some()) => shot.and_then(|m| m.bow).map(|(heading, up)| Course { heading, velocity, up, steady }),
                (STATE_ENGAGE, Some((_, heading, up))) => Some(Course { heading, velocity, up, steady }),
                (_, Some((0, heading, _))) if bow_on || attitude::locks_ahead(spec) => Some(Course { steady, ..Course::bow(heading, velocity) }),
                _ => Some(Course { steady, ..Course::bow(dir, velocity) }),
            }
        }
        // Idle: back on the course it had before the fight, else the helm keeps what it had.
        _ => memory.cruise.take().map(|(heading, v)| Course::bow(heading, add(job.rest, v))),
    };
    // Its heavy weapons take the target (none: they pick their own, fighters included, Q77).
    answer.order = memory.target;
    answer.order_aim = memory.aim;
    answer.events |= order_events(&e.memory, &memory);
    answer.events |= threat_events(&e.memory, &memory);
    answer.memory = memory;
    answer
}

// The course a captain that steers itself takes instead of `answer`'s to keep clear of the civilians near it, or none when that keeps
// clear of them. A detour is changed in place. Running into its own point it goes straight on.
fn off_bystanders<F: Fn(i64) -> i64>(job: &CapitalJob, k: usize, rows: &Rows, row_of: &F, r: usize, answer: &mut Answer) -> Option<Course> {
    let e = &job.entries[k];
    let dead = rows.flags[r] & (FLAG_DISABLED | FLAG_HULK) != 0 || rows.hull_fraction[r] == 0.0;
    if dead || e.status.mode != MODE_AUTO || answer.memory.state == STATE_WITHDRAW && e.status.exit == EXIT_AHEAD {
        return None;
    }
    let target = answer.memory.target;
    let clear = |told: &Course, on_line: bool| bystanders::keep_clear(job, k, rows, row_of, r, target, told, on_line);
    if let Some(detour) = answer.detour {
        if let Some((course, way)) = clear(&detour, true) {
            (answer.detour, answer.memory.gives_way) = (Some(course), Some(way));
        }
        return None;
    }
    // With no fight it flies on as its helm holds it.
    let told = answer.helm.unwrap_or(Course { heading: e.helm.heading, velocity: e.helm.velocity, up: e.helm.up, steady: e.helm.steady });
    let (course, way) = clear(&told, false)?;
    answer.memory.gives_way = Some(way);
    if answer.memory.state == STATE_IDLE {
        // It takes that course up again once nobody is in its way.
        answer.memory.cruise = Some((told.heading, sub(told.velocity, job.rest)));
    }
    Some(course)
}

// The answer's detour: the course the helm will fly after the join (the think's own when its brain steers, else the one it
// holds) bent round the stations ahead (`stations`), and that round the rocks (`rocks`). A hulk steers nothing.
#[allow(clippy::too_many_arguments)]
fn steer_clear<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    k: usize,
    rows: &Rows,
    row_of: &F,
    grid: &Grid,
    query: &mut Query,
    r: usize,
    origin: [f64; 3],
    period: i64,
    answer: &mut Answer,
) {
    let e = &job.entries[k];
    if rows.flags[r] & (FLAG_DISABLED | FLAG_HULK) != 0 || rows.hull_fraction[r] == 0.0 {
        return;
    }
    let own = e.status.mode == MODE_AUTO;
    let (heading, velocity) = match answer.helm {
        Some(c) if own => (c.heading, c.velocity),
        _ => (e.helm.heading, e.helm.velocity),
    };
    let wish = sub(velocity, job.rest);
    let previous = e.helm.detour.map(|(_, v)| sub(v, job.rest));
    let tie = hash_int(e.ordinal);
    // A move for a clear shot looks at its own way but for the jump points, and while its guns are held it is that move's to say where it goes.
    // The way through its own point was clear as it opened, and the point is held for seconds only: nothing beyond turns it off.
    let runs_in = own && answer.memory.state == STATE_WITHDRAW && e.status.exit == EXIT_AHEAD;
    let bound = !(runs_in || e.status.mode == MODE_HELD && e.status.close_in);
    let (mut near, open): (Vec<_>, Vec<_>) =
        fields::close(&job.fields, rows, r).into_iter().partition(|f| fields::too_dense(&e.spec.helm, rows, r, f.field));
    let looks_m = rocks::gap_range_m(&e.spec.helm, rows, r);
    let mut among = fields::stands_in(&near, rows.positions[r], 0.0) || fields::stands_in(&open, rows.positions[r], looks_m);
    near.retain(|_| bound);
    let mut left_m = f64::INFINITY;
    let past = if !bound {
        None
    } else if answer.memory.clear.left_m > 0.0 {
        stations::past_points(&e.spec.helm, rows, r, &job.points, (heading, wish), previous, tie)
    } else {
        let waits = answer.memory.clear.held > 0 || answer.memory.clear.looked > 0;
        let to_go = if own { goes_m(job, e, rows, row_of, r, origin, &answer.memory, wish) } else { f64::INFINITY };
        let mut course = (heading, wish, to_go);
        if !near.is_empty() && !waits {
            let goal = if own { goal_of(job, e, rows, row_of, r, origin, &answer.memory) } else { None };
            let pace = (job.tuning.approach_mps, job.tuning.arrive_s);
            let (count, close) = (near.len(), fields::stands_in(&near, rows.positions[r], looks_m));
            course = fields::course(rows, r, &mut near, goal, course, pace, previous);
            // Close to a field it has to enter it looks for gaps already: its sphere has no line in.
            among |= close && near.len() < count;
        }
        let (bow, v, to_go) = course;
        let round = stations::detour(&e.spec.helm, rows, row_of, r, &stations::Fixed { fields: &near, gates: &job.gates, points: &job.points, hulls: true }, &stations::Course { heading: bow, wish: v, to_go, waits, previous }, tie);
        left_m = if round.is_none() { to_go } else { f64::INFINITY };
        round.or_else(|| (v != wish).then_some((bow, v)))
    };
    let (heading, wish) = past.unwrap_or((heading, wish));
    answer.detour = rocks::detour(&e.spec.helm, rows, grid, query, r, heading, wish, previous, tie, among.then_some(left_m))
        .or(past)
        .map(|(heading, v)| Course::bow(heading, add(v, job.rest)));
    answer.detour_until = e.age + 2 * period;
}

// The place a brain that steers itself is bound for: where it fights its target from, its post off its charge, or its exit, which it
// has to reach; none when it flies on.
fn goal_of<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    e: &Entry,
    rows: &Rows,
    row_of: &F,
    r: usize,
    origin: [f64; 3],
    memory: &Memory,
) -> Option<fields::Goal> {
    let at = rows.positions[r];
    let row = |body: i64| usize::try_from(row_of(body)).ok().filter(|&j| j < rows.positions.len());
    match memory.state {
        STATE_APPROACH | STATE_ENGAGE => {
            let j = row(memory.target)?;
            let (target_at, stand_m) = job.tuning.bound_for(&e.spec, rows, r, j, memory.aim, memory.state == STATE_ENGAGE);
            let back = attitude::unit_or(sub(at, target_at), Vector3::ZERO);
            let from = add(target_at, scale(back, stand_m as f32));
            Some(fields::Goal { at: from, base: rows.velocities[j], must: false })
        }
        STATE_SCREEN => {
            let c = row(e.status.charge)?;
            let post = post_of(rows, r, c, row(memory.target), &job.tuning);
            Some(fields::Goal { at: post, base: rows.velocities[c], must: false })
        }
        STATE_WITHDRAW if e.status.exit == EXIT_FOUND => {
            Some(fields::Goal { at: place_of(e.status.exit_at, origin), base: Vector3::ZERO, must: true })
        }
        _ => None,
    }
}

// Where the escort on row `r` screens its charge on row `c` from: in the middle of its band, on the side of its target on row
// `target`, else ahead of the charge.
fn post_of(rows: &Rows, r: usize, c: usize, target: Option<usize>, t: &Tuning) -> Vector3 {
    let ahead = attitude::nose(&rows.bases[c]);
    let side = target.map_or(ahead, |j| attitude::unit_or(sub(rows.positions[j], rows.positions[c]), ahead));
    let reach = 0.5 * (t.screen_min_m + t.screen_max_m) + rows.radii[c] + rows.radii[r];
    add(rows.positions[c], scale(side, reach as f32))
}

// How far a brain that steers itself goes along `wish` before it stops, m: to where it fights its target from, or to its exit;
// infinite when it flies on.
#[allow(clippy::too_many_arguments)]
fn goes_m<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    e: &Entry,
    rows: &Rows,
    row_of: &F,
    r: usize,
    origin: [f64; 3],
    memory: &Memory,
    wish: Vector3,
) -> f64 {
    let at = rows.positions[r];
    let (goal, stand_m) = match memory.state {
        STATE_APPROACH | STATE_ENGAGE => match usize::try_from(row_of(memory.target)).ok().filter(|&j| j < rows.positions.len()) {
            Some(j) => job.tuning.bound_for(&e.spec, rows, r, j, memory.aim, memory.state == STATE_ENGAGE),
            None => return f64::INFINITY,
        },
        STATE_WITHDRAW if e.status.exit == EXIT_FOUND => (place_of(e.status.exit_at, origin), 0.0),
        _ => return f64::INFINITY,
    };
    let way = sub(goal, at);
    let along = f64::from(dot(normalized(way), normalized(wish)));
    if along < 0.9 { f64::INFINITY } else { maxf(f64::from(length(way)) - stand_m, 0.0) }
}

// A place in universe coordinates in the World's frame.
fn place_of(at: [f64; 3], origin: [f64; 3]) -> Vector3 {
    Vector3::new((at[0] - origin[0]) as f32, (at[1] - origin[1]) as f32, (at[2] - origin[2]) as f32)
}

// Whether a carrier's threat count changed between two thinks' memories.
fn threat_events(before: &Memory, after: &Memory) -> u8 {
    if before.threat_fighters != after.threat_fighters || before.threat_warships != after.threat_warships {
        EVENT_THREAT
    } else {
        0
    }
}

// Whether the order changed between two thinks' memories.
fn order_events(before: &Memory, after: &Memory) -> u8 {
    if before.target != after.target || before.aim != after.aim {
        EVENT_ORDER
    } else {
        0
    }
}

/// Whether a capital should withdraw (D12.10): hull under its share, reactor under its share, or every main engine lost.
pub fn withdraw_due(status: &Status, hull: f64, t: &Tuning) -> bool {
    (hull >= 0.0 && hull < t.withdraw_hull)
        || status.reactor < t.withdraw_reactor
        || (status.engines_total > 0 && status.engines_live == 0)
}

// Whether row `c` is there and no wreck: nobody screens one.
fn is_afloat(rows: &Rows, c: usize) -> bool {
    c < rows.positions.len() && rows.flags[c] & (FLAG_DISABLED | FLAG_HULK) == 0
}

// An escort's course: within the band off its charge, on the side of the threat (else ahead of it), matching its motion;
// the bow brought to bear on a target in reach, else along the charge's. Near its post it keeps that bow as in any fight (`steady`); left
// behind by its charge it turns about for its mains if it must.
#[allow(clippy::too_many_arguments)]
fn screen_course<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    k: usize,
    rows: &Rows,
    row_of: &F,
    r: usize,
    target_row: Option<usize>,
    aim: Option<Vector3>,
    bow_at: Option<Vector3>,
    basis: &Basis,
    t: &Tuning,
) -> Course {
    let e = &job.entries[k];
    let c = row_of(e.status.charge) as usize;
    let charge_at = rows.positions[c];
    let way = sub(post_of(rows, r, c, target_row, t), rows.positions[r]);
    let d = f64::from(length(way));
    let off = distance(rows.positions[r], charge_at) as f64 - rows.radii[c] - rows.radii[r];
    let inside_band = off >= t.screen_min_m && off <= t.screen_max_m && d < 0.5 * (t.screen_max_m - t.screen_min_m) + 200.0;
    let closing = if inside_band { 0.0 } else { clampf(d / t.arrive_s, 0.0, t.approach_mps) };
    let dir = attitude::unit_or(way, attitude::nose(basis));
    let velocity = |closing: f64| add(add(rows.velocities[c], job.rest), scale(dir, closing as f32));
    match target_row {
        Some(j) => {
            let memory = &e.memory;
            let at = place(rows, j, aim);
            let to_target = sub(at, rows.positions[r]);
            let bow_to = attitude::bow_to(&e.spec, rows, r, j, bow_at);
            let (_, heading, up) = attitude::choose(&e.spec, memory, basis, to_target, bow_to, memory.attitude, t);
            let steady = d <= t.screen_max_m && steady::holds(job, k, rows, row_of, r, j, at) && steady::stops_short_of(&e.spec.helm, rows, r, c);
            let closing = if steady { steady::pace(&e.spec.helm, closing, d, 0.0, d, steady::brakes(&e.spec.helm, heading, dir)) } else { closing };
            Course { heading, velocity: velocity(closing), up, steady }
        }
        None => Course::bow(attitude::nose(&rows.bases[c]), velocity(closing)),
    }
}

// Rows a capital ignores entirely: static rows, mines, sheltered ships, the dead.
fn ignored(rows: &Rows, j: usize) -> bool {
    rows.is_static[j] || rows.flags[j] & FLAG_SHELTERED != 0 || rows.hull_fraction[j] == 0.0
}

// How far apart two rows are, squared, in 32 bits as the rows hold them.
fn range_sq(rows: &Rows, a: usize, b: usize) -> f32 {
    dist_sq(rows.positions[a], rows.positions[b])
}

#[cfg(test)]
mod tests;
