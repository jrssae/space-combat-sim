class_name CameraPlaces
extends RefCounted
## The places the camera stands in: the cockpit, then the chase camera nearer, normal and farther. The mouse wheel walks
## them (`step`). An instance keeps the chase camera's distance on the hull followed and writes it into the camera's
## `ChaseCameraConfig`: the hull's own place, moved out or in together with the point it looks at, so the view keeps its
## angle, to the distance that shows the hull as large as any other and then by the player's pick.

## The rear end of a big hull `ChasePlaces` does not know fills no more of the chase view than this, at the normal distance.
const STERN_FILLS_DEG: float = 35.0
## Seconds the chase camera takes to glide to a distance.
const GLIDE_S: float = 0.3

## The hull's own chase place and look-ahead, its outline (empty for none) and how far out it stands at the normal setting, m
## (0 when only the outline tells).
var offset: Vector3
var look_ahead_m: float
var outline: AABB = AABB()
var distance_m: float = 0.0

var _config: ChaseCameraConfig
# The share of the hull's own place the camera is drawn at, and its glide: from, to and how long it has run (`GLIDE_S`: at rest).
var _share: float = 1.0
var _from: float = 1.0
var _to: float = 1.0
var _age_s: float = GLIDE_S


## `steps` places out (the wheel rolled down), or in when negative, counted one by one and stopping at the ends. The cockpit
## is a place only on a hull that has one. The pick is kept as the settings are, for the next flight. Nothing happens during
## a shot or the pause backdrop.
static func step(rig: CameraRig, steps: int) -> void:
	if rig.is_playing_shot() or rig.is_backdrop_running():
		return
	var cockpit: StringName = CameraRig.mode_name(CameraRig.Mode.COCKPIT)
	var places: Array = CameraRig.CHASE_DISTANCES.keys()
	if rig.has_cockpit:
		places.push_front(cockpit)
	var here: StringName = cockpit if rig.mode == CameraRig.Mode.COCKPIT else StringName(str(Settings.get_value(&"chase_distance")))
	var pick: StringName = places[clampi(places.find(here) + steps, 0, places.size() - 1)]
	if pick == here:
		return
	if pick == cockpit:
		rig.set_mode(CameraRig.Mode.COCKPIT)
	else:
		rig.show_chase_at(pick)
	if rig.has_cockpit:  # a hull with no cockpit view leaves the player's choice of view alone
		Settings.change(&"camera_default", CameraRig.mode_name(rig.mode))


func _init(config: ChaseCameraConfig) -> void:
	_config = config
	offset = config.offset_local
	look_ahead_m = config.look_ahead_m


## Puts the camera `by_pick` times the hull's normal distance out: at once, or with `glide` from where it is drawn now.
func apply(by_pick: float, glide: bool = false) -> void:
	var share: float = distance_m / offset.length() if distance_m > 0.0 and not offset.is_zero_approx() \
			else ChaseCameraMath.stern_share(offset, outline, deg_to_rad(STERN_FILLS_DEG))
	_from = _share
	_to = share * by_pick
	_age_s = 0.0 if glide else GLIDE_S
	_place(_from if glide else _to)


## Moves a glide on by `delta` seconds; nothing at rest.
func advance(delta: float) -> void:
	if _age_s < GLIDE_S:
		_age_s = minf(_age_s + delta, GLIDE_S)
		_place(lerpf(_from, _to, smoothstep(0.0, 1.0, _age_s / GLIDE_S)))


## Ends a glide where it was going.
func finish() -> void:
	advance(GLIDE_S)


func _place(share: float) -> void:
	_share = share
	_config.offset_local = offset * share
	_config.look_ahead_m = look_ahead_m * share
