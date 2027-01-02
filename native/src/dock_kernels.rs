// A carrier's docking (M10-T19, docs/architecture.md 19.18): how its fighters leave a cradle, fly back to one and are drawn
// in onto it. Engine-free (test_sim_core reads this file): plain numbers in, plain numbers out, no statics, and a row's
// result depends on that row alone, so any split across threads gives the same answer. The shell (`dock_rows.rs`) keeps
// the rows for GDScript, which owns the ships.
//
// Everything about a cradle is in the carrier's frame: where the fighter rests (`position`, on the pad), how it sits
// (`basis`: its nose along -Z, its back along +Y, straight out from the carrier's axis), and how far out along +Y its
// approach point lies. A fighter is in one of three phases:
//
// * LAUNCH: pushed straight out from the pad, faster and faster, for `LAUNCH_S`; then it is released with that speed.
// * RETURN: it flies itself. The kernel gives the velocity to hold: round the carrier at a safe radius until the cradle's
//   side is in view, then to the approach point, slowing so it arrives nearly at rest against the carrier.
// * CAPTURE: from the approach point the cradle draws it in to the pad for `CAPTURE_S`; then it is docked.
//
// M10-T17: a bay of a capital carrier is a row too (`Row::bay`). Its fighter sits in the hall facing out of the mouth, and its
// launch runs along the bay's `out_axis` (not up off a pad) far enough to clear the mouth, at the cradle's acceleration. A bay
// with a lift (the Nova's hidden elevator) adds three phases: LIFT carries the fighter up from the hangar deck to the bay's floor
// before its launch; after a capture it waits on the floor (HOLD) until the lift is ready, and LOWER takes it down.
//
// A bay's launch may end in a run out (CLEAR): past the mouth the fighter flies on along its own way out of the lane before its
// pilot takes it, so one that turns straight away is not in the way of the next. A returning fighter told to hold (`Row::hold`)
// flies to that place and stops there; once cleared it joins its lane's axis ahead of the mouth and comes in along it.
//
// A bay's lane may bend once (`lane.rs`, `Row::bend`: the Victory's, which dips over its chin and under its bow): a launch and a
// capture follow it, turning with it, and everything out past the approach point goes by the way it has there. A fighter may also stand
// beside its lane (`Row::stand`): LIFT then brings it over into the lane before its launch, and LOWER back once it is drawn in.
// What lies across a lane is looked for in `ahead.rs`. A rack may pull its warships in (`draw.rs`).
use godot::builtin::{Basis, Vector3};

use crate::v3::{add, col_b, col_c, cross, dot, length, neg, normalized, scale, sub, xform, xform_inv};

pub mod ahead;
pub mod draw;
pub mod lane;
use lane::Bend;

pub const PHASE_LAUNCH: i32 = 0;
pub const PHASE_RETURN: i32 = 1;
pub const PHASE_CAPTURE: i32 = 2;
pub const PHASE_LIFT: i32 = 3;
pub const PHASE_LOWER: i32 = 4;
pub const PHASE_HOLD: i32 = 5;
pub const PHASE_CLEAR: i32 = 6;

pub const EVENT_NONE: i32 = 0;
/// The launch is over: the fighter flies on its own from `Out.position` with `Out.velocity`.
pub const EVENT_RELEASED: i32 = 1;
/// A returning fighter reached its approach point slowly enough: the cradle may take it (`Row::begin_capture`).
pub const EVENT_AT_APPROACH: i32 = 2;
/// The capture is over: the fighter sits on its pad (in a bay with a lift: down on the hangar deck).
pub const EVENT_DOCKED: i32 = 3;
/// The lift reached the bay's floor: the fighter's launch run begins and the lift is free to go down again.
pub const EVENT_LIFTED: i32 = 4;
/// A capture into a bay with a lift is over: the fighter waits on the floor for `Row::begin_lower`.
pub const EVENT_IN_BAY: i32 = 5;
/// The push of a launch with a run out is over: the fighter is past the mouth, under its own engines, and its lane is free.
pub const EVENT_OUT: i32 = 6;

/// A launch: how long the cradle pushes, s, and how far out the fighter is when it lets go, m.
pub const LAUNCH_S: f64 = 2.0;
pub const RELEASE_M: f64 = 30.0;
/// A capture: how long the cradle takes to draw the fighter in, s.
pub const CAPTURE_S: f64 = 4.0;
/// A returning fighter is taken once this near its approach point, m, and this slow against the carrier, m/s.
pub const CAPTURE_RADIUS_M: f64 = 10.0;
pub const CAPTURE_MPS: f64 = 20.0;
/// The fastest a returning fighter closes on the carrier, and the slowest it creeps to its approach point, m/s.
pub const RETURN_MPS: f64 = 220.0;
pub const CREEP_MPS: f64 = 6.0;
/// The share of its braking a returning fighter plans with.
pub const BRAKE_SHARE: f64 = 0.6;
/// A returning fighter heads straight for its approach point once that lies within this angle of it, seen from the
/// carrier's centre (cosine); otherwise it flies round outside the hull first.
pub const DIRECT_COS: f32 = 0.5;
/// The same angle on its way to the point in front of its hold place; the angle about the way out within which it then flies
/// straight to the place, side by side with the others; and how near the place it just closes on it, m.
pub const GATE_COS: f32 = 0.87;
pub const FRONT_COS: f32 = 0.8;
pub const HOLD_NEAR_M: f32 = 45.0;
/// It passes the point in front of its place as if it could still take this far to stop, m.
pub const TURN_IN_M: f64 = 60.0;
/// A bay's lift takes this long to rise or sink its whole travel, s.
pub const LIFT_S: f64 = 4.0;
/// A fighter drawn into a bay enters no faster than this, so a long hall takes longer than a cradle's capture, m/s.
pub const BAY_ENTRY_MPS: f64 = 30.0;
/// A bent lane is flown in along with no harder pull than this, m/s2 (a launch's own), and what a fighter stood beside it at the start is made
/// good over this share of the time.
pub const LANE_MPS2: f64 = 15.0;
pub const SETTLE_SHARE: f64 = 0.4;
/// The speed held on a run out, m/s, and the longest one takes, s (a damaged fighter is let go wherever it is).
pub const RUN_OUT_MPS: f64 = 70.0;
pub const RUN_OUT_MAX_S: f64 = 10.0;
/// The share of its braking a fighter plans its stop at a hold place with: past it lies the hull or the next place.
pub const HOLD_SHARE: f64 = 0.35;
/// A fighter stopping at its hold place closes the last of the way at this share of the distance a second.
pub const HOLD_SETTLE_PER_S: f64 = 0.3;
/// The least braking a fighter plans with beside a carrier under hard thrust, m/s2.
pub const LEAST_BRAKE_MPS2: f64 = 2.0;
/// The fastest a fighter near a carrier that starts to swing round backs away from it, m/s: others stand off beside it.
pub const STAND_OFF_MPS: f64 = 30.0;
/// A cleared fighter joins its lane's axis ahead of its approach point: this many times its distance beside the axis, at most
/// `JOIN_MAX_M` out.
pub const JOIN_SLOPE: f32 = 2.0;
pub const JOIN_MAX_M: f32 = 100.0;
/// Beside a hull that reaches out past the approach point, a fighter farther than this from the axis flies out past the prow
/// before it closes on the lane, m.
pub const PROW_BESIDE_M: f32 = 60.0;
pub const PROW_CLEAR_M: f32 = 20.0;
/// The share of its braking it plans that with, and the share of the way it closes a second at the end.
pub const JOIN_SHARE: f64 = 0.3;
pub const JOIN_SETTLE_PER_S: f64 = 0.8;
/// A fighter under the dock keeps this far from the carrier's other craft, m, and looks this far ahead for them, s; the same in
/// a lane, where others fly or wait close by; and how fast it steps aside at most, m/s.
pub const ROOM_M: f32 = 40.0;
pub const AHEAD_S: f32 = 7.0;
pub const LANE_ROOM_M: f32 = 16.0;
/// Round a carrier with pads they are these, m, and only this near its own lane's axis is a fighter in it: a raider fighter is 35 m across
/// and 16 m long, and the next pad's lane, its fighters in line with this one's, 25 m away.
pub const PAD_ROOM_M: f32 = 60.0;
pub const PAD_LANE_ROOM_M: f32 = 22.0;
pub const PAD_LANE_M: f32 = 12.0;
pub const LANE_AHEAD_S: f32 = 3.0;
pub const SIDESTEP_MPS: f32 = 40.0;
/// A fighter flying home keeps its place behind another that flies the same way within this of its own way, m, at least this fast, m/s: it
/// closes on the place this far behind it, m, no faster than this share of its side thrust can shed (its nose is seldom on its way).
pub const IN_LINE_M: f32 = 25.0;
pub const IN_LINE_MPS: f32 = 10.0;
pub const LINE_GAP_M: f32 = 60.0;
pub const LINE_SHARE: f32 = 0.8;
/// Out of the lanes it closes on no other craft within this, m, faster than it can shed before the two are this far apart, m.
pub const APART_SIGHT_M: f32 = 120.0;
pub const APART_M: f32 = 20.0;
/// Two warships never close on each other faster than this share of the side thrust sheds before they are this share of their room apart (in the
/// column below its own rack, where the next ones hang close by, this), looked for this many times that room off.
pub const APART_SHARE: f32 = 0.3;
pub const APART: f32 = 0.75;
pub const COLUMN_APART: f32 = 0.45;
pub const APART_SIGHT: f32 = 4.0;
/// A warship under the dock flies with its carrier's turning this far out, as a share of the shell's radius, and less and less of it up to
/// the shell, where nothing could keep up. In the column to its own place the next one is this near, as a share of its room.
pub const RIDE_SHARE: f32 = 0.6;
pub const COLUMN_SHARE: f32 = 0.55;

/// The carrier this tick, World frame: its origin, axes, velocity and spin.
#[derive(Clone, Copy)]
pub struct Carrier {
    pub position: Vector3,
    pub basis: Basis,
    pub velocity: Vector3,
    pub spin: Vector3,
    /// It turns too fast for a fighter to stay beside a bay: those coming home stand off instead.
    pub swinging: bool,
    /// What it gains by its own engines, World frame, m/s2: a fighter beside it has that much less to brake with against it.
    pub thrust: Vector3,
}

/// One fighter under the dock's control. `rest` is the point of the fighter (its own frame) that meets the pad; `start`
/// is where a capture began, in the carrier's frame.
#[derive(Clone, Copy)]
pub struct Row {
    pub phase: i32,
    pub age_s: f64,
    pub cradle_position: Vector3,
    pub cradle_basis: Basis,
    pub approach_m: f32,
    pub rest: Vector3,
    pub start_position: Vector3,
    pub start_basis: Basis,
    /// The way a launch leaves and a return comes in, the carrier's frame: a cradle's +Y, a bay's mouth.
    pub out_axis: Vector3,
    /// How far a launch pushes before it lets go, m, and how far below the floor a bay's lift starts, m (0: no lift).
    pub launch_m: f64,
    pub lift_m: f32,
    /// How long this row's capture takes, s (set when it begins).
    pub capture_s: f64,
    pub bay: bool,
    /// The way a launched fighter flies on past the mouth and for how far, m (0: let go at the end of the push).
    pub run_out: Vector3,
    pub run_out_m: f64,
    /// How far it first flies straight on along `out_axis` before it turns that way, m: from under what stands out over the mouth.
    pub straight_m: f64,
    /// What the fighter pushes sideways with, m/s2 (0: as hard as it brakes).
    pub side_mps2: f32,
    /// Where a returning fighter waits to be cleared in, the carrier's frame (none: it flies to its approach point).
    pub hold: Option<Vector3>,
    /// How much further out than the others' way round the hull its own lies, m, so that two on their way from two sides do not meet.
    pub further_m: f32,
    /// How far the hull reaches out past the approach point along the way out, m (0: not at all): a prow beside the lane.
    pub prow_m: f32,
    /// Where the bay's lane turns (none: it is straight).
    pub bend: Option<Bend>,
    /// Where the fighter stands while it is not flying, from its place in the lane, the carrier's frame, m (zero: in the lane).
    pub stand: Vector3,
    /// Something big lies across its way out: a launch not yet in its lane's hall waits there, one past the mouth is let go.
    pub barred: bool,
    /// The craft is a warship that keeps this far from others, m (0: a fighter, with a fighter's rooms).
    pub room_m: f32,
    /// A warship this far out from the carrier's middle along its way out is well under the keel, m (0: it is not told).
    pub keel_m: f32,
    /// The rack pulls its warship in on its way home (none: the ship comes up to it by itself).
    pub draw: Option<draw::Draw>,
}

/// What the row asks for this tick. LAUNCH and CAPTURE: the fighter's pose and velocity (World). RETURN: the velocity to
/// hold (World) in `velocity` and the point it flies to in `position`; `basis` is the docked attitude to turn to.
#[derive(Clone, Copy)]
pub struct Out {
    pub event: i32,
    pub position: Vector3,
    pub basis: Basis,
    pub velocity: Vector3,
}

impl Row {
    pub fn new(phase: i32, cradle_position: Vector3, cradle_basis: Basis, approach_m: f32, rest: Vector3) -> Self {
        Row {
            phase,
            age_s: 0.0,
            cradle_position,
            cradle_basis,
            approach_m,
            rest,
            start_position: Vector3::ZERO,
            start_basis: cradle_basis,
            out_axis: col_b(&cradle_basis),
            launch_m: RELEASE_M,
            lift_m: 0.0,
            capture_s: CAPTURE_S,
            bay: false,
            run_out: Vector3::ZERO,
            run_out_m: 0.0,
            straight_m: 0.0,
            side_mps2: 0.0,
            hold: None,
            further_m: 0.0,
            prow_m: 0.0,
            bend: None,
            stand: Vector3::ZERO,
            barred: false,
            room_m: 0.0,
            keel_m: 0.0,
            draw: None,
        }
    }

    /// A bay's row: the fighter rests at `position` (its floor point, the carrier's frame) with attitude `basis`, leaves along
    /// `out_axis` for `launch_m` and comes back to `approach_m` out along it; a lift starts it `lift_m` below the floor. A
    /// launch with a lift starts in LIFT whatever `phase` asks.
    #[allow(clippy::too_many_arguments)]
    pub fn bay(phase: i32, position: Vector3, basis: Basis, out_axis: Vector3, approach_m: f32, launch_m: f64, lift_m: f32, rest: Vector3) -> Self {
        let mut row = Row::new(phase, position, basis, approach_m, rest);
        row.out_axis = normalized(out_axis);
        row.launch_m = launch_m.max(1.0);
        row.lift_m = lift_m.max(0.0);
        row.bay = true;
        if phase == PHASE_LAUNCH && row.lift_m > 0.0 {
            row.phase = PHASE_LIFT;
        }
        row
    }

    /// The cradle takes the fighter from where it is (the carrier's frame). A bay's long hall is entered at a walk.
    pub fn begin_capture(&mut self, position: Vector3, basis: Basis) {
        self.phase = PHASE_CAPTURE;
        self.age_s = 0.0;
        self.start_position = position;
        self.start_basis = basis;
        self.capture_s = if self.bend.is_some() {
            CAPTURE_S.max((6.0 * f64::from(self.approach_m) / LANE_MPS2).sqrt())
        } else if self.bay {
            CAPTURE_S.max(2.0 * f64::from(length(sub(position, docked_origin(self, 0.0)))) / BAY_ENTRY_MPS)
        } else {
            CAPTURE_S
        };
    }

    /// The rack takes its warship as it comes up to it, moving with `velocity` (the carrier's frame).
    pub fn begin_draw(&mut self, position: Vector3, basis: Basis, velocity: Vector3) {
        self.begin_capture(position, basis);
        if let Some(draw) = &mut self.draw {
            draw.velocity = velocity;
            self.capture_s = draw::draw_s(dot(sub(position, docked_origin(self, 0.0)), self.out_axis), -dot(velocity, self.out_axis));
        }
    }

    /// The lift takes a fighter waiting on the bay's floor down to the hangar deck.
    pub fn begin_lower(&mut self) {
        if self.phase == PHASE_HOLD {
            self.phase = PHASE_LOWER;
            self.age_s = 0.0;
        }
    }

    /// After its push a launch flies straight on for `straight_m`, then along `way` for `distance_m`, before it is let go.
    pub fn set_run_out(&mut self, way: Vector3, distance_m: f64, straight_m: f64) {
        self.straight_m = straight_m.max(0.0);
        self.run_out = normalized(way);
        self.run_out_m = distance_m.max(0.0);
    }

    /// The fighter stands `offset` from its place in the lane: one about to launch comes over from there first.
    pub fn set_stand(&mut self, offset: Vector3) {
        self.stand = offset;
        if self.phase == PHASE_LAUNCH && self.age_s == 0.0 && self.has_stand() {
            self.phase = PHASE_LIFT;
        }
    }

    fn has_stand(&self) -> bool {
        self.stand != Vector3::ZERO
    }

    /// How long this row's launch pushes, s: a longer push at the cradle's acceleration.
    pub fn launch_s(&self) -> f64 {
        LAUNCH_S * (self.launch_m / RELEASE_M).sqrt()
    }
}

/// The fighter's origin in the carrier's frame when it sits `height_m` out from its pad (along its bay's way out).
pub fn docked_origin(row: &Row, height_m: f32) -> Vector3 {
    sub(add(row.cradle_position, scale(row.out_axis, height_m)), xform(&row.cradle_basis, row.rest))
}

/// The fighter's origin while a lift has it `below` its travel under the bay's floor, or it is that share of the way over to its stand.
fn lift_origin(row: &Row, below: f32) -> Vector3 {
    add(sub(docked_origin(row, 0.0), scale(col_b(&row.cradle_basis), row.lift_m * below)), scale(row.stand, below))
}

/// How far up its travel a lift is `age_s` after it set off (0 the deck, 1 the floor), easing in and out.
pub fn lift_share(age_s: f64) -> f64 {
    let t = (age_s / LIFT_S).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// The fighter's origin in the carrier's frame `along_m` out on its lane, the way the lane runs there and how the fighter sits in it.
fn on_lane(row: &Row, along_m: f32) -> (Vector3, Vector3, Basis) {
    match &row.bend {
        None => (docked_origin(row, along_m), row.out_axis, row.cradle_basis),
        Some(bend) => {
            let (offset, turn) = bend.at(row.out_axis, along_m);
            (add(docked_origin(row, 0.0), offset), xform(&turn, row.out_axis), turn * row.cradle_basis)
        }
    }
}

/// The way out of a row's lane at its far end: where it launches to and where it is approached from.
fn far_axis(row: &Row) -> Vector3 {
    row.bend.map_or(row.out_axis, |b| b.way)
}

/// The approach point in the carrier's frame: where a returning fighter is handed to the cradle.
pub fn approach_point(row: &Row) -> Vector3 {
    on_lane(row, row.approach_m).0
}

/// How far out a fighter launching `distance_m` over `time_s` is `age_s` into its launch, and how fast it moves out, m and m/s.
pub fn launch_profile_over(age_s: f64, distance_m: f64, time_s: f64) -> (f64, f64) {
    let t = (age_s / time_s).clamp(0.0, 1.0);
    (distance_m * t * t, 2.0 * distance_m * t / time_s)
}

/// The share of a capture of `time_s` done `age_s` into it: quick at first, settling onto the pad.
pub fn capture_share_over(age_s: f64, time_s: f64) -> f64 {
    let t = (age_s / time_s).clamp(0.0, 1.0);
    1.0 - (1.0 - t) * (1.0 - t)
}

/// Where a fighter on its way in along a bent lane is `age_s` into its capture (the carrier's frame), how it sits and its velocity: from rest
/// to rest, what it stood beside the lane and beside its attitude at the start made good over the first of the way.
fn capture_along(row: &Row) -> (Vector3, Basis, Vector3) {
    let t = (row.age_s / row.capture_s).clamp(0.0, 1.0);
    let done = t * t * (3.0 - 2.0 * t);
    let (at, way, basis) = on_lane(row, (f64::from(row.approach_m) * (1.0 - done)) as f32);
    let left = (1.0 - t / SETTLE_SHARE).max(0.0);
    let off = (left * left * (3.0 - 2.0 * left)) as f32;
    let beside = scale(sub(row.start_position, approach_point(row)), off);
    let speed = 6.0 * t * (1.0 - t) * f64::from(row.approach_m) / row.capture_s;
    (add(at, beside), if off > 0.0 { blend(&row.start_basis, &basis, 1.0 - off) } else { basis }, scale(way, -speed as f32))
}

/// The point in front of hold place `place`, straight out from it at the shell's radius, where its fighter turns in to it.
fn turn_in_point(row: &Row, place: Vector3, shell_m: f32) -> Vector3 {
    let out = far_axis(row);
    let along = dot(place, out);
    let reach = shell_m.max(length(place) + HOLD_NEAR_M) + row.further_m;
    let up = (along * along + reach * reach - dot(place, place)).max(0.0).sqrt() - along;
    add(place, scale(out, up))
}

/// Where a returning fighter at `p` (the carrier's frame) flies to now: its hold place or approach point when that is on its side of
/// the carrier, else a point further round at `shell_m` from the centre, so its way never crosses the hull.
pub fn return_aim(row: &Row, p: Vector3, shell_m: f32) -> Vector3 {
    // To a hold place it comes from in front, down the bay's way out from the shell: the hull lies beside and behind the place.
    let (goal, direct) = match row.hold {
        None => (approach_point(row), DIRECT_COS),
        Some(place) => {
            let rel = sub(p, place);
            // A warship well under the keel has nothing between it and a place that lies there too.
            let under = row.keel_m > 0.0 && dot(p, far_axis(row)).min(dot(place, far_axis(row))) >= row.keel_m;
            if under || dot(rel, far_axis(row)) > FRONT_COS * length(rel) || length(rel) < HOLD_NEAR_M {
                return place;
            }
            (turn_in_point(row, place, shell_m), GATE_COS)
        }
    };
    let goal_dir = normalized(goal);
    let here = normalized(p);
    if length(p) < 1e-3 || dot(here, goal_dir) > direct {
        return goal;
    }
    let mut round = add(here, scale(goal_dir, 0.8));
    if length(round) < 0.2 {
        // Straight across the carrier from the cradle: any way round will do; take the one along the carrier's axis.
        round = add(here, if row.bay { col_b(&row.cradle_basis) } else { col_c(&row.cradle_basis) });
    }
    scale(normalized(round), shell_m.max(length(goal)) + if row.hold.is_none() { row.further_m } else { 0.0 })
}

/// What a fighter that brakes with `brake_mps2` sheds of its speed along `way` (unit) against a carrier that gains `thrust`: overtaken
/// by it, the fighter has to match that first. Never more than `brake_mps2`, and always a little.
pub fn brake_against(brake_mps2: f64, thrust: Vector3, way: Vector3) -> f64 {
    let along = f64::from(dot(thrust, way));
    let across = f64::from(dot(thrust, thrust)) - along * along;
    let left = along + (brake_mps2 * brake_mps2 - across).max(0.0).sqrt();
    left.min(brake_mps2).max(LEAST_BRAKE_MPS2.min(brake_mps2))
}

/// The velocity against the carrier that brings a cleared fighter at `p` (the carrier's frame) in along its lane: onto the axis
/// first, ahead of the approach point while it is beside it, each way slow enough to stop on the line and not swing across it
/// into the next lane. Below or beside a prow it flies out past that first: its way in would lie through the hull.
/// `thrust` is what the carrier gains, in its own frame.
pub fn lane_velocity(row: &Row, p: Vector3, brake_mps2: f64, thrust: Vector3) -> Vector3 {
    let rel = sub(p, approach_point(row));
    let axis = far_axis(row);
    let along = dot(rel, axis);
    let off = sub(rel, scale(axis, along));
    let beside = length(off);
    let round_prow = row.prow_m > 0.0 && beside > PROW_BESIDE_M;
    let ahead = if round_prow {
        row.prow_m + PROW_CLEAR_M
    } else {
        (JOIN_SLOPE * (beside - CAPTURE_RADIUS_M as f32)).clamp(0.0, JOIN_MAX_M)
    };
    let side = if row.side_mps2 > 0.0 { f64::from(row.side_mps2) } else { brake_mps2 };
    let speed = |m: f32, push: f64| (2.0 * JOIN_SHARE * push.max(0.1) * f64::from(m)).sqrt().min(JOIN_SETTLE_PER_S * f64::from(m)) as f32;
    let out = along - ahead;
    let inward = if round_prow && along < row.prow_m { 0.0 } else { speed(beside, side) };
    add(scale(normalized(off), -inward), scale(axis, -out.signum() * speed(out.abs(), brake_against(brake_mps2, thrust, scale(axis, -out.signum())))))
}

/// The speed a returning fighter holds `distance_m` from where it is going, able to shed it with `brake_mps2`.
pub fn return_speed(distance_m: f64, brake_mps2: f64) -> f64 {
    (2.0 * BRAKE_SHARE * brake_mps2.max(0.1) * distance_m)
        .sqrt()
        .clamp(CREEP_MPS, RETURN_MPS)
}

// An attitude part way from `a` to `b`: the nose and the back blended and squared up again.
fn blend(a: &Basis, b: &Basis, t: f32) -> Basis {
    let back = normalized(add(scale(col_c(a), 1.0 - t), scale(col_c(b), t)));
    let up_raw = add(scale(col_b(a), 1.0 - t), scale(col_b(b), t));
    let right = normalized(cross(up_raw, back));
    let up = cross(back, right);
    Basis::from_cols(right, up, back)
}

/// Whether a fighter on its own engines at `p` (the carrier's frame) flies in a lane, out or in, where others fly or wait close by.
pub fn in_lane(row: &Row, p: Vector3) -> bool {
    let (from, axis) = if row.bend.is_some() { (approach_point(row), far_axis(row)) } else { (row.cradle_position, row.out_axis) };
    let rel = sub(p, from);
    let beside = length(sub(rel, scale(axis, dot(rel, axis))));
    row.phase == PHASE_CLEAR || (row.phase == PHASE_RETURN && row.hold.is_none() && beside < if row.bay { ROOM_M } else { PAD_LANE_M })
}

/// The velocity, m/s, to add to that of a fighter at `p` moving with `v` so that it passes the `others` (place, velocity) at
/// least `room_m` away, looking `ahead_s` on: away from where each will be when nearest, more the closer that is. Two on one line go opposite ways.
pub fn sidestep(p: Vector3, v: Vector3, others: &[(Vector3, Vector3)], room_m: f32, ahead_s: f32) -> Vector3 {
    let mut out = Vector3::ZERO;
    for &(q, w) in others {
        let r = sub(q, p);
        let u = sub(w, v);
        let speed2 = dot(u, u);
        let soon = if speed2 > 1e-4 { (-dot(r, u) / speed2).max(0.0) } else { 0.0 };
        if soon > ahead_s {
            continue;
        }
        let miss = add(r, scale(u, soon));
        let d = length(miss);
        if d >= room_m {
            continue;
        }
        let away = if d > 0.5 {
            scale(miss, -1.0 / d)
        } else {
            let beside = cross(r, if r.y.abs() > 0.9 * length(r) { Vector3::new(1.0, 0.0, 0.0) } else { Vector3::new(0.0, 1.0, 0.0) });
            if length(beside) < 1e-3 { continue } else { normalized(beside) }
        };
        out = add(out, scale(away, SIDESTEP_MPS * (1.0 - d / room_m)));
    }
    let most = length(out);
    if most > SIDESTEP_MPS { scale(out, SIDESTEP_MPS / most) } else { out }
}

/// How much of the carrier's turning a craft `far_m` from its middle flies with, 0 to 1: a warship cannot keep up with it far out.
fn ride_share(row: &Row, far_m: f32, shell_m: f32) -> f32 {
    if row.room_m <= 0.0 { 1.0 } else { ((1.0 - far_m / shell_m) / (1.0 - RIDE_SHARE)).clamp(0.0, 1.0) }
}

// Whether a warship at `p` (the carrier's frame) is in the column to its own place, side by side with the next ones.
fn in_column(row: &Row, p: Vector3) -> bool {
    let rel = sub(p, row.hold.unwrap_or_else(|| approach_point(row)));
    length(sub(rel, scale(row.out_axis, dot(rel, row.out_axis)))) < 0.5 * row.room_m
}

/// `wanted`, the velocity `row` asks its fighter at `p` (World) to hold on its way to `aim`, slowed for those of `others` (place, velocity)
/// that fly ahead of it on that way, so that the line coming home never closes up on one that slows down. In a bay's lanes, which lie close
/// side by side, that is the one right ahead; before a pad they only step aside.
pub fn in_line(row: &Row, carrier: &Carrier, p: Vector3, wanted: Vector3, aim: Vector3, brake_mps2: f32, others: &[(Vector3, Vector3)]) -> Vector3 {
    let offset = sub(p, carrier.position);
    let round = if carrier.swinging { Vector3::ZERO } else { cross(carrier.spin, offset) };
    let frame = add(carrier.velocity, round);
    let own = sub(wanted, frame);
    let mps = length(own);
    let lane = in_lane(row, xform_inv(&carrier.basis, offset));
    if row.phase != PHASE_RETURN || mps <= IN_LINE_MPS || (lane && !row.bay) {
        return wanted;
    }
    let way = scale(own, 1.0 / mps);
    let brake = LINE_SHARE * if row.side_mps2 > 0.0 { row.side_mps2 } else { brake_mps2 };
    let far = length(sub(aim, p));
    let (wide_m, gap_m) = if row.room_m > 0.0 { (0.5 * row.room_m, 1.3 * row.room_m) } else { (IN_LINE_M, LINE_GAP_M) };
    let mut most = mps;
    for &(q, w) in others {
        let r = sub(q, p);
        let ahead = dot(r, way);
        if ahead <= 0.0 || ahead > far || dot(r, r) - ahead * ahead > wide_m * wide_m {
            continue;
        }
        let its = dot(sub(w, frame), way);
        if its >= IN_LINE_MPS {
            most = most.min(its + (2.0 * brake * (ahead - gap_m).max(0.0)).sqrt());
        }
    }
    if most < mps { add(frame, scale(way, most)) } else { wanted }
}

/// `wanted`, the velocity `row` asks its fighter at `p` (World, moving with `v`) to hold, with its step aside from the carrier's `others`.
pub fn keep_off(row: &Row, carrier: &Carrier, p: Vector3, v: Vector3, wanted: Vector3, others: &[(Vector3, Vector3)]) -> Vector3 {
    let local = xform_inv(&carrier.basis, sub(p, carrier.position));
    let lane = in_lane(row, local);
    let (room_m, ahead_s) = match (lane, row.bay) {
        _ if row.room_m > 0.0 => (if in_column(row, local) { COLUMN_SHARE * row.room_m } else { row.room_m }, AHEAD_S),
        (true, true) => (LANE_ROOM_M, LANE_AHEAD_S),
        (true, false) => (PAD_LANE_ROOM_M, LANE_AHEAD_S),
        (false, true) => (ROOM_M, AHEAD_S),
        (false, false) => (PAD_ROOM_M, AHEAD_S),
    };
    let wanted = if lane || !carrier.swinging { wanted } else { slowed_apart(row, carrier, p, wanted, others) };
    add(wanted, sidestep(p, v, others, room_m, ahead_s))
}

// `wanted`, the velocity `row` asks its fighter at `p` (World) to hold, slowed on its way for each of the `others` (place, velocity) it would
// close on faster than its side thrust can shed. It never leaves that way for them: its own carrier may lie beside it.
fn slowed_apart(row: &Row, carrier: &Carrier, p: Vector3, wanted: Vector3, others: &[(Vector3, Vector3)]) -> Vector3 {
    let round = if carrier.swinging { Vector3::ZERO } else { cross(carrier.spin, sub(p, carrier.position)) };
    let frame = add(carrier.velocity, round);
    let own = sub(wanted, frame);
    let mut share = 1.0_f32;
    for &(q, w) in others {
        let r = sub(q, p);
        let far = length(r);
        if row.side_mps2 <= 0.0 || !(1.0..APART_SIGHT_M).contains(&far) {
            continue;
        }
        let to = scale(r, 1.0 / far);
        let closes = dot(own, to);
        if closes > 0.0 {
            let most = (2.0 * LINE_SHARE * row.side_mps2 * (far - APART_M).max(0.0)).sqrt();
            share = share.min(((most + dot(sub(w, frame), to)) / closes).clamp(0.0, 1.0));
        }
    }
    if share < 1.0 { add(frame, scale(own, share)) } else { wanted }
}

/// `wanted`, the velocity the warship of `row` at `p` (World) is to hold, without what would bring it nearer to one of the `others` (place,
/// velocity) than it can still stop: it is longer than the room between two racks, and steers too slowly to step aside at the last moment.
pub fn hold_apart(row: &Row, carrier: &Carrier, p: Vector3, wanted: Vector3, others: &[(Vector3, Vector3)]) -> Vector3 {
    let column = in_column(row, xform_inv(&carrier.basis, sub(p, carrier.position)));
    let apart_m = row.room_m * if column { COLUMN_APART } else { APART };
    let mut out = wanted;
    for &(q, w) in others {
        let r = sub(q, p);
        let far = length(r);
        if !(1.0..APART_SIGHT * row.room_m).contains(&far) {
            continue;
        }
        let to = scale(r, 1.0 / far);
        let most = (2.0 * APART_SHARE * row.side_mps2 * (far - apart_m).max(0.0)).sqrt();
        let closes = dot(sub(out, w), to);
        if closes > most {
            out = sub(out, scale(to, closes - most));
        }
    }
    out
}

/// One tick of one row. `position` and `velocity` are the fighter's (World); `brake_mps2` is what it can brake with;
/// `shell_m` is the radius a returning fighter keeps from the carrier's centre while it flies round.
pub fn step_row(row: &mut Row, carrier: &Carrier, position: Vector3, velocity: Vector3, brake_mps2: f32, shell_m: f32, delta: f64) -> Out {
    let attitude = carrier.basis * row.cradle_basis;
    let ride = |offset: Vector3| add(carrier.velocity, cross(carrier.spin, offset));
    match row.phase {
        PHASE_LIFT | PHASE_LOWER => {
            row.age_s += delta;
            let share = lift_share(row.age_s);
            let up = if row.phase == PHASE_LIFT { share } else { 1.0 - share };
            let offset = xform(&carrier.basis, lift_origin(row, 1.0 - up as f32));
            // The lift's speed: the ease's slope over its travel.
            let t = (row.age_s / LIFT_S).clamp(0.0, 1.0);
            let slope = (6.0 * t * (1.0 - t) / LIFT_S) as f32;
            let slope = if row.phase == PHASE_LIFT { slope } else { -slope };
            let climb = add(scale(xform(&carrier.basis, col_b(&row.cradle_basis)), slope * row.lift_m), scale(xform(&carrier.basis, row.stand), -slope));
            let done = row.age_s >= LIFT_S && !(row.phase == PHASE_LIFT && row.barred);
            let event = match (done, row.phase) {
                (true, PHASE_LIFT) if row.lift_m > 0.0 => EVENT_LIFTED,
                (true, PHASE_LIFT) => EVENT_NONE,
                (true, _) => EVENT_DOCKED,
                _ => EVENT_NONE,
            };
            if done && row.phase == PHASE_LIFT {
                row.phase = PHASE_LAUNCH;
                row.age_s = 0.0;
            }
            Out {
                event,
                position: add(carrier.position, offset),
                basis: attitude,
                velocity: add(ride(offset), climb),
            }
        }
        PHASE_HOLD => {
            row.age_s += delta;
            let offset = xform(&carrier.basis, docked_origin(row, 0.0));
            Out {
                event: EVENT_NONE,
                position: add(carrier.position, offset),
                basis: attitude,
                velocity: ride(offset),
            }
        }
        PHASE_LAUNCH => {
            row.age_s += delta;
            let time_s = row.launch_s();
            let (height, speed) = launch_profile_over(row.age_s, row.launch_m, time_s);
            let (local, way, sits) = on_lane(row, height as f32);
            let offset = xform(&carrier.basis, local);
            let event = match (row.age_s >= time_s, row.run_out_m > 0.0) {
                (true, true) => EVENT_OUT,
                (true, false) => EVENT_RELEASED,
                _ => EVENT_NONE,
            };
            if event == EVENT_OUT {
                row.phase = PHASE_CLEAR;
                row.age_s = 0.0;
            }
            Out {
                event,
                position: add(carrier.position, offset),
                basis: if row.bend.is_some() { carrier.basis * sits } else { attitude },
                velocity: add(add(carrier.velocity, cross(carrier.spin, offset)), scale(xform(&carrier.basis, way), speed as f32)),
            }
        }
        PHASE_CAPTURE => {
            row.age_s += delta;
            let (local, sits, speed) = if row.bend.is_some() {
                capture_along(row)
            } else if row.draw.is_some() {
                draw::drawn_in(row)
            } else {
                let share = capture_share_over(row.age_s, row.capture_s) as f32;
                let local = add(scale(row.start_position, 1.0 - share), scale(docked_origin(row, 0.0), share));
                (local, blend(&row.start_basis, &row.cradle_basis, share), Vector3::ZERO)
            };
            let offset = xform(&carrier.basis, local);
            let done = row.age_s >= row.capture_s;
            let lifted = row.lift_m > 0.0;
            if done && lifted {
                // Into the bay: it waits on the floor for the lift.
                row.phase = PHASE_HOLD;
                row.age_s = 0.0;
            }
            let stands = row.has_stand() && !lifted;
            if done && stands {
                row.phase = PHASE_LOWER;
                row.age_s = 0.0;
            }
            Out {
                event: match (done, lifted) {
                    (true, true) => EVENT_IN_BAY,
                    (true, false) if !stands => EVENT_DOCKED,
                    _ => EVENT_NONE,
                },
                position: add(carrier.position, offset),
                basis: carrier.basis * sits,
                velocity: add(add(carrier.velocity, cross(carrier.spin, offset)), xform(&carrier.basis, speed)),
            }
        }
        PHASE_CLEAR => {
            row.age_s += delta;
            let offset = sub(position, carrier.position);
            let gone = sub(xform_inv(&carrier.basis, offset), on_lane(row, row.launch_m as f32).0);
            let straight = row.straight_m > 0.0 && f64::from(dot(gone, row.out_axis)) < row.straight_m;
            let run = dot(sub(gone, scale(row.out_axis, row.straight_m as f32)), row.run_out);
            let way = xform(&carrier.basis, if straight { row.out_axis } else { row.run_out });
            let longest_s = RUN_OUT_MAX_S + row.straight_m / RUN_OUT_MPS;
            let back = neg(way);
            let right = normalized(cross(col_b(&attitude), back));
            Out {
                event: if row.barred || (!straight && f64::from(run) >= row.run_out_m) || row.age_s >= longest_s { EVENT_RELEASED } else { EVENT_NONE },
                position,
                basis: Basis::from_cols(right, cross(back, right), back),
                velocity: add(if carrier.swinging { carrier.velocity } else { ride(offset) }, scale(way, RUN_OUT_MPS as f32)),
            }
        }
        _ if carrier.swinging && ride_share(row, length(sub(position, carrier.position)), shell_m) < 0.5 || carrier.swinging && row.room_m <= 0.0 => {
            // Out of the hull's sweep, on its own side, with the carrier but not round with it.
            row.age_s += delta;
            let offset = sub(position, carrier.position);
            let aim = scale(normalized(offset), shell_m + row.further_m);
            let gap = sub(aim, offset);
            let far = f64::from(length(gap));
            let brake = brake_against(f64::from(brake_mps2), carrier.thrust, normalized(gap));
            let most = if length(offset) < length(aim) { STAND_OFF_MPS } else { RETURN_MPS };
            let speed = return_speed(far, HOLD_SHARE / BRAKE_SHARE * brake).min(HOLD_SETTLE_PER_S * far).min(most);
            Out {
                event: EVENT_NONE,
                position: add(carrier.position, aim),
                basis: attitude,
                velocity: add(carrier.velocity, scale(normalized(gap), speed as f32)),
            }
        }
        _ => {
            row.age_s += delta;
            let local = xform_inv(&carrier.basis, sub(position, carrier.position));
            let goal = row.hold.unwrap_or_else(|| approach_point(row));
            let aim = return_aim(row, local, shell_m);
            // On the way round it keeps its speed; it slows for the turn in to its place, and the last leg is flown to a stop.
            let to_goal = f64::from(length(sub(goal, local)));
            let last_leg = length(sub(aim, goal)) < 1e-3;
            let aim_world = add(carrier.position, xform(&carrier.basis, aim));
            let to_aim = sub(aim_world, position);
            let brake = brake_against(f64::from(brake_mps2), carrier.thrust, normalized(to_aim));
            let gentle = HOLD_SHARE / BRAKE_SHARE * brake;
            let speed = match (last_leg, row.hold) {
                (false, Some(place)) => return_speed(f64::from(length(sub(turn_in_point(row, place, shell_m), local))) + TURN_IN_M, gentle),
                (false, None) => return_speed(to_goal.max(400.0), brake),
                (true, None) => return_speed(to_goal, brake),
                (true, Some(_)) => return_speed(to_goal, gentle).min(HOLD_SETTLE_PER_S * to_goal),
            };
            let offset = sub(position, carrier.position);
            let ride = ride_share(row, length(offset), shell_m);
            let frame_velocity = add(carrier.velocity, scale(cross(carrier.spin, offset), ride));
            let relative = f64::from(length(sub(velocity, frame_velocity)));
            let drawn = draw::comes_in(row, local);
            let closing = if drawn {
                let push = (brake_mps2 - length(carrier.thrust)).max(LEAST_BRAKE_MPS2 as f32);
                xform(&carrier.basis, draw::drawn_velocity(row, local, push))
            } else if last_leg && row.bay && row.hold.is_none() {
                xform(&carrier.basis, lane_velocity(row, local, f64::from(brake_mps2), xform_inv(&carrier.basis, carrier.thrust)))
            } else {
                scale(normalized(to_aim), speed as f32)
            };
            let wanted = add(frame_velocity, closing);
            Out {
                event: if row.hold.is_none() && (to_goal < CAPTURE_RADIUS_M && relative < CAPTURE_MPS || drawn && draw::at_hand(row, local, relative as f32)) {
                    EVENT_AT_APPROACH
                } else {
                    EVENT_NONE
                },
                position: aim_world,
                basis: if row.bend.is_some() { carrier.basis * on_lane(row, row.approach_m).2 } else { attitude },
                velocity: wanted,
            }
        }
    }
}

#[cfg(test)]
mod tests;
