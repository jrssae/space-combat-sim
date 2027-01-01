class_name CapitalRepair
extends RefCounted
## The repair of a whole capital ship from outside, a bit at a time: each damaged section is a job (`work`), and with the work done the
## ship also gets its rounds and its lost fighters back (`supply`). Unlike a welder's (`EngineMending`) it brings back what was lost: the
## section stands again when the work on it begins, its guns, bays, and engines one after the other. What is done stays when the work
## stops; `finish` makes the rest whole as a docking does.

## Below this much missing there is nothing to do.
const WHOLE: float = 0.9995
## What a job takes at least, and what each lost part in it adds, next to 1 for a section built anew.
const LEAST_WEIGHT: float = 0.08
const PART_WEIGHT: float = 0.06
## The share of its sections' points a ship has lost when it counts as badly damaged.
const BADLY: float = 0.5
## How badly off a ship counts that lacks only rounds or fighters.
const SUPPLY_ONLY: float = 0.15


## One damaged section.
class Job extends RefCounted:
	var section: String = ""
	var weight: float = 0.0
	## The share of its points it missed as the work began, and how much of the job is done, 0 to 1.
	var missing: float = 0.0
	var done: float = 0.0
	var begun: bool = false
	var lost_parts: Array[Object] = []
	var given_back: int = 0


var ship: CapitalShip = null
var jobs: Array[Job] = []
## How badly off the ship was, 0 to 1.
var severity: float = 0.0
var finished: bool = false

var _rounds_full := PackedInt32Array()
var _rounds_missing := PackedInt32Array()
var _rounds_given := PackedInt32Array()
var _fighters_missing: int = 0
var _fighters_given: int = 0


## What there is to do on `p_ship`.
static func make(p_ship: CapitalShip) -> CapitalRepair:
	var out := CapitalRepair.new()
	out.ship = p_ship
	out._find_jobs()
	out._find_supplies()
	return out


func is_needed() -> bool:
	return severity > 0.0


## The share of all the work that is done, 0 to 1.
func progress() -> float:
	if finished:
		return 1.0
	var all: float = 0.0
	var done: float = 0.0
	for job: Job in jobs:
		all += job.weight
		done += job.weight * job.done
	return done / all if all > 0.0 else 0.0


func work_all() -> float:
	var all: float = 0.0
	for job: Job in jobs:
		all += job.weight
	return all


func work_left() -> float:
	var left: float = 0.0
	for job: Job in jobs:
		left += job.weight * (1.0 - job.done)
	return left


## `amount` of work (in jobs' weights) on `job`.
func work(job: Job, amount: float) -> void:
	if job.done >= 1.0 or amount <= 0.0 or not is_instance_valid(ship) or ship.is_hulk():
		return
	var share: float = minf(amount / job.weight, 1.0 - job.done)
	if not job.begun:
		_begin(job)
	job.done += share
	if job.done > 1.0 - 1e-6:
		job.done = 1.0
	_give_back(job)
	var hull: HullHealth = ship.damageable.hull
	if not job.section.is_empty():
		ship.damage.mend(job.section, job.missing * share, hull)
		if job.done >= 1.0:
			ship.damage.mend(job.section, 1.0, hull)  # what its parts and the hull still miss of it
	supply(progress())
	_note_hull()


## Rounds and fighters up to the share `share` of what was missing.
func supply(share: float) -> void:
	var guns: CapitalGuns = _guns()
	if guns != null and not _rounds_missing.is_empty():
		var now: PackedInt32Array = guns.tubes.rounds(ship)
		var more: bool = false
		for slot: int in mini(now.size(), _rounds_missing.size()):
			var due: int = floori(share * _rounds_missing[slot] + 1e-6) - _rounds_given[slot]
			if due > 0:
				now[slot] = mini(now[slot] + due, _rounds_full[slot])
				_rounds_given[slot] += due
				more = true
		if more:
			guns.tubes.put(ship, now)
	while _fighters_given < floori(share * _fighters_missing + 1e-6):
		_fighters_given += 1
		if not ship.hangar.growth.replace_one():
			break


## The work is done: everything as new, the small things no section holds too.
func finish() -> void:
	supply(1.0)
	ship.damageable.restore()
	var guns: CapitalGuns = _guns()
	if guns != null:
		guns.tubes.refill(ship)
		guns.racks.refill(ship.get_instance_id())
	if ship.pilot != null:
		MissileRack.docked(ship.pilot)
	while ship.hangar != null and ship.hangar.growth.replace_one():
		pass
	var racks: WarshipRacks = WarshipRacks.of(ship)
	if racks != null and racks is not JoinedPieces:
		racks.restock()
	for job: Job in jobs:
		job.done = 1.0
	finished = true
	_note_hull()


func _find_jobs() -> void:
	var points: float = 0.0
	var gone: float = 0.0
	for s: CapitalSection in ship.damage.sections.values():
		var job := Job.new()
		job.section = s.name
		job.missing = 1.0 if s.lost() else 1.0 - s.fraction()
		var worn: float = 0.0
		for part: Object in _parts_of(s):
			if not bool(part.get(&"alive")):
				job.lost_parts.append(part)
			worn = maxf(worn, 1.0 - float(part.get(&"hp")) / float(part.get(&"max_hp")))
		points += s.max_hp
		gone += job.missing * s.max_hp
		if job.missing > 1.0 - WHOLE or worn > 1.0 - WHOLE:
			job.weight = LEAST_WEIGHT + job.missing + PART_WEIGHT * job.lost_parts.size()
			jobs.append(job)
	var hull_gone: float = 1.0 - ship.damage.hull_fraction()
	if jobs.is_empty() and hull_gone > 1.0 - WHOLE:
		_add_plain_job()
	if not jobs.is_empty():
		severity = clampf(maxf(gone / maxf(points, 1.0), hull_gone) / BADLY, 0.05, 1.0)


func _find_supplies() -> void:
	var guns: CapitalGuns = _guns()
	if guns != null and guns.tubes.has(ship):
		# The rows give the full number only by filling them.
		var now: PackedInt32Array = guns.tubes.rounds(ship)
		guns.tubes.refill(ship)
		_rounds_full = guns.tubes.rounds(ship)
		guns.tubes.put(ship, now)
		for slot: int in now.size():
			_rounds_missing.append(_rounds_full[slot] - now[slot])
		_rounds_given.resize(now.size())
	_fighters_missing = ship.hangar.growth.lost_count() if ship.hangar != null else 0
	var racks: WarshipRacks = WarshipRacks.of(ship)
	var short: bool = _fighters_missing > 0 or racks != null and racks.lost > 0
	for missing: int in _rounds_missing:
		short = short or missing > 0
	if short and jobs.is_empty():
		_add_plain_job()
	if short:
		severity = maxf(severity, SUPPLY_ONLY)


# Work with no damaged section to do it at: somewhere on the biggest.
func _add_plain_job() -> void:
	var job := Job.new()
	var most: float = 0.0
	for s: CapitalSection in ship.damage.sections.values():
		if s.max_hp > most:
			most = s.max_hp
			job.section = s.name
	job.weight = LEAST_WEIGHT
	job.begun = true
	jobs.append(job)


# A lost section stands again, with nothing in it yet.
func _begin(job: Job) -> void:
	job.begun = true
	var s: CapitalSection = ship.damage.sections.get(job.section)
	if s == null or not s.lost():
		return
	s.hp = 0.0
	s.state = CapitalSection.State.DAMAGED
	job.lost_parts.clear()
	for part: Object in _parts_of(s):
		part.set(&"alive", false)
		job.lost_parts.append(part)
	_tell(s)


# The lost parts of the section, one after the other as the job goes on.
func _give_back(job: Job) -> void:
	var due: int = floori(job.done * job.lost_parts.size() + 1e-6)
	if due <= job.given_back:
		return
	while job.given_back < due:
		var part: Object = job.lost_parts[job.given_back]
		part.set(&"hp", part.get(&"max_hp"))
		part.set(&"alive", true)
		job.given_back += 1
	_tell(ship.damage.sections[job.section])


# Whoever keeps count of what works looks again: the guns, the drive, the bays.
func _tell(s: CapitalSection) -> void:
	if ship.hangar != null and not s.bays.is_empty():
		ship.hangar.cradles.mend()
		for other: CapitalSection in ship.damage.sections.values():
			if other.lost():
				for index: int in ship.hangar.cradles.on_section(other.name):
					ship.hangar.cradles.lose(index)
	ship.damage.section_changed.emit(s.name, s.state)
	ship.damage.drive_changed.emit()


func _parts_of(s: CapitalSection) -> Array[Object]:
	var out: Array[Object] = []
	for pair: Array in [[s.mounts, ship.damage.mounts], [s.engines, ship.damage.engines], [s.bays, ship.damage.bays]]:
		for part_name: String in pair[0]:
			if (pair[1] as Dictionary).has(part_name):
				out.append(pair[1][part_name])
	return out


func _guns() -> CapitalGuns:
	return CapitalGuns.of(ship.get_parent()) if ship.get_parent() != null else null


func _note_hull() -> void:
	var sim: SimCore = SimCore.for_tree(ship.get_tree()) if ship.is_inside_tree() else null
	if sim != null and sim.core != null:
		sim.core.note_hull(ship.get_instance_id(), ship.damageable.hull.hp, ship.damageable.hull.max_hp)
