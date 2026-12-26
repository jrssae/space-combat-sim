//! Guns that fire unevenly: a battery rains instead of firing as one, at the rate its cycle gives. Each shot falls late in the gun's
//! own cycle, by a seeded hash. A battery with clumps shares a few moments a cycle, and each of its guns joins one of them: some
//! shots come alone, some four to six close together with their heads a little apart.

use super::Mount;
use crate::turret_kernels::unit_hash;

/// The lanes of the hash: the gun's own moment, the clump it joins, the clump's moment, and how far behind it the gun is.
const SLOT_LANE: u64 = 3;
const JOIN_LANE: u64 = 4;
const CLUMP_LANE: u64 = 5;
const LAG_LANE: u64 = 6;
/// How far apart the shots of one clump fall at most, s.
const LAG_S: f64 = 0.07;

/// How a gun shares its battery's rain.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Rain {
    /// The share of its cycle, 0 to 1, its shots may fall late by. 0: a plain gun.
    pub uneven: f64,
    /// How many moments its battery shares a cycle; 0: every gun has its own.
    pub clumps: u32,
    /// What the guns of one battery have in common: the id of its first.
    pub battery: i64,
}

impl Rain {
    // How late in its cycle `k` gun `id` fires, 0 to 1 of the cycle.
    fn late(&self, id: i64, k: i64, cycle_s: f64) -> f64 {
        if self.clumps == 0 {
            return self.uneven * unit_hash(id, k, SLOT_LANE);
        }
        // The hash squared: the guns crowd into a cycle's first clumps, and the last ones stay thin.
        let join = unit_hash(id, k, JOIN_LANE);
        let clump = (join * join * f64::from(self.clumps)) as i64;
        let moment = unit_hash(self.battery, k * i64::from(self.clumps) + clump, CLUMP_LANE);
        let lag = (LAG_S / cycle_s).min(0.5);
        self.uneven * (moment * (1.0 - lag) + unit_hash(id, k, LAG_LANE) * lag)
    }
}

impl Mount {
    // An uneven gun's next moment to fire after `now_s`: one a cycle of its own clock, as late in it as its hash says.
    pub(super) fn next_slot(&self, now_s: f64) -> f64 {
        let cycle = self.spec.cycle_s;
        let slot = |k: i64| (k as f64 + self.rain.late(self.id, k, cycle)) * cycle;
        let now_in = (now_s / cycle).floor() as i64;
        let this = slot(now_in);
        if this > now_s + 1e-6 { this } else { slot(now_in + 1) }
    }

    // An uneven gun lets a moment pass that found it with no shot, so a battery that waited does not open as one volley.
    pub(super) fn keep_uneven(&mut self, now_s: f64, dt: f64) {
        if self.rain.uneven > 0.0 && self.ready_at < now_s - dt - 1e-6 {
            self.ready_at = self.next_slot(now_s);
        }
    }
}
