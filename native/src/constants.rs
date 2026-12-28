//! The constants the native code mirrors from GDScript (M5-T36, L13), as one table: `ScsSimCore.constants()` hands it to
//! GDScript, and `tests/unit/test_native_constants.gd` compares every entry with its GDScript twin, so a change on one
//! side fails the test. A key is `Class.CONST`; a second Rust copy of the same twin adds `@<module>`; `#size` means the
//! twin's array size.
use godot::builtin::Vector3;

use crate::{bolt_kernels as bolt, brain, brain_behaviours, brain_maths, kernels, v3, voice_kernels};

/// One number: `(key, value)`.
pub fn numbers() -> Vec<(&'static str, f64)> {
    vec![
        ("PulseCannonGate.TIME_EPSILON_S@bolt_kernels", bolt::TIME_EPSILON_S),
        ("WeaponCapacitor.CHARGE_EPSILON", bolt::CHARGE_EPSILON),
        ("BoltSlotQuarantine.MAX_STEP_M", bolt::QUARANTINE_MAX_STEP_M),
        ("BoltSlotQuarantine.SIDE_SLACK_M", bolt::QUARANTINE_SIDE_SLACK_M),
        ("BoltSlotQuarantine.SIDE_SLACK_SHARE", bolt::QUARANTINE_SIDE_SLACK_SHARE),
        ("Projectile.MIN_TAIL_SHARE", bolt::MIN_TAIL_SHARE),
        ("ContactScan.SENSOR_RANGE_M", brain::SENSOR_RANGE_M),
        ("PilotWire.TIE_ORDER#size", brain_behaviours::KINDS as f64),
        ("RamResolver.MARGIN_M", kernels::ram::MARGIN_M),
        ("RamResolver.SWEEP_CULL_PAD_M", kernels::ram::SWEEP_CULL_PAD_M),
        ("FlightAssist.FACE_DECEL_FRACTION", kernels::flight::FACE_DECEL_FRACTION),
        ("FireLane.CLEARANCE_M", kernels::pilot::CLEARANCE_M),
        ("InterceptMath.LINEAR_EPSILON", brain_maths::LINEAR_EPSILON),
        ("MineKinds.CHECK_TICKS", crate::mine_kernels::CHECK_TICKS as f64),
        ("MineKinds.OWN_GRACE_S", crate::mine_kernels::OWN_GRACE_S),
        ("MineKinds.FIGHTER_RADIUS_MAX_M", crate::mine_kernels::FIGHTER_RADIUS_MAX_M),
        ("Stealth.NAMED_M", crate::stealth::NAMED_M),
        ("TargetCategories.CAPITAL_IDENT_M", crate::stealth::CAPITAL_IDENT_M),
        ("BodyKind.SHIP@voice_kernels", f64::from(voice_kernels::KIND_SHIP)),
        ("BodyKind.MINE@brain", f64::from(brain::KIND_MINE)),
        ("BodyKind.STATIC@brain", f64::from(brain::KIND_STATIC)),
    ]
}

/// The one vector: `FlightModel.AXIS_SIGN`.
pub fn axis_sign() -> Vector3 {
    v3::AXIS_SIGN
}
