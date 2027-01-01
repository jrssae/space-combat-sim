class_name CapitalOverheat
extends Node
## A hull whose reactor is cooled by heat exchangers (its loadout's `heat_exchangers`): with all of them shot off the reactor overheats, and
## after `explodes_after_s` it blows and takes the ship with it. Nothing stops it but a repair. Meanwhile the hull glows hotter from the
## reactor outward, hot gas leaves the stumps, and the target display counts the seconds.
##
## `heat_exchangers`: `sections` (the damage sections that are the exchangers), `explodes_after_s`, and `from_m`, how far off the ship's axis they
## begin. A lost one is charred. A hull that has become a hulk no longer overheats, but one that was overheating already still blows, dark.
##
## Console: `platform overheat [name]`; `state platform` tells the seconds left.

signal started(seconds: float)

const NODE_NAME: String = "Overheat"
## Damage that takes any reactor.
const REACTOR_GONE: float = 1.0e9
const SHADER: Shader = preload("res://assets/shaders/hull_heat.gdshader")

var ship: CapitalShip = null
var sections := PackedStringArray()
var after_s: float = 60.0
var from_m: float = 0.0
## When it blows, sim time; INF while it does not overheat.
var ends_at: float = INF

var _heat: ShaderMaterial = null
var _vents: HeatVents = null


## Gives `p_ship` its heat exchangers when its loadout names any; null for every other hull.
static func add_to(p_ship: CapitalShip) -> CapitalOverheat:
	var entry: Variant = CapitalData.hull_entry(String(p_ship.type_id)).get("heat_exchangers")
	if not entry is Dictionary:
		return null
	var made := CapitalOverheat.new()
	made.name = NODE_NAME
	made.ship = p_ship
	made.sections = PackedStringArray((entry as Dictionary).get("sections", []))
	made.after_s = float((entry as Dictionary).get("explodes_after_s", made.after_s))
	made.from_m = float((entry as Dictionary).get("from_m", made.from_m))
	made.process_mode = Node.PROCESS_MODE_ALWAYS  # it counts on while its ship is parked far off; the clock is the game's
	p_ship.add_child(made)
	return made


## The node of `p_ship`, or null.
static func of(p_ship: Node) -> CapitalOverheat:
	return p_ship.get_node_or_null(NodePath(NODE_NAME)) as CapitalOverheat if p_ship is CapitalShip else null


## What the target display says of `p_ship`; "" while it does not overheat.
static func warning_of(p_ship: Node) -> String:
	var heat: CapitalOverheat = of(p_ship)
	return "OVERHEATING %d S" % ceili(heat.left_s()) if heat != null and heat.is_running() else ""


func _ready() -> void:
	ship.section_changed.connect(_on_section_changed)
	ship.damageable.restored.connect(reset)
	ship.damageable.destroyed.connect(reset.unbind(1))
	set_physics_process(is_running())


func is_running() -> bool:
	return ends_at < INF


## Seconds until it blows; INF while it does not overheat.
func left_s() -> float:
	return maxf(ends_at - SimClock.now(), 0.0)


## How far the heat has come, 0 to 1.
func heat() -> float:
	return clampf(1.0 - left_s() / after_s, 0.0, 1.0) if is_running() else 0.0


## How many exchangers still work.
func working() -> int:
	return Array(sections).filter(func(name: String) -> bool: return not ship.damage.sections[name].lost()).size()


## The reactor overheats from now on, whatever its exchangers do. False when it does already, or the ship is a wreck.
func start() -> bool:
	if is_running() or ship.damage.is_destroyed or ship.is_hulk():
		return false
	ends_at = SimClock.now() + after_s
	set_physics_process(true)
	_show()
	started.emit(after_s)
	return true


## Cool again: repaired, or gone.
func reset() -> void:
	ends_at = INF
	set_physics_process(false)
	_show()


func _physics_process(_delta: float) -> void:
	if ends_at > SimClock.now():
		_show()
		return
	ends_at = INF
	set_physics_process(false)
	_blow()


func _on_section_changed(section: String, _state: int) -> void:
	if not sections.has(section):
		return
	_show()
	if working() == 0:
		start()
	elif is_running():
		reset()  # an exchanger stands again


# The reactor goes, as if shot; a hull whose reactor is gone already is taken apart all the same.
func _blow() -> void:
	for section: CapitalSection in ship.damage.sections.values():
		if section.kind == CapitalSection.REACTOR:
			ship.damage.hit_part(section.name, REACTOR_GONE)
	if not ship.damageable.hull.destroyed:
		ship.damageable.kill(HitInfo.CAUSE_OVERHEAT)


# --- what is seen of it ---


# The charred exchangers, the hull's glow and the gas, as they are now. Nothing is made before the first exchanger is lost.
func _show() -> void:
	var lost: Array[bool] = []
	for name: String in sections:
		lost.append(ship.damage.sections[name].lost())
	var hot: float = heat() if not ship.is_hulk() else 0.0  # a wreck is dark
	if _heat == null:
		if not lost.has(true) and hot <= 0.0:
			return
		_dress()
	var ways := PackedVector4Array()
	for k: int in sections.size():
		var out: Vector3 = way_of(ship.damage.sections[sections[k]].box)
		ways.append(Vector4(out.x, out.y, out.z, 1.0 if lost[k] else 0.0))
	_heat.set_shader_parameter(&"ways", ways)
	_heat.set_shader_parameter(&"heat", hot)
	_vents.blow(lost, (0.35 + 0.65 * hot) if hot > 0.0 else 0.0)


func _dress() -> void:
	var middle := Vector3.ZERO
	for section: CapitalSection in ship.damage.sections.values():
		if section.kind == CapitalSection.REACTOR:
			middle = section.box.get_center()
	_heat = ShaderMaterial.new()
	_heat.shader = SHADER
	_heat.set_shader_parameter(&"from_m", from_m)
	_heat.set_shader_parameter(&"count", sections.size())
	_heat.set_shader_parameter(&"reactor_z", middle.z)
	_heat.set_shader_parameter(&"reach_m", 0.5 * ship.half_extents().length())
	for node: MeshInstance3D in ship.hull_piece.outside_nodes():
		node.material_overlay = _heat
	var stumps: Array[Transform3D] = []
	for name: String in sections:
		var box: AABB = ship.damage.sections[name].box
		var out: Vector3 = way_of(box)
		stumps.append(Transform3D(Basis(Quaternion(Vector3.UP, out)), out * from_m + Vector3(0.0, 0.0, box.get_center().z)))
	_vents = HeatVents.make(stumps, 1.6 * from_m)
	ship.add_child(_vents)


## The way out from the ship's axis to the middle of `box`.
static func way_of(box: AABB) -> Vector3:
	var at: Vector3 = box.get_center()
	return Vector3(at.x, at.y, 0.0).normalized()
