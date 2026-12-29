//! The way round a big hull that stands in a pilot's way: a ship, a station, or the pieces of a wreck that lie too close together to
//! fly between. The pilot turns off its course by the least angle that takes it past everything of the hull that lies ahead, on one
//! side, keeps to that side until its straight way is free, and is then back on course by itself. What it can fly through on a
//! straight line it does fly through: only a way that meets a hull's own volumes is turned.
use godot::builtin::{Basis, Vector3};

use super::pilot::{MARGIN_M, SLIDE_BAND_M, tie_direction};
use crate::rows::Rows;
use crate::surface;
use crate::v3::{add, clampf, col_a, col_b, col_c, cross, dot, length, normalized, scale, sub};

/// The rows of one table a pilot looks at: its contacts among the ships, or the pieces of wrecks near it.
#[derive(Clone, Copy)]
pub struct Seen<'a> {
    pub rows: &'a Rows,
    pub list: &'a [i32],
}

/// A way a pilot wants to fly: from `from` straight to `end`, a point that itself moves at `end_moves`, at `speed` m/s.
#[derive(Clone, Copy)]
pub struct Way {
    pub from: Vector3,
    pub end: Vector3,
    pub end_moves: Vector3,
    pub speed: f64,
    /// The ship's own size, the size up to which a hull is none of the rule's business, and how much farther off than need be it keeps, m.
    pub radius: f64,
    pub wider_than: f64,
    pub berth: f64,
    /// Settles which way round a hull it meets dead center.
    pub tie_hash: i64,
    /// How the ship moves now, and what it can do to get aside: its side thrusters at once, or its mains once its nose is round, m/s2 and s.
    pub velocity: Vector3,
    pub a_side: f64,
    pub a_main: f64,
    pub turn_s: f64,
}

impl Way {
    fn takes_s(&self) -> f64 {
        f64::from(length(sub(self.end, self.from))) / self.speed.max(1.0)
    }

    // How long the ship takes to get `aside` m to a side it drifts to at `drift` m/s already.
    fn aside_s(&self, aside: f64, drift: f64) -> f64 {
        let burn = |far: f64, a: f64| ((drift * drift + 2.0 * a * far).max(0.0).sqrt() - drift) / a;
        let turned = aside - drift * self.turn_s;
        let mains = self.turn_s + if turned > 0.0 { burn(turned, self.a_main.max(0.01)) } else { 0.0 };
        burn(aside, self.a_side.max(0.01)).min(mains)
    }
}

/// The side a pilot goes round by, kept from tick to tick: the hull, the way out from the course, and when it last needed it.
#[derive(Clone, Copy, Default)]
pub struct Side {
    hull: i64,
    out: Vector3,
    at_s: f64,
    // When it last shifted.
    shifted_s: f64,
    tight: bool,
}

impl Side {
    /// Whether the way it flies at `now_s` is one round a hull.
    pub fn going(&self, now_s: f64) -> bool {
        self.hull != 0 && self.at_s == now_s
    }

    /// Whether that way takes most of what the ship can do: every engine that helps is to burn at once.
    pub fn tight(&self, now_s: f64) -> bool {
        self.going(now_s) && self.tight
    }
}

/// A side is forgotten once the way has been free for this long, s.
const FORGET_S: f64 = 4.0;
/// A hull it would only meet later than this, s, as one it keeps pace with, is none of its business yet.
const AHEAD_S: f64 = 60.0;
/// While it goes round, the straight way counts as free only with this much more room beside it, m.
const HOLD_M: f64 = 25.0;
/// The ways out from a course a new side is picked among, all round it, and how far a kept side may shift to follow a hull
/// that turns: one step of this many, and the next only so much later, s.
const SIDES: usize = 16;
const SHIFTS: usize = 24;
const SHIFT_S: f64 = 0.5;
/// Two ways out as good as this against each other are a tie, and a kept one is only shifted to one this much better.
const TIE: f64 = 0.01;
const BETTER: f64 = 0.1;
/// A way round is tight when it takes more than this share of the time there is.
const TIGHT: f64 = 0.7;
/// This share of its speed toward the hull more than its way has is none that needs every engine.
const SLACK: f64 = 0.1;
/// Another hull's side is kept unless some other is this much better.
const MUCH_BETTER: f64 = 0.3;
/// How fast a ship that keeps a berth goes round a hull at most, m/s, and how much faster for each meter it is farther off.
const ROUND_MPS: f64 = 130.0;
const ROUND_GAIN_PER_S: f64 = 0.1;
/// A goal more than 135 degrees round a hull from the ship is on its far side (the cosine short of the opposite point).
const FAR_SIDE_COS: f64 = std::f64::consts::FRAC_1_SQRT_2;
/// The hulls taken together at once.
const JOINED: usize = 6;

// The hulls gone round as one: each its table and the row of the ship it belongs to.
#[derive(Default)]
struct Group {
    of: [(usize, usize); JOINED],
    count: usize,
}

impl Group {
    fn has(&self, table: usize, whole: usize) -> bool {
        self.of[..self.count].contains(&(table, whole))
    }

    fn join(&mut self, table: usize, whole: usize) -> bool {
        if self.count == JOINED || self.has(table, whole) {
            return false;
        }
        self.of[self.count] = (table, whole);
        self.count += 1;
        true
    }
}

/// The velocity (World) that takes a ship on `way` round the big hulls of `tables` in it, at `way.speed` against its goal; none while the way is free.
/// `side` is the pilot's own, kept between calls; `now_s` is the time.
pub fn steer(tables: &[Seen], way: &Way, now_s: f64, side: &mut Side) -> Option<Vector3> {
    let keep = way.radius + MARGIN_M + way.berth;
    if side.hull != 0 && now_s - side.at_s > FORGET_S {
        *side = Side::default();
    }
    let (table, row) = first_met(tables, way, keep, side.hull)?;
    let rows = tables[table].rows;
    let hull_moves = rows.moves_at(row);
    let to = sub(against(rows, row, way, keep), way.from);
    let far = f64::from(length(to));
    if far < 1.0 {
        return None;
    }
    let ahead = normalized(to);
    let mut group = Group::default();
    group.join(table, rows.mover(row));
    let whole_id = rows.body_ids[rows.mover(row)];
    let known = side.hull == whole_id;
    // The side it has, square to the way as that is now; for a new one the ship's own side of a tie.
    let kept = if side.hull != 0 { square(side.out, ahead) } else { None };
    let same_way = if side.hull == 0 && way.berth > 0.0 { one_way(rows, rows.mover(row), way, ahead) } else { None };
    let first = kept.or(same_way).unwrap_or_else(|| {
        let off = square(sub(way.from, rows.positions[rows.mover(row)]), ahead).unwrap_or_else(|| tie_direction(ahead, way.tie_hash));
        on_the_fan(off, ahead, &rows.bases[rows.mover(row)])
    });
    let other = cross(ahead, first);
    loop {
        let has = room_beside(tables, &group, way.from, keep);
        let room = has.max(keep);
        let look = Look { from: way.from, ahead, first, other, far, room, spare: surface::way::NEARER * has.min(keep) };
        let speed = if way.berth > 0.0 { way.speed.min(ROUND_MPS + ROUND_GAIN_PER_S * (room - keep)) } else { way.speed };
        // A ship with hardly the time to get aside wastes none of it on a second thought.
        let holds = known && kept.is_some() && (side.tight || now_s - side.shifted_s < SHIFT_S);
        let turn = if same_way.is_some() || holds {
            look.best(tables, &group, [0.0], BETTER)
        } else if kept.is_some() && known {
            look.shifted(tables, &group)
        } else {
            look.picked(tables, &group, if kept.is_some() { MUCH_BETTER } else { TIE })
        };
        let out = add(scale(first, turn.angle.1 as f32), scale(other, turn.angle.0 as f32));
        let course = add(scale(ahead, turn.cos as f32), scale(out, turn.sin as f32));
        // Another hull that stands in the way round belongs to the same obstacle: no slot between two is flown into that does not fit.
        let leg = Way { end: add(way.from, scale(course, turn.reach as f32)), end_moves: hull_moves, ..*way };
        if let Some((t, r)) = joins(tables, &leg, keep, &group)
            && group.join(t, tables[t].rows.mover(r))
        {
            continue;
        }
        // No faster at the hull than leaves the time to get aside of it: a freighter brakes, a fighter hardly ever.
        let wish = sub(add(way.end_moves, at_speed(course, sub(hull_moves, way.end_moves), speed)), hull_moves);
        let goes = f64::from(length(wish));
        let drift = sub(way.velocity, hull_moves);
        let aside_s = way.aside_s(turn.reach * turn.sin, f64::from(dot(drift, out)));
        let most = turn.reach * turn.cos / aside_s.max(0.1);
        // By the speed it still closes at, also in front of a wall where the way round leads no nearer.
        let closes = (f64::from(dot(drift, ahead)) - SLACK * goes).max(goes * turn.cos);
        let tight = turn.sin > 0.0 && TIGHT * most < closes;
        let shifted_s = if turn.angle.0 == 0.0 && known { side.shifted_s } else { now_s };
        *side = Side { hull: whole_id, out, at_s: now_s, shifted_s, tight };
        let wish = if turn.sin > 0.0 && most < goes * turn.cos {
            add(scale(ahead, most as f32), scale(out, (goes * goes - most * most).sqrt() as f32))
        } else {
            wish
        };
        return Some(add(hull_moves, wish));
    }
}

// Where the way ends as the hull at row `j` sees it: where its goal will be by the time the ship is there, but never on into the hull,
// for a leader or a prey turns off before that.
fn against(rows: &Rows, j: usize, way: &Way, keep: f64) -> Vector3 {
    let takes_s = way.takes_s();
    let goes = scale(sub(way.end_moves, rows.moves_at(j)), takes_s as f32);
    let end = add(way.end, goes);
    let goes_m = f64::from(length(goes));
    if goes_m < 1.0 {
        return end;
    }
    // A meter short of it, where the way to it is still free.
    surface::way::meets(rows, j, way.end, end, keep).map_or(end, |t| add(way.end, scale(goes, (t - 1.0 / goes_m).max(0.0) as f32)))
}

// The hull the way meets first, as its table and row: none while it passes all of them by `keep` m, or `HOLD_M` more of the one it is
// going round already.
fn first_met(tables: &[Seen], way: &Way, keep: f64, going_round: i64) -> Option<(usize, usize)> {
    let mut first: Option<(f64, usize, usize)> = None;
    for (table, seen) in tables.iter().enumerate() {
        for j in hulls_of(seen, way.wider_than) {
            let end = against(seen.rows, j, way, keep);
            let mut room = keep;
            if going_round != 0 && seen.rows.body_ids[seen.rows.mover(j)] == going_round {
                // Not where the way ends that near the skin itself.
                room = surface::gap_to(seen.rows, j, end, turns(seen.rows, j), keep + HOLD_M).max(keep);
            }
            if let Some(t) = surface::way::meets(seen.rows, j, way.from, end, room)
                && t * way.takes_s() < AHEAD_S
                && first.is_none_or(|(b, _, _)| t < b)
            {
                first = Some((t, table, j));
            }
        }
    }
    first.map(|(_, table, j)| (table, j))
}

// The first hull outside `group` that the way round meets.
fn joins(tables: &[Seen], leg: &Way, keep: f64, group: &Group) -> Option<(usize, usize)> {
    tables.iter().enumerate().find_map(|(table, seen)| {
        hulls_of(seen, leg.wider_than)
            .find(|&j| {
                !group.has(table, seen.rows.mover(j))
                    && surface::way::meets(seen.rows, j, leg.from, against(seen.rows, j, leg, keep), keep).is_some()
            })
            .map(|j| (table, j))
    })
}

fn hulls_of<'a>(seen: &Seen<'a>, wider_than: f64) -> impl Iterator<Item = usize> + use<'a> {
    let rows = seen.rows;
    seen.list.iter().map(|&r| r as usize).filter(move |&j| rows.surface(j).is_some() && rows.radii[rows.mover(j)] > wider_than)
}

fn turns(rows: &Rows, j: usize) -> bool {
    rows.surface(j).is_some_and(|s| s.sweeps())
}

// The room the ship has beside the hulls of `group` now, no more than the way round leaves at most: it is not sent out from a skin it flies
// along.
fn room_beside(tables: &[Seen], group: &Group, from: Vector3, keep: f64) -> f64 {
    let mut room = keep + SLIDE_BAND_M;
    for (table, seen) in tables.iter().enumerate() {
        for j in hulls_of(seen, 0.0).filter(|&j| group.has(table, seen.rows.mover(j))) {
            room = surface::gap_to(seen.rows, j, from, turns(seen.rows, j), room);
        }
    }
    room
}

// The one of the ways out nearest to `out`. They are laid out by the hull's own axes, the same for everybody: ships side by side go round
// it side by side, and none turns into its neighbor.
fn on_the_fan(out: Vector3, ahead: Vector3, basis: &Basis) -> Vector3 {
    let (up, right) = (col_b(basis), col_a(basis));
    let (axis, spare) = if dot(up, ahead).abs() < 0.9 { (up, right) } else { (right, up) };
    let Some(zero) = square(axis, ahead).or_else(|| square(spare, ahead)) else {
        return out;
    };
    let quarter = cross(ahead, zero);
    let step = std::f64::consts::TAU / SIDES as f64;
    let (sin, cos) = libm::sincos(step * (libm::atan2(f64::from(dot(out, quarter)), f64::from(dot(out, zero))) / step).round());
    add(scale(zero, cos as f32), scale(quarter, sin as f32))
}

// The way round the long axis of the hull at `whole` that everybody bound for its far side takes; none for a goal on this side.
fn one_way(rows: &Rows, whole: usize, way: &Way, ahead: Vector3) -> Option<Vector3> {
    let axis = normalized(col_c(&rows.bases[whole]));
    let beside = |p: Vector3| square(sub(p, rows.positions[whole]), axis);
    let (here, there) = (beside(way.from)?, beside(way.end)?);
    (f64::from(dot(here, there)) < -FAR_SIDE_COS).then(|| square(cross(axis, here), ahead)).flatten()
}

// `v` square to the unit vector `ahead`, of length 1; none when it hardly leans off it.
fn square(v: Vector3, ahead: Vector3) -> Option<Vector3> {
    let across = sub(v, scale(ahead, dot(v, ahead)));
    let long = f64::from(length(across));
    (long > 1e-3 * f64::from(length(v)).max(1e-6)).then(|| normalized(across))
}

// The velocity of `speed` m/s that flies along `course` as a hull moving at `hull_moves` sees it.
fn at_speed(course: Vector3, hull_moves: Vector3, speed: f64) -> Vector3 {
    let along = f64::from(dot(hull_moves, course));
    let rest = along * along - f64::from(dot(hull_moves, hull_moves)) + speed * speed;
    let gains = if rest > 0.0 { rest.sqrt() - along } else { speed };
    add(hull_moves, scale(course, gains.max(0.25 * speed) as f32))
}

// A way out found: the side as the sine and cosine round the course, the turn off the course, and how far on it is past.
#[derive(Clone, Copy)]
struct Turn {
    angle: (f64, f64),
    cos: f64,
    sin: f64,
    reach: f64,
}

// The obstacle as seen from the ship along its way.
struct Look {
    from: Vector3,
    ahead: Vector3,
    first: Vector3,
    other: Vector3,
    far: f64,
    room: f64,
    // How near to a volume its straight way comes to count as met by it.
    spare: f64,
}

impl Look {
    // The best of the ways all round, starting at `first`, which is left only for one better by more than `by`.
    fn picked(&self, tables: &[Seen], group: &Group, by: f64) -> Turn {
        // The nearest to the first one to either side come first, so that a tie goes to them.
        let order: [i32; SIDES] = std::array::from_fn(|k| if k % 2 == 1 { (k as i32 + 1) / 2 } else { -(k as i32) / 2 });
        self.best(tables, group, order.map(|k| std::f64::consts::TAU * f64::from(k) / SIDES as f64), by)
    }

    // The side it has, or one a step off it.
    fn shifted(&self, tables: &[Seen], group: &Group) -> Turn {
        let step = std::f64::consts::TAU / SHIFTS as f64;
        self.best(tables, group, [0.0, step, -step], BETTER)
    }

    fn best<const N: usize>(&self, tables: &[Seen], group: &Group, angles: [f64; N], by: f64) -> Turn {
        let mut turns = angles.map(|a| {
            let (sin, cos) = libm::sincos(a);
            Turn { angle: (sin, cos), cos: 1.0, sin: 0.0, reach: 0.0 }
        });
        let room_sq = self.room * self.room;
        self.each_point(tables, group, |x, y, z| {
            // How far on, and how far to the two sides.
            for turn in &mut turns {
                let out = y * turn.angle.1 + z * turn.angle.0;
                let off_sq = x * x + out * out;
                if off_sq <= room_sq || (x <= -self.room && out <= self.room) {
                    continue; // beside it, not ahead: what is that near is kept off by its skin
                }
                let off = off_sq.sqrt();
                // The way that touches the circle of `room` round the point, on the outer side.
                let run = (off_sq - room_sq).sqrt();
                let (cos, sin) = ((x * run - out * self.room) / off_sq, (out * run + x * self.room) / off_sq);
                if sin > 0.0 && cos < turn.cos {
                    (turn.cos, turn.sin, turn.reach) = (cos, sin, off);
                }
            }
        });
        let mut best = turns[0];
        for turn in &turns[1..] {
            if turn.cos > best.cos + by * (1.0 - best.cos).max(1e-3) {
                best = *turn;
            }
        }
        // Never back the way it came.
        if best.cos < 0.0 {
            (best.cos, best.sin) = (0.0, 1.0);
        }
        best.reach = best.reach.min(self.far);
        best
    }

    // Every corner of the group's volumes that lies ahead of the ship and not beyond its goal: how far on it is along the way, and how
    // far aside along `first` and `other`. Of a volume the straight way meets those behind the ship as well: a wall that lies aslant
    // across the way ends there.
    fn each_point(&self, tables: &[Seen], group: &Group, mut each: impl FnMut(f64, f64, f64)) {
        let end = add(self.from, scale(self.ahead, self.far as f32));
        for (table, seen) in tables.iter().enumerate() {
            for j in hulls_of(seen, 0.0).filter(|&j| group.has(table, seen.rows.mover(j))) {
                surface::way::outline(seen.rows, j, self.from, [self.ahead, self.first, self.other], |k, corners, grown| {
                    let nearest = corners.iter().map(|c| c[0]).fold(f64::INFINITY, f64::min) - grown;
                    let farthest = corners.iter().map(|c| c[0]).fold(f64::NEG_INFINITY, f64::max) + grown;
                    if nearest > self.far + self.room || farthest <= -self.room {
                        return;
                    }
                    let whole = nearest <= -self.room && surface::way::meets_volume(seen.rows, j, k, self.from, end, self.spare);
                    for c in corners.iter().filter(|c| whole || c[0] + grown > -self.room) {
                        let side = clampf(libm::hypot(c[1], c[2]), 1e-9, f64::INFINITY);
                        let k = 1.0 + grown / side;
                        each(c[0], c[1] * k, c[2] * k);
                    }
                });
            }
        }
    }
}

#[cfg(test)]
mod tests;
