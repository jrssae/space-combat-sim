// Organic hulls heal (D12.11, Q297): a section not hit for a while closes by itself, so many points a second for the whole
// ship, shared among its quiet wounds, up to a share of the full hull in all, which only a repair gives back. A lost
// section, and every mount, engine and bay, stays as it is. The hull regains what those points had cost it.
use super::capital::{Capital, DRIVE_CHANGED, HEALED, HULL_HP, INTACT, SEC_HP, SECTION_CHANGED};
use super::landing::{ON_CAPITAL, ON_HULL, OUT_WIDTH};
use super::{DamageStore, Hull, Log, LOG_WIDTH};

// Ticks add up to a step or to the quiet time within this, s.
const SLACK_S: f64 = 1e-6;

/// A healing ship's rule and how far it has come.
#[derive(Clone, Debug, PartialEq)]
pub struct Healing {
    /// Its `Hull` in the store, whose points rise with the ledger's own total.
    pub hull: i64,
    /// The share of the full hull it heals a second (0: it does not, and its count is kept).
    pub rate: f64,
    /// How long a section must go without a hit before it heals, s.
    pub quiet_s: f64,
    /// The most it heals, as a share of the full hull, and the points it has healed so far.
    pub limit_share: f64,
    pub healed: f64,
    /// Healing stands still (a Vorlon ship behind its shield).
    pub paused: bool,
    /// How long ago each section was last hit, s.
    pub quiet: Vec<f64>,
    /// The seconds since its last step and until its next: every ship has its own beat, so a fleet's cost is spread.
    pub since_s: f64,
    pub wait_s: f64,
}

impl Healing {
    // `dt` more seconds have passed: the seconds its step covers when it is due now, else 0. Steps come every `step_s`.
    fn due(&mut self, dt: f64, step_s: f64) -> f64 {
        self.since_s += dt;
        self.wait_s -= dt;
        if self.wait_s > SLACK_S {
            return 0.0;
        }
        self.wait_s = (self.wait_s + step_s).max(0.0);
        std::mem::take(&mut self.since_s)
    }
}

impl Capital {
    /// Opts the ship in, or changes its numbers: the points it has healed and its quiet times are kept, so leaving play and
    /// coming back is no fresh start. A rate of 0 stops it. A ship that starts to heal takes its first step in `first_s`.
    pub fn set_healing(&mut self, hull: i64, rate: f64, quiet_s: f64, limit_share: f64, first_s: f64) {
        let rate = if rate > 0.0 { rate } else { 0.0 };
        if self.heal.is_none() && rate == 0.0 {
            return;
        }
        let h = self.healing();
        if h.rate == 0.0 {
            h.wait_s = first_s;
        }
        h.hull = hull;
        h.rate = rate;
        h.quiet_s = quiet_s;
        h.limit_share = limit_share;
    }

    /// Its healing stands still while `on`, also when that is told before it starts to heal.
    pub fn pause_healing(&mut self, on: bool) {
        if on || self.heal.is_some() {
            self.healing().paused = on;
        }
    }

    // Its healing, at a rate of 0 when it had none.
    fn healing(&mut self) -> &mut Healing {
        let sections = self.sections.len();
        self.heal.get_or_insert_with(|| Healing {
            hull: -1,
            rate: 0.0,
            quiet_s: 0.0,
            limit_share: 0.0,
            healed: 0.0,
            paused: false,
            quiet: vec![0.0; sections],
            since_s: 0.0,
            wait_s: 0.0,
        })
    }

    /// Section `si` was hit, on its hull or on a part it holds: its quiet time starts again.
    pub(super) fn disturb(&mut self, si: usize) {
        if let Some(h) = &mut self.heal {
            h.quiet[si] = -h.since_s; // the next step adds the whole time since the last
        }
    }

    /// `dt` seconds of healing: the hull points regained. A section heals from the first step that ends after its quiet time.
    /// The log holds the new points, then what changed.
    pub fn heal_step(&mut self, dt: f64, log: &mut Log) -> f64 {
        let Some(mut h) = self.heal.take() else {
            return 0.0;
        };
        for q in &mut h.quiet {
            *q += dt;
        }
        let gained = if h.rate > 0.0 && !h.paused && !self.disabled && !self.destroyed && self.hull_hp > 0.0 {
            self.close_wounds(&mut h, dt, log)
        } else {
            0.0
        };
        self.heal = Some(h);
        gained
    }

    // Shares the step's points evenly among the quiet wounds, in section order; what one cannot use goes to the others.
    fn close_wounds(&mut self, h: &mut Healing, dt: f64, log: &mut Log) -> f64 {
        let mut left = (h.rate * self.hull_max * dt).min(h.limit_share * self.hull_max - h.healed);
        let mut open: Vec<usize> = (0..self.sections.len())
            .filter(|&i| {
                let s = &self.sections[i];
                h.quiet[i] > h.quiet_s + SLACK_S && !s.lost() && s.hp < s.max_hp
            })
            .collect();
        if open.is_empty() || !(left > 0.0) {
            return 0.0;
        }
        let power_before = self.power();
        let wounds = open.clone();
        let mut to_hull = 0.0;
        while !open.is_empty() && left > 0.0 {
            let each = left / open.len() as f64;
            let count = open.len();
            open.retain(|&i| {
                let share = if self.sections[i].is_subsystem() { self.rules.subsystem_hull_share } else { 1.0 };
                let s = &mut self.sections[i];
                let missing = s.max_hp - s.hp;
                let closes = missing <= each;
                let points = if closes { missing } else { each };
                s.hp = if closes { s.max_hp } else { s.hp + points };
                left -= points;
                h.healed += points;
                to_hull += points * share;
                !closes
            });
            if open.len() == count {
                break; // every wound took its full share: the step is spent
            }
        }
        for &i in &wounds {
            log.push(SEC_HP, i as f64, self.sections[i].hp, 0.0);
        }
        self.hull_hp = (self.hull_hp + to_hull).min(self.hull_max);
        log.push(HULL_HP, self.hull_hp, 0.0, 0.0);
        log.push(HEALED, h.healed, 0.0, 0.0);
        for &i in &wounds {
            let s = &mut self.sections[i];
            if s.hp >= s.max_hp {
                s.state = INTACT;
                log.push(SECTION_CHANGED, i as f64, f64::from(INTACT), 0.0);
            }
        }
        if self.power() != power_before {
            log.push(DRIVE_CHANGED, 0.0, 0.0, 0.0);
        }
        to_hull
    }
}

impl Hull {
    /// Puts up to `amount` points back, never past the full hull; a dead hull stays dead.
    pub fn heal(&mut self, amount: f64) {
        if !self.destroyed && amount > 0.0 && self.hp < self.max_hp {
            self.hp = (self.hp + amount).min(self.max_hp);
        }
    }
}

/// What a step of healing hands back: the writes and the events, as a beam batch's entries, and the ledgers that healed.
#[derive(Default, Debug, PartialEq)]
pub struct HealOut {
    pub writes: Vec<f64>,
    pub events: Vec<f64>,
    pub healed: Vec<i64>,
}

impl DamageStore {
    /// `dt` seconds of healing at once for every ship that heals, in ledger order.
    pub fn heal_step(&mut self, dt: f64) -> HealOut {
        self.heal_each(|_| dt)
    }

    /// A tick of `dt` seconds: the ships whose step is due (one every `step_s`) heal for the time since their last.
    pub fn heal_tick(&mut self, dt: f64, step_s: f64) -> HealOut {
        self.heal_each(|h| h.due(dt, step_s))
    }

    // Every ship heals for the seconds `time` gives it, 0 for not now.
    fn heal_each(&mut self, mut time: impl FnMut(&mut Healing) -> f64) -> HealOut {
        let mut out = HealOut::default();
        let mut log = Log::default();
        for (ledger, c) in self.capitals.iter_mut() {
            let Some(h) = &mut c.heal else {
                continue;
            };
            let (id, dt) = (h.hull, time(h));
            if dt <= 0.0 {
                continue;
            }
            if self.hulls.get(id).is_some_and(|h| h.destroyed) {
                continue; // a wreck, whatever its sections say
            }
            log.clear();
            let gained = c.heal_step(dt, &mut log);
            if log.entries.is_empty() {
                continue;
            }
            out.healed.push(ledger as i64);
            for e in log.entries.chunks(LOG_WIDTH) {
                let to = if matches!(e[0] as u8, SECTION_CHANGED | DRIVE_CHANGED) { &mut out.events } else { &mut out.writes };
                to.extend_from_slice(&[f64::from(ON_CAPITAL), ledger as f64, e[0], e[1], e[2], e[3]]);
            }
            if let Some(hull) = self.hulls.get_mut(id) {
                hull.heal(gained);
                let entry: [f64; OUT_WIDTH] = [f64::from(ON_HULL), id as f64, 0.0, hull.hp, f64::from(u8::from(hull.destroyed)), 0.0];
                out.writes.extend_from_slice(&entry);
            }
        }
        out
    }
}
