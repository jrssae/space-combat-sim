class_name BoxCapital
extends CapitalBody
## A capital with a plain box for a hull and no weapons, engines or brain, for tests that need a big body of exact size: what
## every capital shares (`CapitalBody`), and nothing of a real ship's.

## Per class: the hull box (m), its mass (kg) and hull points.
const CLASSES: Dictionary = {
	&"cruiser": {"size": Vector3(60.0, 40.0, 300.0), "mass": 5.0e6, "hull": 2.0e4},
	&"destroyer": {"size": Vector3(110.0, 70.0, 600.0), "mass": 2.0e7, "hull": 5.0e4},
	&"carrier": {"size": Vector3(220.0, 140.0, 1200.0), "mass": 8.0e7, "hull": 1.2e5},
}

var ship_class: StringName = &"cruiser"


## A box of class `cls` for `p_faction`, called `display_name`, moving at `velocity`. Add it to the tree (`WorldFrame.spawn`).
static func create(cls: StringName, p_faction: StringName, display_name: String, velocity: Vector3) -> BoxCapital:
	var cap := BoxCapital.new()
	cap.ship_class = cls
	cap.jump_drive.recharge_s = CapitalData.jump_recharge_s(cls)
	cap.faction = p_faction
	cap.cruise_velocity = velocity
	cap.linear_velocity = velocity
	cap.name = display_name.replace(" ", "_")
	cap._build(display_name)
	return cap


## The radius of the sphere that holds a `cls` box, m.
static func hull_radius(cls: StringName) -> float:
	return 0.5 * (CLASSES[cls]["size"] as Vector3).length()


func half_extents() -> Vector3:
	return 0.5 * (CLASSES[ship_class]["size"] as Vector3)


func can_open_jump_point() -> bool:
	return true


## With no engines to push it, it takes the velocity of its new course at once.
func set_course(heading: Vector3, velocity: Vector3, close_in: bool = false) -> void:
	super(heading, velocity, close_in)
	linear_velocity = velocity


func carrier_class() -> StringName:
	return ship_class


func _build(display_name: String) -> void:
	mass = float(CLASSES[ship_class]["mass"])
	var box := BoxShape3D.new()
	box.size = CLASSES[ship_class]["size"]
	var shape := CollisionShape3D.new()
	shape.name = "Hull"
	shape.shape = box
	add_child(shape)
	targetable = Targetable.new()
	targetable.name = "Targetable"
	targetable.display_name = display_name
	targetable.faction = faction
	targetable.kind = Targetable.Kind.CAPITAL
	targetable.class_label = String(ship_class).to_upper()
	add_child(targetable)
	damageable = Damageable.new()
	damageable.name = "Damageable"
	add_child(damageable)
	var hull: Array[Dictionary] = [{"name": "hull", "shape": box, "transform": Transform3D.IDENTITY}]
	damageable.setup(hull, float(CLASSES[ship_class]["hull"]), faction)
