// The core's shell around the capital ships' helms and brains (M10-T16, Q70): the table GDScript fills per ship and per
// event, the helm stepped every tick on the main thread (`capital_helm_commands`), the launch's copy for the AI job and the
// join's answers, applied to the entries whose stamp they were thought for. Every engine type stays here; the maths is
// `capital_helm` and `capital_brain`, engine-free.
use std::sync::Arc;

use godot::prelude::*;

use crate::brain_maths::Capability;
use crate::capital_brain::bystanders::line::{Line, holds_bow};
use crate::capital_brain::fields::Field;
use crate::capital_brain::{
    Answer, BrainMount, BrainPoint, CapitalJob, CapitalSpec, Doctrine, EVENT_ORDER, EVENT_THREAT, EVENT_WITHDRAW, EXIT_AHEAD, EXIT_FOUND, EXIT_NONE,
    EXIT_UNKNOWN, Entry, MODE_AUTO, MODE_HELD, Memory, STATE_NAMES, Status, Tuning,
};
use crate::capital_brain::runs::RunTuning;
use crate::capital_helm::post::Post;
use crate::capital_helm::{self as ch, Helm, HelmSpec};
use crate::frame_rows::to_game;
use crate::relations::Relations;
use crate::sim_core::ScsSimCore;

/// Numbers per mount in `capital_add`'s `mounts`: place (3), axis (3), cone half angle (deg), dps, range (m), shape, role,
/// works (`MOUNT_DRY`: it stands with no round left); per part in `points`: place (3), kind, works, half extents (3).
pub const MOUNT_LEN: usize = 12;
const MOUNT_DRY: f64 = 2.0;
pub const POINT_LEN: usize = 8;
/// `capital_add`'s `helm`: gravitic, retros (`RETROS_*`, 0 for none), a_main, a_retro, a_rcs x and y, rate max (3), alpha max (3); `brain`: hull
/// points, class value, threat and value weights, cripple, carrier, fights bow-on, civilian, how close it attacks any craft, m.
pub const HELM_LEN: usize = 12;
pub const BRAIN_LEN: usize = 9;
/// The helm's retros: a brake of their own, or only a weak push beside turning about (`HelmSpec::weak_retros`).
const RETROS_FULL: f64 = 1.0;
const RETROS_WEAK: f64 = 2.0;
/// `capital_set_tuning`'s numbers, in `Tuning`'s field order, the fighters' runs (`RunTuning`) and the raiders' numbers (`prey::Tuning`, the way
/// astern in degrees) last.
pub const TUNING_LEN: usize = 34;
/// Numbers per field in `set_rock_fields`: its middle off its rock (3), its x, y and z axes (9), half sizes (3), the space between rocks and
/// their size (m).
pub const FIELD_LEN: usize = 17;
/// `FlightBatch`'s command layout per ship.
const CMD_SCALARS: usize = 4;
const CMD_VECTORS: usize = 6;
const CMD_FLAGS: usize = 4;

// One capital in the table: the brain's entry, its helm, the order its weapons hold and what GDScript is yet to hear.
struct Row {
    entry: Entry,
    order: i64,
    order_aim: Option<Vector3>,
    /// `order` is from an order the ship was given (`Answer::ordered`).
    ordered: bool,
    /// It drifts: its helm gives no command and no assist, whoever flies it, its course and orders kept.
    drift: bool,
    changes: u8,
}

/// The capitals' helms and brains in the core.
#[derive(Default)]
pub struct CapitalTable {
    rows: Vec<Row>,
    tuning: Tuning,
    relations: Arc<Relations>,
    fields: Vec<Field>,
    next_stamp: u32,
    answers_applied: i64,
    answers_stale: i64,
    // The capital thinks' cost so far: jobs that thought, thinks, and their time, ns (readouts).
    think_jobs: i64,
    thinks: i64,
    think_ns: u64,
    // The helm's cost so far: calls, ships stepped, and their time, ns (readouts).
    helm_calls: i64,
    helm_ships: i64,
    helm_ns: u64,
}

impl CapitalTable {
    fn index_of(&self, body: i64) -> Option<usize> {
        self.rows.iter().position(|r| r.entry.spec.body == body)
    }

    fn new_stamp(&mut self) -> u32 {
        self.next_stamp = self.next_stamp.wrapping_add(1).max(1);
        self.next_stamp
    }

    /// Every velocity the core holds loses `dv` (a velocity rebase, M6-T05): the helms' too. An answer still out was thought in
    /// the old frame: the new stamps drop it.
    pub fn boost(&mut self, dv: Vector3) {
        let stamp = self.new_stamp();
        for r in &mut self.rows {
            r.entry.stamp = stamp;
            r.entry.helm.velocity = crate::v3::sub(r.entry.helm.velocity, dv);
            if let Some((_, v)) = r.entry.helm.detour.as_mut() {
                *v = crate::v3::sub(*v, dv);
            }
            if let Some(line) = r.entry.status.line.as_mut() {
                line.told = crate::v3::sub(line.told, dv);
            }
        }
    }
}

impl ScsSimCore {
    /// The launch's copy for the AI job: every capital as it stands, the relations, the tuning, the rest and the tick.
    pub(crate) fn capital_snapshot_into(&mut self, job: &mut CapitalJob) {
        let t = &self.capitals;
        job.entries.clear();
        job.entries.extend(t.rows.iter().map(|r| r.entry.clone()));
        job.relations = Arc::clone(&t.relations);
        job.fields.clone_from(&t.fields);
        job.tuning = t.tuning;
        job.rest = self.frame_rest().velocity;
        job.answers.clear();
        job.raiders_ix = self.factions.iter().position(|f| *f == "raiders").map(|i| i as u32);
    }

    /// The far capitals' helms (M10-T16): each low-attention tier row a capital's helm steers takes this tick's command from
    /// its helm, flown by the tier like a fighter's, and its brain keeps its beat. Called before the tier's step.
    pub(crate) fn capital_tier_helms(&mut self) {
        let rest = self.frame_rest().velocity;
        let ScsSimCore { tier, capitals, frame, .. } = self;
        for i in 0..tier.len() {
            if !tier.helmed[i] || tier.hulk[i] {
                continue;
            }
            let Some(k) = capitals.index_of(tier.body_ids[i]) else {
                continue;
            };
            let row = &mut capitals.rows[k];
            row.entry.age += 1;
            row.entry.helm.expire(row.entry.age);
            if row.drift {
                tier.commands[i].cmd = Default::default();
                tier.assist_on[i] = false;
                // What its engines pushed until the row's next beat goes too.
                tier.accel[i] = Vector3::ZERO;
                tier.alpha[i] = Vector3::ZERO;
                continue;
            }
            row.entry.helm.keep_post(&row.entry.spec.helm, tier.positions[i], to_game(frame.origin()), rest);
            let c = ch::command(&row.entry.spec.helm, &mut row.entry.helm, &tier.bases[i], tier.velocities[i]);
            tier.commands[i].cmd = [
                c.main_left,
                c.main_right,
                c.retro_left,
                c.retro_right,
                f64::from(c.strafe_x),
                f64::from(c.strafe_y),
                f64::from(c.rot.x),
                f64::from(c.rot.y),
                f64::from(c.rot.z),
                f64::from(u8::from(c.brake)),
            ];
        }
    }

    /// A joined job's answers: each lands on its capital when the entry is still the one it was thought for.
    pub(crate) fn take_capital_answers(&mut self, job: &CapitalJob) {
        let t = &mut self.capitals;
        if !job.answers.is_empty() {
            t.think_jobs += 1;
            t.thinks += job.answers.len() as i64;
            t.think_ns += job.think_ns;
        }
        for a in &job.answers {
            let Some(i) = t.index_of(a.body).filter(|&i| t.rows[i].entry.stamp == a.stamp) else {
                t.answers_stale += 1;
                continue;
            };
            t.answers_applied += 1;
            apply(&mut t.rows[i], a);
        }
    }
}

// One answer onto its row: the memory, the helm (only when the brain steers), the order and the events for GDScript.
fn apply(row: &mut Row, a: &Answer) {
    let bearings = std::mem::take(&mut row.entry.memory.bearings);
    row.entry.memory = a.memory.clone();
    if row.entry.memory.bearings.is_empty() {
        row.entry.memory.bearings = bearings;
    }
    // In a line its orders say.
    if row.entry.status.line.is_none() {
        row.entry.helm.steady = row.entry.status.mode == MODE_AUTO && a.helm.is_some_and(|c| c.steady);
    }
    if row.entry.status.mode == MODE_AUTO
        && let Some(course) = a.helm
    {
        row.entry.helm.heading = course.heading;
        row.entry.helm.velocity = course.velocity;
        row.entry.helm.up = course.up;
    }
    // Round the rocks, whoever steers (the brain thought it for the course the helm holds).
    row.entry.helm.detour = a.detour.map(|c| (c.heading, c.velocity));
    row.entry.helm.detour_until = a.detour_until;
    if row.order != a.order || row.order_aim != a.order_aim || row.ordered != a.ordered {
        row.order = a.order;
        row.order_aim = a.order_aim;
        row.ordered = a.ordered;
        row.changes |= EVENT_ORDER;
    }
    row.changes |= a.events & (EVENT_WITHDRAW | EVENT_THREAT);
}

fn v3(p: &[f64], k: usize) -> Vector3 {
    Vector3::new(p[k] as f32, p[k + 1] as f32, p[k + 2] as f32)
}

#[godot_api(secondary)]
impl ScsSimCore {
    /// Takes the asteroid fields whole: for each the row id of one of its rocks, which says where the field is now, and
    /// `FIELD_LEN` numbers. Called when the static rows change. Returns false, after logging why, when the arrays do not line up.
    #[func]
    fn set_rock_fields(&mut self, rocks: PackedInt64Array, numbers: PackedFloat64Array) -> bool {
        let (ids, n) = (rocks.as_slice(), numbers.as_slice());
        self.capitals.fields.clear();
        if n.len() != ids.len() * FIELD_LEN {
            godot_error!("ScsSimCore.set_rock_fields: {} numbers for {} fields", n.len(), ids.len());
            return false;
        }
        self.capitals.fields.extend(ids.iter().zip(n.as_chunks::<FIELD_LEN>().0).map(|(&rock, f)| Field {
            rock,
            middle: v3(f, 0),
            basis: Basis::from_cols(v3(f, 3), v3(f, 6), v3(f, 9)),
            half: [f[12], f[13], f[14]],
            spacing_m: f[15],
            rock_m: f[16],
        }));
        true
    }

    /// How many asteroid fields the brains know (a readout).
    #[func]
    fn rock_field_count(&self) -> i64 {
        self.capitals.fields.len() as i64
    }

    /// The numbers every capital brain shares (`TUNING_LEN`, `capitals.json`'s `capital_brain`).
    #[func]
    fn capital_set_tuning(&mut self, n: PackedFloat64Array) -> bool {
        let n = n.as_slice();
        if n.len() != TUNING_LEN {
            godot_error!("ScsSimCore.capital_set_tuning: {} numbers, {TUNING_LEN} wanted", n.len());
            return false;
        }
        self.capitals.tuning = Tuning {
            think_hz: n[0],
            engage_share: n[1],
            approach_mps: n[2],
            arrive_s: n[3],
            sensor_m: n[4],
            screen_min_m: n[5],
            screen_max_m: n[6],
            withdraw_hull: n[7],
            withdraw_reactor: n[8],
            outgunned_ratio: n[9],
            keep_bonus: n[10],
            attitude_margin: n[11],
            launch_m: n[12],
            clear_shot_wait_s: n[13],
            clear_shot_most_m: n[14],
            leave_mps: n[15],
            apart_m: n[16],
            runs: RunTuning {
                fire_from_m: n[17],
                fire_to_m: n[18],
                circle_to_m: n[19],
                dart_s: n[20],
                burst_s: n[21],
                station_dart_s: n[22],
                hauler_dart_s: n[23],
                open_m: n[24],
                replan_s: n[25],
                regroup_m: n[26],
            },
            raiders: crate::prey::Tuning {
                fire_from_m: n[27],
                hold_m: n[28],
                open_m: n[29],
                replan_s: n[30],
                shot_at_s: n[31],
                astern_cos: libm::cos(n[32].to_radians()),
                part_m: n[33],
            },
        };
        true
    }

    /// The brains go by the core's relations as they are now.
    #[func]
    fn capitals_take_relations(&mut self) {
        self.capitals.relations = Arc::clone(&self.relations);
    }

    /// Capital `body` joins (again: its spec is replaced, its memory and helm kept): its helm (`HELM_LEN`), its worth and
    /// doctrine (`BRAIN_LEN`), its mounts (`MOUNT_LEN` each) and subsystem points (`POINT_LEN` each). Returns its stamp (0
    /// when the numbers are short).
    #[func]
    fn capital_add(
        &mut self,
        body: i64,
        helm: PackedFloat64Array,
        brain: PackedFloat64Array,
        mounts: PackedFloat64Array,
        points: PackedFloat64Array,
    ) -> i64 {
        let (h, b, m, p) = (helm.as_slice(), brain.as_slice(), mounts.as_slice(), points.as_slice());
        if h.len() != HELM_LEN || b.len() != BRAIN_LEN || m.len() % MOUNT_LEN != 0 || p.len() % POINT_LEN != 0 {
            godot_error!("ScsSimCore.capital_add: the numbers are short for body {body}");
            return 0;
        }
        let spec = CapitalSpec {
            body,
            helm: HelmSpec {
                gravitic: h[0] != 0.0,
                retros: h[1] == RETROS_FULL,
                weak_retros: h[1] == RETROS_WEAK,
                cap: Capability {
                    a_main: h[2],
                    a_retro: h[3],
                    a_rcs_x: h[4],
                    a_rcs_y: h[5],
                    rate_max: v3(h, 6),
                    alpha_max: v3(h, 9),
                },
            },
            hull_max: b[0],
            value: b[1],
            doctrine: Doctrine {
                threat_w: b[2],
                value_w: b[3],
                cripple: b[4] != 0.0,
            },
            carrier: b[5] != 0.0,
            bow_on: b[6] != 0.0,
            civilian: b[7] != 0.0,
            hunts_m: b[8],
            mounts: m
                .as_chunks::<MOUNT_LEN>()
                .0
                .iter()
                .map(|c| BrainMount {
                    at: v3(c, 0),
                    aim: v3(c, 0),
                    axis: crate::v3::normalized(v3(c, 3)),
                    cos_half: libm::cos(c[6].to_radians()) as f32,
                    dps: c[7],
                    range_m: c[8],
                    kind: c[9] as u8,
                    role: c[10] as u8,
                    works: c[11] != 0.0,
                    dry: c[11] == MOUNT_DRY,
                })
                .collect(),
            points: p
                .as_chunks::<POINT_LEN>()
                .0
                .iter()
                .map(|c| BrainPoint {
                    at: v3(c, 0),
                    aim: v3(c, 0),
                    kind: c[3] as u8,
                    works: c[4] != 0.0,
                    half: v3(c, 5),
                })
                .collect(),
            solid: false,
        };
        let stamp = self.capitals.new_stamp();
        let t = &mut self.capitals;
        match t.index_of(body) {
            Some(i) => {
                let row = &mut t.rows[i];
                row.entry.stamp = stamp;
                row.entry.spec = Arc::new(spec);
                row.entry.memory.bearings.clear();
            }
            None => {
                // Its place in the stagger: how many capitals were there before it (the same in every run).
                let ordinal = t.rows.len() as i64;
                t.rows.push(Row {
                    entry: Entry {
                        stamp,
                        ordinal,
                        age: 0,
                        spec: Arc::new(spec),
                        status: Status::default(),
                        memory: Memory::default(),
                        helm: Helm {
                            level: true,
                            ..Default::default()
                        },
                    },
                    order: 0,
                    order_aim: None,
                    ordered: false,
                    drift: false,
                    changes: 0,
                });
            }
        }
        i64::from(stamp)
    }

    /// Capital `body` leaves; an answer still out for it is dropped at the join.
    #[func]
    fn capital_remove(&mut self, body: i64) {
        if let Some(i) = self.capitals.index_of(body) {
            self.capitals.rows.remove(i);
        }
    }

    #[func]
    fn capital_count(&self) -> i64 {
        self.capitals.rows.len() as i64
    }

    /// Orders for `body`'s helm: its bow toward `heading` (World; zero holds it) and `velocity` held (World frame). From now
    /// its brain no longer steers (Hold) until `capital_release`. `close_in`: the course leads close to a station on purpose, so
    /// the ship does not steer round one.
    #[func]
    fn capital_set_course(&mut self, body: i64, heading: Vector3, velocity: Vector3, close_in: bool) {
        if let Some(i) = self.capitals.index_of(body) {
            let row = &mut self.capitals.rows[i];
            row.entry.status.mode = MODE_HELD;
            row.entry.status.close_in = close_in;
            row.entry.status.line = None;
            row.entry.helm.steady = false;
            row.entry.helm.up = Vector3::ZERO;
            row.entry.helm.heading = if crate::v3::length_squared(heading) > 1e-12 {
                crate::v3::normalized(heading)
            } else {
                Vector3::ZERO
            };
            row.entry.helm.velocity = velocity;
        }
    }

    /// `body` flies its course in line `line` (any id, one for the fleet that runs in): the first ship of the line looks out for the
    /// civilians in the way of all (`capital_line_way`). `told` is the velocity it is to fly when nobody is (World frame); its course has the
    /// line's way in it already. `brakes`: it slows down for its enemy, and may turn about to. Told again with every `capital_set_course`.
    #[func]
    fn capital_set_line(&mut self, body: i64, line: i64, told: Vector3, brakes: bool) {
        if let Some(i) = self.capitals.index_of(body) {
            let entry = &mut self.capitals.rows[i].entry;
            entry.status.line = Some(Line { id: line, told, brakes });
            entry.helm.steady = holds_bow(crate::v3::sub(entry.helm.velocity, told), entry.helm.heading, brakes);
        }
    }

    /// What every ship of line `line` adds to the velocity it is told, to keep the line clear of civilians (World axes, m/s); zero with
    /// nobody in the way.
    #[func]
    fn capital_line_way(&self, line: i64) -> Vector3 {
        let of_it = |r: &&Row| r.entry.status.line.is_some_and(|l| l.id == line);
        let ways = self.capitals.rows.iter().filter(of_it).filter_map(|r| r.entry.memory.gives_way);
        ways.map(|way| way.by()).next().unwrap_or(Vector3::ZERO)
    }

    /// The helm's velocity alone, its heading and mode kept (a ship back from the tier with its cruise).
    #[func]
    fn capital_set_helm_velocity(&mut self, body: i64, velocity: Vector3) {
        if let Some(i) = self.capitals.index_of(body) {
            self.capitals.rows[i].entry.helm.velocity = velocity;
        }
    }

    /// Capital `body`'s tier row is steered live by its helm from now on (M10-T16), flown with tier type `type_ix` (its
    /// thrusters, `tier_register_type`) and its assist on. False when it has no tier row or the type is unknown.
    #[func]
    fn capital_tier_helm(&mut self, body: i64, type_ix: i64) -> bool {
        let (Some(i), Ok(ty)) = (self.tier.index_of(body), u32::try_from(type_ix)) else {
            return false;
        };
        if ty as usize >= self.tier_types.len() || self.capitals.index_of(body).is_none() {
            return false;
        }
        self.tier.type_ix[i] = ty;
        self.tier.helmed[i] = true;
        self.tier.assist_on[i] = true;
        true
    }

    /// Capital `body` keeps the place at universe `x, y, z`, lying as `basis` when it faces nothing (`capital_helm::post`): from now on it
    /// goes nowhere else.
    #[func]
    fn capital_set_post(&mut self, body: i64, x: f64, y: f64, z: f64, basis: Basis) {
        if let Some(i) = self.capitals.index_of(body) {
            let helm = &mut self.capitals.rows[i].entry.helm;
            let post = Post::new([x, y, z], &basis);
            (helm.post, helm.heading, helm.up) = (Some(post), post.heading, post.up);
        }
    }

    /// Capital `body`, on a post, rolls to bring the launchers that turn about `axis` (its own frame) to bear as it comes round
    /// (`capital_brain::on_post`).
    #[func]
    fn capital_post_rolls(&mut self, body: i64, axis: Vector3) {
        if let Some(post) = self.capitals.index_of(body).and_then(|i| self.capitals.rows[i].entry.helm.post.as_mut()) {
            post.turns_about = (axis.length() > 0.5).then(|| axis.normalized());
        }
    }

    /// Capital `body`, on a post, has guns that turn all round by themselves and tilt `tilt_deg` up and down: its hull only leans for the rest.
    #[func]
    fn capital_set_post_lean(&mut self, body: i64, tilt_deg: f64) {
        if let Some(post) = self.capitals.index_of(body).and_then(|i| self.capitals.rows[i].entry.helm.post.as_mut()) {
            post.guns_tilt = Some(tilt_deg.clamp(0.0, 90.0).to_radians());
        }
    }

    /// How far capital `body` is from its place, m; -1 for a hull that keeps none.
    #[func]
    fn capital_off_post_m(&self, body: i64) -> f64 {
        let post = self.capitals.index_of(body).and_then(|i| self.capitals.rows[i].entry.helm.post);
        let at = match self.tier.index_of(body) {
            Some(i) => Some(self.tier.positions[i]),
            None => usize::try_from(self.row_of_id(body)).ok().and_then(|r| self.rows.positions.get(r).copied()),
        };
        post.zip(at).map_or(-1.0, |(p, at)| f64::from(crate::v3::length(p.way(at, to_game(self.frame.origin())))))
    }

    /// `body`'s brain steers again.
    #[func]
    fn capital_release(&mut self, body: i64) {
        if let Some(i) = self.capitals.index_of(body) {
            let status = &mut self.capitals.rows[i].entry.status;
            (status.mode, status.line) = (MODE_AUTO, None);
        }
    }

    /// Capital `body` drifts from now on (near and far): no command from its helm or its pilot and no assist, until told
    /// otherwise. Its course, orders and brain go on, and it takes them up again.
    #[func]
    fn capital_set_drift(&mut self, body: i64, on: bool) {
        if let Some(i) = self.capitals.index_of(body) {
            self.capitals.rows[i].drift = on;
        }
        if !on && let Some(i) = self.tier.index_of(body).filter(|&i| self.tier.helmed[i]) {
            self.tier.assist_on[i] = true;
        }
    }

    /// Capital `body` is whole again: a withdrawal its damage began is over. An answer thought before is dropped.
    #[func]
    fn capital_repaired(&mut self, body: i64) {
        let stamp = self.capitals.new_stamp();
        if let Some(i) = self.capitals.index_of(body) {
            let entry = &mut self.capitals.rows[i].entry;
            entry.memory.leaving = false;
            entry.status.break_off = false;
            entry.stamp = stamp;
        }
    }

    /// Capital `body` forgets the course from before its fight: it was told to rest where it is, and does so again after its next one. An
    /// answer thought before is dropped.
    #[func]
    fn capital_forget_course(&mut self, body: i64) {
        let stamp = self.capitals.new_stamp();
        if let Some(i) = self.capitals.index_of(body) {
            let entry = &mut self.capitals.rows[i].entry;
            entry.memory.cruise = None;
            entry.stamp = stamp;
        }
    }

    /// What changed for `body` (per event): the reactor's share, its live and total main engines, the charge it escorts
    /// (0 none).
    #[func]
    fn capital_set_status(&mut self, body: i64, reactor: f64, engines_live: i64, engines_total: i64, charge: i64) {
        if let Some(i) = self.capitals.index_of(body) {
            let s = &mut self.capitals.rows[i].entry.status;
            s.reactor = reactor;
            s.engines_live = engines_live.max(0) as u32;
            s.engines_total = engines_total.max(0) as u32;
            s.charge = charge;
        }
    }

    /// The player's orders for `body` (M10-T77, Q101): `target` the body to attack (0 none) with `part` the kind of part to aim
    /// at there (`capital_brain::PART_*`, 0 its own aim), `attack` whether it takes the hostile nearest to itself while that
    /// target is none or not hostile, and `out` a jump out (it withdraws as its brain would, asking for an exit).
    #[func]
    fn capital_set_orders(&mut self, body: i64, target: i64, part: i64, attack: bool, out: bool) {
        if let Some(i) = self.capitals.index_of(body) {
            let s = &mut self.capitals.rows[i].entry.status;
            s.ordered = target.max(0);
            s.ordered_part = u8::try_from(part).unwrap_or(0);
            s.ordered_attack = attack;
            s.ordered_out = out;
        }
    }

    /// `body` came off the racks of `carrier` (0: no more) and keeps out of the ball that one's hull can sweep: the middle of its box
    /// in its own frame, and half the box.
    #[func]
    fn capital_set_carrier(&mut self, body: i64, carrier: i64, middle: Vector3, half: Vector3) {
        if let Some(i) = self.capitals.index_of(body) {
            let hull = crate::off_hull::Hull::new(middle, half);
            self.capitals.rows[i].entry.status.carrier = crate::capital_brain::own_carrier::Own { body: carrier, hull };
        }
    }

    /// Whether `body`'s captain breaks off its fight, and how fast it runs, m/s (`CapitalRetreat`).
    #[func]
    fn capital_set_retreat(&mut self, body: i64, break_off: bool, run_mps: f64) {
        if let Some(i) = self.capitals.index_of(body) {
            let s = &mut self.capitals.rows[i].entry.status;
            s.break_off = break_off;
            s.run_mps = run_mps.max(1.0);
        }
    }

    /// Where to aim to hit each of `body`'s mounts and points (its frame), in `capital_add`'s order: solid hull (`solid_points`).
    /// Until it is told, their own places. `solid`: its very middle lies in thick hull.
    #[func]
    fn capital_set_aims(&mut self, body: i64, mounts: PackedVector3Array, points: PackedVector3Array, solid: bool) {
        let Some(i) = self.capitals.index_of(body) else {
            return;
        };
        let spec = Arc::make_mut(&mut self.capitals.rows[i].entry.spec);
        spec.solid = solid;
        for (m, &aim) in spec.mounts.iter_mut().zip(mounts.as_slice()) {
            m.aim = aim;
        }
        for (p, &aim) in spec.points.iter_mut().zip(points.as_slice()) {
            p.aim = aim;
        }
    }

    /// Which of `body`'s mounts and points still work, one byte each in `capital_add`'s order (a mount: 2 for one with no round left).
    #[func]
    fn capital_set_works(&mut self, body: i64, mounts: PackedByteArray, points: PackedByteArray) {
        let Some(i) = self.capitals.index_of(body) else {
            return;
        };
        let spec = Arc::make_mut(&mut self.capitals.rows[i].entry.spec);
        for (m, &w) in spec.mounts.iter_mut().zip(mounts.as_slice()) {
            m.works = w != 0;
            m.dry = f64::from(w) == MOUNT_DRY;
        }
        for (p, &w) in spec.points.iter_mut().zip(points.as_slice()) {
            p.works = w != 0;
        }
    }

    /// The withdraw's exit for `body`: `kind` 1 found (at universe `x, y, z`), 2 none (it fights on), 3 its own point ahead
    /// of its bow (it runs through to `x, y, z`), 0 not asked yet.
    #[func]
    fn capital_set_exit(&mut self, body: i64, kind: i64, x: f64, y: f64, z: f64) {
        let stamp = self.capitals.new_stamp();
        if let Some(i) = self.capitals.index_of(body) {
            let row = &mut self.capitals.rows[i];
            row.entry.status.exit = match kind {
                1 => EXIT_FOUND,
                2 => EXIT_NONE,
                3 => EXIT_AHEAD,
                _ => EXIT_UNKNOWN,
            };
            row.entry.status.exit_at = [x, y, z];
            if kind == 0 {
                row.entry.memory.withdraw_asked = false;
                row.entry.stamp = stamp; // an answer still out remembers it as asked
            }
        }
    }

    /// Whether a station, a capital's wreck or a jumpgate's arm comes within `wide` of the straight way from `from` to `to`, m (World).
    #[func]
    fn capital_way_taken(&self, from: Vector3, to: Vector3, wide: f64) -> bool {
        crate::capital_brain::stations::on_way(&self.rows, &|b| self.row_for_kernel(b), &self.gates.rows(), from, to, wide)
    }

    /// This tick's helm commands for `bodies`, `states` holding each ship's basis columns and velocity (4 vectors, World):
    /// `[scalars, vectors, flags]` in the flight batch's command layout (the assist and propellant on), and each helm's
    /// velocity (what `cruise_velocity` mirrors). A body with no helm gets an empty command.
    #[func]
    fn capital_helm_commands(&mut self, bodies: PackedInt64Array, states: PackedVector3Array) -> VarArray {
        let started = std::time::Instant::now();
        let (b, s) = (bodies.as_slice(), states.as_slice());
        let n = b.len().min(s.len() / 4);
        let mut scalars = PackedFloat64Array::new();
        let mut vectors = PackedVector3Array::new();
        let mut flags = PackedByteArray::new();
        let mut velocities = PackedVector3Array::new();
        scalars.resize(n * CMD_SCALARS);
        vectors.resize(n * CMD_VECTORS);
        flags.resize(n * CMD_FLAGS);
        velocities.resize(n);
        let (rest, origin) = (self.frame_rest().velocity, to_game(self.frame.origin()));
        {
            let (sc, ve, fl, vel) =
                (scalars.as_mut_slice(), vectors.as_mut_slice(), flags.as_mut_slice(), velocities.as_mut_slice());
            for k in 0..n {
                fl[k * CMD_FLAGS + 2] = 1;
                fl[k * CMD_FLAGS + 3] = 1;
                let Some(i) = self.capitals.index_of(b[k]) else {
                    continue;
                };
                let row = &mut self.capitals.rows[i];
                row.entry.age += 1;
                row.entry.helm.expire(row.entry.age);
                if row.entry.helm.post.is_some()
                    && let Some(&at) = usize::try_from(self.row_of_id(b[k])).ok().and_then(|r| self.rows.positions.get(r))
                {
                    let row = &mut self.capitals.rows[i];
                    row.entry.helm.keep_post(&row.entry.spec.helm, at, origin, rest);
                }
                let row = &mut self.capitals.rows[i];
                vel[k] = row.entry.helm.velocity;
                if row.drift {
                    fl[k * CMD_FLAGS + 2] = 0; // the assist would hold it still
                    continue;
                }
                let basis = Basis::from_cols(s[4 * k], s[4 * k + 1], s[4 * k + 2]);
                let cmd = ch::command(&row.entry.spec.helm, &mut row.entry.helm, &basis, s[4 * k + 3]);
                sc[k * CMD_SCALARS] = cmd.main_right;
                sc[k * CMD_SCALARS + 1] = cmd.main_left;
                sc[k * CMD_SCALARS + 2] = cmd.retro_right;
                sc[k * CMD_SCALARS + 3] = cmd.retro_left;
                ve[k * CMD_VECTORS] = Vector3::new(cmd.strafe_x, cmd.strafe_y, 0.0);
                ve[k * CMD_VECTORS + 1] = cmd.rot;
                fl[k * CMD_FLAGS] = u8::from(cmd.brake);
            }
        }
        let mut out = VarArray::new();
        out.push(&scalars.to_variant());
        out.push(&vectors.to_variant());
        out.push(&flags.to_variant());
        out.push(&velocities.to_variant());
        let t = &mut self.capitals;
        t.helm_calls += 1;
        t.helm_ships += n as i64;
        t.helm_ns += started.elapsed().as_nanos() as u64;
        out
    }

    /// `body`'s helm: `[heading, velocity, flipping, gravitic, detouring]` (detouring: it flies round rocks), empty without one.
    #[func]
    fn capital_helm_state(&self, body: i64) -> VarArray {
        let mut out = VarArray::new();
        if let Some(i) = self.capitals.index_of(body) {
            let row = &self.capitals.rows[i];
            out.push(&row.entry.helm.heading.to_variant());
            out.push(&row.entry.helm.velocity.to_variant());
            out.push(&row.entry.helm.flipping.to_variant());
            out.push(&row.entry.spec.helm.gravitic.to_variant());
            out.push(&row.entry.helm.detour.is_some().to_variant());
        }
        out
    }

    /// A helm command for a hull of `helm` numbers (`HELM_LEN`) told `heading` and `velocity`, mid-flip or not, at `basis`
    /// moving at `current`: main l/r, retro l/r, strafe x/y, rot x/y/z, flipping after (the parity test's probe).
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn capital_helm_probe(
        helm: PackedFloat64Array,
        heading: Vector3,
        velocity: Vector3,
        flipping: bool,
        basis: Basis,
        current: Vector3,
    ) -> PackedFloat64Array {
        let h = helm.as_slice();
        if h.len() != HELM_LEN {
            return PackedFloat64Array::new();
        }
        let spec = HelmSpec {
            gravitic: h[0] != 0.0,
            retros: h[1] == RETROS_FULL,
            weak_retros: h[1] == RETROS_WEAK,
            cap: Capability {
                a_main: h[2],
                a_retro: h[3],
                a_rcs_x: h[4],
                a_rcs_y: h[5],
                rate_max: v3(h, 6),
                alpha_max: v3(h, 9),
            },
        };
        let mut state = Helm {
            heading,
            velocity,
            up: Vector3::ZERO,
            level: false,
            flipping,
            ..Default::default()
        };
        let c = ch::command(&spec, &mut state, &basis, current);
        PackedFloat64Array::from(
            [
                c.main_left,
                c.main_right,
                c.retro_left,
                c.retro_right,
                f64::from(c.strafe_x),
                f64::from(c.strafe_y),
                f64::from(c.rot.x),
                f64::from(c.rot.y),
                f64::from(c.rot.z),
                if state.flipping { 1.0 } else { 0.0 },
            ]
            .as_slice(),
        )
    }

    /// `body`'s brain as the console and tests read it: `[state, target body, aim (or null), attitude, thinks, mode, exit,
    /// withdraw asked, order body, hostile fighters and warships within its launch reach, the player's ordered
    /// target, its part, jump out and attack (M10-T77), its move for a clear shot (m left, 0 none; whether its bow turns onto it),
    /// whether its damage sent it out for good (`Memory::leaving`), whether it drifts, how far off a target in plain sight it fights from, m]`;
    /// empty without one.
    #[func]
    fn capital_brain_state(&self, body: i64) -> VarArray {
        let mut out = VarArray::new();
        if let Some(i) = self.capitals.index_of(body) {
            let row = &self.capitals.rows[i];
            let m = &row.entry.memory;
            out.push(&GString::from(STATE_NAMES[usize::from(m.state).min(STATE_NAMES.len() - 1)]).to_variant());
            out.push(&m.target.to_variant());
            out.push(&m.aim.map_or(Variant::nil(), |a| a.to_variant()));
            out.push(&i64::from(m.attitude).to_variant());
            out.push(&m.thinks.to_variant());
            out.push(&i64::from(row.entry.status.mode == MODE_HELD).to_variant());
            out.push(&i64::from(row.entry.status.exit).to_variant());
            out.push(&m.withdraw_asked.to_variant());
            out.push(&row.order.to_variant());
            out.push(&i64::from(m.threat_fighters).to_variant());
            out.push(&i64::from(m.threat_warships).to_variant());
            out.push(&row.entry.status.ordered.to_variant());
            out.push(&i64::from(row.entry.status.ordered_part).to_variant());
            out.push(&row.entry.status.ordered_out.to_variant());
            out.push(&row.entry.status.ordered_attack.to_variant());
            out.push(&m.clear.left_m.max(0.0).to_variant());
            out.push(&(m.clear.left_m > 0.0 && m.clear.turned).to_variant());
            out.push(&m.leaving.to_variant());
            out.push(&row.drift.to_variant());
            out.push(&self.capitals.tuning.gun_stand_m(&row.entry.spec).to_variant());
        }
        out
    }

    /// What GDScript is yet to hear since the last call: `[bodies, order targets, aims, flags, threat fighters, threat
    /// warships]`, one entry per capital with a change (flags: 1 its order changed, 2 it has an aim point, 4 it wants an exit
    /// to withdraw through, 8 a carrier's count of hostiles within its launch reach changed, 16 its target is one it was
    /// ordered onto).
    #[func]
    fn capital_take_changes(&mut self) -> VarArray {
        let mut bodies = PackedInt64Array::new();
        let mut targets = PackedInt64Array::new();
        let mut aims = PackedVector3Array::new();
        let mut flags = PackedByteArray::new();
        let mut fighters = PackedInt32Array::new();
        let mut warships = PackedInt32Array::new();
        for row in &mut self.capitals.rows {
            if row.changes == 0 {
                continue;
            }
            bodies.push(row.entry.spec.body);
            targets.push(row.order);
            aims.push(row.order_aim.unwrap_or(Vector3::ZERO));
            let mut f = 0u8;
            if row.changes & EVENT_ORDER != 0 {
                f |= 1;
            }
            if row.order_aim.is_some() {
                f |= 2;
            }
            if row.changes & EVENT_WITHDRAW != 0 {
                f |= 4;
            }
            if row.changes & EVENT_THREAT != 0 {
                f |= 8;
            }
            if row.ordered {
                f |= 16;
            }
            flags.push(f);
            fighters.push(row.entry.memory.threat_fighters as i32);
            warships.push(row.entry.memory.threat_warships as i32);
            row.changes = 0;
        }
        let mut out = VarArray::new();
        out.push(&bodies.to_variant());
        out.push(&targets.to_variant());
        out.push(&aims.to_variant());
        out.push(&flags.to_variant());
        out.push(&fighters.to_variant());
        out.push(&warships.to_variant());
        out
    }

    /// Readouts so far: answers applied, answers dropped as stale, jobs that thought, thinks, their time (ns), helm calls,
    /// helms stepped, their time (ns, the packing included).
    #[func]
    fn capital_readouts(&self) -> PackedInt64Array {
        let t = &self.capitals;
        PackedInt64Array::from(
            [
                t.answers_applied,
                t.answers_stale,
                t.think_jobs,
                t.thinks,
                t.think_ns as i64,
                t.helm_calls,
                t.helm_ships,
                t.helm_ns as i64,
            ]
            .as_slice(),
        )
    }

    /// A digest of every capital's brain and helm (state, target's row, aim, attitude, heading, velocity, flip, order's row),
    /// for the threads test.
    #[func]
    fn capital_digest(&self) -> i64 {
        let mut h: u64 = 0xcbf2_9ce4_8422_2325;
        let mut word = |w: u64| {
            for b in w.to_le_bytes() {
                h ^= u64::from(b);
                h = h.wrapping_mul(0x0000_0100_0000_01b3);
            }
        };
        for row in &self.capitals.rows {
            let m = &row.entry.memory;
            word(u64::from(m.state));
            word(self.row_of_id(m.target) as u64);
            word(self.row_of_id(row.order) as u64);
            let (detour_heading, detour_velocity) = row.entry.helm.detour.unwrap_or((Vector3::ZERO, Vector3::ZERO));
            for v in [m.aim.unwrap_or(Vector3::ZERO), row.entry.helm.heading, row.entry.helm.velocity, detour_heading, detour_velocity] {
                for c in [v.x, v.y, v.z] {
                    word(u64::from(c.to_bits()));
                }
            }
            word(u64::from(m.attitude));
            word(u64::from(row.entry.helm.flipping));
            word(m.thinks as u64);
            word(u64::from(m.clear.held) | (u64::from(m.clear.tries) << 32));
            word(m.clear.left_m.to_bits());
            word(u64::from(m.threat_fighters) | (u64::from(m.threat_warships) << 32));
        }
        h as i64
    }
}
