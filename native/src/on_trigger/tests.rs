// The trigger's modes, beside the kernel and outside its engine-free guard (test builds only).
use super::*;

#[test]
fn only_the_mode_the_trigger_is_held_in_fires() {
    assert_eq!(OnTrigger::in_mode(0), None);
    let mut t = OnTrigger::in_mode(2).unwrap();
    t.pull(1, 7, [0.0; 3]);
    assert!(!t.held);
    t.pull(2, 7, [1.0, 2.0, 3.0]);
    assert_eq!(t, OnTrigger { mode: 2, held: true, target: 7, part: [1.0, 2.0, 3.0], bears: false, presses: 1 });
    t.pull(0, 0, [0.0; 3]);
    assert_eq!(t, OnTrigger { mode: 2, presses: 1, ..OnTrigger::default() }, "the press waits for its round");
}

#[test]
fn what_stands_is_counted_and_only_a_working_weapon_holds_anything() {
    let mut s = Standing::default();
    for (works, target) in [(true, 7), (true, 8), (true, 0), (false, 7)] {
        s.count(works, target, 7);
    }
    assert_eq!(s, Standing { all: 4, working: 3, engaged: 2, on_order: 1 });
    // With no order a weapon that holds nothing is not on it.
    let mut s = Standing::default();
    s.count(true, 0, 0);
    assert_eq!(s, Standing { all: 1, working: 1, ..Standing::default() });
}
