//! The ram: a badly hurt pilot with few friends left may commit to flying its hull into a hostile.
use crate::brain_maths::{self, FlightCmd, Pcg, Temperament};
use crate::kernels::pilot;
use crate::v3::{add, length, normalized, scale, sub};

use super::steer::{Wish, seek_velocity};
use super::tick::Tick;
use super::{Context, Describe, Ship, TARGET_NONE};

pub(super) struct RamState {
    may_ram: bool,
    seed: i64,
    rng: Pcg,
    pub(super) committed: bool,
    pub(super) target_id_value: i64,
    pub(super) rolls: i64,
    pub(super) max_friends_seen: i64,
    eligible_since_s: f64,
    target: i32,
    // The target `commit` would take as of the last think (the attack's target, else the nearest hostile), for a commit
    // from outside between thinks; 0 for none.
    pub(super) pick: i64,
}

impl RamState {
    const HULL_BELOW: f64 = 0.25;
    const ALLIES_LEFT_SHARE: f64 = 0.25;
    const ROLL_EVERY_S: f64 = 5.0;
    const COMMIT_CHANCE: f64 = 0.35;
    const CLOSURE_MPS: f64 = 200.0;

    pub(super) fn new(seed: i64) -> Self {
        let mut s = RamState {
            may_ram: false,
            seed,
            rng: Pcg::seeded(seed),
            committed: false,
            target_id_value: 0,
            rolls: 0,
            max_friends_seen: 0,
            eligible_since_s: f64::NEG_INFINITY,
            target: -1,
            pick: 0,
        };
        s.reset();
        s
    }

    // Remembers the target a commit from outside would take now.
    pub(super) fn remember_pick(&mut self, tick: &Tick, ctx: &Context) {
        let mut pick = Self::hostile(tick, ctx.current_target_id);
        if pick < 0 {
            let mut best = f64::INFINITY;
            for h in 0..tick.lists.hostiles.len() {
                if tick.lists.ranges[h] < best {
                    best = tick.lists.ranges[h];
                    pick = tick.hostile_row(h) as i32;
                }
            }
        }
        self.pick = if pick >= 0 {
            tick.rows.ids[pick as usize]
        } else {
            0
        };
    }

    pub(super) fn retune(&mut self, t: &Temperament) {
        self.may_ram = t.may_ram();
        if !self.may_ram {
            self.committed = false;
        }
    }

    pub(super) fn reset(&mut self) {
        self.rng = Pcg::seeded(self.seed);
        self.committed = false;
        self.target_id_value = 0;
        self.rolls = 0;
        self.max_friends_seen = 0;
        self.eligible_since_s = f64::NEG_INFINITY;
        self.target = -1;
    }

    // `BehaviourRam._hostile`: the hostile with this id, as a row, or -1.
    fn hostile(tick: &Tick, wanted: i64) -> i32 {
        if wanted == 0 {
            return -1;
        }
        for h in 0..tick.lists.hostiles.len() {
            let row = tick.hostile_row(h);
            if tick.rows.ids[row] == wanted {
                return row as i32;
            }
        }
        -1
    }

    pub(super) fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        if !self.may_ram {
            return 0.0;
        }
        if self.committed {
            self.target = Self::hostile(tick, self.target_id_value);
            if self.target < 0 {
                self.committed = false;
                self.target_id_value = 0;
                self.eligible_since_s = f64::NEG_INFINITY;
                return 0.0;
            }
            return 1.0;
        }
        if ctx.out_of_reach {
            return 0.0;
        }
        let mut friends: i64 = 0;
        for k in 0..tick.contacts.len() {
            let row = tick.row(k);
            if tick.rows.rigid[row] && tick.relation(row) == pilot::FRIENDLY {
                friends += 1;
            }
        }
        self.max_friends_seen = self.max_friends_seen.max(friends);
        let eligible = tick.p.hull_fraction < Self::HULL_BELOW
            && friends as f64 <= Self::ALLIES_LEFT_SHARE * self.max_friends_seen as f64
            && !tick.lists.hostiles.is_empty();
        if !eligible {
            self.eligible_since_s = f64::NEG_INFINITY;
            return 0.0;
        }
        if self.eligible_since_s == f64::NEG_INFINITY {
            self.eligible_since_s = tick.p.now_s - Self::ROLL_EVERY_S;
        }
        while tick.p.now_s - self.eligible_since_s >= Self::ROLL_EVERY_S {
            self.eligible_since_s += Self::ROLL_EVERY_S;
            self.rolls += 1;
            if f64::from(self.rng.randf()) < Self::COMMIT_CHANCE {
                self.commit(tick, ctx);
                break;
            }
        }
        if self.committed { 1.0 } else { 0.0 }
    }

    // `BehaviourRam.commit`: the attack's target, else the nearest hostile ship.
    fn commit(&mut self, tick: &Tick, ctx: &Context) -> bool {
        let mut pick = Self::hostile(tick, ctx.current_target_id);
        if pick < 0 {
            let mut best = f64::INFINITY;
            for h in 0..tick.lists.hostiles.len() {
                if tick.lists.ranges[h] < best {
                    best = tick.lists.ranges[h];
                    pick = tick.hostile_row(h) as i32;
                }
            }
        }
        if pick < 0 {
            return false;
        }
        self.committed = true;
        self.target_id_value = tick.rows.ids[pick as usize];
        self.target = pick;
        true
    }

    pub(super) fn think(&mut self, tick: &Tick, ship: &Ship, cmd: &mut FlightCmd, wish: &mut Wish) {
        if self.target < 0 {
            return;
        }
        let p = &tick.p;
        let t = self.target as usize;
        let los = sub(tick.rows.positions[t], p.position);
        let los_dir = if f64::from(length(los)) > 1e-3 {
            normalized(los)
        } else {
            p.forward
        };
        let v_des = add(
            tick.rows.velocities[t],
            scale(los_dir, Self::CLOSURE_MPS as f32),
        );
        let dv = sub(v_des, p.velocity);
        cmd.rot = brain_maths::face(
            &p.basis,
            if f64::from(length(dv)) > 5.0 {
                dv
            } else {
                los_dir
            },
            ship.capability.rate_max,
            brain_maths::K_FACE,
        );
        seek_velocity(cmd, p, &ship.capability, v_des, true, wish);
    }

    pub(super) fn target_id(&self) -> i64 {
        if self.committed {
            self.target_id_value
        } else {
            TARGET_NONE
        }
    }

    pub(super) fn describe(&self, d: &mut Describe) {
        d.state = if self.committed {
            "committed"
        } else {
            "not committed"
        }
        .to_string();
        d.names.push((
            "target",
            if self.committed {
                self.target_id_value
            } else {
                0
            },
        ));
        d.ints.push(("rolls", self.rolls));
    }
}
