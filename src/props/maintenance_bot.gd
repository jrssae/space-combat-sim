class_name MaintenanceBot
extends Node3D
## One maintenance bot (M7-T11, Q11, D78): the generated `maintenance_bot` mesh on a node that follows its `BotMover`. Ambient
## only: no `Targetable`, no `Damageable`, no body and no row in the native core, so nothing targets it, shoots it, rams it or
## sees it as a contact. A hidden bot stays in the tree (the fleet is its pool) and is only not drawn.
##
## A crew bot (M7-T35) is a child of the station's node and a ferry bot of its frame, so it rides the station through rebases with
## no work of its own; its motion places it on the turning drum itself. `BotFleet` drives it each physics tick.

const ASSET_ID: String = "maintenance_bot"
## How quickly the nose follows the heading, 1/s: a bot swings round a hatch's corner over a second or so, never snaps.
const TURN_RATE: float = 2.0
## Past this a 4.6 m bot is far under a pixel; it is not drawn (the crew hangs from the station's node, which is never shrunk for
## the far field, M7-T35).
const DRAW_RANGE_M: float = 20000.0

var motion: BotMover = null
## The body whose frame its motion is in: `StationHardpoints.FRAME` (the drum's turn is in the motion).
var home_body: String = ""
var loop_name: String = ""

var _mesh_node: MeshInstance3D = null
# The light in its nozzles; null for a model that paints none.
var _drive: MotionDriveLight = null
var _was_visible: bool = true


func setup(p_name: String, p_loop_name: String, p_body: String, p_motion: BotMover, mesh: Mesh) -> void:
	name = p_name
	loop_name = p_loop_name
	home_body = p_body
	motion = p_motion
	# Interpolated on its own even under the drum's pivot, which is turned each frame and so is not: the bot's own steps are
	# physics ticks.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	_mesh_node = MeshInstance3D.new()
	_mesh_node.name = "Body"
	_mesh_node.mesh = mesh
	_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_node.visibility_range_end = DRAW_RANGE_M
	add_child(_mesh_node)
	_drive = MotionDriveLight.on([_mesh_node], JsonFile.object_if_any(ShipSpec.ASSET_ROOT.path_join(ASSET_ID).path_join("hardpoints.json")), self)
	transform = Transform3D(motion.target_basis(), motion.position)
	visible = motion.is_visible()
	_was_visible = visible


## Moves the bot `delta` seconds on and puts its node where it now is.
func advance(delta: float, alarm: bool) -> void:
	motion.step(delta, alarm)
	if _drive != null:
		_drive.follow(motion.nose_speed_mps(), delta)
	var shown: bool = motion.is_visible()
	var target: Basis = motion.target_basis()
	var came_out: bool = shown and not _was_visible
	if came_out:
		basis = target
	else:
		basis = Basis(basis.get_rotation_quaternion().slerp(target.get_rotation_quaternion(), 1.0 - exp(-TURN_RATE * delta)))
	position = motion.position
	if shown != _was_visible:
		visible = shown
		if came_out:
			reset_physics_interpolation()
			if _drive != null:
				_drive.reset(motion.nose_speed_mps())
	_was_visible = shown

