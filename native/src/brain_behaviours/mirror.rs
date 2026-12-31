//! The brain's mirrored state and its console description, read by the facade.
use crate::v3::snappedf;

use super::{
    Brain, Describe, KIND_ATTACK, KIND_EVADE, KIND_FOLLOW_PATH, KIND_FORMATION, KIND_GUARD, KIND_NAMES, KIND_RALLY,
    KIND_RAM, KIND_RETREAT, MIRROR, PathResult, split_id,
};

impl Brain {
    /// The behaviour in control's state the facade mirrors into its GDScript objects, up to `MIRROR` numbers.
    pub fn mirror(&self, out: &mut [f64; MIRROR]) {
        *out = [0.0; MIRROR];
        match self.current_kind() {
            k if k == i32::from(KIND_ATTACK) => {
                let a = &self.attack;
                out[0] = f64::from(u8::from(a.uses_slash));
                out[1] = f64::from(a.brain.state);
                out[2] = f64::from(u8::from(a.brain.firing));
                out[3] = a.brain.on_target_s;
                out[4] = a.brain.state_time_s;
                out[5] = f64::from(a.slash.state);
                out[6] = f64::from(u8::from(a.slash.firing));
                out[7] = f64::from(u8::from(a.slash.in_gate));
                out[8] = a.slash.passes as f64;
                out[9] = a.slash.time_on_target_s;
                out[10] = a.slash.state_time_s;
                out[11] = f64::from(u8::from(a.transit));
            }
            k if k == i32::from(KIND_EVADE) => {
                out[0] = self.evade.jinks as f64;
                out[1] = self.evade.jink_left_s;
                out[2] = self.evade.lock_until_jinks as f64;
            }
            k if k == i32::from(KIND_RAM) => {
                out[0] = f64::from(u8::from(self.ram.committed));
                out[1] = self.ram.rolls as f64;
                out[2] = self.ram.max_friends_seen as f64;
                let (hi, lo) = split_id(self.ram.target_id_value);
                out[3] = hi;
                out[4] = lo;
            }
            k if k == i32::from(KIND_FORMATION) => {
                out[0] = self.formation.slot_error_m;
                out[1] = f64::from(u8::from(self.formation.on_link));
                out[2] = f64::from(u8::from(self.formation.firing));
                out[3] = f64::from(u8::from(self.formation.holding));
            }
            k if k == i32::from(KIND_GUARD) => out[0] = self.guard.post_error_m,
            k if k == i32::from(KIND_FOLLOW_PATH) => {
                out[0] = self.path.index as f64;
                out[1] = f64::from(self.path.phase);
                out[2] = self.path.lag_m;
                out[3] = self.path.visited.len() as f64;
                out[4] = self.path.results.len() as f64;
                out[5] = self.path.hold_left_s;
            }
            _ => {}
        }
    }

    /// The console's `describe()` for the behaviour in control (`behaviour`, `state`, `for_s` and its own fields); the
    /// shell adds the scores and resolves the ids to names.
    pub fn describe(&self) -> Describe {
        let mut d = Describe::default();
        let kind = self.current_kind();
        d.behaviour = if kind < 0 {
            "none".to_string()
        } else {
            KIND_NAMES[kind as usize].to_string()
        };
        d.for_s = if kind < 0 {
            0.0
        } else {
            snappedf(self.dwell_s, 0.1)
        };
        d.state = "none".to_string();
        if kind < 0 {
            return d;
        }
        match kind as u8 {
            KIND_ATTACK => self.attack.describe(&mut d),
            KIND_EVADE => self.evade.describe(&mut d),
            KIND_RETREAT => self.retreat.describe(&mut d),
            KIND_RAM => self.ram.describe(&mut d),
            KIND_FORMATION => self.formation.describe(&mut d),
            KIND_GUARD => self.guard.describe(&mut d),
            KIND_RALLY => self.rally.describe(&mut d),
            KIND_FOLLOW_PATH => self.path.describe(&self.ctx.route, &mut d),
            _ => {
                d.state = if self.circles {
                    "circle"
                } else if self.profile.idle_hold {
                    "hold"
                } else {
                    "coast"
                }
                .to_string()
            }
        }
        d
    }

    /// `BehaviourFollowPath.visited` and the finished demos' results, for the facade's mirror.
    pub fn path_visited(&self) -> &[i32] {
        &self.path.visited
    }

    pub fn path_results(&self) -> &[PathResult] {
        &self.path.results
    }
}
