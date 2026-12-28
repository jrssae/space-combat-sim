//! A fighter's missile racks: a few rounds under its wings, launched one at a time by the pilot's trigger, or, on a ship its brain
//! flies, now and then by a seeded choice of its own. A round leaves as a pilot's does (`launchers::launch_piloted`) and is any
//! other missile from then on: guided, shot at, its warhead blasting where it strikes. A ship in the low-attention tier keeps its
//! rounds.

use godot::builtin::Vector3;

use super::{GunSpec, GunWorld, Mount, Owner, Shot, WARHEAD_NONE, enemy, friends::launch_waits, launchers};
use crate::friend_lane::FriendLane;
use crate::on_trigger::OnTrigger;
use crate::rows::Bolts;
use crate::stealth;
use crate::tier_fire::roll;
use crate::v3::{add, dot, length, scale, sub, xform};

/// The rounds leave this far apart at least, s.
pub const RELOAD_S: f64 = 2.0;
/// How often a brain's ship weighs a launch, in ticks, each ship on its own beat.
pub const WEIGH_EVERY: i64 = 120;
/// It launches at a target this far off, m: closer its guns do better, and a fighter has time to turn away from further out.
pub const NEAREST_M: f64 = 700.0;
pub const FARTHEST_M: f64 = 3500.0;
/// And this near its bow (cosine of 25 degrees).
const AHEAD_COS: f64 = 0.906;
/// The share of the chances it weighs that a ship takes: its own, between these.
pub const LEAST_EAGER: f64 = 0.10;
pub const MOST_EAGER: f64 = 0.35;
/// Keeps the racks' draws apart from the tier's.
const RACK_KEY: i64 = 0x5241_434b;

/// One ship's racks: a launcher that moves from station to station, `left` rounds still hanging. The stations are in the order they
/// are fired from.
#[derive(Clone, Debug, PartialEq)]
pub struct Rack {
    pub mount: Mount,
    pub owner: Owner,
    pub stations: Vec<Vector3>,
    pub left: usize,
    /// Its place in the order the racks joined, which its draws are made from.
    pub ordinal: i64,
    /// Its ship's brain launches; off: only the trigger.
    pub by_itself: bool,
    /// The trigger was pulled this tick, with this body selected (0 none).
    pub pulled: Option<i64>,
    /// The bolt of its latest round.
    pub latest: i64,
}

/// The tick's clock and the game's seed.
#[derive(Clone, Copy, Debug)]
pub struct Beat {
    pub now_s: f64,
    pub tick: i64,
    pub seed: u64,
}

impl Rack {
    pub fn new(body: i64, ordinal: i64, stations: &[Vector3], spec: GunSpec, by_itself: bool) -> Rack {
        let ahead = Vector3::new(0.0, 0.0, -1.0);
        let up = Vector3::new(0.0, 1.0, 0.0);
        let spec = GunSpec { barrels: 1, burst_shots: 1, cycle_s: RELOAD_S, launcher: true, ..spec };
        let mut mount = Mount::new(body, ordinal, stations.first().copied().unwrap_or(Vector3::ZERO), ahead, up, 0.5, true, 0.0, spec);
        mount.trigger = Some(OnTrigger { mode: 1, ..OnTrigger::default() });
        Rack {
            mount,
            owner: Owner { body, ..Owner::default() },
            stations: stations.to_vec(),
            left: stations.len(),
            ordinal,
            by_itself,
            pulled: None,
            latest: 0,
        }
    }

    /// Every station full again, and ready.
    pub fn refill(&mut self) {
        self.left = self.stations.len();
        self.mount.ready_at = f64::NEG_INFINITY;
        self.pulled = None;
        self.latest = 0;
    }

    /// Ready to launch: something hangs there and the last launch is long enough ago.
    pub fn ready(&self, now_s: f64) -> bool {
        self.left > 0 && self.mount.works && now_s + 1e-6 >= self.mount.ready_at
    }

    // The share of its chances this ship takes.
    fn eager(&self, seed: u64) -> f64 {
        LEAST_EAGER + (MOST_EAGER - LEAST_EAGER) * roll(seed, 0, self.ordinal, RACK_KEY)
    }

    // Whether its last round still flies.
    fn in_flight(&self, bolts: &Bolts) -> bool {
        self.latest != 0 && launchers::row_of_round(bolts, self.latest).is_some_and(|i| !bolts.spent[i])
    }
}

/// One tick of every rack: the pulls answered, and the brains' ships that weigh a launch now at the target their brain has. `rows_of`
/// is each rack's ship's row (`None`: not in play near by), `wanted` its brain's target's row. A shot's `mount` is its rack's index.
#[allow(clippy::too_many_arguments)]
pub fn step<F: Fn(i64) -> Option<usize>>(
    racks: &mut [Rack],
    rows_of: &[Option<usize>],
    wanted: &[Option<usize>],
    world: &GunWorld<'_, F>,
    bolts: &Bolts,
    beat: Beat,
    shots: &mut Vec<Shot>,
    lane: &mut FriendLane,
) {
    for (i, rack) in racks.iter_mut().enumerate() {
        let pulled = rack.pulled.take();
        let Some(r) = rows_of[i].filter(|_| rack.ready(beat.now_s)) else {
            continue;
        };
        let basis = world.rows.bases[r];
        rack.mount.local_at = rack.stations[rack.stations.len() - rack.left];
        // Whom to fly at is the pilot's to say: a round leaves for a ship its people would spare too.
        rack.owner.order = pulled.or(wanted[i].map(|j| world.rows.body_ids[j])).unwrap_or(0);
        let pivot = add(world.rows.positions[r], xform(&basis, rack.mount.local_at));
        let mark = match pulled {
            Some(body) => (world.row_of)(body),
            None => match wanted[i].filter(|&j| rack.by_itself && launches(rack, world, r, j, bolts, beat)) {
                Some(j) if !launch_waits(&rack.mount, lane, &rack.owner, world, r, &basis, pivot, j) => Some(j),
                _ => continue,
            },
        };
        let before = shots.len();
        launchers::launch_piloted(&mut rack.mount, i, &rack.owner, world, r, &basis, pivot, mark, beat.now_s, shots);
        rack.left -= shots.len() - before;
    }
}

// Whether a brain's ship on row `r` launches at row `j` now: its beat, no round of its own under way, an enemy it has a lock on ahead
// at the right range, and its draw.
fn launches<F: Fn(i64) -> Option<usize>>(rack: &Rack, world: &GunWorld<'_, F>, r: usize, j: usize, bolts: &Bolts, beat: Beat) -> bool {
    if (beat.tick + rack.ordinal).rem_euclid(WEIGH_EVERY) != 0 || rack.in_flight(bolts) {
        return false;
    }
    let rows = world.rows;
    if !enemy(&rack.owner, world, r, j) || !stealth::locks(rows, r, j) {
        return false;
    }
    let rel = sub(rows.positions[j], rows.positions[r]);
    let far = f64::from(length(rel));
    if !(NEAREST_M..=FARTHEST_M).contains(&(far - rows.radii[j])) {
        return false;
    }
    let bow = xform(&rows.bases[r], Vector3::new(0.0, 0.0, -1.0));
    f64::from(dot(scale(rel, (1.0 / far) as f32), bow)) >= AHEAD_COS && roll(beat.seed, beat.tick, rack.ordinal, RACK_KEY) < rack.eager(beat.seed)
}

/// Whether `spec` is a round a rack can carry: a guided one with a warhead.
pub fn carries(spec: &GunSpec) -> bool {
    spec.launcher && spec.warhead != WARHEAD_NONE
}
