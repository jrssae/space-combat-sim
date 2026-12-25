class_name BeamPulses
extends RefCounted
## The bright pulses that travel along a beam from the lens to what it strikes, for a weapon with a `beam_pulse_m`: looks alone, the beam
## does its damage steadily. Where they are comes from how long the beam has been on, so nothing is kept per pulse and nothing is random.
## `beam_pulses.gdshader` draws the same.

## At least this many are under way at once: on a line too short for that they keep closer together, and travel slower.
const LEAST_UNDER_WAY: float = 2.0


## m from one pulse to the next on a line `length_m` long whose weapon spaces them `spacing_m` apart.
static func spacing(length_m: float, spacing_m: float) -> float:
	return minf(spacing_m, maxf(length_m, 1.0) / LEAST_UNDER_WAY)


## How many pulses have set out after `on_s`, with the share of the wait for the next: the first leaves as the beam goes on.
static func sent(on_s: float, spacing_m: float, speed_mps: float) -> float:
	return on_s * speed_mps / maxf(spacing_m, 1.0)


## How many pulses have reached the end of a line `length_m` long, with the share of the wait for the next; below 0 none has yet.
static func arrived(length_m: float, on_s: float, spacing_m: float, speed_mps: float) -> float:
	return sent(on_s, spacing_m, speed_mps) - length_m / spacing(length_m, spacing_m)
