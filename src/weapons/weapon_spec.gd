class_name WeaponSpec
extends Resource
## Tunable parameters of one weapon type (architecture §15.1, §15.2): the pulse cannon's muzzle speed, rate of fire,
## damage and bolt look, and the energy store that pays for the shots. Pure data, like `ShipSpec`: the cannon, the gate,
## the projectile and the tests read the same resource, so expected values in tests are derived from it. The defaults
## are the Starfury's M1 numbers.

## m/s, relative to the shooter: a bolt inherits the shooter's velocity and adds this along the nose.
@export var muzzle_speed_mps: float = 1000.0
## s per bolt. ALTERNATING fires one bolt every interval; LINKED fires every muzzle together every interval × muzzles,
## so both modes put out the same number of bolts per second.
@export var shot_interval_s: float = 0.25
## Hull points taken from a hostile ship by one bolt.
@export var damage: float = 10.0
## s of sim time from launch to the bolt expiring.
@export var lifetime_s: float = 4.0
## m, the bolt's radius for hit detection (generous next to the visual `bolt_radius_m`).
@export var hit_radius_m: float = 0.25
## Material of the bolt capsule; null keeps the pulse bolt material.
@export var bolt_material: Material = null
## m, the visual capsule's length and radius.
@export var bolt_length_m: float = 1.5
@export var bolt_radius_m: float = 0.05
## Tint of the bolt's impact flash and sparks (and, later, of its sound). HDR, like the bolt material.
@export var bolt_color: Color = Color(0.9, 1.5, 3.0, 1.0)
## The light a bolt throws on its own ship's hull as it leaves (`ShotLights`): how far, m (0: none), and how strongly.
@export var bolt_light_m: float = 0.0
@export var bolt_light_energy: float = 0.0
## Plasma: where such a bolt lands it throws the most and the hottest bits off the hull (`FxSpecs.hit_reach_m`).
@export var plasma: bool = false
## m: how far such a bolt throws its bits off a hull, which sets their number and size too; 0: by its damage.
@export var spray_reach_m: float = 0.0
## m: where the muzzles' lines cross, measured ahead of the ship along its nose. 0 = the guns fire parallel (the Starfury).
## A raider's guns are spread over a 6 m width, so parallel bolts would miss a small target aimed at its centre: with a
## convergence range each muzzle aims at the point that far ahead, and the bolts hit the aim point at that range.
@export var convergence_range_m: float = 0.0
## Energy units the capacitor holds when full (`WeaponCapacitor`).
@export var capacitor_capacity: float = 100.0
## Energy units one bolt costs.
@export var capacitor_cost_per_shot: float = 14.0
## Energy units regained per second.
@export var capacitor_recharge_per_s: float = 25.0
## Whether the cannon starts in LINKED mode, every muzzle firing together (the Starfury starts alternating, Q79).
@export var fire_linked: bool = false

@export_group("Turret")
## Read only by a defensive turret (M5-T21, D61): m, the farthest it fires at; degrees, its bolts' spread round the barrel;
## degrees per second, how fast it traverses round its base and lifts its barrel.
@export var turret_range_m: float = 1500.0
@export var turret_spread_deg: float = 0.8
@export var turret_traverse_deg_s: float = 50.0
@export var turret_elevation_deg_s: float = 40.0
## Bursts (M7-T43, the heavy cannon): shots a burst, `burst_spacing_s` apart; `shot_interval_s` is then the whole cycle, from one
## burst's first shot to the next's. One shot a burst is a plain gun.
@export var burst_shots: int = 1
@export var burst_spacing_s: float = 0.0

@export_group("Capital")
## M10-T12 to T16 (D12.9): the weapon's `loadouts.json` id and role (`ac` anti-capital: the hull's `damage_scale` multiplies
## it, Q54; `af` anti-fighter; `dual`; `fighter`) and its one trait (`kinetic` or none; Q56 dropped `push`).
@export var weapon_id: StringName = &""
@export var role: StringName = &""
@export var weapon_trait: StringName = &""
## M10-T14: bolts (or missiles) a capital gun (or launcher) fires together each shot, side by side; the loadouts' `barrels`.
@export var barrels: int = 1
## Those barrels fire one after the other, each every `shot_interval_s`, not all together.
@export var barrels_in_turn: bool = false
## How unevenly the guns of a battery fire, 0 (each on its beat) to 1: the share of its cycle a shot may come late by. The rate stays the cycle's.
@export_range(0.0, 1.0) var uneven: float = 0.0
## How many moments a cycle a battery of uneven guns shares, so that some shots come alone and some close together; 0: each gun has its own.
@export_range(0, 64) var uneven_clumps: int = 0
## The ball of light under a battery of this weapon while it fires (`BatteryFlare`): how wide it is, m (0: none), how far past the muzzles
## it hangs, m, its color, and how far, m, and how strongly it lights the hull.
@export var flare_m: float = 0.0
@export var flare_drop_m: float = 0.0
@export var flare_color: Color = Color.WHITE
@export var flare_light_m: float = 0.0
@export var flare_energy: float = 0.0
## The collar round the battery that the ball turns its color: how far out its foot (level with the muzzles) and its top stand from the
## battery's axis, and how high it is, m; zero: none.
@export var flare_wash: Vector3 = Vector3.ZERO

@export_group("Beam")
## M10-T12 (D12.9): 0 not a beam, 1 pulsed (one tick, `damage` on the first hull on the line), 2 sustained (on for `beam_on_s`,
## `beam_dps` each tick to the first hull under the line). A beam fires every `shot_interval_s` (its cycle), after
## `beam_charge_s` of charge, as far as `beam_range_m`, its emitter turning at `turret_traverse_deg_s`; it is drawn in
## `bolt_color`, `beam_width_m` across. A pulsed emitter with `burst_shots` barrels lands them as one pulse.
## A fighter's weapon (`role` fighter) with a pulsed kind is a lance (M10-T58, `is_lance`): it reads only `beam_range_m`,
## `beam_on_s` (how long each pulse is drawn), `beam_width_m` and, for a gathering one, `beam_gather_width_m`, `beam_flash_m` and
## `beam_flash_color`; the rest is its bolt numbers.
@export_enum("none", "pulsed", "sustained") var beam_kind: int = 0
@export var beam_dps: float = 0.0
@export var beam_on_s: float = 0.0
@export var beam_charge_s: float = 0.0
@export var beam_range_m: float = 0.0
@export var beam_width_m: float = 3.0
## The least width it is drawn on screen, px, however far off it is (0: `BeamDraw.MIN_PX`, every beam's).
@export var beam_least_px: float = 0.0
## The bright core's own color, HDR; clear (alpha 0) for `bolt_color` whitened.
@export var beam_core_color: Color = Color(0.0, 0.0, 0.0, 0.0)
## How wide the white flash where the beam leaves the ship is, m, shown as long as the beam (0: none).
@export var beam_flash_m: float = 0.0
## That flash's halo, HDR; clear (alpha 0) for the usual white with a touch of blue.
@export var beam_flash_color: Color = Color(0.0, 0.0, 0.0, 0.0)
## A gathering lance (a Vorlon fighter's): how wide the beams are, m, that run from the hull's `emitters` to the muzzle, where they meet
## in a ball of light `beam_flash_m` across, for as long as the ship keeps firing (0: the lance leaves the muzzle alone).
@export var beam_gather_width_m: float = 0.0
## Degrees off the nose a fighter's lance swings to the target its pilot has selected, on the pilot's own trigger alone; 0: fixed ahead.
@export var pilot_swing_deg: float = 0.0
## Bright pulses that travel along a sustained beam (`BeamPulses`), looks alone: how long one is, from one to the next, m, and how fast
## they go, m/s (0: a steady line).
@export var beam_pulse_m: float = 0.0
@export var beam_pulse_spacing_m: float = 0.0
@export var beam_pulse_mps: float = 0.0
## How wide the flash with sparks where such a beam, or a pulsed one, strikes is, m (0: none).
@export var beam_strike_m: float = 0.0
## The light a beam throws on the hulls about both its ends while it is drawn (`BeamLights`): how far, m (0: none), and how strongly.
@export var beam_light_m: float = 0.0
@export var beam_light_energy: float = 0.0
## A pulse's flash at the muzzle, against a bolt's: 0 for none.
@export var beam_flare: float = 0.0
## A gun that takes all of its ship's power (`MainGun`): after its shot the ship has none for this long, s. Its damage is the same from
## every hull, and the whole hull it strikes takes it. 0 for every other weapon.
@export var blackout_s: float = 0.0
## How long a pilot holds the trigger to set such a gun off, s: a tap does nothing, and once it is set off nothing calls the shot back.
@export var hold_s: float = 0.0

@export_group("Missile")
## M10-T14 (D12.9): 0 a gun's bolt, 1 a guided missile, 2 a torpedo; a missile's or torpedo's warhead blasts where it strikes
## (`BlastTable`'s `missile` or `torpedo` row). Guided by proportional navigation at `missile_nav_gain`, turning at most
## `missile_turn_rad_s`, at `muzzle_speed_mps` for `lifetime_s`; launched at targets within `turret_range_m` inside the
## launcher's arc. `toughness`: interceptor pulses it takes to stop one of these shots (T13).
@export_enum("none", "missile", "torpedo") var warhead: int = 0
@export var missile_nav_gain: float = 4.0
@export var missile_turn_rad_s: float = 0.6
@export var toughness: int = 1
## A round that speeds up: it leaves its tube at `launch_speed_mps`, turning `launch_turn_rad_s` at most, and reaches
## `muzzle_speed_mps` and its usual turn evenly over `speed_up_s`. 0 s: at its full speed from the start. It comes straight out of its tube for
## a tenth of the way to its target, `launch_straight_m` at the most, and turns then. Only a ship's tubes launch so; a fighter's rack lets go at
## full speed.
@export var speed_up_s: float = 0.0
@export var launch_speed_mps: float = 0.0
@export var launch_turn_rad_s: float = 0.0
@export var launch_straight_m: float = 0.0
## The launchers of this weapon on one ship fire one after the other: a captain's a round every `launch_apart_s` seconds, a pilot's one a
## press, no sooner than `press_apart_s` after the last. 0: each whenever it is ready.
@export var launch_apart_s: float = 0.0
@export var press_apart_s: float = 0.0
## Its rocket's plume (`MissileShape`), looks alone: its color, HDR, a rocket's yellow orange (clear, alpha 0: no plume, a plain bolt), the radius
## of the glow at the nozzle, m, and how long the fading trail behind it is, m.
@export var plume_color: Color = Color(0.0, 0.0, 0.0, 0.0)
@export var plume_m: float = 0.0
@export var trail_m: float = 0.0


## Whether a fighter's cannon fires this weapon as beam pulses (M10-T58, Q122): each shot an instant lance `beam_range_m` long,
## drawn for `beam_on_s`, at the bolt's rate, damage per shot and capacitor cost.
func is_lance() -> bool:
	return beam_kind == BEAM_PULSED and role == &"fighter"


## Whether its hull's emitters feed the muzzle with beams that meet there (`beam_gather_width_m`).
func gathers() -> bool:
	return is_lance() and beam_gather_width_m > 0.0


## s from one shot of a capital's gun to its next: barrels that fire in turn share the cycle.
func shot_spacing_s() -> float:
	return shot_interval_s / float(maxi(barrels, 1)) if barrels_in_turn else shot_interval_s


## Whether a capital's weapon is there for fighters (`role` af), which it takes before capitals.
func is_against_fighters() -> bool:
	return role == &"af"


## Whether its shot leaves its ship without power.
func takes_all_power() -> bool:
	return blackout_s > 0.0


## What a pilot and the HUD lead a target with: a bolt's speed and life, or a lance's, which crosses its whole reach in the
## one tick the hit resolver sweeps it (so the lead is next to nothing and ends at its range).
func aim_speed_mps() -> float:
	return beam_range_m / LANCE_SWEEP_S if is_lance() else muzzle_speed_mps


func aim_lifetime_s() -> float:
	return LANCE_SWEEP_S if is_lance() else lifetime_s


## m, how far its shots fly.
func aim_reach_m() -> float:
	return aim_speed_mps() * aim_lifetime_s()


## m, the farthest a pilot should fire from: a lance's reach, no limit for a bolt (its tactics' range holds).
func fire_reach_m() -> float:
	return beam_range_m if is_lance() else INF


## Whether it is drawn as a round with a rocket burning behind it.
func has_plume() -> bool:
	return plume_color.a > 0.0 and plume_m > 0.0


## Whether bright pulses travel along this beam.
func has_beam_pulses() -> bool:
	return beam_pulse_m > 0.0 and beam_pulse_spacing_m > 0.0 and beam_pulse_mps > 0.0


## A capacitor sized for this weapon, full.
func make_capacitor() -> WeaponCapacitor:
	return WeaponCapacitor.new(capacitor_capacity, capacitor_cost_per_shot, capacitor_recharge_per_s)


const WEAPON_DIR: String = "res://assets/weapons"
const BEAM_NONE: int = 0
const BEAM_PULSED: int = 1
const BEAM_SUSTAINED: int = 2
## s, the physics tick a lance's line is swept over (`Projectile.fire_beam`, the core's lance rows).
const LANCE_SWEEP_S: float = 1.0 / 60.0
const WARHEAD_NONE: int = 0
const WARHEAD_MISSILE: int = 1
const WARHEAD_TORPEDO: int = 2


## The spec of capital weapon `id` (`assets/weapons/<id>.tres`), or null.
static func of_weapon(id: StringName) -> WeaponSpec:
	var path: String = "%s/%s.tres" % [WEAPON_DIR, id]
	return load(path) as WeaponSpec if ResourceLoader.exists(path) else null


## The bolt colour of every bolt weapon's spec under `assets/weapons` and every fighter's lance (not the capitals' beams'),
## each once: what the impact flashes are warmed for at load.
static func known_bolt_colors() -> Array[Color]:
	var out: Array[Color] = []
	for file: String in DirAccess.get_files_at(WEAPON_DIR):
		var path: String = "%s/%s" % [WEAPON_DIR, file.trim_suffix(".remap")]
		if not path.ends_with(".tres"):
			continue
		var spec := load(path) as WeaponSpec
		if spec != null and (spec.beam_kind == BEAM_NONE or spec.is_lance()) and not out.has(spec.bolt_color):
			out.append(spec.bolt_color)
	return out
