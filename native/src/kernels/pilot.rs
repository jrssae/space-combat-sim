//! The AI pilot's per-contact loops (`ScsPilotKernels`): avoidance over the contacts and statics, the fire lane,
//! and the context lists. Each is a pure function of the rows and one ship's inputs and writes only that ship's result,
//! so the ships of a tick can run on worker threads. The maths repeats `AvoidanceMath`, `FireLane` and
//! `AiContext.refresh` step for step: 32-bit vectors, 64-bit scalars, a scalar rounded to 32 bits before it scales a
//! vector, the engine's order of operations, so both paths give the same bits.
use std::f64::consts::PI;

use godot::builtin::Vector3;

use crate::relations::{FRIENDLY, HOSTILE, NEUTRAL};
use crate::rows::Rows;
use crate::station_target::is_station;
use crate::surface;
use crate::v3::{
    FORWARD, RIGHT, UP, add, clampf, cross, div_s, dot, length, length_squared, limit_length, maxf,
    minf, normalized, rotated, scale, sub,
};

// `AvoidanceMath`'s constants.
pub const MARGIN_M: f64 = 15.0;
const HORIZON_MIN_S: f64 = 4.0;
const MATCHED_MPS: f64 = 3.0;
const PUSH_S: f64 = 2.0;
const AIM_PAST_M: f64 = 1.0;
const TIE_M: f64 = 0.1;
const TIE_SPREAD_DEG: f64 = 40.0;
const URGENT_SETTLE_S: f64 = 1.0;
const MIN_TIME_S: f64 = 0.25;
// `FireLane.CLEARANCE_M`.
pub const CLEARANCE_M: f64 = 5.0;

/// The thinking ship as avoidance sees it: its pose, size, what it can do, and its tie-break (`hash(seed)`, passed in
/// so the kernel holds no hash of its own).
pub struct Ship {
    pub position: Vector3,
    pub velocity: Vector3,
    pub radius: f64,
    pub a_retro: f64,
    pub rate_max_x: f64,
    pub rate_max_y: f64,
    pub a_rcs_x: f64,
    pub a_rcs_y: f64,
    pub tie_hash: i64,
}

/// `AvoidanceMath.filter`'s answer: the wish with every threat's dodge added, and whether a dodge is urgent.
pub struct Avoided {
    pub v_des: Vector3,
    pub urgent: bool,
    /// The ship is closing on a big hull faster than its side thrusters can stop it in the room left: it
    /// must turn its nose and burn for `v_des` with everything.
    pub pull_out: bool,
}

/// `AiContext.refresh`'s lists for one ship: the hostile ships (their places in the contact list), their offsets and
/// ranges, the friendly ids (the ship's own first), and the leader's place, or -1. The caller owns it and reuses it.
#[derive(Default)]
pub struct Lists {
    pub hostiles: Vec<i32>,
    pub offsets: Vec<Vector3>,
    pub ranges: Vec<f64>,
    /// The hostile ships it leaves alone, in none of the lists above: only a civilian runs from them.
    pub spared: Vec<i32>,
    pub friendly_ids: Vec<i64>,
    pub leader: i32,
}

/// `AvoidanceMath.filter` over the rows `contacts` (but the one whose id is `exempt_id`, a rammer's target) and then
/// the rows `statics`. A row the table does not hold is no threat.
pub fn avoid(
    rows: &Rows,
    ship: &Ship,
    contacts: &[i32],
    statics: &[i32],
    exempt_id: i64,
    v_des: Vector3,
) -> Avoided {
    avoid_keeping_off(rows, ship, contacts, statics, exempt_id, &[], v_des)
}

/// What stops the ship and what moves it aside, m/s2, and how long before a meeting it is urgent, s: the time its nose takes round.
pub(super) fn stops_and_sides(ship: &Ship) -> (f64, f64, f64) {
    let turn_rate = maxf(minf(ship.rate_max_x, ship.rate_max_y), 0.01);
    (maxf(ship.a_retro, 0.01), maxf(minf(ship.a_rcs_x, ship.a_rcs_y), 0.01), 0.5 * PI / turn_rate + URGENT_SETTLE_S)
}

/// A station no wider than this, m from its middle, is gone round by the way out from its middle.
const COMPACT_M: f64 = 500.0;
/// The share of the wish's speed that goes into that way out.
const ROUND_SHARE: f64 = 0.5;

/// How near a friendly ship a wingman keeps when nothing closes, m (twice a Starfury's keep-off).
pub const KEEP_OFF_FRIEND_M: f64 = 50.0;
// The most friends a wish is kept off at once, the nearest.
const FRIEND_WALLS: usize = 8;

/// `avoid`, with the rows `friends` kept off as well (a wing forming up): the answer never closes on one the
/// ship could not stop short of `KEEP_OFF_FRIEND_M` (`closing_wall`), whatever the dodges round the others and a big
/// hull's slide asked for; a big hull's own walls still have the last word.
#[allow(clippy::too_many_arguments)]
pub fn avoid_keeping_off(
    rows: &Rows,
    ship: &Ship,
    contacts: &[i32],
    statics: &[i32],
    exempt_id: i64,
    friends: &[i32],
    v_des: Vector3,
) -> Avoided {
    let mut dodge = Vector3::new(0.0, 0.0, 0.0);
    let mut urgent = false;
    let mut pull_out = false;
    // The big hulls near enough to shape the wish: each one's outward normal here, how much of a way in it forbids
    // (0..1), its velocity and how far it is. A handful at most (the station's frame and drum).
    let mut walls: [(Vector3, f32, Vector3, f32); 6] = [(Vector3::ZERO, 0.0, Vector3::ZERO, 0.0); 6];
    let mut wall_count = 0;
    let mut hull_seen = false;
    // A compact station's pieces: the dodges they ask for, and whether the wish leads into one of them. Then those dodges, one from each
    // side of it, would hold the ship in front of it for good: it goes out from the station's middle instead.
    let mut station_dodge = Vector3::ZERO;
    let mut round: Option<usize> = None;
    let mut beside_station = false;
    let (a_stop, a_side, urgent_s) = stops_and_sides(ship);
    let listed = contacts
        .iter()
        .filter_map(|&r| row(rows, r))
        .filter(|&j| (exempt_id == 0 || rows.ids[j] != exempt_id) && !rows.is_nav(j))
        .chain(statics.iter().filter_map(|&r| row(rows, r)));
    for j in listed {
        let c_velocity = rows.moves_at(j);
        if let Some(surface) = rows.surface(j) {
            hull_seen = true;
            let whole = rows.mover(j);
            let compact = is_station(rows, whole) && rows.radii[whole] <= COMPACT_M;
            // A big hull: each of its volumes near enough to matter is a threat at its nearest point, so a
            // ship goes round the station's skin, not its 4 km bounding sphere, and keeps off a tunnel's walls.
            let reach = ship.radius + MARGIN_M;
            // Near the skin a wish that heads into it is turned along it, so a ship whose way is through
            // the hull goes round instead of hanging beside it. The part used is the one the ship has least room to
            // stop short of, not always the nearest: sliding along the drum, it may be falling at an arm.
            let (urgent_skin, nearest_skin) = skin_points(rows, j, ship, c_velocity, reach, a_stop, urgent_s);
            let (slid, pull, wall) = match urgent_skin {
                Some((near, d, falling)) => {
                    slide_along(ship, c_velocity, near, d, falling, v_des, reach, a_stop, urgent_s)
                }
                None => (v_des, false, (Vector3::ZERO, 0.0, 0.0)),
            };
            let near_wall = nearest_skin.map_or((Vector3::ZERO, 0.0, 0.0), |(near, d)| wall_of(ship, near, d, reach));
            let ahead = wish_wall(rows, j, ship, c_velocity, v_des, reach, a_stop, urgent_s);
            for (n, share, d) in [wall, near_wall, ahead] {
                if share > 0.0 && wall_count < walls.len() && (wall_count == 0 || walls[wall_count - 1].0 != n) {
                    walls[wall_count] = (n, 1.0, c_velocity, d);
                    wall_count += 1;
                }
            }
            if compact {
                beside_station |= nearest_skin.is_some_and(|(_, d)| d < reach);
                round = round.or((ahead.1 > 0.0).then_some(whole));
            }
            pull_out = pull_out || pull;
            urgent = urgent || pull;
            let mut asked = sub(slid, v_des);
            let w = sub(slid, c_velocity);
            let speed = f64::from(length(w));
            let relative = f64::from(length(sub(ship.velocity, c_velocity)));
            let horizon = maxf(
                maxf(HORIZON_MIN_S, maxf(speed, relative) / a_stop),
                (2.0 * reach / a_side).sqrt() + URGENT_SETTLE_S,
            );
            // A turning hull is kept off where its parts sweep (the drum's arms come round at 40 m/s), not where
            // they are this tick.
            let within = reach + speed * horizon;
            let mut meet = |near: Vector3, _: f64| {
                if let Some((push, hurry)) =
                    threat(ship, near, c_velocity, 0.0, early_s(ship.radius + MARGIN_M, a_side), slid, a_stop, urgent_s)
                {
                    asked = add(asked, push);
                    urgent = urgent || hurry;
                }
            };
            if surface.sweeps() {
                surface::near_swept(rows, j, ship.position, within, 2.0 * reach, &mut meet);
            } else {
                surface::near_volumes(rows, j, ship.position, within, &mut meet);
            }
            if compact {
                station_dodge = add(station_dodge, asked);
            } else {
                dodge = add(dodge, asked);
            }
            continue;
        }
        let Some((push, hurry)) = threat(
            ship,
            rows.positions[j],
            c_velocity,
            rows.radii[j],
            if rows.is_static[j] || rows.is_civilian(j) { early_s(ship.radius + rows.radii[j] + MARGIN_M, a_side) } else { 0.0 },
            v_des,
            a_stop,
            urgent_s,
        ) else {
            continue;
        };
        dodge = add(dodge, push);
        urgent = urgent || hurry;
    }
    if let Some(whole) = round.filter(|_| !beside_station) {
        station_dodge = way_round(rows, whole, ship, v_des);
    }
    dodge = add(dodge, station_dodge);
    // Between two hulls (the drum under the spine) one's dodge must not lead into the other: what is left of a way
    // in to each is taken out of the sum, twice round so the second does not undo the first.
    // The nearest hull has the last word.
    walls[..wall_count].sort_by(|a, b| b.3.total_cmp(&a.3));
    let mut v_out = add(v_des, dodge);
    // Near a big hull a stop short of a friend may have to wait for the urgent turn.
    let friend_settle_s = if hull_seen { urgent_s } else { URGENT_SETTLE_S };
    // The friends' walls, the nearest `FRIEND_WALLS` of them, the nearest last: a friend closing from behind cannot
    // push the wish into one braking ahead.
    let mut friend_walls = [(Vector3::ZERO, 0.0_f64, Vector3::ZERO); FRIEND_WALLS];
    let mut friend_count = 0;
    for j in friends.iter().filter_map(|&r| row(rows, r)) {
        let c_velocity = rows.velocities[j];
        let Some((away, d)) = closing_wall(
            ship.position,
            ship.velocity,
            rows.positions[j],
            c_velocity,
            KEEP_OFF_FRIEND_M,
            friend_settle_s,
            a_side,
        ) else {
            continue;
        };
        if friend_count < FRIEND_WALLS {
            friend_walls[friend_count] = (away, d, c_velocity);
            friend_count += 1;
        } else if let Some(far) = (0..FRIEND_WALLS).max_by(|&a, &b| friend_walls[a].1.total_cmp(&friend_walls[b].1)) {
            if d < friend_walls[far].1 {
                friend_walls[far] = (away, d, c_velocity);
            }
        }
    }
    friend_walls[..friend_count].sort_by(|a, b| b.1.total_cmp(&a.1));
    for _ in 0..2 {
        for &(away, _, c_velocity) in &friend_walls[..friend_count] {
            let into = -dot(sub(v_out, c_velocity), away);
            if into > 0.0 {
                v_out = add(v_out, scale(away, into));
            }
        }
        for &(n, share, c_velocity, _) in &walls[..wall_count] {
            let into = -dot(sub(v_out, c_velocity), n);
            if into > 0.0 {
                v_out = add(v_out, scale(n, into * share));
            }
        }
    }
    Avoided {
        v_des: v_out,
        urgent,
        pull_out,
    }
}

// The way round the station at row `whole` for a ship whose wish `v_des` leads into it: out from its middle, across the wish.
fn way_round(rows: &Rows, whole: usize, ship: &Ship, v_des: Vector3) -> Vector3 {
    let w = sub(v_des, rows.moves_at(whole));
    let ahead = normalized(w);
    let off = sub(ship.position, rows.positions[whole]);
    let across = sub(off, scale(ahead, dot(off, ahead)));
    let out = if f64::from(length(across)) > TIE_M { normalized(across) } else { tie_direction(ahead, ship.tie_hash) };
    scale(out, (ROUND_SHARE * f64::from(length(w))) as f32)
}

/// Whether a ship at `position` moving at `velocity` must not let its wish close on a body at `c_position` moving at
/// `c_velocity`: it is nearer than `keep_m` plus the room it needs to stop closing (a settle of
/// `settle_s`, then `a_stop`). When it must, the unit vector from the body to the ship and the distance.
pub fn closing_wall(
    position: Vector3,
    velocity: Vector3,
    c_position: Vector3,
    c_velocity: Vector3,
    keep_m: f64,
    settle_s: f64,
    a_stop: f64,
) -> Option<(Vector3, f64)> {
    let off = sub(position, c_position);
    let d = f64::from(length(off));
    if d < 1e-3 {
        return None;
    }
    let away = div_s(off, d as f32);
    let closing_now = maxf(-f64::from(dot(sub(velocity, c_velocity), away)), 0.0);
    let look = keep_m + closing_now * settle_s + closing_now * closing_now / (2.0 * a_stop);
    if d >= look {
        return None;
    }
    Some((away, d))
}

/// How far outside a big hull's keep-off distance a wish into it starts to turn along the skin, m.
pub const SLIDE_BAND_M: f64 = 60.0;
// A wish this much along the skin already is kept; under it (head on) the ship's seeded side picks the way round.
const SLIDE_HEAD_ON: f64 = 0.25;

// Big hull `j`'s skin seen from `ship`: the point it has least room to stop short of at its speed (a turn of
// `turn_s` and a burn at `a_stop` included; a face its way meets counts as well as nearest points), and the nearest
// point, each with its distance. Only points within the room its speed needs are looked at; ties go to the earlier.
fn skin_points(
    rows: &Rows,
    j: usize,
    ship: &Ship,
    c_velocity: Vector3,
    reach: f64,
    a_stop: f64,
    turn_s: f64,
) -> (Option<(Vector3, f64, f64)>, Option<(Vector3, f64)>) {
    let relative = f64::from(length(sub(ship.velocity, c_velocity)));
    let look = reach + SLIDE_BAND_M + relative * turn_s + relative * relative / (2.0 * a_stop);
    let mut urgent: Option<(Vector3, f64, f64, f64)> = None;
    let mut nearest: Option<(Vector3, f64)> = None;
    let v = sub(ship.velocity, c_velocity);
    let v_sq = f64::from(length_squared(v));
    let mut consider = |near: Vector3, d: f64| {
        let off = sub(ship.position, near);
        // A part the ship's way passes wide of is no fall.
        let t = if v_sq > 1e-9 { maxf(0.0, -f64::from(dot(off, v)) / v_sq) } else { 0.0 };
        let passes_wide = f64::from(length(add(off, scale(v, t as f32)))) >= reach;
        let falling = if f64::from(length(off)) < 1e-3 || (passes_wide && d > reach) {
            0.0
        } else {
            -f64::from(dot(v, normalized(off)))
        };
        let mut room = d - reach;
        if falling > MATCHED_MPS {
            room -= falling * turn_s + falling * falling / (2.0 * a_stop);
        }
        if urgent.is_none_or(|(_, _, _, r)| room < r) {
            urgent = Some((near, d, falling, room));
        }
        if nearest.is_none_or(|(_, b)| d < b) {
            nearest = Some((near, d));
        }
    };
    if rows.surface(j).is_some_and(|s| s.sweeps()) {
        surface::near_swept(rows, j, ship.position, look, 2.0 * reach, &mut consider);
    } else {
        surface::near_volumes(rows, j, ship.position, look, &mut consider);
    }
    // The face the ship's way meets inside the time it needs to turn and stop: a thin plate met face on, whose nearest
    // point is an edge the way passes wide of.
    let stop_s = turn_s + v_sq.sqrt() / a_stop;
    if let Some((t, n)) = surface::path_entry(rows, j, ship.position, v, stop_s, reach) {
        let falling = -f64::from(dot(v, n));
        if falling > MATCHED_MPS {
            let to_face = falling * t + reach;
            let room = falling * t - (falling * turn_s + falling * falling / (2.0 * a_stop));
            if urgent.is_none_or(|(_, _, _, r)| room < r) {
                urgent = Some((sub(ship.position, scale(n, to_face as f32)), to_face, falling, room));
            }
        }
    }
    (urgent.map(|(near, d, falling, _)| (near, d, falling)), nearest)
}

// The face of big hull `j` the wish `v_des` leads to with too little room to stop short of it at the wish's speed
//, as a wall: so a wish is turned off the skin before the ship is falling at it, not after. No wall (share 0)
// for a wish with room, or one that meets no face in the time a stop takes.
#[allow(clippy::too_many_arguments)]
fn wish_wall(
    rows: &Rows,
    j: usize,
    ship: &Ship,
    c_velocity: Vector3,
    v_des: Vector3,
    reach: f64,
    a_stop: f64,
    turn_s: f64,
) -> (Vector3, f32, f32) {
    let w = sub(v_des, c_velocity);
    let speed = f64::from(length(w));
    if speed <= MATCHED_MPS {
        return (Vector3::ZERO, 0.0, 0.0);
    }
    let stop_s = turn_s + speed / a_stop;
    let Some((t, n)) = surface::path_entry(rows, j, ship.position, w, stop_s, reach) else {
        return (Vector3::ZERO, 0.0, 0.0);
    };
    let falling = -f64::from(dot(w, n));
    let room = falling * t - (falling * turn_s + falling * falling / (2.0 * a_stop));
    if falling <= MATCHED_MPS || room > 0.0 {
        return (Vector3::ZERO, 0.0, 0.0);
    }
    (n, 1.0, (falling * t + reach) as f32)
}

// The wall skin point `near` at `d` makes for `ship`: its outward normal, how much of a way in it forbids (0..1) and
// its distance.
fn wall_of(ship: &Ship, near: Vector3, d: f64, reach: f64) -> (Vector3, f32, f32) {
    let off = sub(ship.position, near);
    if f64::from(length(off)) < 1e-3 {
        return (Vector3::ZERO, 0.0, 0.0);
    }
    let share = clampf((reach + SLIDE_BAND_M - d) / SLIDE_BAND_M, 0.0, 1.0) as f32;
    (normalized(off), share, d as f32)
}

// The wish `v_des` as skin point `near` at `d`, closing at `falling` (`skin_points`: none when the ship's way passes
// wide of it), lets it stand, and whether the ship must pull out. Within
// `SLIDE_BAND_M` of the keep-off distance `reach`, the part of the wish heading into the skin is turned along it. A ship
// falling at the skin faster than it can stop in the room left (a turn of `turn_s`, then `a_stop`) pulls out.
#[allow(clippy::too_many_arguments)]
fn slide_along(
    ship: &Ship,
    c_velocity: Vector3,
    near: Vector3,
    d: f64,
    falling: f64,
    v_des: Vector3,
    reach: f64,
    a_stop: f64,
    turn_s: f64,
) -> (Vector3, bool, (Vector3, f32, f32)) {
    // Inside a turning hull's swept ring the point given marks the way out; inside a volume at rest there is none.
    let off = sub(ship.position, near);
    if f64::from(length(off)) < 1e-3 {
        return (v_des, false, (Vector3::ZERO, 0.0, 0.0));
    }
    let n = normalized(off);
    let pull = falling > MATCHED_MPS
        && d - reach <= falling * turn_s + falling * falling / (2.0 * a_stop);
    let soft = reach + SLIDE_BAND_M;
    let share = if pull {
        1.0
    } else {
        clampf((soft - d) / SLIDE_BAND_M, 0.0, 1.0) as f32
    };
    let wall = (n, share, d as f32);
    // Pulling out, the stop comes first: the wish may change the ship's way along the skin by no more than
    // the fall, so most of the thrust goes into stopping.
    if pull {
        let v = sub(ship.velocity, c_velocity);
        let v_along = add(v, scale(n, falling as f32));
        let w = sub(v_des, c_velocity);
        let w_along = sub(w, scale(n, dot(w, n)));
        let change = limit_length(sub(w_along, v_along), falling as f32);
        return (add(c_velocity, add(v_along, change)), true, wall);
    }
    let w = sub(v_des, c_velocity);
    let into = -f64::from(dot(w, n));
    if into <= MATCHED_MPS || d >= soft {
        return (v_des, pull, wall);
    }
    let speed = f64::from(length(w));
    let mut along = add(w, scale(n, into as f32));
    if f64::from(length(along)) < SLIDE_HEAD_ON * speed {
        along = tie_direction(scale(n, -1.0), ship.tie_hash);
    }
    let along = scale(normalized(along), speed as f32);
    (
        add(c_velocity, add(scale(w, 1.0 - share), scale(along, share))),
        pull,
        wall,
    )
}

// A rock, a mine or a big hull is seen early enough to go round: at least the time a sideways burn takes to clear its `reach`, s.
pub(super) fn early_s(reach: f64, a_side: f64) -> f64 {
    (2.0 * reach / a_side).sqrt() + URGENT_SETTLE_S
}

// One threat's dodge for `AvoidanceMath.filter` and whether it is urgent: a body at `c_position` moving at `c_velocity`
// with `c_radius`, seen `early_s` ahead at least.
#[allow(clippy::too_many_arguments)]
pub(super) fn threat(
    ship: &Ship,
    c_position: Vector3,
    c_velocity: Vector3,
    c_radius: f64,
    early_s: f64,
    v_des: Vector3,
    a_stop: f64,
    urgent_s: f64,
) -> Option<(Vector3, bool)> {
    let reach = ship.radius + c_radius + MARGIN_M;
    let s = sub(ship.position, c_position);
    let w = sub(v_des, c_velocity);
    let d = f64::from(length(s));
    if d < reach {
        let out_dir = if d > TIE_M {
            div_s(s, d as f32)
        } else {
            tie_direction(w, ship.tie_hash)
        };
        let closing = -f64::from(dot(w, out_dir));
        let push = (reach - d) / PUSH_S + maxf(closing, 0.0);
        return Some((scale(out_dir, push as f32), closing > MATCHED_MPS));
    }
    let speed_sq = f64::from(length_squared(w));
    if speed_sq < MATCHED_MPS * MATCHED_MPS {
        return None;
    }
    let t_star = -f64::from(dot(s, w)) / speed_sq;
    if t_star <= 0.0 {
        return None; // opening
    }
    let speed = speed_sq.sqrt();
    let relative = f64::from(length(sub(ship.velocity, c_velocity)));
    let horizon = maxf(maxf(HORIZON_MIN_S, maxf(speed, relative) / a_stop), early_s);
    if t_star > horizon {
        return None;
    }
    let offset = add(s, scale(w, t_star as f32));
    let miss = f64::from(length(offset));
    if miss >= reach {
        return None;
    }
    let side = if miss > TIE_M {
        div_s(offset, miss as f32)
    } else {
        tie_direction(w, ship.tie_hash)
    };
    let x = sideways_speed(miss, speed * t_star, reach + AIM_PAST_M, speed, t_star);
    Some((scale(side, x as f32), t_star < urgent_s))
}

/// `FireLane.clear` over the rows `contacts`: true when nothing that must not be hit sits in the lane from `position`
/// along `aim_dir`, short of `range_m`. `relations` is the shooter's relation to each faction of the table.
pub fn fire_lane(
    rows: &Rows,
    relations: &[u8],
    observer: u32,
    contacts: &[i32],
    position: Vector3,
    aim_dir: Vector3,
    range_m: f64,
    target_id: i64,
    friendly_fire: bool,
) -> bool {
    if f64::from(length_squared(aim_dir)) < 1e-12 || range_m <= 0.0 {
        return true;
    }
    let dir = normalized(aim_dir);
    for j in contacts.iter().filter_map(|&r| row(rows, r)) {
        if rows.ids[j] == target_id
            || !protected(relation(rows, relations, observer, j), rows.rigid[j], friendly_fire)
        {
            continue;
        }
        if rows.surface(j).is_some() {
            // A big hull is in the lane where its volumes are, not across its bounding sphere.
            let end = add(position, scale(dir, range_m as f32));
            if surface::segment_enters(rows, j, position, end, CLEARANCE_M) {
                return false;
            }
            continue;
        }
        let rel = sub(rows.positions[j], position);
        let along = f64::from(dot(rel, dir));
        if along <= 0.0 || along >= range_m {
            continue;
        }
        let width = rows.radii[j] + CLEARANCE_M;
        if f64::from(length_squared(sub(rel, scale(dir, along as f32)))) < width * width {
            return false;
        }
    }
    true
}

/// `AiContext.refresh`'s split of the rows `contacts` into `out`: hostile ships with their offsets and ranges from
/// `position`, the friendly ids after `self_id` (when not 0), and the place of the friendly whose id is `leader_id`. The hostile
/// rows it `spares` are kept apart.
pub fn context_lists(
    rows: &Rows,
    relations: &[u8],
    observer: u32,
    contacts: &[i32],
    position: Vector3,
    self_id: i64,
    leader_id: i64,
    spares: impl Fn(usize) -> bool,
    out: &mut Lists,
) {
    out.hostiles.clear();
    out.offsets.clear();
    out.ranges.clear();
    out.spared.clear();
    out.friendly_ids.clear();
    out.leader = -1;
    if self_id != 0 {
        out.friendly_ids.push(self_id);
    }
    for (k, &r) in contacts.iter().enumerate() {
        let Some(j) = row(rows, r) else {
            continue;
        };
        match relation(rows, relations, observer, j) {
            HOSTILE => {
                if rows.rigid[j] && spares(j) {
                    out.spared.push(k as i32);
                } else if rows.rigid[j] {
                    let offset = sub(rows.positions[j], position);
                    out.hostiles.push(k as i32);
                    out.offsets.push(offset);
                    out.ranges.push(f64::from(length(offset)));
                }
            }
            FRIENDLY => {
                out.friendly_ids.push(rows.ids[j]);
                if rows.ids[j] == leader_id {
                    out.leader = k as i32;
                }
            }
            _ => {}
        }
    }
}

// The row index `r` names, when the table holds it.
fn row(rows: &Rows, r: i32) -> Option<usize> {
    usize::try_from(r).ok().filter(|&j| j < rows.ids.len())
}

// How the asking ship regards row `j`'s faction; a faction its row does not reach is neutral.
fn relation(rows: &Rows, relations: &[u8], observer: u32, j: usize) -> u8 {
    relations
        .get(rows.seen_ix(j, observer) as usize)
        .copied()
        .unwrap_or(NEUTRAL)
}

// `FireLane._protected`: a friendly always, any ship but a hostile with friendly fire on.
fn protected(relation: u8, is_ship: bool, friendly_fire: bool) -> bool {
    relation == FRIENDLY || (friendly_fire && is_ship && relation != HOSTILE)
}

// `AvoidanceMath.tie_direction`: "right" of the relative velocity with world up (world right when it is nearly
// vertical), turned about it by the seeded angle, so two ships dead on dodge apart for any pair of seeds.
fn tie_direction(rel_vel: Vector3, tie_hash: i64) -> Vector3 {
    let axis = if f64::from(length_squared(rel_vel)) > 1e-12 {
        normalized(rel_vel)
    } else {
        FORWARD
    };
    let reference = if f64::from(dot(axis, UP)).abs() < 0.9 {
        UP
    } else {
        RIGHT
    };
    let base = normalized(cross(axis, reference));
    rotated(base, axis, tie_angle(tie_hash) as f32)
}

/// The tie's seeded turn, rad: `deg_to_rad(TIE_SPREAD_DEG) * (2 * unit - 1)`. The engine's `deg_to_rad` multiplies by
/// the factor `PI / 180` (not by `PI`, then divides), so the double is the same bits.
pub fn tie_angle(tie_hash: i64) -> f64 {
    let unit = tie_hash.rem_euclid(65536) as f64 / 65535.0;
    TIE_SPREAD_DEG * (PI / 180.0) * (2.0 * unit - 1.0)
}

// `AvoidanceMath._sideways_speed`: the sideways speed that lifts the straight-line miss to `target`, at most `speed`.
fn sideways_speed(miss: f64, along: f64, target: f64, speed: f64, t_star: f64) -> f64 {
    let x = if along > target + 1e-3 {
        let distance_sq = along * along + miss * miss;
        speed * (target * (distance_sq - target * target).sqrt() - miss * along)
            / (along * along - target * target)
    } else {
        (target - miss) / maxf(t_star, MIN_TIME_S)
    };
    clampf(x, 0.0, speed)
}
