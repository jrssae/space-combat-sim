// Capital beams as rows (M10-T12, D12.9): every beam emitter of every capital in play is a row with no node per shot. A pulsed
// beam lands once on the first hull on its line; a sustained one stays on for a few seconds and lands each tick on the first
// hull under its line while its emitter sweeps after the target. Each emitter charges, fires and cools on sim time, keeps to
// its mount's arc and picks targets by what its ship perceives (the renegades' disguise). Run once a tick on the main thread
// over the rows of the tick's sync, in emitter order, so 1 and 6 threads land the same beams. Engine-free (test_sim_core
// reads this file): rows in, plain numbers out, no statics.
use godot::builtin::{Basis, Vector3};

use crate::capital_targets::{KIND_CAPITAL, KIND_SHIP, enemy, free_against, target_hull};
use crate::crossing_kernels::{self as cross_k, Crossing, PilotsCrossing};
use crate::friend_lane::{Asker, FriendLane, Sides, Wait, enters_body};
use crate::keep_clear::{self, Block};
use crate::on_trigger::{FireOrder, OnTrigger};
use crate::relations::Relations;
use crate::rows::{FLAG_DISABLED, FLAG_HULK, FLAG_SHELTERED, Piece, Rows, Surface};
use crate::station_target::{is_station, place, span_m};
use crate::stealth;
use crate::surface::{into_body, sweep};
use crate::v3::{add, cross, dist_sq, dot, length, normalized, scale, sub, xform, xform_inv};

/// A pulsed beam: one tick, the first hull on the line.
pub const PULSED: u8 = 1;
/// A sustained beam: on for `on_s`, each tick to the first hull under the line, sweeping.
pub const SUSTAINED: u8 = 2;

/// Where an emitter is in its cycle.
pub const READY: u8 = 0;
pub const CHARGING: u8 = 1;
pub const FIRING: u8 = 2;
pub const COOLING: u8 = 3;

/// The target kinds a beam takes (the core's entity kinds): ships and capitals.
/// A fighter's line is measured against this share of its bounding sphere (hulls are thinner than their spheres; as
/// the far fire's shot model).
pub const SPHERE_FACTOR: f64 = 0.7;
/// The least angle off the target an emitter fires within, rad (half a degree; a big hull's own size widens it).
const GATE_MIN_RAD: f64 = 0.5 * std::f64::consts::PI / 180.0;
/// An emitter with no target looks for one this many ticks apart, staggered by its index, so a fleet's idle beams do not
/// all walk the rows in the same tick.
pub const PICK_EVERY: u32 = 15;
/// A phase ends when this little is left, so a timer counted down in ticks ends on the tick it should (not one later for a
/// rounding error).
const TIMER_EPS: f64 = 1e-9;

/// The longest a beam burns in one go, s, the standard of every beam weapon. On a pilot's trigger a full charge lasts this long.
pub const BEAM_MAX_ON_S: f64 = 5.0;
/// A quick emitter's full charge lasts at most this share of its cycle, so it still has to fill up again.
const ON_SHARE_MAX: f64 = 5.0 / 6.0;

/// One weapon's numbers, from its `WeaponSpec` (the hull's `damage_scale` already in `damage` and `dps`).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct BeamSpec {
    pub kind: u8,
    /// A pulse's hull points.
    pub damage: f64,
    /// A sustained beam's hull points a second while on.
    pub dps: f64,
    pub on_s: f64,
    /// From one shot's start to the next's, s.
    pub cycle_s: f64,
    pub charge_s: f64,
    pub range_m: f64,
    /// How fast the emitter turns its beam, rad/s (its traverse, and a sustained beam's sweep).
    pub turn_rad_s: f64,
}

impl BeamSpec {
    /// How long a full charge keeps it on for a pilot, s.
    pub fn burn_s(&self) -> f64 {
        (self.cycle_s * ON_SHARE_MAX).clamp(0.001, BEAM_MAX_ON_S)
    }

    // How long an empty one takes to fill, s: with the burn, as long as from one shot to the next by itself.
    fn refill_s(&self) -> f64 {
        (self.cycle_s + self.charge_s - self.burn_s()).max(0.001)
    }

    // What a full charge does, hull points: one cycle's damage.
    fn whole_damage(&self) -> f64 {
        if self.kind == SUSTAINED { self.dps * self.on_s } else { self.damage }
    }
}

/// One emitter: its ship, where it sits and looks in the ship's frame, its arc, its weapon, and its state.
#[derive(Clone, Debug, PartialEq)]
pub struct Beam {
    /// The ship's body id.
    pub owner: i64,
    pub local_at: Vector3,
    pub local_fwd: Vector3,
    /// The cosine of the arc's half angle.
    pub arc_cos: f64,
    /// Locked ahead, its line crossing the ship's middle line at the target's range (`crossing_kernels`): it does not turn on
    /// its target by itself, and its arc, round the middle line, only says what it holds. None: it turns freely in its arc.
    pub crossing: Option<Crossing>,
    /// On its pilot's trigger (`on_trigger`): while that is switched on it burns, at the selected target within its arc or ahead, until
    /// its charge is used up. None: it picks and fires by itself.
    pub trigger: Option<OnTrigger>,
    /// What a beam on the trigger, or one that holds, has left to burn, 0 to 1.
    pub charge: f64,
    pub spec: BeamSpec,
    /// A small emitter against small craft: it takes ships before capitals and leaves its brain's order to the big ones (never its
    /// pilot's word), and of the ships it holds one the fewest of its ship's other small emitters are on.
    pub small_craft: bool,
    /// It is as much against fighters as against capitals: it takes the nearest of either.
    pub any_craft: bool,
    /// It swings so wide that its own ship can stand in its line: it holds no target behind its own hull, and never burns through
    /// it (one that is on goes off until its line is clear). The other emitters' arcs keep clear of the hull by themselves.
    pub past_own_hull: bool,
    /// It is locked ahead but for a cone it turns in: by itself it burns the middle, as the locked ones do (`reaches_part`).
    pub in_cone: bool,
    /// By itself it burns its charge down as a pilot's does, for as long as its target stays in its line, in place of its shot and
    /// its cycle.
    pub holds: bool,
    /// On the trigger it turns on the selected target itself inside its arc (`piloted::way`), in place of the point its ship's other beams meet in.
    pub swings: bool,
    /// How long a beam that holds has been on past its target, s.
    pub missed_s: f64,
    /// It takes turns with the other emitters of its ship in the same group; none: it fires whenever it is ready.
    pub turn: Option<Turn>,
    /// It is the barrel of a turret that turns by itself (`turret_fold`), which says where it points; none: it turns itself.
    pub ride: Option<Ride>,
    pub pod: Option<pod::Pod>,
    /// Whoever commands its ship keeps it from charging: a gun too dear for the target it holds.
    pub kept: bool,
    /// Its damage goes to the whole hull it strikes, whatever part that was (`Capital::hit_whole`). On the trigger it burns no charge down:
    /// held for a while the trigger sets it off (`hold`), and it charges, fires its one shot and cools, whatever the pilot does then.
    pub whole: bool,
    pub hold: Hold,
    /// Its mount works (alive, its section standing, the ship neither disabled nor destroyed).
    pub works: bool,
    /// Its ship's rate of fire, 0 to 1 (half on last orders with the bridge lost).
    pub rate: f64,
    /// It left with a piece of its ship that flies by itself: its ship does not count it.
    pub away: bool,
    pub phase: u8,
    /// Seconds left in the phase.
    pub timer: f64,
    /// The body it holds, 0 none.
    pub target: i64,
    /// Where its beam points, a unit vector in the ship's frame.
    pub aim: Vector3,
    /// Ticks until it looks for a target again.
    pub pick_wait: u32,
    /// What a sustained beam that went off for a friend in its line has left of its time on, s; 0: it has not begun.
    pub left_s: f64,
    /// The body it turned from because a friend was in that line, to come back to once it is clear; 0 none.
    pub passed: i64,
    /// The shots it held for a friend in its line (`friend_lane`).
    pub wait: Wait,
}

/// An emitter's place among those of its ship that fire in turn: their group, the least time between two of them lighting up, s,
/// and how long ago this one did.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Turn {
    pub group: i64,
    pub gap_s: f64,
    pub since_s: f64,
}

/// A beam on a turret: which of its ship's folding turrets, the cosine of the cone overhead the turret cannot reach, whether it is
/// up, and the way its barrel points now (ship frame).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Ride {
    pub turret: usize,
    pub over_cos: f64,
    pub up: bool,
    pub way: Vector3,
}

/// A turret's beam bends this far off its barrel's line to meet what it is laid on (half a degree), cosine.
const RIDE_GATE_COS: f64 = 0.999_961_923_064_171_3;

impl Beam {
    pub fn new(
        owner: i64,
        local_at: Vector3,
        local_fwd: Vector3,
        arc_half_rad: f64,
        spec: BeamSpec,
    ) -> Beam {
        let fwd = normalized(local_fwd);
        Beam {
            owner,
            local_at,
            local_fwd: fwd,
            arc_cos: libm::cos(arc_half_rad.clamp(0.0, std::f64::consts::PI)),
            crossing: None,
            trigger: None,
            charge: 1.0,
            spec,
            small_craft: false,
            any_craft: false,
            past_own_hull: false,
            in_cone: false,
            holds: false,
            swings: false,
            missed_s: 0.0,
            turn: None,
            ride: None,
            pod: None,
            kept: false,
            whole: false,
            hold: Hold::default(),
            works: true,
            away: false,
            rate: 1.0,
            phase: READY,
            timer: 0.0,
            target: 0,
            aim: fwd,
            pick_wait: 0,
            left_s: 0.0,
            passed: 0,
            wait: Wait::default(),
        }
    }

    // It goes off with its time on not used up: charged still, it keeps what is left.
    fn stay_charged(&mut self) {
        self.phase = CHARGING;
        self.left_s = self.timer;
        self.timer = 0.0;
    }

    // Its time on is over, all of it used or given up: it recharges.
    fn cool(&mut self) {
        self.phase = COOLING;
        self.timer = (self.spec.cycle_s - self.spec.on_s).max(0.0);
        self.left_s = 0.0;
    }
}

/// A ship's own bodies (its hull and its rotating sections), which its beams pass through, and the target its brain gives,
/// with the point to sweep there (its frame; none: the centre, M10-T16), and what its pilot orders the emitters that fire by
/// themselves.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Owner {
    pub body: i64,
    pub bodies: Vec<i64>,
    pub order: i64,
    pub order_aim: Option<Vector3>,
    pub fire: FireOrder,
    /// Where the beams on its pilot's trigger meet (`crossing_kernels::pilots`).
    pub pilots: PilotsCrossing,
    /// The way in and out of its docking bay, for a ship whose beams can reach across it (`bay_lane`).
    pub lane: Option<Lane>,
    /// A station's people hold their fire until they are attacked (`grid_kernels::Latch`): the sides its weapons are free against now;
    /// none for a ship, which fires at any hostile.
    pub free: Option<Vec<u32>>,
    /// The berths at its docks, and those of them a ship is in or docking at now, which no shot of its own may cross (`keep_clear`).
    pub berths: Vec<Block>,
    pub clear: Vec<Block>,
}

/// A beam landed this tick: the emitter, the hull (`Rows::hull_at`'s index: a row, or a far capital's rotating section), where,
/// the surface volume it entered (-1 for a sphere), and the hull points.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct BeamHit {
    pub beam: u32,
    pub hull: u32,
    pub point: Vector3,
    pub volume: i32,
    pub damage: f64,
}

/// A beam to draw this tick: the emitter, its phase, the line's ends (World), and whether it ends on a hull.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct BeamDraw {
    pub beam: u32,
    pub phase: u8,
    pub from: Vector3,
    pub to: Vector3,
    pub hit: bool,
}

/// What a step reads beside the rows: the hull rows in the sweep's order, each owner's row (-1: not in the rows this tick),
/// the hostility table by the core's faction indices (`factions` square), and how to find a body's row.
pub struct BeamWorld<'a, F: Fn(i64) -> Option<usize>> {
    pub rows: &'a Rows,
    pub hull_rows: &'a [u32],
    pub owner_rows: &'a [i32],
    pub relations: &'a Relations,
    pub row_of: F,
}

impl<F: Fn(i64) -> Option<usize>> BeamWorld<'_, F> {
    // The same rows as the check for friends in the line reads them. A beam takes no time, so nobody moves while it flies.
    fn sides(&self) -> Sides<'_> {
        Sides { rows: self.rows, hull_rows: self.hull_rows, relations: self.relations, rest: Vector3::ZERO }
    }
}

/// One tick of every emitter, in order: phases on by `dt`, targets kept or picked, beams turned and fired. Appends the
/// hits and the lines to draw. A beam that fires by itself does not light, and one that is on goes off, while a friend is in its
/// line (`lane`) or a craft on its way in or out of its ship's own bay (`bay_lane`, a pilot's too): one charged waits, one that went off keeps the rest of its time on. Those that burn a charge down: `burning`.
#[allow(clippy::too_many_arguments)]
pub fn step<F: Fn(i64) -> Option<usize>>(
    beams: &mut [Beam],
    owners: &mut [Owner],
    owner_of: &[u32],
    world: &BeamWorld<'_, F>,
    dt: f64,
    lane: &mut FriendLane,
    hits: &mut Vec<BeamHit>,
    draws: &mut Vec<BeamDraw>,
) {
    piloted::aim(beams, owners, owner_of, world, dt);
    let drawn = draws.len();
    for i in 0..beams.len() {
        let (before, rest) = beams.split_at_mut(i);
        let Some((b, after)) = rest.split_first_mut() else {
            break;
        };
        let others = Others { before, after };
        let o = owner_of[i] as usize;
        let Some(owner) = owners.get(o) else {
            continue;
        };
        let Some(r) = usize::try_from(world.owner_rows[o]).ok() else {
            continue; // out of the rows this tick (parked, pooled): it holds its state
        };
        if b.trigger.is_some() && !b.works {
            b.trigger = b.trigger.map(|t| OnTrigger { held: false, ..t }); // the press goes on: `Hold::spent` stays
            b.hold.held_s = 0.0;
            if !b.whole {
                b.phase = READY;
                continue;
            }
        }
        if b.holds && b.trigger.is_none() && (!b.works || b.rate <= 0.0) {
            burning::goes_off(b);
            continue;
        }
        if !b.works || b.rate <= 0.0 {
            if b.phase == FIRING || b.phase == CHARGING {
                b.phase = COOLING;
                b.timer = b.spec.cycle_s;
                b.left_s = 0.0;
            }
            continue;
        }
        if let Some(t) = b.turn.as_mut() {
            t.since_s += dt * b.rate;
        }
        let basis = world.rows.bases[r];
        let origin = world.rows.positions[r];
        let from = add(origin, xform(&basis, b.local_at));
        if let Some(t) = b.trigger {
            b.target = if piloted::selected(t.target, b.swings, owner, world, r).is_some() { t.target } else { 0 };
        } else if b.target != 0 && !bears(b, owner, world, r, &basis, from, b.target) {
            b.target = 0;
        }
        if b.target != 0 {
            b.wait.tick();
        }
        let ceased = owner.fire.cease && b.trigger.is_none();
        if ceased && !b.holds && (b.phase == FIRING || b.left_s > 0.0) {
            b.cool(); // off at once, and it recharges as at the end of its time on
        } else if ceased && b.phase == CHARGING {
            b.phase = READY;
        }
        if b.phase == READY && b.passed != 0 {
            come_back(b, lane, owner, world, r, &basis, from);
        }
        if b.trigger.is_some() {
            // its pilot picks
        } else if owner.fire.on_target
            && b.phase == READY
            && b.target != owner.order
            && owner.order != 0
            && b.passed != owner.order
            && bears(b, owner, world, r, &basis, from, owner.order)
        {
            b.target = owner.order; // the one its pilot selected, before each shot
        } else if b.phase == READY && b.target == 0 {
            b.target = choose(b, owner, world, r, &basis, from, &others);
        } else if b.phase == READY && gives_way(b, owner, world) {
            // What it holds gives way to a better target before each shot (M10-T14 review): a ready emitter charges at once, so
            // this looks every time, not on the pick beat.
            b.pick_wait = 0;
            let better = choose(b, owner, world, r, &basis, from, &others);
            if better != 0 {
                b.target = better;
            }
        }
        // A sustained beam that lost its target holds its line for the rest of its time on; an idle emitter rests forward.
        let rest = if b.phase == FIRING {
            b.aim
        } else {
            b.local_fwd
        };
        let aim = owner.order_aim.filter(|_| b.target == owner.order).filter(|&at| reaches_part(b, owner, world, &basis, from, at));
        if b.trigger.is_some() {
            let wanted = piloted::way(b, owner, world, &basis, from, aim);
            b.aim = if b.crossing.is_some() { wanted } else { turned(b.aim, wanted, b.spec.turn_rad_s * dt) };
        } else if let Some(c) = b.crossing {
            b.aim = cross_k::direction(b.local_at, target_at(world, b.target, aim).map(|at| c.range_m(&basis, origin, at)));
        } else if let Some(ride) = b.ride {
            let wanted = target_dir(world, &basis, from, b.target, aim).filter(|d| f64::from(dot(*d, ride.way)) >= RIDE_GATE_COS);
            b.aim = wanted.unwrap_or(ride.way);
        } else {
            let wanted = target_dir(world, &basis, from, b.target, aim).unwrap_or(rest);
            b.aim = turned(b.aim, wanted, b.spec.turn_rad_s * dt);
        }
        if b.trigger.is_some() && !b.whole {
            burning::by_trigger(b, i, owner, world, &basis, from, dt, hits, draws);
            continue;
        }
        let ready = !b.kept && b.ride.is_none_or(|ride| ride.up);
        if b.holds && b.trigger.is_none() {
            let on_line = ready && !ceased && b.target != 0 && on_target(world, &basis, from, b, aim);
            let blocked = (on_line && b.charge >= 1.0 || b.phase == FIRING) && friend_in_line(b, lane, owner, world, r, &basis, from);
            if blocked {
                burning::goes_off(b);
                hold(b, lane, owner, world, r, &basis, from, &others);
            }
            burning::by_itself(b, i, owner, world, &basis, from, dt, on_line && !blocked, hits, draws);
            continue;
        }
        // A pilot's beam looks for no other target: it waits for the ship's own traffic as for its own hull.
        let traffic = b.trigger.is_some() && bay_lane::is_shut(b, owner, b.aim);
        let own_hull = b.phase != COOLING && (traffic || own_hull_along(b, owner, world, from, normalized(xform(&basis, b.aim))));
        match b.phase {
            COOLING => {
                b.timer -= dt * b.rate;
                if b.timer <= TIMER_EPS {
                    b.phase = READY;
                    b.timer = 0.0;
                }
            }
            READY => {
                // A pilot's word goes: no friend in the line keeps the charge from starting, and the ship's own traffic only keeps the shot waiting.
                let piloted = b.trigger.is_some();
                let may = (piloted || !own_hull) && ready && others.leave_a_turn(b);
                let asked = match b.trigger {
                    Some(t) => b.hold.step(t.held, dt),
                    None => !ceased && b.target != 0 && on_target(world, &basis, from, b, aim),
                };
                if may && asked {
                    if !piloted && friend_in_line(b, lane, owner, world, r, &basis, from) {
                        hold(b, lane, owner, world, r, &basis, from, &others);
                        continue;
                    }
                    b.phase = CHARGING;
                    b.timer = b.spec.charge_s;
                    b.hold = Hold { held_s: 0.0, spent: true, ..b.hold };
                    if let Some(t) = b.turn.as_mut() {
                        t.since_s = 0.0;
                    }
                }
            }
            CHARGING => {
                // By itself it gives up with its target; set off by a pilot nothing calls it back.
                if b.trigger.is_none() && (b.kept || b.target == 0) {
                    if b.left_s > 0.0 {
                        b.cool();
                    } else {
                        b.phase = READY;
                    }
                } else {
                    b.timer -= dt;
                    draws.push(BeamDraw {
                        beam: i as u32,
                        phase: CHARGING,
                        from,
                        to: from,
                        hit: false,
                    });
                    // Charged, a locked beam waits for its ship's helm to bring its line onto the target, a turret's for its turret.
                    let on_line = !own_hull && ((b.crossing.is_none() && b.ride.is_none()) || b.trigger.is_some() || on_target(world, &basis, from, b, aim));
                    if b.timer <= TIMER_EPS && on_line {
                        if b.trigger.is_none() && friend_in_line(b, lane, owner, world, r, &basis, from) {
                            hold(b, lane, owner, world, r, &basis, from, &others);
                            continue;
                        }
                        b.wait.fired();
                        if b.spec.kind == SUSTAINED {
                            b.phase = FIRING;
                            b.timer = if b.left_s > 0.0 { b.left_s } else { b.spec.on_s };
                            b.left_s = 0.0;
                        } else {
                            fire(b, i, owner, world, &basis, from, b.spec.damage, hits, draws);
                            b.phase = COOLING;
                            b.timer = b.spec.cycle_s;
                        }
                    }
                }
            }
            FIRING => {
                if own_hull {
                    b.stay_charged(); // it swept onto its own ship: on again once it is past
                    continue;
                }
                if friend_in_line(b, lane, owner, world, r, &basis, from) {
                    b.stay_charged(); // it is on again as soon as the line is clear
                    b.wait.hold();
                    continue;
                }
                fire(b, i, owner, world, &basis, from, b.spec.dps * dt, hits, draws);
                b.timer -= dt;
                if b.timer <= TIMER_EPS {
                    b.cool();
                }
            }
            _ => b.phase = READY,
        }
    }
    bay_lane::listen(beams, owners, owner_of, &draws[drawn..], dt);
}

// Whether the line from `from` along unit `dir` (World) goes into the space ship `owner` keeps clear.
fn into_clear_space<F: Fn(i64) -> Option<usize>>(owner: &Owner, world: &BeamWorld<'_, F>, from: Vector3, dir: Vector3) -> bool {
    let rows = world.rows;
    !owner.clear.is_empty()
        && (world.row_of)(owner.body).is_some_and(|r| keep_clear::crossed(&owner.clear, &rows.bases[r], rows.positions[r], from, add(from, dir)))
}

// Whether its own ship stands in the line of an emitter that can swing onto it, from `from` along unit `dir` (World).
fn own_hull_along<F: Fn(i64) -> Option<usize>>(b: &Beam, owner: &Owner, world: &BeamWorld<'_, F>, from: Vector3, dir: Vector3) -> bool {
    b.past_own_hull && owner.bodies.iter().any(|&body| enters_body(world.rows, body, (world.row_of)(body), from, add(from, scale(dir, b.spec.range_m as f32))))
}

// Whether an emitter that can swing onto its own ship has the point `at` of its target (that body's frame) inside its arc and clear of
// that ship; else it goes on burning the middle, which it holds the target by. The other emitters' arcs are taken as they are. One in a
// cone leaves a part it could reach too, but for its pilot's word (the trigger, fire on a part) and a station's, as the guns do.
fn reaches_part<F: Fn(i64) -> Option<usize>>(b: &Beam, owner: &Owner, world: &BeamWorld<'_, F>, basis: &Basis, from: Vector3, at: Vector3) -> bool {
    let told = !b.in_cone || b.trigger.is_some() || owner.fire.on_part || (world.row_of)(b.target).is_some_and(|j| is_station(world.rows, j));
    let clear = |d| f64::from(dot(d, b.local_fwd)) >= b.arc_cos && !own_hull_along(b, owner, world, from, normalized(xform(basis, d)));
    told && (!b.past_own_hull || target_dir(world, basis, from, b.target, Some(at)).is_none_or(clear))
}

// Whether a friend is in emitter `b`'s line, short of where it stops, or its ship's own traffic is.
fn friend_in_line<F: Fn(i64) -> Option<usize>>(
    b: &Beam,
    lane: &mut FriendLane,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    r: usize,
    basis: &Basis,
    from: Vector3,
) -> bool {
    let target = (b.target != 0).then(|| (world.row_of)(b.target)).flatten();
    meets_friend(b, lane, owner, world, r, from, normalized(xform(basis, b.aim)), target)
}

// The same for the line from `from` along unit `dir` (World): it stops at row `target` when it meets that, else at full range.
#[allow(clippy::too_many_arguments)]
fn meets_friend<F: Fn(i64) -> Option<usize>>(
    b: &Beam,
    lane: &mut FriendLane,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    r: usize,
    from: Vector3,
    dir: Vector3,
    target: Option<usize>,
) -> bool {
    let shut = owner.lane.is_some() && bay_lane::is_shut(b, owner, xform_inv(&world.rows.bases[r], dir)) || into_clear_space(owner, world, from, dir);
    if shut || !lane.on() {
        return shut;
    }
    let (rows, sides) = (world.rows, world.sides());
    let by = Asker { faction: rows.faction_ix[r], own: &owner.bodies, target };
    let mut within = |range_m: f64| lane.crosses(&sides, &by, from, add(from, scale(dir, range_m as f32)), 0.0);
    let stop = |j: usize| first_hull(rows, &[j as u32], &[], from, dir, b.spec.range_m).map(|(_, t, _)| t);
    within(b.spec.range_m) && target.and_then(stop).is_none_or(&mut within)
}

// Emitter `b` holds for a friend in its line: one that turns takes the best target it holds with a clear line, on its pick beat,
// and otherwise keeps its own and waits.
#[allow(clippy::too_many_arguments)]
fn hold<F: Fn(i64) -> Option<usize>>(
    b: &mut Beam,
    lane: &mut FriendLane,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    r: usize,
    basis: &Basis,
    from: Vector3,
    others: &Others<'_>,
) {
    if b.wait.hold() {
        b.pick_wait = 0;
    }
    if b.crossing.is_some() || b.left_s > 0.0 {
        return;
    }
    if b.pick_wait > 0 {
        b.pick_wait -= 1;
        return;
    }
    b.pick_wait = PICK_EVERY - 1;
    let rows = world.rows;
    let clear = |j: usize| {
        let dir = unit_or_zero(sub(place(rows, j, owner.order_aim), from));
        rows.flags[j] & FLAG_DISABLED == 0 && !meets_friend(b, lane, owner, world, r, from, dir, Some(j))
    };
    let found = nearest(b, owner, world, r, basis, from, others, clear);
    if found != 0 {
        if b.passed == 0 {
            b.passed = b.target;
        }
        b.target = found;
        b.phase = READY; // it charges again once it lies on that one
    }
}

// Emitter `b` turns back to the target it passed over once no friend is in that line; it forgets one it can no longer hold.
fn come_back<F: Fn(i64) -> Option<usize>>(b: &mut Beam, lane: &mut FriendLane, owner: &Owner, world: &BeamWorld<'_, F>, r: usize, basis: &Basis, from: Vector3) {
    match (world.row_of)(b.passed).filter(|&j| takes(b, owner, world, r, basis, from, j)) {
        Some(j) if meets_friend(b, lane, owner, world, r, from, unit_or_zero(sub(place(world.rows, j, owner.order_aim), from)), Some(j)) => {}
        Some(_) => b.target = std::mem::take(&mut b.passed),
        None => b.passed = 0,
    }
}

// The beam along its aim this tick: the first hull on the line takes `damage`; the line is drawn to it or to full range.
#[allow(clippy::too_many_arguments)]
fn fire<F: Fn(i64) -> Option<usize>>(
    b: &Beam,
    i: usize,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    basis: &Basis,
    from: Vector3,
    damage: f64,
    hits: &mut Vec<BeamHit>,
    draws: &mut Vec<BeamDraw>,
) {
    let dir = normalized(xform(basis, b.aim));
    let found = first_met(
        world.rows,
        world.hull_rows,
        &owner.bodies,
        from,
        dir,
        b.spec.range_m,
    );
    let to = match found {
        Some((hull, t, volume)) => {
            let point = add(from, scale(dir, t as f32));
            hits.push(BeamHit {
                beam: i as u32,
                hull,
                point,
                volume,
                damage,
            });
            point
        }
        None => add(from, scale(dir, b.spec.range_m as f32)),
    };
    draws.push(BeamDraw {
        beam: i as u32,
        phase: if b.spec.kind == SUSTAINED || b.trigger.is_some() || b.holds {
            FIRING
        } else {
            COOLING
        },
        from,
        to,
        hit: found.is_some(),
    });
}

/// The first hull of `hull_rows` the line from `from` along unit `dir` meets within `range_m`, skipping `own` bodies: its
/// row, how far along, and the surface volume entered (-1 for a sphere). A big hull is met on its surface, any other on a
/// share of its bounding sphere. Ties go to the earlier row.
pub fn first_hull(
    rows: &Rows,
    hull_rows: &[u32],
    own: &[i64],
    from: Vector3,
    dir: Vector3,
    range_m: f64,
) -> Option<(u32, f64, i32)> {
    let mut best: Option<(u32, f64, i32)> = None;
    let mut best_t = range_m;
    for &r in hull_rows {
        let j = r as usize;
        if j >= rows.positions.len() || !can_block(rows, j) || own.contains(&rows.body_ids[j]) {
            continue;
        }
        let radius = rows.radii[j];
        let Some((along, off)) = passes_sphere(rows.positions[j], radius, from, dir, best_t) else {
            continue;
        };
        let met = if let Some(s) = rows.surface(j) {
            surface_entry(s, &rows.bases[j], rows.positions[j], radius, along, from, dir, best_t)
        } else {
            sphere_entry(along, off, radius * SPHERE_FACTOR).map(|t| (t, -1))
        };
        if let Some((t, volume)) = met
            && t < best_t
        {
            best_t = t;
            best = Some((r, t, volume));
        }
    }
    best
}

/// `first_hull` with the rotating sections of the tier's capitals, which have no row: the index is `Rows::hull_at`'s.
pub fn first_met(rows: &Rows, hull_rows: &[u32], own: &[i64], from: Vector3, dir: Vector3, range_m: f64) -> Option<(u32, f64, i32)> {
    let mut best = first_hull(rows, hull_rows, own, from, dir, range_m);
    for (index, piece) in rows.far_pieces().filter(|(_, p)| !own.contains(&p.body)) {
        let best_t = best.map_or(range_m, |(_, t, _)| t);
        if let Some((t, volume)) = piece_entry(&piece, from, dir, best_t)
            && t < best_t
        {
            best = Some((index, t, volume));
        }
    }
    best
}

// How far along the line from `from` along unit `dir` a sphere's centre lies and how far off it, or none when the line misses it
// or meets it only behind or past `best_t`.
fn passes_sphere(centre: Vector3, radius: f64, from: Vector3, dir: Vector3, best_t: f64) -> Option<(f64, f64)> {
    let rel = sub(centre, from);
    let along = f64::from(dot(rel, dir));
    if along + radius < 0.0 || along - radius > best_t {
        return None;
    }
    let off = f64::from(length(sub(rel, scale(dir, along as f32))));
    if off > radius { None } else { Some((along, off)) }
}

// Where the line enters surface `s` of a body at `basis`, `origin`, whose bounding sphere's centre lies `along` it, and the volume.
#[allow(clippy::too_many_arguments)]
fn surface_entry(s: &Surface, basis: &Basis, origin: Vector3, radius: f64, along: f64, from: Vector3, dir: Vector3, best_t: f64) -> Option<(f64, i32)> {
    // Only the stretch of the line inside the hull's bounding sphere can meet its volumes.
    let (t0, t1) = ((along - radius).max(0.0), (along + radius).min(best_t));
    let (a, b) = (add(from, scale(dir, t0 as f32)), add(from, scale(dir, t1 as f32)));
    sweep(s, into_body(basis, origin, a), into_body(basis, origin, b), 0.0).map(|(f, k)| (t0 + f * (t1 - t0), k as i32))
}

// Where the line enters a far capital's rotating section no farther than `best_t`, and the volume.
fn piece_entry(p: &Piece<'_>, from: Vector3, dir: Vector3, best_t: f64) -> Option<(f64, i32)> {
    let (along, _) = passes_sphere(p.origin, p.surface.reach, from, dir, best_t)?;
    surface_entry(p.surface, p.basis, p.origin, p.surface.reach, along, from, dir, best_t)
}

// Where a line first enters a sphere whose centre lies `along` the line and `off` from it, or none when it misses or the
// sphere is wholly behind; 0 when the line starts inside.
fn sphere_entry(along: f64, off: f64, radius: f64) -> Option<f64> {
    if off > radius {
        return None;
    }
    let half = (radius * radius - off * off).sqrt();
    if along + half < 0.0 {
        return None;
    }
    Some((along - half).max(0.0))
}

// Whether a beam stops on row `j`: a hull in play or a tier row, not a mine, not sheltered in a station.
fn can_block(rows: &Rows, j: usize) -> bool {
    rows.flags[j] & FLAG_SHELTERED == 0 && target_hull(rows, j, true)
}

// Whether emitter `b` of the ship at row `r` can hold body `target`: a live hostile ship or capital its ship perceives as
// hostile, within range and inside the mount's arc.
fn bears<F: Fn(i64) -> Option<usize>>(
    b: &Beam,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    r: usize,
    basis: &Basis,
    from: Vector3,
    target: i64,
) -> bool {
    (world.row_of)(target).is_some_and(|j| takes(b, owner, world, r, basis, from, j))
}

// Whether row `j` is a target for emitter `b` (see `bears`).
fn takes<F: Fn(i64) -> Option<usize>>(
    b: &Beam,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    r: usize,
    basis: &Basis,
    from: Vector3,
    j: usize,
) -> bool {
    let rows = world.rows;
    // No beam is spent on a hulk; a gun takes one when it finds nothing better.
    if !enemy(rows, world.relations, r, &owner.bodies, (owner.order, owner.order_aim), j, true) || !free_against(rows, owner.free.as_deref(), j) || rows.flags[j] & FLAG_HULK != 0 || !stealth::locks(rows, r, j) {
        return false;
    }
    let rel = sub(place(rows, j, owner.order_aim), from);
    let d = f64::from(length(rel));
    if d - span_m(rows, j) > b.spec.range_m {
        return false;
    }
    if b.crossing.is_some() {
        let middle = add(xform_inv(basis, rel), sub(b.local_at, cross_k::middle(b.local_at)));
        return f64::from(dot(unit_or_zero(middle), b.local_fwd)) >= b.arc_cos;
    }
    let off = f64::from(dot(normalized(xform_inv(basis, rel)), b.local_fwd));
    let clear = || if b.pod.is_some() { pod::reaches(b, owner, world, basis, rows.positions[r], add(from, rel)) } else { !own_hull_along(b, owner, world, from, normalized(rel)) };
    d < 1e-6 || (off >= b.arc_cos && b.ride.is_none_or(|ride| off <= ride.over_cos) && clear() && !into_clear_space(owner, world, from, normalized(rel)))
}

// The target emitter `b` takes when it has none: its brain's order when that bears, else (on its staggered pick tick) the
// best of `nearest`. 0: none; it looks again `PICK_EVERY` ticks later. A small emitter leaves the order to the big ones.
#[allow(clippy::too_many_arguments)]
fn choose<F: Fn(i64) -> Option<usize>>(
    b: &mut Beam,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    r: usize,
    basis: &Basis,
    from: Vector3,
    others: &Others<'_>,
) -> i64 {
    if owner.order != 0 && !b.small_craft && bears(b, owner, world, r, basis, from, owner.order) {
        return owner.order;
    }
    if b.pick_wait > 0 {
        b.pick_wait -= 1;
        return 0;
    }
    b.pick_wait = PICK_EVERY - 1;
    nearest(b, owner, world, r, basis, from, others, |_| true)
}

// The body emitter `b` holds best of those `clear` accepts: a disabled hull last, then capitals before ships, nearest first. For
// a small emitter ships come before capitals, and of the ships those the fewest of its ship's `others` hold. 0: none.
#[allow(clippy::too_many_arguments)]
fn nearest<F: Fn(i64) -> Option<usize>>(
    b: &Beam,
    owner: &Owner,
    world: &BeamWorld<'_, F>,
    r: usize,
    basis: &Basis,
    from: Vector3,
    others: &Others<'_>,
    mut clear: impl FnMut(usize) -> bool,
) -> i64 {
    let rows = world.rows;
    let taken: Vec<i64> = others.held_beside(b);
    let mut best: Option<((bool, bool, bool, usize), f32, usize)> = None;
    for &h in world.hull_rows {
        let j = h as usize;
        if !takes(b, owner, world, r, basis, from, j) {
            continue;
        }
        let second = !b.any_craft && (rows.kinds[j] == KIND_CAPITAL) == b.small_craft;
        let shared = taken.iter().filter(|&&t| t == rows.body_ids[j]).count();
        let rank = (rows.flags[j] & FLAG_DISABLED != 0, is_station(rows, j), second, shared);
        let d = dist_sq(rows.positions[j], from);
        if best.is_none_or(|(bs, bd, _)| (rank, d) < (bs, bd)) && clear(j) {
            best = Some((rank, d, j));
        }
    }
    best.map_or(0, |(_, _, j)| rows.body_ids[j])
}

// Whether what emitter `b` holds gives way to a better target: a disabled hull, or a capital a small emitter has for want of ships
// (not the one its pilot selected).
fn gives_way<F: Fn(i64) -> Option<usize>>(b: &Beam, owner: &Owner, world: &BeamWorld<'_, F>) -> bool {
    let spare = b.small_craft && !(owner.fire.on_target && b.target == owner.order);
    b.target != 0
        && (world.row_of)(b.target).is_some_and(|j| world.rows.flags[j] & FLAG_DISABLED != 0 || (spare && world.rows.kinds[j] != KIND_SHIP))
}

// Every emitter but the one at work.
struct Others<'a> {
    before: &'a [Beam],
    after: &'a [Beam],
}

impl Others<'_> {
    // Whether none of the emitters `own` takes turns with has just lit up. One that was shot off since holds up nobody.
    fn leave_a_turn(&self, own: &Beam) -> bool {
        let Some(turn) = own.turn else {
            return true;
        };
        let same = |b: &&Beam| b.works && b.owner == own.owner && b.turn.is_some_and(|t| t.group == turn.group && t.since_s < turn.gap_s - TIMER_EPS);
        !self.before.iter().chain(self.after).any(|b| same(&b))
    }

    // The targets the other small emitters of `own`'s ship hold, none for a big one. It walks every beam: only for a pick that is due.
    fn held_beside(&self, own: &Beam) -> Vec<i64> {
        if !own.small_craft {
            return Vec::new();
        }
        let beside = self.before.iter().chain(self.after).filter(|b| b.owner == own.owner && b.small_craft && b.works && b.target != 0);
        beside.map(|b| b.target).collect()
    }
}

// `v` as a unit vector, zero when it has no length.
fn unit_or_zero(v: Vector3) -> Vector3 {
    if dot(v, v) < 1e-12 { Vector3::ZERO } else { normalized(v) }
}

// Where on body `target` a beam aims (World): `aim` in its frame, else its centre; none without one.
fn target_at<F: Fn(i64) -> Option<usize>>(world: &BeamWorld<'_, F>, target: i64, aim: Option<Vector3>) -> Option<Vector3> {
    let j = (target != 0).then(|| (world.row_of)(target)).flatten()?;
    Some(match aim {
        Some(local) => add(world.rows.positions[j], xform(&world.rows.bases[j], local)),
        None => world.rows.positions[j],
    })
}

// Whether the line from `from` along unit `dir` meets row `j` within `range_m`: its hull, or one of its rotating sections.
fn line_meets<F: Fn(i64) -> Option<usize>>(world: &BeamWorld<'_, F>, j: usize, from: Vector3, dir: Vector3, range_m: f64) -> bool {
    let rows = world.rows;
    let meets = |k: usize| first_hull(rows, &[k as u32], &[], from, dir, range_m).is_some();
    let hull = rows.body_ids[j];
    meets(j)
        || rows.far_pieces().any(|(_, p)| p.surface.named_by == hull && piece_entry(&p, from, dir, range_m).is_some())
        || rows.surfaces.as_ref().is_some_and(|all| {
            all.iter()
                .any(|(&body, piece)| piece.named_by == hull && body != hull && (world.row_of)(body).is_some_and(&meets))
        })
}

// The way to body `target` from `from`, in the ship's frame (unit), or none.
fn target_dir<F: Fn(i64) -> Option<usize>>(
    world: &BeamWorld<'_, F>,
    basis: &Basis,
    from: Vector3,
    target: i64,
    aim: Option<Vector3>,
) -> Option<Vector3> {
    let rel = sub(target_at(world, target, aim)?, from);
    if dot(rel, rel) < 1e-6 {
        return None;
    }
    Some(normalized(xform_inv(basis, rel)))
}

// Whether emitter `b` lies on its target: within half a degree of the point `aim` it is told to hit there; without one, within
// half a degree of its middle or the angle half its size subtends; a locked beam when its line really meets the target.
fn on_target<F: Fn(i64) -> Option<usize>>(
    world: &BeamWorld<'_, F>,
    basis: &Basis,
    from: Vector3,
    b: &Beam,
    aim: Option<Vector3>,
) -> bool {
    let Some(j) = (world.row_of)(b.target) else {
        return false;
    };
    if b.crossing.is_some() {
        return line_meets(world, j, from, normalized(xform(basis, b.aim)), b.spec.range_m);
    }
    let Some(want) = target_dir(world, basis, from, b.target, aim) else {
        return true; // it stands in the target
    };
    let d = f64::from(length(sub(world.rows.positions[j], from))).max(1e-6);
    let size = if aim.is_some() { 0.0 } else { libm::atan(0.5 * world.rows.radii[j] * SPHERE_FACTOR / d) };
    let gate = GATE_MIN_RAD.max(size);
    libm::acos(f64::from(dot(b.aim, want)).clamp(-1.0, 1.0)) <= gate
}

/// Unit `from` turned toward unit `to` by at most `max_rad`.
pub fn turned(from: Vector3, to: Vector3, max_rad: f64) -> Vector3 {
    let c = f64::from(dot(from, to)).clamp(-1.0, 1.0);
    let angle = libm::acos(c);
    if angle <= max_rad.max(0.0) || angle < 1e-9 {
        return to;
    }
    let mut axis = cross(from, to);
    if length(axis) < 1e-9 {
        // Opposite: any axis across `from`.
        axis = cross(from, Vector3::new(0.0, 1.0, 0.0));
        if length(axis) < 1e-6 {
            axis = cross(from, Vector3::new(1.0, 0.0, 0.0));
        }
    }
    let axis = normalized(axis);
    let (s, k) = (libm::sin(max_rad) as f32, libm::cos(max_rad) as f32);
    // Rodrigues' turn of `from` about an axis across it.
    normalized(add(scale(from, k), scale(cross(axis, from), s)))
}

pub mod bay_lane;
mod burning;
pub mod hold;
mod piloted;
pub mod pod;
use bay_lane::Lane;
use hold::Hold;

#[cfg(test)]
mod tests;
