//! The turrets' state as one number, for comparing runs.
use godot::prelude::*;

use crate::sim_core::ScsSimCore;

#[godot_api(secondary)]
impl ScsSimCore {
    /// A hash of every mount's aim, target, gate and shots and of the memory, for comparing runs byte for byte (ships by
    /// their rows, which a seeded run lays out alike, not by instance ids, which differ from run to run).
    #[func]
    fn turret_digest(&self) -> i64 {
        let mut h: u64 = 0xcbf2_9ce4_8422_2325;
        let mut word = |w: u64| {
            for b in w.to_le_bytes() {
                h ^= u64::from(b);
                h = h.wrapping_mul(0x0000_0100_0000_01b3);
            }
        };
        let m = &self.turrets.mounts;
        for s in 0..m.taken.len() {
            if !m.taken[s] {
                word(0);
                continue;
            }
            word(m.azimuth[s].to_bits());
            word(m.elevation[s].to_bits());
            word(self.row_of_id(m.target[s]) as u64);
            word(m.ready_at[s].to_bits());
            word(m.shots[s] as u64);
            word(u64::from(m.out[s]));
            // Only a burst in progress adds words (M7-T43), so every digest without one is as it was.
            if m.burst_fired[s] > 0 {
                word(u64::from(m.burst_fired[s]));
                word(m.burst_started_s[s].to_bits());
            }
            // Only a battery adds words (M7-T41), so every digest without one is as it was.
            if let Some(Some(b)) = self.turrets.batteries.get(s) {
                word(b.next as u64);
                for r in &b.ready_at[..b.count] {
                    word(r.to_bits());
                }
            }
            // Only a mount with a rig adds words, so every digest without one is as it was.
            if let Some(r) = &m.rig[s] {
                word(r.deploy.to_bits());
                word(u64::from(r.want));
                word(r.next as u64);
                word(r.charge_from.to_bits());
            }
            // And only a mount told its one target, likewise.
            if m.only[s] != 0 {
                word(m.only[s] as u64);
            }
        }
        let mem = &self.turrets.memory;
        for k in 0..mem.len() {
            word(self.row_of_id(mem.victim[k]) as u64);
            word(self.row_of_id(mem.attacker[k]) as u64);
            word(mem.until_s[k].to_bits());
            if mem.provoked[k] {
                word(1); // only a provoked pair adds a word, so every digest without one is as it was
            }
        }
        for &(g, e) in &self.turrets.latch.pairs {
            word(u64::from(g) << 32 | u64::from(e));
        }
        h as i64
    }
}
