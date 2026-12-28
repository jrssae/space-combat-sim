class_name CarrierPads
extends RefCounted
## The pads of a carrier's dock: which fighter sits on which cradle, and the one multimesh that draws them. The dock decides
## when a ship docks or launches and writes `on_cradle` itself; this holds the state and the pad-side clean-up, and calls
## nothing up. It reads the cradle table (a shared data object), never the dock.
##
## Its statics steer a craft flying home to its pad: the carrier's turning frame, the keep-out shell and the command that brings
## the craft's velocity to the one the native rows ask for; everything arrives per call.

## A returning fighter keeps this far outside the carrier's hull while it flies round to its cradle's side, m.
const SHELL_MARGIN_M: float = 40.0
## Retros weaker than this are none (`ShipCapability` floors a hull without retro nozzles just above 0), m/s2.
const NO_RETRO_MPS2: float = 0.5
## A returning fighter turns its nose onto its velocity error while that is larger than this, else onto its docked heading.
const FACE_DV_MPS: float = 30.0
## It keeps up with a carrier that gains more than this share of its side thrust on its mains, its nose along the way.
const LEAD_SHARE: float = 0.5
## A returning fighter follows the carrier's turning only within this of it, m; by twice this it flies the straight way.
const TURN_FRAME_M: float = 400.0

## Per cradle, the ship docked on it (null: none).
var on_cradle: Array[Ship] = []
## The point of a fighter that meets the pad.
var rest: Vector3 = Vector3.ZERO
var cradles: CarrierCradles = CarrierCradles.new()
var _multimesh: MultiMesh = null


## Takes the hull's cradles and clears every pad.
func setup(p_cradles: CarrierCradles) -> void:
	cradles = p_cradles
	on_cradle.resize(cradles.count())
	on_cradle.fill(null)


## Makes the multimesh that draws the docked fighters and returns the node that shows it (null when the fighter's mesh is
## missing). Every instance starts hidden.
func build() -> MultiMeshInstance3D:
	var mesh: Mesh = MeshAssets.for_asset(CarrierDock.FIGHTER_ASSET)
	var bounds: AABB = mesh.get_aabb() if mesh != null else AABB(Vector3(-8.5, -0.8, -4.3), Vector3(17.0, 2.0, 7.2))
	rest = CarrierCradles.rest_point(bounds, CarrierDock.DOCK_GAP_M)
	if mesh == null:
		return null
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.mesh = mesh
	_multimesh.instance_count = cradles.count()
	var shown := MultiMeshInstance3D.new()
	shown.name = "Docked"
	shown.multimesh = _multimesh
	for i: int in cradles.count():
		show_pad(i, false)
	return shown


func is_docked(ship: Ship) -> bool:
	return ship != null and on_cradle.has(ship)


## The cradle `ship` sits on, -1 when none.
func index_of(ship: Ship) -> int:
	return on_cradle.find(ship)


## Draws or hides the docked fighter on cradle `index`.
func show_pad(index: int, shown: bool) -> void:
	if _multimesh == null:
		return
	var xform: Transform3D = cradles.docked_transform(index, rest)
	MultiMeshUpload.set_instance_transform(_multimesh, index,
			xform if shown else Transform3D(Basis.from_scale(Vector3.ZERO), xform.origin))


## Takes the craft docked on cradle `index` off it, still out of play, and frees the cradle. Null when none sits there.
func take_from(index: int) -> Ship:
	var ship: Ship = on_cradle[index] if index >= 0 and index < on_cradle.size() else null
	if ship == null:
		return null
	on_cradle[index] = null
	cradles.set_state(index, CarrierCradles.State.FREE)
	show_pad(index, false)
	if is_instance_valid(ship) and ship.has_meta(CarrierDock.DOCKED_META):
		ship.remove_meta(CarrierDock.DOCKED_META)
		release_pilot(ship)
	return ship if is_instance_valid(ship) else null


## Takes every docked fighter off its cradle and returns them, still out of play.
func take_docked() -> Array[Ship]:
	var out: Array[Ship] = []
	for i: int in cradles.count():
		var ship: Ship = on_cradle[i]
		if ship != null:
			if is_instance_valid(ship) and ship.has_meta(CarrierDock.DOCKED_META):
				ship.remove_meta(CarrierDock.DOCKED_META)
				release_pilot(ship)
				out.append(ship)
			on_cradle[i] = null
			cradles.set_state(i, CarrierCradles.State.FREE)
			show_pad(i, false)
	return out


## The carrier died: every docked fighter comes back into play where it sat, and `on_lost` is called for each one.
func lose_all(body: RigidBody3D, on_lost: Callable) -> void:
	for i: int in cradles.count():
		lose(i, body, on_lost)


## Cradle `index` is lost (the carrier died, or the section it stands on): a fighter docked there comes back into play where
## it sat and `on_lost` is called for it.
func lose(index: int, body: RigidBody3D, on_lost: Callable) -> void:
	var ship: Ship = on_cradle[index]
	on_cradle[index] = null
	cradles.set_state(index, CarrierCradles.State.FREE)
	show_pad(index, false)
	if ship == null or not is_instance_valid(ship) or not ship.has_meta(CarrierDock.DOCKED_META):
		return
	bring_out(ship, index, body)
	release_pilot(ship)
	on_lost.call(ship)


## `ship`, docked on cradle `index` of the carrier `body`, is back in play where it sat.
func bring_out(ship: Ship, index: int, body: RigidBody3D) -> void:
	ship.remove_meta(CarrierDock.DOCKED_META)
	ShiftableRegistry.set_out(ship, WorldFrame.PARKED_META, false)
	ship.process_mode = Node.PROCESS_MODE_INHERIT
	ship.visible = true
	ship.reset_to(body.global_transform * cradles.docked_transform(index, rest))
	ship.linear_velocity = body.linear_velocity


## `ship` has docked: its missiles are hung again, and it is out of play, `at` its carrier for whoever asks how far away it is, its tier exemption kept for its next launch.
static func put_away(ship: Ship, tier_exempt: bool, at: Vector3) -> void:
	MissileRack.docked(ship)
	ship.set_meta(CarrierDock.DOCKED_META, tier_exempt)
	ship.visible = false
	ship.process_mode = Node.PROCESS_MODE_DISABLED
	ShiftableRegistry.set_out(ship, WorldFrame.PARKED_META, true)
	ship.global_position = at
	ship.linear_velocity = Vector3.ZERO
	ship.angular_velocity = Vector3.ZERO


## The radius a craft flying home keeps from `body`, m.
static func shell_m(body: RigidBody3D) -> float:
	var hull: Damageable = Damageable.of(body)
	return (hull.bounding_radius if hull != null else 0.0) + SHELL_MARGIN_M


## What a craft coming home plans to shed its speed with, m/s2: its retros, since it flies its last leg nose first and has no
## room there to turn its mains against its way (a raider's retros are a third of its mains; a Starfury's pods push the same
## both ways). One with no retros turns and brakes on its mains.
static func brake_mps2(capability: ShipCapability) -> float:
	return minf(capability.a_main, capability.a_retro) if capability.a_retro > NO_RETRO_MPS2 else capability.a_main


## The velocity the kernel asks for (`wanted`), corrected for the carrier's turning: the kernel flies in the carrier's turning
## frame, which is right beside the hull only. Kilometres out a slow turn asked for hundreds of m/s sideways.
static func frame_velocity(ship: Ship, body: RigidBody3D, wanted: Vector3, motion: HangarMotion) -> Vector3:
	if motion.swinging:
		return wanted  # asked for without the turning
	var offset: Vector3 = ship.global_position - body.global_position
	var far: float = clampf((offset.length() - TURN_FRAME_M) / TURN_FRAME_M, 0.0, 1.0)
	return wanted - body.angular_velocity.cross(offset) * far


## The command that brings a returning ship's velocity to `wanted` (World), its nose on the change or, near it, on `course`. `lead`
## goes on top: what the carrier's own thrust adds to that velocity meanwhile. More than its side thrust gives it flies nose first.
## One `lined` up on a bay's lane with its nose held on `course` pushes on every axis (backing into a bay it brakes on its mains), and so does
## one that `dodges`.
static func steer(ship: Ship, capability: ShipCapability, wanted: Vector3, course: Vector3, lead: Vector3 = Vector3.ZERO, dodges: bool = false,
		lined: bool = false) -> void:
	var cmd := FlightCommand.new()
	var change: Vector3 = wanted - ship.linear_velocity
	var nose: Vector3 = lead if lead.length() > LEAD_SHARE * capability.a_rcs.x * PilotSteering.HORIZON_S else course
	var turns: bool = change.length() > FACE_DV_MPS
	if turns:
		nose = change + lead
	if nose.length() > 1e-6:
		cmd.rot = PilotSteering.face(ship.global_basis, nose, capability.rate_max_rad)
	PilotSteering.apply_seek(cmd, PilotSteering.seek(ship.linear_velocity, wanted + lead, ship.global_basis, capability, PilotSteering.HORIZON_S,
			dodges or (lined and not turns)))
	ship.set_flight_command(cmd)


## Puts craft `key` on `rows` in `phase` for cradle `index`, its point `rest` on the cradle's place: a pad's row, or a bay's with its way
## out, run and lift.
static func put_row(rows: ScsDockRows, cradles: CarrierCradles, key: int, phase: int, index: int, rest_at: Vector3) -> void:
	if not cradles.is_bays():
		rows.add(key, phase, cradles.positions[index], cradles.bases[index], cradles.approach_m[index], rest_at)
		return
	rows.add_bay(key, phase, cradles.positions[index], cradles.bases[index], cradles.out_axes[index], cradles.approach_m[index],
			cradles.launch_m[index], cradles.lift_m[index], rest_at)
	rows.set_prow(key, cradles.prow_m)
	LaneBend.give(rows, key, cradles.bend_of(index))


static func radius_of(ship: Ship) -> float:
	var hull: Damageable = Damageable.of(ship)
	return hull.bounding_radius if hull != null else DockLookout.CRAFT_RADIUS_M


static func release_pilot(ship: Ship) -> void:
	var driver: AiPilotDriver = driver_of(ship)
	if driver != null:
		driver.in_passage = false


static func driver_of(ship: Node) -> AiPilotDriver:
	for child: Node in ship.get_children():
		if child is AiPilotDriver:
			return child as AiPilotDriver
	return null


## Whether the craft of a dock's hold `entry` is being drawn into a bay of `cradles` and has its nose past the mouth.
static func is_in_hall(entry: Dictionary, cradles: CarrierCradles, body: RigidBody3D) -> bool:
	var ship: Ship = entry["ship"] as Ship if is_instance_valid(entry["ship"]) else null
	if bool(entry["flying"]) or not cradles.is_bays() or not is_instance_valid(ship):
		return false
	var index: int = entry["cradle"]
	var off: Vector3 = body.global_transform.affine_inverse() * ship.global_position - cradles.positions[index]
	var mesh: Mesh = ship.hull_mesh()
	var nose_m: float = 0.5 * mesh.get_aabb().size.z if mesh != null else 0.0
	return off.dot(cradles.out_axes[index]) - nose_m < cradles.run_in_m[index]
