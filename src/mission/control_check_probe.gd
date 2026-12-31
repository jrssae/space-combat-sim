class_name ControlCheckProbe
extends RefCounted
## Reads what the control checks measure from the game (M8 D80): the player's ship, its camera, weapon, wing and menus, and the
## command `Main` sampled this tick. A thin adapter: `MissionRunner` calls it once per physics tick while a check is open or watched.


## This tick's sample. With the player down only the command's events are filled, so nothing passes on a wreck.
static func sample(services: GameServices) -> ControlCheckSample:
	var out := ControlCheckSample.new()
	out.events = ControlCheckSample.events_of(services.adapter.last)
	var ship: Ship = services.ship
	if ship == null or not is_instance_valid(ship) or not services.player_alive:
		return out
	out.velocity = ship.linear_velocity - ship.rest_velocity()
	out.basis = ship.global_basis
	out.angular_velocity = ship.angular_velocity
	var wing: Wing = services.wings.player_wing()
	out.state = {
		ControlCheckSample.ASSIST: ship.assist_on,
		ControlCheckSample.CAMERA: String(CameraRig.mode_name(services.camera_rig.mode)),
		ControlCheckSample.LOOK_DEG: services.camera_rig.look_goal().length(),
		ControlCheckSample.LIGHTS: ship.running_lights,
		ControlCheckSample.TRACKING: ship.get_flight_output().tracking,
		ControlCheckSample.TARGET: ship.targeting.selected_id(),
		ControlCheckSample.TARGET_NAME: ship.targeting.selected_name(),
		ControlCheckSample.TARGET_SECTION: services.target_menu.selected_section(),
		ControlCheckSample.FIRE_MODE: String(PulseCannonGate.mode_name(services.cannon.gate.mode)),
		ControlCheckSample.INTERACTIONS: services.interactions.runs,
		ControlCheckSample.WING_ORDER: String(AiContext.order_word(wing.order)) if wing != null else "",
		ControlCheckSample.WING_ORDERS: services.wings.orders_given,
		ControlCheckSample.TARGET_MENUS: services.target_menu.opens,
		ControlCheckSample.STATION_GRID: services.station_commands != null and services.station_commands.grid_on(),
	}
	return out
