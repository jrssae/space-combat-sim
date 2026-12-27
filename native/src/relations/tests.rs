use super::*;

#[test]
fn a_table_answers_for_the_factions_it_knows() {
    let r = Relations::new(3, &[0, 1, 2, 1, 0, 0, 2, 0, 0]).expect("three factions");
    assert_eq!((r.of(0, 0), r.of(0, 1), r.of(0, 2), r.of(1, 2)), (FRIENDLY, NEUTRAL, HOSTILE, FRIENDLY));
    assert!(r.hostile(0, 2) && r.hostile(2, 0) && !r.hostile(0, 1) && !r.hostile(0, 0) && !r.hostile(0, 3) && !r.hostile(3, 3));
    assert_eq!((r.of(0, 3), r.of(3, 3), r.of(u32::MAX, 1)), (NEUTRAL, FRIENDLY, NEUTRAL), "one it does not know");
    assert_eq!(Relations::default().of(0, 1), NEUTRAL);
}

#[test]
fn a_table_that_is_not_square_is_refused() {
    assert!(Relations::new(2, &[0, 1, 2]).is_none());
}
