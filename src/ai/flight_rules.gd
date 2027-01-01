class_name FlightRules
extends RefCounted
## How fighters fly in flights (M8-T19, D85), from `data/wings/flights.json`: a flight's size, how far a wingman may stray from
## its lead before it rejoins, and how far apart a squadron's flights form up. Pure; `split` says which flight and place a
## squadron's nth fighter takes.

const PATH: String = "res://data/wings/flights.json"

## Ships in a flight, the lead included.
var size: int = 3
## A wingman farther than this from its lead breaks off and rejoins, m; it fights again within `rejoined_m`.
var cohesion_m: float = 2500.0
var rejoined_m: float = 1000.0
## The slots of a squadron's flight leads, in formation spacings.
var lead_spacing: float = 4.0
## A long rejoin (M8-T17): a ship in formation farther than this from its slot closes at up to `catch_up_mps`, braking back to
## formation's own closing in time.
var catch_up_beyond_m: float = 5000.0
var catch_up_mps: float = 1000.0
## Weapons free in formation (M8-T13): under FORM ON ME a wingman shoots at hostiles in its guns' range, those within `form_engage_m` of
## the player first; off its slot by more than `form_leash_m`, or for longer than `form_off_slot_s`, a burn back goes before a shot.
var form_engage_m: float = 1500.0
var form_leash_m: float = 400.0
var form_off_slot_s: float = 6.0

static var _shared: FlightRules = null


## The game's rules, read once.
static func shared() -> FlightRules:
	if _shared == null:
		_shared = from_file()
	return _shared


## The rules in `path`; a missing or broken file, or a bad number, warns and keeps the default.
static func from_file(path: String = PATH) -> FlightRules:
	var parsed: Variant = JsonFile.read_if_any(path)
	if not (parsed is Dictionary):
		push_warning("FlightRules: %s is missing or not a JSON object; defaults" % path)
		return FlightRules.new()
	return from_dict(parsed as Dictionary, path)


static func from_dict(d: Dictionary, source: String = "flights") -> FlightRules:
	var rules := FlightRules.new()
	var flight_size: Variant = d.get("size", rules.size)
	if (flight_size is float or flight_size is int) and int(flight_size) >= 2 and float(flight_size) == float(int(flight_size)):
		rules.size = int(flight_size)
	else:
		push_warning("FlightRules: %s: size must be a whole number of 2 or more; %d kept" % [source, rules.size])
	rules.cohesion_m = _positive(d, "cohesion_m", rules.cohesion_m, source)
	rules.rejoined_m = _positive(d, "rejoined_m", rules.rejoined_m, source)
	rules.lead_spacing = _positive(d, "lead_spacing", rules.lead_spacing, source)
	rules.catch_up_beyond_m = _positive(d, "catch_up_beyond_m", rules.catch_up_beyond_m, source)
	rules.catch_up_mps = _positive(d, "catch_up_mps", rules.catch_up_mps, source)
	rules.form_engage_m = _positive(d, "form_engage_m", rules.form_engage_m, source)
	rules.form_leash_m = _positive(d, "form_leash_m", rules.form_leash_m, source)
	rules.form_off_slot_s = _positive(d, "form_off_slot_s", rules.form_off_slot_s, source)
	if rules.rejoined_m >= rules.cohesion_m:
		push_warning("FlightRules: %s: rejoined_m must be less than cohesion_m; half of it used" % source)
		rules.rejoined_m = 0.5 * rules.cohesion_m
	return rules


static func _positive(d: Dictionary, key: String, fallback: float, source: String) -> float:
	var value: Variant = d.get(key, fallback)
	if (value is float or value is int) and float(value) > 0.0:
		return float(value)
	push_warning("FlightRules: %s: %s must be a number above 0; %s kept" % [source, key, fallback])
	return fallback


## Wingmen in a flight: its size less the lead.
func wingmen() -> int:
	return size - 1


## Where a squadron's fighter number `index` (0 first) flies when the squadron is split into flights from `first_flight` on:
## `Vector2i(flight, place)`, flights counted from 1 and place 0 the lead. Flights fill in order, so a count that does not
## divide leaves the last flight short.
func split(index: int, first_flight: int = 1) -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(first_flight + index / size, index % size)


## The number the lead of flight `flight` (1 first) carries in its squadron's callsigns: 1, 4, 7, ... for flights of three.
func first_number(flight: int) -> int:
	return 1 + (maxi(flight, 1) - 1) * size
