// What a pilot hears of ships beyond its sensors: a broadcast carries, but a hostile stealthy ship's does not.
use super::*;
use crate::stealth;

const FAR: i64 = 300;

// The rows a raider hears with one ship of `faction` 8 km off that broadcasts over 500 km, stealthy at `level`.
fn heard(faction: u32, level: u8) -> Vec<u32> {
    let ships = [(RAIDER, 1, Vector3::new(0.0, 0.0, 3000.0)), (FAR, faction, Vector3::new(8000.0, 0.0, 3000.0))];
    let mut rows = rows_with(&ships, 100.0, 0.0);
    rows.reach[2] = 500_000.0;
    rows.stealth.levels = vec![stealth::NONE, stealth::NONE, level];
    let mut bench = Bench::new(rows);
    let mut brain = raider_brain(&[KIND_IDLE]);
    bench.think(&mut brain, 0.0, 0, NEVER, 12);
    bench.scratch.broadcasts.iter().map(|&i| i as u32).collect()
}

#[test]
fn a_hostile_stealthy_ship_is_silent_and_every_other_broadcast_carries() {
    assert_eq!(heard(0, stealth::NONE), vec![2], "a hostile with no stealth, in a battle that has some");
    assert!(heard(0, stealth::SHARED).is_empty(), "a hostile Sharlin");
    assert!(heard(0, stealth::SMALL).is_empty(), "a hostile Nial");
    assert_eq!(heard(1, stealth::SHARED), vec![2], "a stealthy ship of its own side");
}
