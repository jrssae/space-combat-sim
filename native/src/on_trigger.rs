// A capital's mounts on its pilot's trigger: a mount in one of the pilot's weapon modes never picks a target or fires by itself.
// The trigger fires the mounts of the mode it is held in, at the pilot's selected target or straight ahead with none. A mount
// with no `OnTrigger` (every mount of an AI's ship, and what aims itself on a pilot's) is untouched. Shared by the capital
// guns, the beams and the mine layers. Engine-free (test_sim_core reads this file).

/// A mount's place on the trigger, and what the pilot does with it now.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct OnTrigger {
    /// The weapon mode it fires in (`FlownWeapons.Mode`).
    pub mode: u8,
    /// The trigger is held in that mode.
    pub held: bool,
    /// The body the pilot has selected, 0 none.
    pub target: i64,
}

impl OnTrigger {
    /// On the trigger in weapon mode `mode`; 0: not on it.
    pub fn in_mode(mode: i64) -> Option<OnTrigger> {
        u8::try_from(mode).ok().filter(|&m| m != 0).map(|mode| OnTrigger { mode, ..OnTrigger::default() })
    }

    /// The pilot holds the trigger in mode `held_mode` (0: lets go) with body `target` selected.
    pub fn pull(&mut self, held_mode: i64, target: i64) {
        self.held = held_mode == i64::from(self.mode);
        self.target = target;
    }
}

#[cfg(test)]
mod tests;
