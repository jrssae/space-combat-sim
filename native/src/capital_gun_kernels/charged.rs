//! What a gun that fires bursts has in store on its pilot's trigger: one full burst, filled again over its cycle, and every shot takes its
//! own share as it leaves. A press fires what is there, one round at the least and a whole burst at the most; a trigger held down goes on
//! with full bursts only, so it does the damage it does on a ship that fires by itself. `Mount::ready_at` is when the store is full.
//! Engine-free (test_sim_core reads this file).

use super::Mount;

const EPSILON_S: f64 = 1e-6;

/// The rounds of the burst under way still to come, and when the next may leave, s.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Burst {
    pub left: u32,
    pub next_at: f64,
}

impl Mount {
    /// Whether it fires from a store on its pilot's trigger: a gun of bursts that waits for no other gun's turn.
    pub fn charged(&self) -> bool {
        self.trigger.is_some() && self.spec.burst_shots > 1 && !self.spec.launcher && !self.takes_turns
    }

    // How long one round takes to fill again, s.
    fn round_s(&self) -> f64 {
        let turns = if self.in_turn { self.spec.barrels.max(1) } else { 1 };
        self.spec.cycle_s / f64::from(turns) / f64::from(self.spec.burst_shots.max(1)) / self.rate.max(EPSILON_S)
    }

    /// The rounds in store now.
    pub fn rounds(&self, now_s: f64) -> u32 {
        let short = ((self.ready_at - now_s - EPSILON_S) / self.round_s()).ceil().max(0.0);
        self.spec.burst_shots.saturating_sub(short as u32)
    }

    /// Whether a round leaves now, with the trigger `held` or just `pressed`. Its share of the store is gone then.
    pub(super) fn fires_from_store(&mut self, held: bool, pressed: bool, now_s: f64) -> bool {
        if self.burst.left == 0 {
            let rounds = self.rounds(now_s);
            if !(pressed || held && rounds == self.spec.burst_shots) {
                return false;
            }
            self.burst.left = rounds;
        }
        if self.burst.left == 0 || now_s + EPSILON_S < self.burst.next_at {
            return false;
        }
        self.burst.left -= 1;
        self.burst.next_at = now_s + self.spec.burst_spacing_s / self.rate.max(EPSILON_S);
        self.ready_at = self.ready_at.max(now_s) + self.round_s();
        self.shots += 1;
        true
    }
}
