// A ship that is worked on from outside (the construction tender's welder) gets points back: a section that is hurt but stands with the
// parts still alive in it, and the hull with it. What is lost stays lost, and the points a lost section held are the hull's no more.
// Unlike healing it has no limit above the lowest the hull has been, and that lowest rises with it.
use super::capital::{Capital, DRIVE_CHANGED, HULL_HP, INTACT, PART_BAY, PART_ENGINE, PART_HP, PART_MOUNT, SEC_HP, SECTION_CHANGED};
use super::{DamageStore, Hull, Log};
use crate::v3::maxf;

impl Capital {
    /// Puts `share` of section `section`'s points back, with the same share of each part alive in it; once the section is whole the
    /// same points go to what else the hull misses, up to `mend_top`. The hull points regained. Nothing for a lost section, a
    /// hulk or a wreck.
    pub fn mend(&mut self, section: i64, share: f64, log: &mut Log) -> f64 {
        let Some(si) = self.standing(section).filter(|_| share > 0.0) else {
            return 0.0;
        };
        let power_before = self.power();
        let points = share * self.sections[si].max_hp;
        let missing = self.sections[si].max_hp - self.sections[si].hp;
        let mut to_hull = points;
        if missing > 0.0 {
            to_hull = points.min(missing) * self.hull_share(si);
            let s = &mut self.sections[si];
            s.hp = if missing <= points { s.max_hp } else { s.hp + points };
            log.push(SEC_HP, si as f64, s.hp, 0.0);
        }
        for (kind, i) in self.worn_parts(si) {
            let p = &mut self.list_mut(kind)[i];
            p.hp = (p.hp + share * p.max_hp).min(p.max_hp);
            log.push(PART_HP, f64::from(kind), i as f64, p.hp);
        }
        let gained = maxf(to_hull.min(self.mend_top() - self.hull_hp), 0.0);
        if gained > 0.0 {
            self.hull_hp += gained;
            self.hull_low = (self.hull_low + gained).min(self.hull_hp);
            log.push(HULL_HP, self.hull_hp, 0.0, 0.0);
        }
        let s = &mut self.sections[si];
        if missing > 0.0 && s.hp >= s.max_hp {
            s.state = INTACT;
            log.push(SECTION_CHANGED, si as f64, f64::from(INTACT), 0.0);
        }
        if self.power() != power_before {
            log.push(DRIVE_CHANGED, 0.0, 0.0, 0.0);
        }
        gained
    }

    /// Whether work on section `section` still gets anything back.
    pub fn mendable(&self, section: i64) -> bool {
        self.standing(section).is_some_and(|si| {
            let s = &self.sections[si];
            s.hp < s.max_hp || !self.worn_parts(si).is_empty() || self.mend_top() - self.hull_hp > 1e-6 * self.hull_max
        })
    }

    // `section` as an index, for one that stands on a ship with power.
    fn standing(&self, section: i64) -> Option<usize> {
        let i = usize::try_from(section).ok()?;
        let stands = !self.disabled && !self.destroyed && self.sections.get(i).is_some_and(|s| !s.lost());
        stands.then_some(i)
    }

    // The parts of section `si` that are alive but hurt.
    fn worn_parts(&self, si: usize) -> Vec<(u8, usize)> {
        let s = &self.sections[si];
        [(PART_MOUNT, &s.mounts), (PART_ENGINE, &s.engines), (PART_BAY, &s.bays)]
            .into_iter()
            .flat_map(|(kind, list)| list.iter().map(move |&i| (kind, i)))
            .filter(|&(kind, i)| {
                let p = &self.list(kind)[i];
                p.alive && p.hp < p.max_hp
            })
            .collect()
    }

    // The hull points it can be brought back to now: a full hull, less what its standing sections still miss and all a lost one held.
    fn mend_top(&self) -> f64 {
        let gone = |i: usize| {
            let s = &self.sections[i];
            (if s.lost() { s.max_hp } else { s.max_hp - s.hp }) * self.hull_share(i)
        };
        self.hull_max - (0..self.sections.len()).map(gone).sum::<f64>()
    }
}

impl Hull {
    /// Puts up to `amount` points back, never past the full hull; a dead hull stays dead. What it got.
    pub fn mend(&mut self, amount: f64) -> f64 {
        let before = self.hp;
        self.heal(amount);
        let gained = self.hp - before;
        let hp = self.hp;
        if let Some(h) = &mut self.heal {
            h.lowest = (h.lowest + gained).min(hp);
        }
        gained
    }
}

impl DamageStore {
    /// `Capital::mend` on ledger `ledger`, with its `Hull` `hull` kept at the same points.
    pub fn mend_capital(&mut self, ledger: i64, hull: i64, section: i64, share: f64, log: &mut Log) -> f64 {
        if self.hulls.get(hull).is_none_or(|h| h.destroyed) {
            return 0.0;
        }
        let gained = self.capitals.get_mut(ledger).map_or(0.0, |c| c.mend(section, share, log));
        if let Some(h) = self.hulls.get_mut(hull) {
            h.mend(gained);
        }
        gained
    }
}
