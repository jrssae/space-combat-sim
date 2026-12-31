//! What the engine tells the far fire of the World's frame (`capital_far_fire`), and reads of the rounds on their way.

use godot::prelude::*;

use crate::capital_gun_rows::ScsCapitalGuns;
use crate::sim_core::ScsSimCore;

#[godot_api(secondary)]
impl ScsCapitalGuns {
    /// The World's rebase moved every place in it by `offset`: the far rounds' launch places move along.
    #[func]
    fn shift(&mut self, offset: Vector3) {
        self.far.shift(offset);
    }

    /// Where the far rounds in flight were launched from, World (a readout).
    #[func]
    fn far_round_places(&self) -> PackedVector3Array {
        self.far.rounds.iter().map(|x| x.from).collect()
    }
}

impl ScsCapitalGuns {
    // Tells the core whom this step's far guns shot at, a hit or not: no bolt of theirs flies past to be seen. A guided round says
    // nothing until it lands.
    pub(crate) fn note_far_shots(&self, core: &mut ScsSimCore, now_s: f64) {
        for shot in &self.far_shots {
            let mount = &self.mounts[shot.mount as usize];
            if !mount.spec.launcher {
                core.note_shot_at(shot.target, mount.owner, now_s);
            }
        }
    }
}
