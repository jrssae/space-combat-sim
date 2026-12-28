class_name BeamLights
extends RefCounted
## The light a heavy beam throws on the hulls about both its ends (`BeamDraw`): one `LightEmitter` where it leaves its ship and one where
## it strikes, in the beam's color, as bright as the beam is drawn, in the `LightRig`'s competition. The emitters are kept and handed to
## whatever beams are lit on this frame.

## How far off its end a light stands, along the beam, of its reach: on the skin itself it would only graze it.
const OFF: float = 0.12
const FALLOFF: float = 1.0

## Lights handed out on the last frame (a readout for the tests).
var lit: int = 0
var _emitters: Array[LightEmitter] = []


## Lights the hulls about `lines`, which lie in `frame`; lights no line needs go out.
func show(lines: Array[BeamDraw.Line], frame: Node3D) -> void:
	var rig: LightRig = LightRig.of(frame)
	if rig == null:
		return
	var before: int = lit
	lit = 0
	for line: BeamDraw.Line in lines:
		if line.light_m <= 0.0:
			continue
		var along: Vector3 = (line.to - line.from).normalized() * OFF * line.light_m
		_light(line, frame.global_transform * (line.from + along))
		if line.strike_m > 0.0:
			_light(line, frame.global_transform * (line.to - along))
	for k: int in _emitters.size():
		if k >= lit:
			_emitters[k].energy = 0.0
		if k < lit and k >= before:
			rig.add_emitter(_emitters[k])
		elif k >= lit and k < before:
			rig.remove_emitter(_emitters[k])


# The next free light, for `line`, at `at` in the scene.
func _light(line: BeamDraw.Line, at: Vector3) -> void:
	if lit == _emitters.size():
		_emitters.append(LightEmitter.new("beam", LightEmitter.PRIORITY_EXPLOSION, Color.WHITE, 0.0, 1.0, FALLOFF))
	var emitter: LightEmitter = _emitters[lit]
	emitter.color = Color(line.color / maxf(maxf(line.color.r, line.color.g), maxf(line.color.b, 1e-6)), 1.0)
	emitter.energy = line.light_energy * line.brightness()
	emitter.omni_range = line.light_m
	emitter.position = at
	lit += 1
