//! A split twin (Q168): one casemate whose two guns aim, pick and fire each on its own. The lead picks first; the second gun
//! (`Mounts::follows`) is told the lead's target, which it leaves to the lead while another is there to take.
use super::{Mounts, Pick, PickMount};

impl Mounts {
    /// Pairs `lead` and `other` as the two guns of one split twin; false when either slot is free or they are one.
    pub fn pair(&mut self, lead: usize, other: usize) -> bool {
        if lead == other || !self.has(lead) || !self.has(other) {
            return false;
        }
        // A gun paired before leaves its old partner a single gun, free to lead again.
        self.unpair(lead);
        self.unpair(other);
        self.partner[lead] = other as i64;
        self.partner[other] = lead as i64;
        self.follows[lead] = false;
        self.follows[other] = true;
        true
    }

    /// `slot`'s partner while both are mounted.
    pub fn partner_of(&self, slot: usize) -> Option<usize> {
        usize::try_from(self.partner[slot]).ok().filter(|&p| self.has(p) && self.partner[p] == slot as i64)
    }

    /// Ends `slot`'s pairing on both sides, leaving its partner a single gun.
    pub(super) fn unpair(&mut self, slot: usize) {
        if let Some(p) = self.partner_of(slot) {
            self.partner[p] = -1;
            self.follows[p] = false;
        }
        self.partner[slot] = -1;
        self.follows[slot] = false;
    }
}

/// The mounts in picking order: every lead and single mount first, then the second guns of split twins.
pub(super) fn leads_first(mounts: &[PickMount]) -> impl Iterator<Item = &PickMount> {
    mounts.iter().filter(|m| m.lead.is_none()).chain(mounts.iter().filter(|m| m.lead.is_some()))
}

/// `m` told what its lead took this pick (`PickMount::avoid`); a mount with no lead as it is.
pub(super) fn told_lead(m: &PickMount, picks: &[Pick]) -> PickMount {
    let mut m = *m;
    if let Some(lead) = m.lead {
        m.avoid = picks.iter().find(|p| p.slot == lead).map_or(0, |p| p.target);
    }
    m
}
