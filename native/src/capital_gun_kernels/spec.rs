//! One capital weapon's numbers, as its mounts and rounds read them.

use super::FLIGHT_SHARE;
use crate::round_pace::Pace;
use crate::turret_kernels::Gun;

/// How a round that speeds up starts: its speed at launch, how long until its top speed, how fast it turns at first (falling to its
/// usual rate as it speeds up), and how far it flies straight out of its tube at the most before it turns.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SpeedUp {
    pub from_mps: f64,
    pub over_s: f64,
    pub turn_rad_s: f64,
    pub straight_m: f64,
}

/// The share of the way to its target that a round flies straight out of its tube, and the least share of `SpeedUp::straight_m`.
const STRAIGHT_SHARE: f64 = 0.1;
const STRAIGHT_LEAST: f64 = 0.3;

/// One weapon's numbers, from its `WeaponSpec` (the hull's `damage_scale` already in `damage`).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct GunSpec {
    /// A launcher (missiles, torpedoes) rather than a gun.
    pub launcher: bool,
    pub role: u8,
    /// One bolt's or warhead impact's hull points.
    pub damage: f64,
    /// Bolts (or missiles) one shot fires together.
    pub barrels: u32,
    /// Shots a burst and the time between them; one shot a burst is a plain gun.
    pub burst_shots: u32,
    pub burst_spacing_s: f64,
    /// From one shot's (or burst's) start to the next, s.
    pub cycle_s: f64,
    pub speed_mps: f64,
    pub range_m: f64,
    pub lifetime_s: f64,
    pub hit_radius_m: f64,
    pub spread_rad: f64,
    pub traverse_rad_s: f64,
    pub elevation_rad_s: f64,
    /// A missile's guidance: proportional navigation's gain and its most turn, rad/s.
    pub nav_gain: f64,
    pub turn_rad_s: f64,
    /// A round that leaves slower than `speed_mps`; none: it flies at that from the start.
    pub speed_up: Option<SpeedUp>,
    pub warhead: u8,
    pub color: [f32; 4],
    pub look: u8,
    /// Interceptor pulses one of its shots takes to shoot down (Q81: 1, 2 or 3).
    pub toughness: u8,
}

impl GunSpec {
    /// The turret kernels' gun for the lead, the slew and the gate.
    pub fn gun(&self) -> Gun {
        Gun {
            muzzle_speed: self.speed_mps,
            interval_s: self.cycle_s,
            lifetime_s: self.lifetime_s,
            damage: self.damage,
            hit_radius: self.hit_radius_m,
            range_m: self.range_m,
            spread_rad: self.spread_rad,
            traverse_rad_s: self.traverse_rad_s,
            elevation_rad_s: self.elevation_rad_s,
            color: self.color,
            look: self.look,
            toughness: self.toughness,
        }
    }

    /// How fast its round flies and turns through its life.
    pub fn pace(&self) -> Pace {
        let start = self.speed_up.unwrap_or(SpeedUp { from_mps: self.speed_mps, over_s: 0.0, turn_rad_s: self.turn_rad_s, straight_m: 0.0 });
        Pace { launch_mps: start.from_mps, top_mps: self.speed_mps, over_s: start.over_s, launch_turn_rad_s: start.turn_rad_s, turn_rad_s: self.turn_rad_s }
    }

    /// How far its round flies straight out of its tube before it turns onto a target `away_m` off (none: along the bow): less for a near
    /// one, which it would else fly past. 0 for a round at one speed.
    pub fn straight_m(&self, away_m: Option<f64>) -> f64 {
        let most = self.speed_up.map_or(0.0, |s| s.straight_m);
        away_m.map_or(most, |away| (STRAIGHT_SHARE * away).clamp(STRAIGHT_LEAST * most, most))
    }

    /// How far it fires: its range, a launcher's no further than its round flies in `FLIGHT_SHARE` of its life.
    pub fn reach_m(&self) -> f64 {
        if self.launcher {
            self.range_m.min(self.pace().flown_m(FLIGHT_SHARE * self.lifetime_s))
        } else {
            self.range_m
        }
    }
}
