//! The numbers of the fighters' attack runs on a capital.

/// The fighters' attack runs on a capital (`capitals.json`, `capital_brain.fighter_runs`): they set up `open_m` off the hull,
/// re-planning the way in every `replan_s`, fire from `fire_from_m` in, circle it `fire_to_m` to `circle_to_m` off its skin in
/// darts of `dart_s` between bursts of `burst_s` (`station_dart_s` at a station, `hauler_dart_s` at an armed hauler), and regroup
/// `regroup_m` off it once their squadron aborts.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RunTuning {
    pub fire_from_m: f64,
    pub fire_to_m: f64,
    pub circle_to_m: f64,
    pub dart_s: f64,
    pub burst_s: f64,
    pub station_dart_s: f64,
    pub hauler_dart_s: f64,
    pub open_m: f64,
    pub replan_s: f64,
    pub regroup_m: f64,
}

impl Default for RunTuning {
    fn default() -> Self {
        RunTuning {
            fire_from_m: 1500.0,
            fire_to_m: 350.0,
            circle_to_m: 700.0,
            dart_s: 3.6,
            burst_s: 0.8,
            station_dart_s: 11.0,
            hauler_dart_s: 0.4,
            open_m: 3000.0,
            replan_s: 2.0,
            regroup_m: 5000.0,
        }
    }
}
