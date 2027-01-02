// A capital's mounts on its pilot's trigger: a mount in one of the pilot's weapon modes never picks a target or fires by itself.
// The trigger fires the mounts of the mode it is held in, at the pilot's selected target or straight ahead with none. A mount
// with no `OnTrigger` (every mount of an AI's ship, and what aims itself on a pilot's) is untouched. Shared by the capital
// guns, the beams and the mine layers. What the pilot orders the other mounts, those that fire by themselves, is a `FireOrder`.
// Engine-free (test_sim_core reads this file).

/// A mount's place on the trigger, and what the pilot does with it now.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct OnTrigger {
    /// The weapon mode it fires in (`FlownWeapons.Mode`).
    pub mode: u8,
    /// The trigger is held in that mode; for a beam: it is switched on.
    pub held: bool,
    /// The body the pilot has selected, 0 none.
    pub target: i64,
    /// The part they picked there, in that body's frame, m; its middle without one.
    pub part: [f32; 3],
    /// A gun that aims by itself has that target inside its cone (written by the gun's own step).
    pub bears: bool,
    /// Presses in that mode not answered yet: by a launcher with a round (`one_by_one`), by a gun of bursts at its next tick (`charged`).
    pub presses: u8,
}

impl OnTrigger {
    /// On the trigger in weapon mode `mode`; 0: not on it.
    pub fn in_mode(mode: i64) -> Option<OnTrigger> {
        u8::try_from(mode).ok().filter(|&m| m != 0).map(|mode| OnTrigger { mode, ..OnTrigger::default() })
    }

    /// The pilot holds the trigger in mode `held_mode` (0: lets go) with `part` of body `target` selected.
    pub fn pull(&mut self, held_mode: i64, target: i64, part: [f32; 3]) {
        let was = std::mem::replace(&mut self.held, held_mode == i64::from(self.mode));
        self.presses = self.presses.saturating_add(u8::from(self.held && !was));
        self.target = target;
        self.part = part;
    }
}

/// What a ship's pilot orders its guns, launchers and beams that fire by themselves. The default is no order: each picks its own
/// target and fires at will. Interceptors and the mounts on the trigger never read it.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct FireOrder {
    /// No new shot. They go on tracking; a burst already begun finishes, a beam stops at once.
    pub cease: bool,
    /// The ship's ordered target is the one the pilot has selected: whatever bears on it leaves its own target for it. An
    /// anti-fighter gun still takes a fighter in its reach first.
    pub on_target: bool,
    /// The order's aim point is the part the pilot picked there: every gun aims at it, not the heavy ones alone.
    pub on_part: bool,
}

/// The weapons of one ship that fire by themselves, counted for its pilot's display.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Standing {
    pub all: i64,
    pub working: i64,
    /// Of those that work, how many hold a target, and how many the ship's ordered one.
    pub engaged: i64,
    pub on_order: i64,
}

impl Standing {
    /// Counts a weapon holding `target` (0 none) on a ship whose order is `order` (0 none).
    pub fn count(&mut self, works: bool, target: i64, order: i64) {
        self.all += 1;
        if works {
            self.working += 1;
            self.engaged += i64::from(target != 0);
            self.on_order += i64::from(target != 0 && target == order);
        }
    }
}

#[cfg(test)]
mod tests;
