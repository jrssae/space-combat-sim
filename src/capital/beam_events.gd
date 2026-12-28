class_name BeamEvents
extends RefCounted
## When a capital's beams come on and go off, told once for a ship's emitters of one weapon together (for their sounds).
## `CapitalBeams` reports each line it draws this tick (`line`) and ends the tick (`finish`). Pure: no scene, no clock but `delta`.
##
## - A **pulse** starts and has no end; pulses closer together than `PULSE_CLUMP_S` are one.
## - A beam that **stays** on, by its own time or on a pilot's trigger, starts as the first emitter lights and ends when all have been off
##   for `LINGER_S`, so one that blinks for a friend in its line is still the same beam. An emitter that joins later than
##   `STAYS_CLUMP_S` after the last start is a new one.

signal started(at: Vector3, weapon: String, ship_id: int, stays: bool)
signal ended(weapon: String, ship_id: int)

const LINGER_S: float = 0.15
const PULSE_CLUMP_S: float = 0.09
const STAYS_CLUMP_S: float = 0.3


class Run:
	extends RefCounted
	var ship_id: int = 0
	var weapon: String = ""
	var since_s: float = INF  # since it last started
	var off_s: float = 0.0  # how long none of its emitters has been lit
	var lit: bool = false  # one is, this tick
	var on: bool = false  # a beam that stays has started and not ended


var _runs: Dictionary[int, Array] = {}  # ship id -> its runs, one a weapon


## Emitter of `weapon` on `ship_id` draws from `at` this tick; `stays`: it is a beam that is on, `fresh`: it was dark a tick ago.
func line(ship_id: int, weapon: String, at: Vector3, stays: bool, fresh: bool) -> void:
	var run: Run = _run(ship_id, weapon)
	if not stays:
		if run.since_s >= PULSE_CLUMP_S:
			run.since_s = 0.0
			started.emit(at, weapon, ship_id, false)
		return
	var starts: bool = not run.on or (fresh and run.off_s == 0.0 and run.since_s >= STAYS_CLUMP_S)
	run.lit = true
	run.on = true
	if starts:
		run.since_s = 0.0
		started.emit(at, weapon, ship_id, true)


## Ends the tick: beams dark for long enough are over.
func finish(delta: float) -> void:
	for ship_id: int in _runs.keys():
		var kept: Array = []
		for run: Run in _runs[ship_id]:
			run.since_s += delta
			run.off_s = 0.0 if run.lit else run.off_s + delta
			run.lit = false
			if run.on and run.off_s >= LINGER_S:
				run.on = false
				ended.emit(run.weapon, ship_id)
			if run.on or run.since_s < STAYS_CLUMP_S:
				kept.append(run)
		if kept.is_empty():
			_runs.erase(ship_id)
		else:
			_runs[ship_id] = kept


## `ship_id` left: its beams are over at once.
func drop(ship_id: int) -> void:
	var gone: Array = _runs.get(ship_id, [])
	_runs.erase(ship_id)
	for run: Run in gone:
		if run.on:
			ended.emit(run.weapon, ship_id)


## The weapons with a beam followed now (tests).
func count() -> int:
	var n: int = 0
	for runs: Array in _runs.values():
		n += runs.size()
	return n


func _run(ship_id: int, weapon: String) -> Run:
	var runs: Array = _runs.get_or_add(ship_id, [])
	for run: Run in runs:
		if run.weapon == weapon:
			return run
	var made := Run.new()
	made.ship_id = ship_id
	made.weapon = weapon
	runs.append(made)
	return made
