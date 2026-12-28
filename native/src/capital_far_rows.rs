//! What the engine tells the far fire of the World's frame (`capital_far_fire`), and reads of the rounds on their way.

use godot::prelude::*;

use crate::capital_gun_rows::ScsCapitalGuns;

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
