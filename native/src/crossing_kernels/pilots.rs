//! Where the shots of a ship's pilot cross: as far ahead of the ship as its target will be away when they arrive, wherever ahead it
//! flies. The target's own speed toward or away counts and its flight round the ship does not, so a raider that circles leaves the
//! crossing where it is and one that flees is met. Nothing jumps: the lines close in from parallel when a target is taken, open again
//! when it is lost, and slide from one target to the next.

use godot::builtin::Vector3;

use crate::v3::{dot, length};

/// Seconds the lines take from parallel to the crossing, and back.
const TAKE_S: f64 = 0.3;
/// How fast the crossing slides, as the change a second of 1 / its distance (1/m): 3500 m to 1000 m in a third of a second. Far above
/// what any flight asks for, so a flying target is followed exactly.
const SLIDE_PER_M_S: f64 = 0.002;
/// Time constant the target's speed toward or away is smoothed with, s.
const SPEED_EASE_S: f64 = 0.3;

/// The target its pilot aims at: its body, and where it is and how it moves from the ship (World).
#[derive(Clone, Copy, Debug)]
pub struct Aimed {
    pub body: i64,
    pub to: Vector3,
    pub velocity: Vector3,
}

/// How a shot flies: its speed, how long it lives, and how far ahead of the ship it leaves.
#[derive(Clone, Copy, Debug)]
pub struct Flown {
    pub speed_mps: f64,
    pub lifetime_s: f64,
    pub from_m: f64,
}

/// The crossing of one mount on its pilot's trigger, from tick to tick.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct PilotsCrossing {
    target: i64,
    // The target's speed away from the ship, smoothed, m/s.
    away_mps: f64,
    // 1 / the distance the lines close on.
    per_m: f64,
    // How far they have closed from parallel, 0 to 1.
    closed: f64,
}

impl PilotsCrossing {
    /// One tick on a ship whose nearest safe crossing is `nearest_m`, for the target `aimed` at (none, or none ahead: the lines open to parallel) and what is `flown` at it (none: a beam,
    /// there at once): how far ahead the lines cross now, none while parallel.
    pub fn step(&mut self, nearest_m: f64, aimed: Option<Aimed>, flown: Option<Flown>, dt: f64) -> Option<f64> {
        let Some(at) = aimed else {
            self.target = 0;
            self.closed = (self.closed - dt / TAKE_S).max(0.0);
            return self.crosses_m();
        };
        let now_m = f64::from(length(at.to));
        let away_mps = if now_m > 1.0 { f64::from(dot(at.to, at.velocity)) / now_m } else { 0.0 };
        let known = self.target == at.body;
        self.away_mps = if known { self.away_mps + (away_mps - self.away_mps) * (dt / (SPEED_EASE_S + dt)) } else { away_mps };
        self.target = at.body;
        let per_m = 1.0 / flown.map_or(now_m, |f| now_m + self.away_mps * arrives_s(&f, now_m, self.away_mps)).max(nearest_m).max(1.0);
        self.per_m = if self.closed > 0.0 { self.per_m + (per_m - self.per_m).clamp(-SLIDE_PER_M_S * dt, SLIDE_PER_M_S * dt) } else { per_m };
        self.closed = (self.closed + dt / TAKE_S).min(1.0);
        self.crosses_m()
    }

    /// How far ahead the lines cross now, m; none while parallel.
    pub fn crosses_m(&self) -> Option<f64> {
        (self.closed > 0.0).then(|| 1.0 / (self.closed * self.per_m))
    }

    /// The distance the lines close on, m, and how far they have closed on it, 0 (parallel) to 1.
    pub fn sight(&self) -> (f64, f64) {
        if self.closed > 0.0 { (1.0 / self.per_m, self.closed) } else { (0.0, 0.0) }
    }
}

// When a shot meets a target `now_m` away that leaves at `away_mps`, s; one it cannot catch: the end of its life.
fn arrives_s(f: &Flown, now_m: f64, away_mps: f64) -> f64 {
    let closing = f.speed_mps - away_mps;
    if closing <= 0.0 { f.lifetime_s } else { ((now_m - f.from_m) / closing).clamp(0.0, f.lifetime_s) }
}
