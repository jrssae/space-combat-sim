// What a pilot's press does to a beam: it switches a beam on and off, and a gun that spends all of its ship's power it sets off once it
// has been held long enough (`Beam::whole`). Engine-free, as `beam_kernels`.
use super::{Beam, READY, TIMER_EPS};

/// The press that sets a gun off (`Beam::whole`): how long it has to be held, s, how long it has been, and whether it has set the gun off
/// already, so that only a new press can again.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Hold {
    pub need_s: f64,
    pub held_s: f64,
    pub spent: bool,
}

impl Hold {
    // One tick of the trigger, held or not: whether it has been held long enough.
    pub(super) fn step(&mut self, held: bool, dt: f64) -> bool {
        self.held_s = if held && !self.spent {
            (self.held_s + dt).min(self.need_s)
        } else {
            0.0
        };
        held && !self.spent && self.held_s + TIMER_EPS >= self.need_s
    }

    /// How much of the hold is done, 0 to 1.
    pub fn share(&self) -> f64 {
        if self.need_s > 0.0 {
            self.held_s / self.need_s
        } else {
            0.0
        }
    }
}

impl Beam {
    /// Its pilot switches it on, on whatever charge it has, or off.
    pub fn switch(&mut self, on: bool) {
        let lights = on && self.works && self.charge > 0.0;
        // A press counts only when it begins on a gun that is ready.
        self.hold.spent = on && (self.hold.spent || !self.works || self.phase != READY);
        if let Some(t) = &mut self.trigger {
            t.held = lights;
        }
    }
}
