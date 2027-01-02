// Capital turrets and missile launchers as rows (M10-T14, D12.9): every gun turret and launcher of every capital in play is
// a row with no node. A gun picks a hostile by its role (anti-fighter guns take fighters first, anti-capital guns capitals
// first, dual guns the nearest), leads it, slews inside its mount's arc and fires bolts through the core's own bolt rows; a
// launcher fires guided missiles or torpedoes, which this file also steers until they meet something. Targets are judged by
// what the ship perceives (the renegades' disguise); a ship's own hull blocks its fire. Run once a tick on the main thread
// before the bolts move, in mount order with no randomness but a seeded hash, so 1 and 6 threads fire the same shots.
// Engine-free (test_sim_core reads this file): rows in, plain numbers out, no statics.
use godot::builtin::{Basis, Vector3};

use crate::capital_gun_arcs as arcs;
use crate::capital_targets::{self, KIND_CAPITAL};
use crate::crossing_kernels::{self as cross_k, Aimed, Crossing, Flown, PilotsCrossing};
use crate::friend_lane::{FriendLane, Sides, WARY_TICKS, Wait, enters_body};
use crate::gun_house::{House, Perch};
use crate::intercept_kernels::Battery;
use crate::keep_clear::{self, Block};
use crate::on_trigger::{FireOrder, OnTrigger};
use crate::relations::Relations;
use crate::rows::{FLAG_DISABLED, FLAG_HULK, Piece, Rows};
use crate::station_target::{is_station, place, sent_at, span_m};
use crate::stealth;
use crate::surface::{enters_from_outside, into_body};
use crate::turret_fold::Fold;
use crate::turret_kernels::{self as tk, Gun, LINE_LIFT_M};
use crate::v3::{add, cross, dist_sq, dot, length, normalized, scale, sub, xform, xform_inv};
use friends::{line_waits, waits};
use launchers::{Leaving, launch};
use locked_ahead::{fire_crossing, hidden, segment_distance};

/// A weapon's role (`loadouts.json`): anti-fighter, dual, anti-capital, and point defence (an interceptor battery, M10-T13: it
/// never fires at a ship; `capital_intercepts` steps it).
pub const ROLE_AF: u8 = 0;
#[cfg(test)] // a rank treats every other role as this one
pub const ROLE_DUAL: u8 = 1;
pub const ROLE_AC: u8 = 2;
pub const ROLE_PD: u8 = 3;
/// A launched round's warhead: a bolt has none; a missile's and a torpedo's blast where they strike (T09's rows).
pub const WARHEAD_NONE: u8 = 0;
pub const WARHEAD_MISSILE: u8 = 1;
pub const WARHEAD_TORPEDO: u8 = 2;

/// Hulls up to this radius are fighters to a gun's pick; anything larger (and every capital) is a capital (as the grid's).
pub const FIGHTER_RADIUS_MAX_M: f64 = 50.0;
/// A mount looks for a target this many ticks apart, staggered by its index (as the beams do); one holding a target looks
/// for a better one (its own class, a live hull, its ship's order) on the same beat.
pub const PICK_EVERY: u32 = 15;
/// A mount whose every candidate its own hull hid looks again this many ticks later, staggered as its picks are.
pub const HIDDEN_WAIT: u32 = 60;
/// How much further than its range a gun picks a target, so it is already laid when the target comes in.
pub const PICK_REACH: f64 = 1.1;
/// A launcher fires only at what its round reaches in this share of its life (a torpedo's range was its whole flight).
pub const FLIGHT_SHARE: f64 = 0.9;
/// A missile whose mount has gone (its ship left the rows).
pub const NO_MOUNT: u32 = u32::MAX;
/// A capital is aimed at its centre; a gun fires when its miss there is within this share of the hull's radius (at least
/// `CAPITAL_AIM_MIN_M`), since a long hull is far thinner than its bounding sphere.
pub const CAPITAL_AIM_SHARE: f64 = 0.1;
pub const CAPITAL_AIM_MIN_M: f64 = 20.0;
/// How many of a big hull's nearest surface volumes a pick tries to aim at past its own hull (the pick's cost).
pub const AIM_POINTS_TRIED: usize = 6;
/// How far from its cell a missile starts, m (clear of the launcher's own housing).
pub const CELL_CLEAR_M: f64 = 6.0;

/// The bodies that move with a gun (`Mount::body`), 0 for one it does not have.
pub type GunBodies = [i64; 2];
/// A gun that is part of its hull.
pub const NO_BODY: GunBodies = [0; 2];
/// In place of a housing: the gun stands round its ship's hull, so nothing of that ship is ever in its way.
pub const ROUND_HULL: i64 = -1;

/// One mount: its ship, where it sits in the ship's frame, the cone it covers, its weapon, and its state.
#[derive(Clone, Debug, PartialEq)]
pub struct Mount {
    /// The ship's body id.
    pub owner: i64,
    /// What its spread is hashed from (stable for its life).
    pub id: i64,
    pub local_at: Vector3,
    /// The cone's axis in the ship's frame: a turret's base up, a fixed gun's or a launcher's forward.
    pub axis: Vector3,
    /// Azimuth 0 round the axis, in the ship's frame.
    pub zero: Vector3,
    /// The lowest elevation above the cone's base plane, rad (the cone's half angle is 90 deg less this).
    pub min_elevation: f64,
    /// A fixed gun (Q71): it fires along its axis when its ship's helm brings the target onto the line. With an arc it is a gun on a
    /// hinge (`hinged`), which tilts along that line by itself.
    pub fixed: bool,
    /// The lowest elevation a target may lie at to be picked or held, rad: the aim's own, wider for a fixed gun so it holds
    /// a target the helm is turning onto.
    pub pick_min_elevation: f64,
    /// Its ship's loadout spreads this gun's fire (`spread_targets`): it takes a target no other such gun of its ship holds
    /// before one they hold.
    pub spread: bool,
    /// Its ship's loadout keeps this gun on capitals (`capitals_only`): it never takes a fighter.
    pub capitals_only: bool,
    /// Locked ahead, its shots crossing on the ship's middle line at the target's range (`crossing_kernels`); none: they
    /// follow the barrel.
    pub crossing: Option<Crossing>,
    /// Its barrels stand far apart round its hull: each bolt flies to where the target will be, crossing the others there but
    /// no nearer than this, m; none: they all fly along the barrels.
    pub meet_m: Option<f64>,
    /// From one of its barrels to the next, in the ship's frame, for a gun that aims itself in a cone; none: they share a muzzle.
    pub apart: Option<Vector3>,
    /// Its barrels fire one after the other, each once a cycle; off: all of them together.
    pub in_turn: bool,
    /// It takes turns with its ship's other such guns (`turns`), and may next fire by that turn no sooner than `turn_at`, s.
    pub takes_turns: bool,
    pub turn_at: f64,
    /// It left with a piece of its ship that flies by itself: its ship does not count it.
    pub away: bool,
    /// How unevenly it fires with the rest of its battery (`rain`); a plain gun by default.
    pub rain: Rain,
    /// A launcher that takes turns with its ship's others (`one_by_one`): how long after one of theirs its round may leave, s; 0: at any time.
    pub apart_s: f64,
    /// A launcher's tubes, each reloading by itself; none: it reloads as one.
    pub tubes: Option<one_by_one::Tubes>,
    /// On its pilot's trigger (`on_trigger`); none: it picks and fires by itself.
    pub trigger: Option<OnTrigger>,
    pub barrel_m: f64,
    pub spec: GunSpec,
    /// Its mount works (alive, its section standing, the ship neither disabled nor destroyed).
    pub works: bool,
    /// Its ship's rate of fire, 0 to 1 (half on last orders with the bridge lost).
    pub rate: f64,
    pub azimuth: f64,
    pub elevation: f64,
    /// The body it holds, 0 none.
    pub target: i64,
    /// Where on that body it aims, in the body's frame: a big hull's surface volume its own hull does not hide, else the
    /// centre (zero).
    pub aim_local: Vector3,
    pub ready_at: f64,
    pub burst_fired: u32,
    pub burst_started_s: f64,
    /// The burst under way of a gun that fires from a store on its pilot's trigger (`charged`).
    pub burst: charged::Burst,
    /// Ticks until it looks for a target again.
    pub pick_wait: u32,
    pub shots: i64,
    /// An interceptor's barrels in turn (M10-T13); a gun's is unused.
    pub battery: Battery,
    /// A gun that turns through an arc to one side (`capital_gun_arcs`), its `axis` and `zero` the arc's own; none for the rest.
    pub arc: Option<arcs::Arc>,
    /// A turret that lies folded until its ship fights (`turret_fold`), with the beam it may carry; none for the rest.
    pub fold: Option<Fold>,
    /// The bodies that move with that gun: what tilts, and a housing that only turns; 0 for none (a gun that is part of its hull).
    pub body: GunBodies,
    /// The shots it held for a friend in its line (`friend_lane`).
    pub wait: Wait,
    /// A housing without a weapon of its own that turns with several on it, and a launcher's place on one (`gun_house`).
    pub house: Option<House>,
    pub perch: Option<Perch>,
}

impl Mount {
    /// A mount at `local_at` covering a cone of `half_rad` round `axis` (ship frame), its barrel resting on the axis when
    /// `rest_on_axis` (a fixed gun, a launcher), else on the cone's edge toward `zero` (a turret lying on its base).
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        owner: i64,
        id: i64,
        local_at: Vector3,
        axis: Vector3,
        zero_hint: Vector3,
        half_rad: f64,
        rest_on_axis: bool,
        barrel_m: f64,
        spec: GunSpec,
    ) -> Mount {
        let axis = unit_or(axis, Vector3::new(0.0, 1.0, 0.0));
        let zero = flat_on(axis, zero_hint);
        let half = half_rad.clamp(0.0, std::f64::consts::PI);
        let min_elevation = (std::f64::consts::FRAC_PI_2 - half).max(-std::f64::consts::FRAC_PI_2);
        Mount {
            owner,
            id,
            local_at,
            axis,
            zero,
            min_elevation,
            fixed: rest_on_axis && !spec.launcher,
            pick_min_elevation: min_elevation,
            spread: false,
            capitals_only: false,
            crossing: None,
            meet_m: None,
            apart: None,
            in_turn: false,
            takes_turns: false,
            turn_at: f64::NEG_INFINITY,
            away: false,
            rain: Rain::default(),
            apart_s: 0.0,
            tubes: None,
            trigger: None,
            barrel_m: barrel_m.max(0.0),
            spec,
            works: true,
            rate: 1.0,
            azimuth: 0.0,
            elevation: if rest_on_axis {
                std::f64::consts::FRAC_PI_2
            } else {
                min_elevation.max(0.0)
            },
            target: 0,
            aim_local: Vector3::ZERO,
            ready_at: f64::NEG_INFINITY,
            burst_fired: 0,
            burst_started_s: 0.0,
            burst: charged::Burst::default(),
            pick_wait: 0,
            shots: 0,
            battery: Battery::row(spec.barrels as usize, barrel_m.max(0.0), spec.cycle_s),
            arc: None,
            fold: None,
            body: NO_BODY,
            wait: Wait::default(),
            house: None,
            perch: None,
        }
    }

    /// The same mount picking targets within `half_rad` of its axis (never narrower than its aim's cone).
    pub fn with_pick_cone(mut self, half_rad: f64) -> Mount {
        let half = half_rad.clamp(0.0, std::f64::consts::PI);
        self.pick_min_elevation = (std::f64::consts::FRAC_PI_2 - half).clamp(-std::f64::consts::FRAC_PI_2, self.min_elevation);
        self
    }

    // Barrel `barrel`'s own lane of the spread's hash, so two barrels never throw the same.
    fn lane_of(&self, barrel: u32) -> i64 {
        self.id.wrapping_mul(8).wrapping_add(i64::from(barrel))
    }

    // The barrels its next shot leaves from.
    fn volley(&self) -> std::ops::Range<u32> {
        let mut barrels = self.spec.barrels.max(1);
        if barrels == 1 && self.arc.is_some() {
            barrels = self.battery.count.max(1) as u32; // one shot at a time out of each barrel its model has
        } else if !self.in_turn {
            return 0..barrels;
        }
        let next = self.shots.rem_euclid(i64::from(barrels)) as u32;
        next..next + 1
    }

    /// When it may next fire: loaded again, and its turn come.
    pub fn due_at(&self) -> f64 {
        self.ready_at.max(self.turn_at)
    }

    // It fires now: when its next shot, or its next burst, may follow.
    fn fired(&mut self, now_s: f64) {
        let turns = if self.in_turn { self.spec.barrels.max(1) } else { 1 };
        let next = tk::next_ready(
            self.spec.cycle_s / f64::from(turns),
            self.spec.burst_shots,
            self.spec.burst_spacing_s,
            &mut self.burst_fired,
            &mut self.burst_started_s,
            now_s,
        );
        let next = if self.rain.uneven > 0.0 { self.next_slot(now_s) } else { next };
        self.ready_at = now_s + (next - now_s) / self.rate;
        self.shots += 1;
    }

    // A friend is in its line: the shot waits, and it looks for another target on the next tick when that is news.
    fn hold_for_friend(&mut self) {
        if self.wait.hold() {
            self.pick_wait = 0;
        }
    }
}

/// A ship's own bodies (its hull and its rotating sections), which never block or take its fire, and the target its brain
/// gives its anti-capital mounts, with the point its heavy weapons aim at there (its frame; none: the centre, M10-T16), and
/// what its pilot orders the mounts that fire by themselves.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Owner {
    pub body: i64,
    pub bodies: Vec<i64>,
    pub order: i64,
    pub order_aim: Option<Vector3>,
    /// The ship was ordered onto that target, its brain did not pick it: spreading heavy guns take it too.
    pub ordered: bool,
    pub fire: FireOrder,
    /// The turn of its guns that fire one after the other (`turns`).
    pub turn: turns::Turn,
    /// Where the guns on its pilot's trigger have their shots meet (`crossing_kernels::pilots`).
    pub pilots: PilotsCrossing,
    /// What its launchers' tubes load from, one a weapon, and whether one ran dry since its shell last asked.
    pub magazines: Vec<one_by_one::Magazine>,
    pub ran_dry: bool,
    /// A station's people hold their fire until they are attacked (`grid_kernels::Latch`): the sides its weapons are free against now;
    /// none for a ship, which fires at any hostile.
    pub free: Option<Vec<u32>>,
    /// The berths at its docks, and those of them a ship is in or docking at now, which no shot of its own may cross (`keep_clear`).
    pub berths: Vec<Block>,
    pub clear: Vec<Block>,
}

impl Owner {
    // Whether row `j` is a station this ship is sent at.
    pub(crate) fn attacks_station(&self, rows: &Rows, j: usize) -> bool {
        sent_at(rows, j, self.order, self.order_aim)
    }

    // Whether mount `m` of this ship must not fire now: under a cease fire all but a burst already begun.
    pub(crate) fn holds_fire(&self, m: &Mount) -> bool {
        self.fire.cease && m.burst_fired == 0
    }
}

/// `owner` takes `order` with its aim point, `ordered` when it was given and not its brain's own pick. Once an order it was given
/// ends, its spreading guns still on that target pick again at once and part evenly.
pub(crate) fn take_order(owner: &mut Owner, mounts: &mut [Mount], order: i64, aim: Option<Vector3>, ordered: bool) {
    let was = if owner.ordered && !ordered { owner.order } else { 0 };
    (owner.order, owner.order_aim, owner.ordered) = (order, aim, ordered);
    if was != 0 {
        for m in mounts.iter_mut().filter(|m| m.owner == owner.body && m.spread && m.target == was && m.trigger.is_none()) {
            m.target = 0;
            m.pick_wait = 0;
        }
    }
}

/// A shot this tick: the mount, where it leaves and how fast (World), and for a missile the body it is guided at.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Shot {
    pub mount: u32,
    pub start: Vector3,
    pub velocity: Vector3,
    pub target: i64,
}

/// A missile or torpedo in flight: its bolt row's id, the body it flies at (0 lost: straight on), its mount and guidance.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Missile {
    pub bolt: i64,
    pub target: i64,
    pub mount: u32,
    pub nav_gain: f64,
    pub turn_rad_s: f64,
    pub warhead: u8,
    /// Not yet on its way (`launchers::come_about`): fired by a pilot, or slow enough at first to turn onto it sharply.
    pub leaving: Option<Leaving>,
    /// Still speeding up; none once it flies at its top speed.
    pub speeding: Option<Speeding>,
}

/// What a step reads beside the rows: the hull rows in the sweep's order, each owner's row (-1: not in the rows this tick),
/// the hostility table by the core's faction indices (`factions` square), how to find a body's row, and the local frame's
/// own velocity against its anchor (missiles hold their speed against the anchor), and whether a far (tier) row is a target
/// too (M10-T85: a fight across the tier's edge; the far rolls).
pub struct GunWorld<'a, F: Fn(i64) -> Option<usize>> {
    pub rows: &'a Rows,
    pub hull_rows: &'a [u32],
    pub owner_rows: &'a [i32],
    pub relations: &'a Relations,
    pub row_of: F,
    pub rest: Vector3,
    pub tier_targets: bool,
}

impl<F: Fn(i64) -> Option<usize>> GunWorld<'_, F> {
    /// The same rows as the check for friends in the line reads them.
    pub fn sides(&self) -> Sides<'_> {
        Sides { rows: self.rows, hull_rows: self.hull_rows, relations: self.relations, rest: self.rest }
    }
}

/// Buffers a pick reuses from tick to tick, so a pick allocates nothing.
#[derive(Clone, Debug, Default)]
pub struct Scratch {
    ranked: Vec<(u8, usize, f64, usize, usize)>,
    points: Vec<(f32, usize, Vector3)>,
    /// The targets the other spreading guns of the picking mount's ship hold (`note_taken`).
    taken: Vec<i64>,
    /// The fighters the picking launcher leaves alone (`saving`).
    saved: saving::Saved,
    /// The order a step takes the mounts in (`turns::order`).
    pub turn_order: Vec<usize>,
    /// The check for friends in the line, off until its shell turns it on for the tick (`FriendLane::begin`).
    pub lane: FriendLane,
}

/// Before mount `i` picks: the targets held by the other spreading guns of its ship (its ship's mounts stand together in
/// the list). Nothing for a gun that does not spread.
pub fn note_taken(mounts: &[Mount], owner_of: &[u32], i: usize, scratch: &mut Scratch) {
    scratch.taken.clear();
    if !mounts[i].spread {
        return;
    }
    let o = owner_of[i];
    let first = (0..i).rev().take_while(|&k| owner_of[k] == o).last().unwrap_or(i);
    for (k, m) in mounts.iter().enumerate().skip(first).take_while(|&(k, _)| owner_of[k] == o) {
        if k != i && m.spread && m.target != 0 {
            scratch.taken.push(m.target);
        }
    }
}

/// Counts a step adds to (readouts).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Tally {
    /// Shots the gate allowed but the ship's own hull was in the way.
    pub blocked: i64,
    /// Picks that found a target.
    pub picks: i64,
    /// Candidates a pick passed over because the ship's own hull hid them.
    pub hidden: i64,
}

/// One tick of every mount, in order: targets kept or picked, guns laid and fired through their gate, launchers fired
/// when ready. Appends the shots (a gun's barrels one after the other).
#[allow(clippy::too_many_arguments)]
pub fn step<F: Fn(i64) -> Option<usize>>(
    mounts: &mut [Mount],
    owners: &mut [Owner],
    owner_of: &[u32],
    world: &GunWorld<'_, F>,
    now_s: f64,
    dt: f64,
    tick: i64,
    shots: &mut Vec<Shot>,
    scratch: &mut Scratch,
    tally: &mut Tally,
) {
    piloted::aim(mounts, owners, owner_of, world, dt);
    turns::gate(mounts, owners, owner_of);
    turns::order(mounts, &mut scratch.turn_order);
    for k in 0..mounts.len() {
        let i = scratch.turn_order[k];
        note_taken(mounts, owner_of, i, scratch);
        note_saved(mounts, owners, owner_of, world, i, now_s, scratch);
        arcs::refresh(mounts, i);
        housemates::share(mounts, i);
        let m = &mut mounts[i];
        if m.house.is_some() {
            continue; // laid by `gun_house::step`
        }
        if m.spec.role == ROLE_PD {
            if m.works && m.rate > 0.0 && world.owner_rows[owner_of[i] as usize] >= 0 {
                arcs::idle(m, dt); // a battery on an arc turns to what it wants
            }
            continue; // an interceptor: `capital_intercepts::Guards::step`
        }
        let o = owner_of[i] as usize;
        let Some(owner) = owners.get(o) else {
            continue;
        };
        let Some(r) = usize::try_from(world.owner_rows[o]).ok() else {
            continue; // out of the rows this tick (parked, pooled, in the tier): it holds its state
        };
        if !m.works || m.rate <= 0.0 || owner.is_dry(m) {
            m.rest();
            if m.arc.is_some_and(|a| a.want.is_some()) {
                arcs::idle(m, dt); // its housing turns for the other gun in it
            }
            continue;
        }
        let basis = world.rows.bases[r];
        let origin = world.rows.positions[r];
        let pivot = add(origin, xform(&basis, m.local_at));
        if let Some(t) = m.trigger {
            piloted::step(m, t, i, owner, world, r, &basis, pivot, now_s, dt, tick, shots);
            one_by_one::note(mounts, &mut owners[o], i, shots, now_s);
            turns::note(mounts, &mut owners[o], i, shots, now_s);
            continue;
        }
        m.keep_uneven(now_s, dt);
        if m.target != 0 && !bears(m, owner, world, r, &basis, pivot, m.target, PICK_REACH) {
            m.target = 0;
        }
        if m.pick_wait > 0 {
            m.pick_wait -= 1;
        } else if let Some((target, aim_local)) = aim_again::pick(m, owner, world, r, &basis, pivot, scratch, tally) {
            m.target = target;
            m.aim_local = aim_local;
            tally.picks += 1;
        }
        end_stalled_burst(m, now_s);
        let Some(j) = (m.target != 0).then(|| (world.row_of)(m.target)).flatten() else {
            arcs::idle(m, dt);
            continue;
        };
        if let Some(arc) = m.arc.as_mut() {
            arc.idle_s = 0.0;
        }
        m.wait.tick();
        if m.spec.launcher {
            if !owner.holds_fire(m) {
                launch(m, i, owner, world, r, &basis, pivot, j, now_s, dt, shots, &mut scratch.lane);
                one_by_one::note(mounts, &mut owners[o], i, shots, now_s);
            }
        } else if let Some(c) = m.crossing {
            fire_crossing(m, &c, i, owner, world, r, j, now_s, tick, shots, &mut scratch.lane, tally);
        } else {
            fire_gun(m, i, owner, world, r, &basis, pivot, j, now_s, dt, tick, shots, &mut scratch.lane, tally);
        }
        turns::note(mounts, &mut owners[o], i, shots, now_s);
    }
}

// A gun's tick at its target (row `j`): the lead and the slew, then its gate, its own hull, and the shot of every barrel.
#[allow(clippy::too_many_arguments)]
fn fire_gun<F: Fn(i64) -> Option<usize>>(
    m: &mut Mount,
    i: usize,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    j: usize,
    now_s: f64,
    dt: f64,
    tick: i64,
    shots: &mut Vec<Shot>,
    lane: &mut FriendLane,
    tally: &mut Tally,
) {
    let rows = world.rows;
    let frame = tk::Frame {
        pivot,
        up: normalized(xform(basis, m.axis)),
        forward: normalized(xform(basis, m.zero)),
        side: normalized(xform(basis, cross(m.axis, m.zero))),
    };
    let ship_velocity = rows.velocities[r];
    let mut gun = m.spec.gun();
    let capital = is_capital(rows, j);
    // A capital is within reach while its near side is: its centre may lie up to its radius further.
    if capital {
        gun.range_m += span_m(rows, j);
    }
    let a = match m.arc {
        Some(arc) => arcs::aim(&arc, m, &frame, ship_velocity, &gun, aim_point(rows, j, m.aim_local), target_velocity(world, j), dt),
        None => tk::aim(
            &frame,
            ship_velocity,
            m.azimuth,
            m.elevation,
            m.min_elevation,
            &gun,
            aim_point(rows, j, m.aim_local),
            target_velocity(world, j),
            dt,
        ),
    };
    m.azimuth = a.azimuth;
    m.elevation = a.elevation;
    let allowance = aim_allowance(rows, j);
    let open = if m.fixed {
        fixed_gate(m, &a, &gun, world, j, pivot, ship_velocity, now_s)
    } else {
        tk::gate(&a, &gun, allowance, m.due_at(), now_s)
    };
    if !open || m.arc.is_some_and(|a| a.waits) {
        return;
    }
    let from = if m.hinged() { add(pivot, scale(a.axis, m.barrel_m as f32)) } else { line_from(m, pivot, frame.up) };
    // A fixed gun's bolt flies down its barrel's line, wherever its aim point lies.
    let to = if m.fixed { add(pivot, scale(a.axis, a.range_m as f32)) } else { a.lead_point };
    if own_hull_blocks(world, owner, m.body, from, to) {
        // Its own hull came between (the ship or the target turned): it looks for another point or target.
        tally.blocked += 1;
        m.target = 0;
        return;
    }
    if owner.holds_fire(m) {
        return;
    }
    // Barrel `barrel`'s bolt: thrown off its line by the spread of tick `thrown`, or straight down it.
    let bolt = |m: &Mount, barrel: u32, thrown: Option<i64>| {
        let direction = thrown.map_or(a.axis, |t| tk::spread(a.axis, m.spec.spread_rad, m.lane_of(barrel), t));
        // A gun that turns: from its muzzle as its model, turned and tilted, holds it.
        let muzzle = m.arc.is_some().then(|| m.battery.muzzle_at(&frame, m.azimuth, m.elevation, barrel)).or_else(|| m.muzzle_apart(basis, pivot, barrel));
        let direction = muzzle.map_or(direction, |at| m.meeting(pivot, direction, a.lead_point, at));
        let (start, velocity) = tk::shot(pivot, a.axis, direction, m.barrel_m, ship_velocity, m.spec.speed_mps);
        (muzzle.unwrap_or(start), velocity)
    };
    let barrels = m.volley();
    // Neither the line it points along nor any bolt as it would be thrown may meet a friend.
    let lines = barrels.clone().flat_map(|k| [bolt(m, k, None), bolt(m, k, Some(tick))]);
    if waits(m, lane, owner, world, r, j, a.range_m, lines) {
        m.hold_for_friend();
        return;
    }
    m.wait.fired();
    m.fired(now_s);
    for barrel in barrels {
        let (start, velocity) = bolt(m, barrel, Some(tick));
        shots.push(Shot {
            mount: i as u32,
            start,
            velocity,
            target: m.target,
        });
    }
}

// A fixed gun's gate (Q71): ready, the target in reach, and the line its bolt flies (against the target's own motion over the
// flight) meeting the target's hull: its surface for a big hull, its sphere otherwise. Its arc is the helm's business.
#[allow(clippy::too_many_arguments)]
fn fixed_gate<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    a: &tk::Aim,
    gun: &Gun,
    world: &GunWorld<'_, F>,
    j: usize,
    pivot: Vector3,
    ship_velocity: Vector3,
    now_s: f64,
) -> bool {
    if a.range_m > gun.range_m || now_s + 1e-6 < m.due_at() {
        return false;
    }
    line_meets(world, j, gun, add(pivot, scale(a.axis, m.barrel_m as f32)), a.axis, ship_velocity, false)
}

// Whether a bolt of `gun` leaving `from` along `axis` (World) meets row `j`, against the target's own motion over the flight. The
// rotating sections of a far target count for a `far` shooter only: its rolls land on them, a bolt in play flies past.
fn line_meets<F: Fn(i64) -> Option<usize>>(
    world: &GunWorld<'_, F>,
    j: usize,
    gun: &Gun,
    from: Vector3,
    axis: Vector3,
    ship_velocity: Vector3,
    far: bool,
) -> bool {
    let rows = world.rows;
    let relative = sub(add(ship_velocity, scale(axis, gun.muzzle_speed as f32)), target_velocity(world, j));
    let flight = gun.lifetime_s.min(gun.range_m / gun.muzzle_speed.max(1.0));
    let to = add(from, scale(relative, flight as f32));
    let crosses = |p: Piece<'_>| enters_from_outside(p.surface, into_body(p.basis, p.origin, from), into_body(p.basis, p.origin, to));
    match rows.piece(rows.body_ids[j], Some(j)) {
        // Its rotating sections count too: the sweep lands a bolt on them as on the hull.
        Some(own) => {
            crosses(own)
                || rows.surfaces.as_ref().is_some_and(|all| {
                    let hull = rows.body_ids[j];
                    all.iter().any(|(&body, piece)| {
                        piece.named_by == hull
                            && body != hull
                            && Some((world.row_of)(body)).filter(|k| far || k.is_some()).and_then(|k| rows.piece(body, k)).is_some_and(crosses)
                    })
                })
        }
        None => segment_distance(from, to, rows.positions[j]) <= rows.radii[j] + gun.hit_radius,
    }
}

/// Whether row `j` is a capital to a gun: a capital or any hull bigger than a fighter.
pub fn is_capital(rows: &Rows, j: usize) -> bool {
    rows.kinds.get(j).copied() == Some(KIND_CAPITAL) || rows.radii[j] > FIGHTER_RADIUS_MAX_M
}

// A row's velocity as a lead reads it: a moving hull's own, the frame's rest for one with no body of its own.
pub(crate) fn target_velocity<F: Fn(i64) -> Option<usize>>(world: &GunWorld<'_, F>, j: usize) -> Vector3 {
    if world.rows.rigid[j] {
        world.rows.velocities[j]
    } else {
        world.rest
    }
}

// How far off row `j`'s aim point a gun's line may pass and still fire, m.
pub(crate) fn aim_allowance(rows: &Rows, j: usize) -> f64 {
    if is_capital(rows, j) {
        (span_m(rows, j) * CAPITAL_AIM_SHARE).max(CAPITAL_AIM_MIN_M)
    } else {
        rows.radii[j]
    }
}

// Where a mount's line of fire starts for the own-hull test: a turret's just over its base (a hinged gun's over its hinge), a fixed
// gun's at its muzzle (its bolt starts there, so the pod around its barrel never hides the target). `up` is the mount's axis in World.
pub(crate) fn line_from(m: &Mount, pivot: Vector3, up: Vector3) -> Vector3 {
    let lift = if m.fixed && !m.hinged() { m.barrel_m } else { LINE_LIFT_M };
    add(pivot, scale(up, lift as f32))
}

// Whether a shot of ship `owner` from `from` toward `to` goes into the space it keeps clear.
fn into_clear_space<F: Fn(i64) -> Option<usize>>(world: &GunWorld<'_, F>, owner: &Owner, from: Vector3, to: Vector3) -> bool {
    let rows = world.rows;
    !owner.clear.is_empty() && (world.row_of)(owner.body).is_some_and(|r| keep_clear::crossed(&owner.clear, &rows.bases[r], rows.positions[r], from, to))
}

/// Whether the line from `from` to `to` enters one of the ship's own hulls (its hull, rotating sections and other turning guns)
/// from outside, or goes on into the space it keeps clear. `gun` is the firing mount's own bodies (`Mount::body`): they turn with the
/// line, so they are never in the way (`ROUND_HULL`: nor is anything else of the ship).
pub fn own_hull_blocks<F: Fn(i64) -> Option<usize>>(world: &GunWorld<'_, F>, owner: &Owner, gun: GunBodies, from: Vector3, to: Vector3) -> bool {
    !gun.contains(&ROUND_HULL) && owner.bodies.iter().filter(|&&b| !gun.contains(&b)).any(|&b| enters_body(world.rows, b, (world.row_of)(b), from, to)) || into_clear_space(world, owner, from, to)
}

// Whether mount `m` of the ship at row `r` can hold body `target`: a live hostile ship or capital its ship perceives as
// hostile, within `reach` times its range and inside its cone.
#[allow(clippy::too_many_arguments)]
pub(crate) fn bears<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    target: i64,
    reach: f64,
) -> bool {
    (world.row_of)(target).is_some_and(|j| takes(m, owner, world, r, basis, pivot, j, reach))
}

// Whether row `j` is a live ship or capital that the ship at row `r` perceives as hostile; a station, or one it `spares`, only by its orders.
fn enemy<F: Fn(i64) -> Option<usize>>(owner: &Owner, world: &GunWorld<'_, F>, r: usize, j: usize) -> bool {
    capital_targets::enemy(world.rows, world.relations, r, &owner.bodies, (owner.order, owner.order_aim), j, world.tier_targets)
        && capital_targets::free_against(world.rows, owner.free.as_deref(), j)
}

// Whether row `j` is a target for mount `m` (see `bears`). A torpedo (an anti-capital launcher) takes capitals only.
#[allow(clippy::too_many_arguments)]
fn takes<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    j: usize,
    reach: f64,
) -> bool {
    let rows = world.rows;
    if !enemy(owner, world, r, j) || !stealth::locks(rows, r, j) || (m.capitals_only || m.spec.launcher && m.spec.role == ROLE_AC) && !is_capital(rows, j) {
        return false;
    }
    let rel = sub(place(rows, j, owner.order_aim), pivot);
    let d = f64::from(length(rel));
    if d - span_m(rows, j) > m.spec.reach_m() * reach || m.spec.launcher && into_clear_space(world, owner, pivot, add(pivot, rel)) {
        return false;
    }
    if let Some(arc) = &m.arc {
        let frame = tk::frame(basis, Vector3::ZERO, Vector3::ZERO, m.axis, m.zero);
        let slack = aim_allowance(rows, j) / d.max(1e-6) + arc.launch + if m.fixed { arcs::HELM_RAD } else { 0.0 };
        return d < 1e-6 || arc.bears(&frame, scale(rel, (1.0 / d) as f32), m.min_elevation, slack);
    }
    if let Some(c) = &m.crossing {
        // The helm aims it, so its cone stands round the ship's middle line and a pair either side holds the same targets.
        let rel = add(rel, xform(basis, sub(m.local_at, c.beside(m.local_at))));
        return in_cone(m, basis, rel, f64::from(length(rel)).max(1e-6));
    }
    d < 1e-6 || in_cone(m, basis, rel, d)
}

// Whether a World offset `rel` (length `d`) from the pivot lies inside the cone the mount picks in.
fn in_cone(m: &Mount, basis: &Basis, rel: Vector3, d: f64) -> bool {
    let along = f64::from(dot(xform_inv(basis, rel), m.axis)) / d;
    libm::asin(along.clamp(-1.0, 1.0)) >= m.pick_min_elevation
}

// A station comes after every live ship; ranks from the next up are disabled hulls and hulks.
const STATION_RANK: u8 = 4;
const DISABLED_RANK: u8 = 5;

// Where row `j` stands in mount `m`'s preference, 0 best: a live hull of its own class (anti-fighter guns fighters,
// anti-capital guns capitals, dual guns either; any class under a fighter order), a live hull of the other class, then a
// disabled hull or a hulk, engaged only when nothing live is in reach. A spreading gun ranks each one another such gun of its
// ship holds (`taken`) just below the same one free; among those it held, `choose` takes the least held.
fn rank(m: &Mount, rows: &Rows, j: usize, any_class: bool, taken: &[i64]) -> u8 {
    if is_station(rows, j) {
        return STATION_RANK;
    }
    let capital = is_capital(rows, j);
    let off_class = match m.spec.role {
        ROLE_AF => capital,
        ROLE_AC => !capital,
        _ => false, // a gun for both has no off class
    };
    let disabled = rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) != 0;
    let shared = m.spread && taken.contains(&rows.body_ids[j]);
    DISABLED_RANK * u8::from(disabled) + 2 * u8::from(off_class && !any_class) + u8::from(shared)
}

// Mount `m`'s pick on its staggered beat, and the point on the target to aim at: its brain's order (an anti-capital or dual
// weapon; one that spreads finds its own unless the ship was ordered onto it, `Owner::ordered`) when that bears and shows,
// else the best hostile by `rank` in reach and cone, nearest first, that its own hull does not wholly hide. A mount holding a target trades it only for its order or a
// better-ranked one, so it never leaves a fighter for a nearer fighter. An order on a fighter (only the player gives one) is every
// gun's that bears on it, and a gun it does not bear on takes the nearest hostile, whatever its class. A capital its pilot ordered
// (`FireOrder::on_target`) is every gun's too, an anti-fighter one's while no fighter is in its reach. None: it keeps what it holds
// (or nothing) and looks again `PICK_EVERY` ticks later, `HIDDEN_WAIT` when its own hull hid every candidate and it holds nothing.
#[allow(clippy::too_many_arguments)]
fn choose<F: Fn(i64) -> Option<usize>>(
    m: &mut Mount,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    scratch: &mut Scratch,
    tally: &mut Tally,
) -> Option<(i64, Vector3)> {
    let Scratch { ranked, points, taken, saved, lane, .. } = scratch;
    let rows = world.rows;
    let from = line_from(m, pivot, normalized(xform(basis, m.axis)));
    m.pick_wait = PICK_EVERY - 1;
    let fighter_order = owner.order != 0 && (world.row_of)(owner.order).is_some_and(|j| !is_capital(rows, j));
    // Under a fighter order the class does not count: the nearest live hostile first.
    let rank_of = |j: usize| rank(m, rows, j, fighter_order, taken);
    let mut fighter_about = || {
        world.hull_rows.iter().any(|&h| {
            let j = h as usize;
            !is_capital(rows, j)
                && rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) == 0
                && !saved.holds(rows, j)
                && takes(m, owner, world, r, basis, pivot, j, PICK_REACH)
                && visible_point(m, world, owner, basis, from, j, points).is_some()
        })
    };
    // A mount that held a shot for a friend passes over the targets with a friend in the line for a while.
    let wary = m.wait.wary > 0 && lane.on() && !m.fixed && m.crossing.is_none();
    let mut shy = |j: usize, at: Vector3| wary && line_waits(m, lane, owner, world, r, basis, from, j, at);
    let mut passed = false;
    let on_target = owner.fire.on_target;
    let heavy = m.spec.role != ROLE_AF && (!m.spread || on_target || owner.ordered);
    if owner.order != 0 && (heavy || fighter_order || (on_target && !fighter_about())) {
        // Heavy weapons aim at the subsystem the brain names when their own hull does not hide it (M10-T16, Q17), every gun at
        // the part its pilot picked.
        let ordered = (world.row_of)(owner.order).and_then(|j| {
            let at = owner.order_aim.filter(|_| m.spec.role == ROLE_AC || owner.fire.on_part || is_station(rows, j))?;
            (m.spec.launcher || !hidden(m, world, owner, basis, from, aim_point(rows, j, at))).then_some(at)
        });
        if m.target == owner.order {
            if !(world.row_of)(owner.order).is_some_and(|j| shy(j, m.aim_local)) {
                return ordered.filter(|&at| at != m.aim_local).map(|at| (owner.order, at));
            }
        } else if bears(m, owner, world, r, basis, pivot, owner.order, 1.0)
            && let Some(aim) = ordered.or_else(|| {
                (world.row_of)(owner.order).and_then(|j| visible_point(m, world, owner, basis, from, j, points))
            })
        {
            passed = (world.row_of)(owner.order).is_some_and(|j| shy(j, aim));
            if !passed {
                return Some((owner.order, aim));
            }
        }
    }
    // Only a better rank than the held target's is worth a look.
    let bar = match (m.target != 0).then(|| (world.row_of)(m.target)).flatten() {
        // With a friend in its line, any other live hostile is better.
        Some(j) if shy(j, m.aim_local) => {
            passed = true;
            rank_of(j).max(DISABLED_RANK)
        }
        Some(j) => rank_of(j),
        None if m.target != 0 => return None,
        None => u8::MAX,
    };
    if bar == 0 {
        return None;
    }
    // Every hostile it could take, best first; its own hull is tested only down that list, until one shows.
    ranked.clear();
    for (k, &h) in world.hull_rows.iter().enumerate() {
        let j = h as usize;
        if saved.holds(rows, j) || !takes(m, owner, world, r, basis, pivot, j, PICK_REACH) {
            continue;
        }
        let class = rank_of(j);
        if class < bar {
            // A spreading gun that must share takes the target fewest of its ship's other spreading guns hold.
            let holders = if m.spread { taken.iter().filter(|&&t| t == rows.body_ids[j]).count() } else { 0 };
            ranked.push((class, holders, f64::from(dist_sq(rows.positions[j], pivot)), k, j));
        }
    }
    // Equal keys keep the hull rows' order, so a pick never depends on the sort.
    ranked.sort_unstable_by(|a, b| a.0.cmp(&b.0).then(a.1.cmp(&b.1)).then(a.2.total_cmp(&b.2)).then(a.3.cmp(&b.3)));
    let mut spare = None;
    for &(_, _, _, _, j) in ranked.iter() {
        if let Some(aim) = visible_point(m, world, owner, basis, from, j, points) {
            if !shy(j, aim) {
                return Some((rows.body_ids[j], aim));
            }
            passed = true;
            spare = spare.or(Some((rows.body_ids[j], aim)));
            continue;
        }
        tally.hidden += 1;
    }
    if passed {
        m.wait.wary = WARY_TICKS; // it does not turn back while the friend is there
        return spare.filter(|_| m.target == 0); // a gun with no target lies on the best and waits
    }
    // Only hulls its own hull hides: they take a while to come round.
    if m.target == 0 && !ranked.is_empty() {
        m.pick_wait = HIDDEN_WAIT - 1;
    }
    None
}

// Where on row `j`, in its body frame, mount `m` at `from` can see past its own hull (`own_basis`): the centre when it shows (always, for a
// launcher), else for a big hull the first that shows of the `AIM_POINTS_TRIED` surface volumes lying highest over the mount's base; none when
// it hides them all, but the centre for a gun with no swing whose barrel looks out past its own hull (a keel gun under the bow's tip).
fn visible_point<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    world: &GunWorld<'_, F>,
    owner: &Owner,
    own_basis: &Basis,
    from: Vector3,
    j: usize,
    points: &mut Vec<(f32, usize, Vector3)>,
) -> Option<Vector3> {
    let rows = world.rows;
    // On a station every gun aims at the point its captain names there.
    if is_station(rows, j) {
        return owner.order_aim.filter(|&at| m.spec.launcher || !hidden(m, world, owner, own_basis, from, aim_point(rows, j, at)));
    }
    // A launcher's rounds climb out of their cells and turn: its own hull never hides a target.
    if m.spec.launcher || !hidden(m, world, owner, own_basis, from, rows.positions[j]) {
        return Some(Vector3::ZERO);
    }
    let surface = rows.surface(j)?;
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    // The parts lying highest over the mount's base (for a fixed gun, nearest its line) clear its own hull most easily.
    let axis = normalized(xform(own_basis, m.helm_line()));
    // A gun with no swing never points at them: when its barrel's own line is free, its helm can bring that line onto the target.
    let line_free = m.fixed
        && m.crossing.is_none()
        && (m.hinged() || m.min_elevation >= std::f64::consts::FRAC_PI_2)
        && !own_hull_blocks(world, owner, m.body, from, add(from, scale(axis, m.spec.reach_m() as f32)));
    points.clear();
    points.extend(surface.volumes.iter().enumerate().map(|(k, v)| {
        let local = Vector3::new(v.centre[0] as f32, v.centre[1] as f32, v.centre[2] as f32);
        (-dot(normalized(sub(add(origin, xform(basis, local)), from)), axis), k, local)
    }));
    // Only the best few are tried, so only they are put in order (ties by the volume's place).
    let best = |a: &(f32, usize, Vector3), b: &(f32, usize, Vector3)| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1));
    if points.len() > AIM_POINTS_TRIED {
        points.select_nth_unstable_by(AIM_POINTS_TRIED - 1, best);
        points.truncate(AIM_POINTS_TRIED);
    }
    points.sort_unstable_by(best);
    points
        .iter()
        .find(|&&(_, _, local)| !hidden(m, world, owner, own_basis, from, add(origin, xform(basis, local))))
        .map(|&(_, _, local)| local)
        .or(line_free.then_some(Vector3::ZERO))
}

// The World point a gun aims at on row `j`: `aim_local` in its body frame.
pub(crate) fn aim_point(rows: &Rows, j: usize, aim_local: Vector3) -> Vector3 {
    add(rows.positions[j], xform(&rows.bases[j], aim_local))
}

// `hint` laid flat on the plane across unit `axis` (unit); any direction across it when `hint` runs along it.
fn flat_on(axis: Vector3, hint: Vector3) -> Vector3 {
    for h in [hint, Vector3::new(0.0, 0.0, -1.0), Vector3::new(0.0, 1.0, 0.0)] {
        let flat = sub(h, scale(axis, dot(axis, h)));
        if f64::from(dot(flat, flat)) > 1e-4 {
            return normalized(flat);
        }
    }
    normalized(cross(axis, Vector3::new(1.0, 0.0, 0.0)))
}

fn unit_or(v: Vector3, fallback: Vector3) -> Vector3 {
    if f64::from(dot(v, v)) < 1e-12 {
        fallback
    } else {
        normalized(v)
    }
}

pub(crate) mod aim_again;
mod charged;
mod friends;
mod housemates;
mod launchers;
pub(crate) mod one_by_one;
mod locked_ahead;
pub(crate) mod piloted;
pub mod racks;
mod rain;
mod saving;
mod spec;
pub(crate) mod turns;
mod upkeep;
pub(crate) use launchers::{Speeding, leaving, mark_on, publish_thrust, steer_missiles};
pub(crate) use spec::{GunSpec, SpeedUp};
pub(crate) use locked_ahead::{crossing_open, crossing_range};
pub(crate) use rain::Rain;
pub(crate) use saving::note_saved;
pub(crate) use upkeep::{end_stalled_burst, remove_owner};

#[cfg(test)]
mod tests;
