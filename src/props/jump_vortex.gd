class_name JumpVortex
extends Node3D
## A jump vortex (M6-T14, T19, D69): the funnel of light a ship comes out of or goes into hyperspace through, meshes and shaders
## only (D22). Stand-alone: a jumpgate opens one fitted to its arms, raiders arriving at open points open one sized for the ship
## (`JumpPointPool`), and a capital ship can open its own the same way (M10).
##
## The node's origin is the mouth's centre and its -Z the way ships come out (the funnel recedes along +Z); `fit` gives the mouth's
## radius and the depth. An opening runs on `VortexTiming`: the opener's lead-in (a gate's arm sequence; none for a ship-made
## point), the flash at the jump point's centre (the funnel's base), the funnel unfolding from that point forward to the rim of
## its mouth, open, then folding back to the centre and a flash there as it goes. A ship's own point first shows a small star that
## holds a moment (M7-T23). Timings and colours are data (`VortexLook`). Blue for an arrival, turning counter-clockwise seen from in front, its patches spiralling
## out from the throat; orange to golden yellow for a departure, turning clockwise, its patches spiralling in (`VortexSwirl`).
## A gate's mouth is an ellipse (`VortexFit`); the funnel keeps that section down to its throat. The age runs on physics ticks from `delta` (a pause freezes it); the visuals follow it
## each rendered frame. In `world_shiftable` when it stands alone, so a rebase moves it; a gate's moves with the gate.
##
## Cheap at a hundred (M6-T20): every vortex of one set of colours shares its materials (one per direction, one flash) and the
## meshes; its own values (growth, the base's view, the swirl's time, the detail) are instance uniforms. The detail follows the
## mouth's size on screen (`VortexLod`), and a pool may cap which of its points carry a light (`lit`) or a sound (`muted`).
## Nothing processes while it is closed; a pool can draw its points itself (`driven`).

enum Direction { ARRIVAL, DEPARTURE }
const DIRECTION_NAMES: Array[StringName] = VortexParts.DIRECTION_NAMES

const SCENE_PATH: String = "res://src/props/jump_vortex.tscn"
const FUNNEL_SHADER: Shader = VortexParts.FUNNEL_SHADER
## Its second pass, over a gate's hull alone (M8-T17): solid walls there, so the arms never show through the vortex.
## Colours (linear) when the opener gives none, from `data/jump/vortex_look.json` (the gate generator's values).
static var DEFAULT_COLOURS: Dictionary = {
	&"arrival": VortexLook.funnel_colours("arrival", [Color(0.06, 0.38, 0.85), Color(0.36, 0.75, 1.0)]),
	&"departure": VortexLook.funnel_colours("departure", [Color(0.95, 0.42, 0.06), Color(1.0, 0.82, 0.38)]),
}
static var DEFAULT_FLASH: Color = VortexLook.colour(VortexLook.data().get("flash_colour"), Color(1.0, 0.62, 0.86))
## A flash's lens flare by the mouth's radius on screen, px: none under the first, whole from the second.
static var FLARE_FROM_PX: float = VortexLook.number("flare", "from_px", 40.0)
static var FLARE_FULL_PX: float = VortexLook.number("flare", "full_px", 160.0)
static var LIGHT_PEAK_ENERGY: float = float(VortexLook.data().get("light_peak_energy", 12.0))
## The opening starburst (Q149), drawn on the flash quad and the funnel.
var burst: VortexBurst = VortexBurst.new()
## What a shot from outside does to its walls until it collapses.
var ruin: VortexRuin = VortexRuin.new()
## The mouth's semi-axes and the depth.
var fit: VortexFit = VortexFit.new()
## The opening flash's colour, also the screen's flash in the player's jump.
var flash_colour: Color = DEFAULT_FLASH
## The closing flash's own colour, and a gate's arm-end glows' (data, by opener): pink-red at a gate, blue-purple at a ship's
## point. Every opening shows the common starburst instead (`VortexParts.burst_material`).
var centre_colour: Color = DEFAULT_FLASH
var direction: Direction = Direction.ARRIVAL
## Sim seconds since this opening began; meaningless while closed.
var age_s: float = 0.0
## Openings so far (tests, console).
var openings: int = 0
var timing: VortexTiming = VortexTiming.new()
## Whether its light enters the rig while it is open (a pool lights only its nearest few points).
var lit: bool = true:
	set(value):
		if value == lit:
			return
		lit = value
		if _active and lit:
			_join_rig()
		elif _active:
			_leave_rig()
## No sound on this opening (a pool keeps a wave of points from all sounding at once).
var muted: bool = false
## Drawn by its pool (`update_visuals_for`), not by its own `_process`.
var driven: bool = false:
	set(value):
		driven = value
		_sync_processing()
## The mouth's radius on screen at the last draw, px, and the detail level it gave (`VortexLod.level`).
var radius_px: float = VortexLod.MAX_PX
var lod_level: int = 0
## Ships flying its funnel now (M6-T22, `VortexTransits`): it is kept open while any is, and a pool does not take it back.
var passing: int = 0
## The ship holding this opening (M6-T23, `JumpCapability`): a point closes when it leaves its hold range, is destroyed or is
## disabled. Null for a gate's vortex and a debug point (the console's), which nothing holds.
var opener: Node3D = null
## Whether an opener holds this opening (an opener freed meanwhile still counts, and collapses it).
var held: bool = false
## The opener's jump drive, drained by this opening until it has closed; null for a point no drive holds.
var drive: JumpDrive = null
## How far from the mouth the opener may be, m.
var hold_range_m: float = 0.0
## Kept open until its opener is wholly out of it and `VortexTiming.POINT_AFTER_S` more, whatever its hold (a ship's own point).
var waits_for_opener: bool = false
## Every ship coming out of it keeps its speed until it is this far past the mouth, m: the longest one's stern is out then, so ships in
## rows keep their distance as they slow down.
var run_out_m: float = 0.0
## The one speed at which they come out (`JumpPassageRules.exit_mps`), set as the first does, m/s; 0 before.
var exit_mps: float = 0.0
## How long it may stay open at most, s (INF: as long as it is kept open); the next opening clears it.
var limit_s: float = INF
## Sim time until which it is held for the ships that leave with its opener (`JumpShare`), its opener through or not (-1: none).
var fleet_until_s: float = -1.0
## Sim time at which the opener touched this point's own black ring on its way out (-1: it has not).
var opener_through_at_s: float = -1.0
## Sim time until which the point holds after its opener went through, for its craft in the funnel (-1: none).
var craft_until_s: float = -1.0
## Why the last opening collapsed (`JumpCapability`'s reasons; empty when it closed by its timing).
var collapse_reason: StringName = &""
## Ships the rule that jump points kill destroyed as this vortex formed, and as it closed (M8-T17).
var form_kills: int = 0
var close_kills: int = 0
## The node whose frame is the vortex's true one when it is drawn under a far stand-in (a gate's vortex follows its gate's
## `FarProp` look, which shrinks toward the eye far away); null for a stand-alone point.
var frame_owner: Node3D = null
## A ship's own jump point (not a gate's vortex): it starts as a small star that holds before it flares (M7-T23).
var own_point: bool = true
## The closing flash at its peak as a share of the mouth's radius, and how strong its rays are (data, by opener).
var flash_size: float = 1.1
var flash_rays: float = 0.0
## Its soft halo and thin lens ring, and how strong its lens flare is at its peak, seen close (`FlashFlare`).
var flash_halo: float = 0.25
var flash_ring: float = 0.0
var flare_level: float = 0.5
## A gate's flash whites out a close view at its peak: the star's size inside the quad, the bloom's strength and the level it
## starts from (`jump_glow.gdshaderinc`).
var flash_spread: float = 1.0
var flash_bloom: float = 0.0
var flash_bloom_from: float = 0.55
## A point's funnel first shows as a ring this share of its mouth's radius, then grows.
var ring_start: float = 0.0
## The dark eye as a share of the funnel's radius while it unfolds: a gate's opens as a disc, a point's as a ring.
var eye_share: float = 0.3
## The funnel's depth as it starts to unfold, as a share of its full depth: a point opens wide and shallow, then deepens.
var shallow: float = 1.0
## Every vortex draws this level when 0 or more (`vortex lod <level>`, for captures); -1 follows the size on screen.
static var forced_level: int = -1

var funnel: MeshInstance3D = null
var flash_quad: MeshInstance3D = null
var emitter: LightEmitter = null
var sound: VortexSound = null  # null for one made without sound

var _active: bool = false
var _formed: bool = false  # this opening has formed (its ships swept)
var _close_swept: bool = false  # and closed (swept again)
var _spared: Dictionary = {}  # instance id -> true: the ships this opening brings through or takes away
var _out: Dictionary = {}  # and those of them that have come out and slowed down
var _let_off: Dictionary = {}  # and those too late for it: they keep clear, but its close does not kill them
## How long this opening held its lead-in for AI pilots leaving its funnel (M8-T17; at most `VortexTiming.CLEAR_WAIT_S`).
var clear_waited_s: float = 0.0
## How far it is thinned for a pilot who looks at the ship through it, 0..1 (`VortexVeil`; the next opening clears it).
var veil: float = 0.0
## Bumped whenever the spared ships change, so `VortexKeepOuts` sends its volumes again.
var spared_version: int = 0
var _materials: Array[ShaderMaterial] = []  # by direction, shared with every vortex of these colours
var _colours: Dictionary = DEFAULT_COLOURS.duplicate()
var _rig: LightRig = null
var _drawing := VortexDrawing.new()
var _throat: float = 0.24
var _closing_flash: ShaderMaterial = null  # the opener's round flash as it closes, shared like the starburst's


## A vortex built and ready to add to the tree: `vortex_data` as a gate's `vortex` hardpoints entry (colours, flash; empty for the
## defaults), `standalone` when it is not a gate's child (it then follows rebases itself).
static func create(vortex_data: Dictionary = {}, standalone: bool = true, with_sound: bool = true) -> JumpVortex:
	var vortex := (load(SCENE_PATH) as PackedScene).instantiate() as JumpVortex
	if standalone:
		vortex.add_to_group(WorldFrame.SHIFTABLE_GROUP)
		vortex.add_to_group(WorldFrame.ANCHORED_GROUP)
	vortex.own_point = standalone
	vortex.setup(vortex_data, with_sound)
	return vortex


## Builds the meshes, the light and the sound. Call once, before it enters the tree (`create` does).
func setup(vortex_data: Dictionary = {}, with_sound: bool = true) -> void:
	var colours: Variant = vortex_data.get("colours")
	if colours is Dictionary:
		for key: StringName in DEFAULT_COLOURS:
			var entry: Variant = (colours as Dictionary).get(String(key))
			if entry is Dictionary:
				_colours[key] = [VortexParts.colour((entry as Dictionary).get("colour"), DEFAULT_COLOURS[key][0]),
						VortexParts.colour((entry as Dictionary).get("highlight"), DEFAULT_COLOURS[key][1])]
	var kind: String = "point" if own_point else "gate"
	flash_colour = VortexParts.colour(vortex_data.get("flash"), DEFAULT_FLASH)
	centre_colour = VortexLook.colour(VortexLook.section(kind).get("flash_colour"), flash_colour)
	flash_spread = VortexLook.number(kind, "flash_spread", flash_spread)
	flash_bloom = VortexLook.number(kind, "flash_bloom", flash_bloom)
	flash_bloom_from = VortexLook.number(kind, "flash_bloom_from", flash_bloom_from)
	ring_start = VortexLook.number(kind, "ring_start", ring_start)
	flash_size = VortexLook.number(kind, "flash_size", flash_size)
	flash_rays = VortexLook.number(kind, "flash_rays", flash_rays)
	flash_halo = VortexLook.number(kind, "flash_halo", flash_halo)
	flash_ring = VortexLook.number(kind, "flash_ring", flash_ring)
	flare_level = VortexLook.number(kind, "flare_level", flare_level)
	eye_share = VortexLook.number(kind, "eye_share", eye_share)
	shallow = VortexLook.number(kind, "shallow", shallow)
	_throat = VortexLook.number("look", "throat_radius", _throat)
	_materials = [VortexParts.funnel_material(_colours, Direction.ARRIVAL), VortexParts.funnel_material(_colours, Direction.DEPARTURE)]
	funnel = MeshInstance3D.new()
	funnel.name = "Funnel"
	funnel.mesh = VortexParts.funnel_mesh()
	funnel.material_override = _materials[Direction.ARRIVAL]
	funnel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(funnel)
	flash_quad = MeshInstance3D.new()
	flash_quad.name = "Flash"
	flash_quad.mesh = VortexParts.flash_mesh()
	_closing_flash = VortexParts.flash_material(centre_colour, flash_rays, flash_spread, flash_bloom, flash_bloom_from, flash_halo,
			flash_ring)
	flash_quad.material_override = VortexParts.burst_material()
	flash_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash_quad.custom_aabb = AABB(Vector3(-1.0, -1.0, -1.0), Vector3(2.0, 2.0, 2.0))
	add_child(flash_quad)
	emitter = LightEmitter.new("jump_vortex", LightEmitter.PRIORITY_EXPLOSION, Color.WHITE, 0.0, 600.0)
	emitter.anchor = self
	if with_sound:
		sound = VortexSound.new(self)
	_hide_all()


## Every jump vortex joins this group, so the HUD can warn a pilot sitting in one about to form (`VortexHazard.warning`).
const GROUP: StringName = &"jump_vortices"


func _ready() -> void:
	add_to_group(GROUP)
	_sync_processing()
	_make_keep_outs.call_deferred()


# The World's `VortexKeepOuts` is made with its first vortex, so no node enters the tree when one opens.
func _make_keep_outs() -> void:
	if is_inside_tree():
		VortexKeepOuts.wake(self)
		VortexWalls.wake(self)


func _exit_tree() -> void:
	_leave_rig()
	_let_drive_go()


# The point has closed: its opener's drive holds it no longer and recharges.
func _let_drive_go() -> void:
	if drive != null:
		drive.close(SimClock.now())
		drive = null


func open_at(xform: Transform3D, p_fit: VortexFit, p_direction: Direction, hold_s: float = VortexTiming.DEFAULT_HOLD_S,
		lead_s: float = 0.0) -> bool:
	if _active:
		return false
	transform = xform
	fit.take(p_fit)
	reset_physics_interpolation()
	return open(p_direction, hold_s, lead_s)


## Starts an opening in `p_direction` that stays open `hold_s` once grown, after the opener's `lead_s`. An opening already running
## the same way is kept open that much longer instead; one running the other way refuses (one direction per opening). Returns
## whether it is opening.
func open(p_direction: Direction, hold_s: float = VortexTiming.DEFAULT_HOLD_S, lead_s: float = 0.0) -> bool:
	if _active and direction != p_direction:
		return false
	if _active and timing.phase(age_s) < VortexTiming.Phase.CLOSING:
		timing.extend(age_s, hold_s)
		return true
	if _active:
		return false  # closing or in its closing flash: it must finish before it opens again
	direction = p_direction
	opener = null
	held = false
	hold_range_m = 0.0
	waits_for_opener = false
	run_out_m = 0.0
	exit_mps = 0.0
	veil = 0.0
	limit_s = INF
	fleet_until_s = -1.0
	opener_through_at_s = -1.0
	craft_until_s = -1.0
	collapse_reason = &""
	# A ship's own point shows its star and pause first, unless its opener gave a lead-in of its own.
	timing.reset(hold_s, VortexTiming.POINT_LEAD_S if own_point and lead_s <= 0.0 else lead_s, own_point)
	age_s = 0.0
	_active = true
	_formed = false
	_close_swept = false
	clear_waited_s = 0.0
	_spared.clear()
	_out.clear()
	_let_off.clear()
	spared_version += 1
	if sound != null:
		sound.begin()
	openings += 1
	funnel.material_override = _materials[direction]
	emitter.color = (_colours[DIRECTION_NAMES[direction]][1] as Color)
	emitter.omni_range = fit.mouth_radius_m * 6.0
	if lit:
		_join_rig()
	_sync_processing()
	if not driven:
		update_visuals()
	VortexKeepOuts.wake(self)  # AI pilots keep clear from now until it folds (M8-T17)
	VortexWalls.wake(self)
	return true


## Starts the close now, or once the funnel is fully open.
func close() -> void:
	if _active:
		timing.close_now(age_s)


## Collapses the opening now (its opener lost it, M6-T23): the closing flash at once, nothing passes from now on. The ships in its
## funnel are the caller's to kill (`JumpPointPool.collapse`).
func collapse(reason: StringName) -> void:
	if not _active or timing.collapsed:
		return
	collapse_reason = reason
	held = false
	timing.collapse_now(age_s)
	if not driven:
		update_visuals()


## Holds this opening by `ship`, `range_m` from its mouth at most (cleared by the next opening). One that comes out of it may be further off by
## the way it flies while its drive can hold the point, so a ship that just flies on does not break its own point.
func hold_by(ship: Node3D, range_m: float) -> void:
	opener = ship
	held = ship != null
	hold_range_m = range_m + (flown_on_m(ship) if direction == Direction.ARRIVAL and ship != null else 0.0)
	opener_through_at_s = -1.0
	craft_until_s = -1.0


## How far past the mouth `ship` gets out of its own point before its drive gives out, m.
static func flown_on_m(ship: Node3D) -> float:
	return JumpPassageRules.slow_m() + JumpPassageRules.SETTLE_MPS * JumpRun.hold_most_s(ship)


## How much longer it takes ships in behind its opener, s: its hold, or `VortexTiming.POINT_AFTER_S` after its opener went through
## its ring, whichever ends later (INF while the opener has not).
func behind_opener_s() -> float:
	if opener_through_at_s < 0.0:
		return INF
	return maxf(maxf(opener_through_at_s + VortexTiming.POINT_AFTER_S, fleet_until_s) - SimClock.now(), timing.open_at_s + timing.hold_s - age_s)


## How long it may still be open, s (INF without a limit): until the collapse once it was hit.
func left_s() -> float:
	return minf(timing.open_at_s + limit_s, timing.doomed_at_s) - age_s


## Seconds until this opening is over as it stands now, its closing flash out: a ship still on its way may keep it open longer.
func over_in_s() -> float:
	return maxf(minf(timing.done_at_s(), timing.doomed_at_s + VortexTiming.END_FLASH_S) - age_s, 0.0) if _active else 0.0


## Ends the opening at once, with no close (a pool taking its oldest point back).
func stop() -> void:
	_active = false
	if sound != null:
		sound.stop()
	_let_drive_go()
	_leave_rig()
	_hide_all()
	_sync_processing()


## Keeps the current opening open at least `hold_s` more, never past its limit.
func extend(hold_s: float) -> void:
	if _active:
		timing.extend(age_s, minf(hold_s, timing.open_at_s + limit_s - maxf(age_s, timing.open_at_s)))


## Spares `body` from this opening's sweeps: it is coming out of it or going in on purpose (cleared by the next opening).
func spare(body: Node) -> void:
	if body != null and not _spared.has(body.get_instance_id()):
		_spared[body.get_instance_id()] = true
		spared_version += 1


## A ship goes through its ring at `at` (World): heard there.
func sound_passage(at: Vector3) -> void:
	if sound != null and not muted:
		sound.passage(at, direction, age_s)


## Whoever flew through is gone and nobody will see it close: heard closing all the same.
func sound_shut() -> void:
	if sound != null and not muted:
		sound.shut(age_s)


## `body` has come out of it and flies on by itself: nothing spares it from the walls any more, and its pilot keeps out of the funnel.
func came_out(body: Node) -> void:
	if body != null and not _out.has(body.get_instance_id()):
		_out[body.get_instance_id()] = true
		spared_version += 1


## Whether any ship has.
func has_let_out() -> bool:
	return not _out.is_empty()


## Whether `body` still has its passage through this opening before it.
func awaits(body: Node) -> bool:
	return spares(body) and not _out.has(body.get_instance_id())


## Whether its walls stand: unfolded at least in part, not folded, collapsed or shot down.
func stands() -> bool:
	return _active and collapse_reason == &"" and timing.phase(age_s) < VortexTiming.Phase.END_FLASH and timing.growth(age_s) > 0.0


## No longer spares `body` (a wingman that was to follow through and now keeps clear instead).
func unspare(body: Node) -> void:
	if body != null and _spared.erase(body.get_instance_id()):
		spared_version += 1


## `body` was to go in and comes too late: it keeps clear, and one that cannot stop is not killed by the close.
func let_off(body: Node) -> void:
	_let_off[body.get_instance_id()] = true


## The closing sweep now, if this opening formed and has not had it yet (an opening stopped early still kills on its close, and is
## heard closing).
func sweep_close_now() -> void:
	if _active:
		sound_shut()
	if _active and _formed and not _close_swept:
		_close_swept = true
		close_kills += VortexHazard.sweep(self)


## The body ids this opening leaves alone (its opener among them), for the AI's keep-out; `inside`: those that may be in its funnel,
## without the ones that have come out.
func spared_ids(inside: bool = false) -> PackedInt64Array:
	var out := PackedInt64Array(_spared.keys())
	if is_instance_valid(opener) and not _spared.has(opener.get_instance_id()):
		out.append(opener.get_instance_id())
	if inside:
		return PackedInt64Array(Array(out).filter(func(id: int) -> bool: return not _out.has(id)))
	return out


## Whether this opening's sweeps leave `body` whole: its opener, a ship it brings through or takes away, or one riding its opener.
func spares(body: Node) -> bool:
	if body == null:
		return false
	if body == opener or _spared.has(body.get_instance_id()) or _let_off.has(body.get_instance_id()):
		return true
	var carrier: CapitalBody = opener as CapitalBody if is_instance_valid(opener) else null  # its ship may be gone by now
	return carrier != null and carrier.pads != null and body is Ship \
			and carrier.pads.is_docked(body as Ship)


## Whether it is about to form: the opener's lead-in runs, the flash not yet come (`VortexHazard.warning`).
func is_forming() -> bool:
	return _active and timing.phase(age_s) == VortexTiming.Phase.ACTIVATE


func is_active() -> bool:
	return _active


## Ships of `p_direction` may pass now.
func is_open_for(p_direction: Direction) -> bool:
	return _active and direction == p_direction and timing.is_open(age_s)


## A ship going `p_direction` may go through now: the funnel at least half unfolded (a ship a little early still makes it).
func is_passable_for(p_direction: Direction) -> bool:
	return _active and direction == p_direction and timing.growth(age_s) >= 0.5


## Seconds until it is open for `p_direction`: 0 when it is, INF when it is closed or opening the other way.
func open_in_s(p_direction: Direction) -> float:
	if not _active or direction != p_direction or timing.phase(age_s) >= VortexTiming.Phase.CLOSING:
		return INF
	return timing.open_in_s(age_s)


## The vortex's frame in the World (origin the mouth's centre, +Z down the funnel), wherever it is drawn.
func true_frame() -> Transform3D:
	if frame_owner != null and is_instance_valid(frame_owner):
		return frame_owner.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, fit.mouth_z_m))
	return global_transform if is_inside_tree() else transform


## The funnel as it is drawn now.
func shape() -> VortexShape:
	return VortexShape.new(fit, timing, age_s, burst, ring_start, shallow)


func phase_name() -> String:
	return timing.phase_name(age_s) if _active else "closed"


func direction_name() -> StringName:
	return DIRECTION_NAMES[direction] if _active else &"none"


func _physics_process(delta: float) -> void:
	advance(delta)


func _process(_delta: float) -> void:
	update_visuals()


## Moves the opening `delta` sim seconds on; it hides itself when done. Public for tests.
func advance(delta: float) -> void:
	if not _active:
		return
	# Every AI pilot clears an opening point's mouth (M8-T17, maintainer 2026-11-20): it does not form on one still leaving.
	if not _formed and age_s + delta >= timing.lead_s and clear_waited_s < VortexTiming.CLEAR_WAIT_S \
			and VortexHazard.strays(self) > 0:
		var wait: float = minf(age_s + delta - timing.lead_s + 1e-4, VortexTiming.CLEAR_WAIT_S - clear_waited_s)
		timing.delay(wait)
		clear_waited_s += wait
	age_s += delta
	var now: VortexTiming.Phase = timing.phase(age_s)
	# Jump points kill (M8-T17): the ships where it forms as it flashes, and those still in it as its funnel folds away.
	if not _formed and now != VortexTiming.Phase.ACTIVATE:
		_formed = true
		form_kills += VortexHazard.sweep(self)
	if now >= VortexTiming.Phase.END_FLASH:
		_let_drive_go()
	if _formed and not _close_swept and now >= VortexTiming.Phase.END_FLASH:
		_close_swept = true
		close_kills += VortexHazard.sweep(self)
	if sound != null and not muted:
		sound.follow(timing, age_s, not own_point, delta)
	if timing.is_done(age_s):
		stop()


## Puts the meshes and the light on the opening's current age, its detail on its size from the viewport's camera (full detail
## with none).
func update_visuals() -> void:
	if not _active:
		return
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		update_visuals_for(global_position if is_inside_tree() else position, 0.0)
		return
	var height: float = get_viewport().get_visible_rect().size.y
	update_visuals_for(camera.global_position, camera.get_camera_projection().y.y * 0.5 * height)


## `update_visuals` for a camera at `camera_position` with `px_per_unit` (`VortexLod.px_per_unit`; 0 for full detail); a pool
## works these out once for all its points.
func update_visuals_for(camera_position: Vector3, px_per_unit: float) -> void:
	if _active:
		_drawing.draw(self, camera_position, px_per_unit, _throat, _closing_flash)


## The layers' weights the funnel draws now (`VortexLod.LAYER_NAMES` order): from its size on screen, or the forced level.
func detail() -> PackedFloat32Array:
	if forced_level >= 0:
		return VortexLod.level_weights(forced_level)
	return VortexLod.weights(radius_px)


## Whether the funnel draws its coarse mesh now.
func is_coarse() -> bool:
	return _drawing.coarse


## The funnel's shared material for `colours` (as `DEFAULT_COLOURS`) going `p_direction`.
static func funnel_material(colours: Dictionary, p_direction: Direction) -> ShaderMaterial:
	return VortexParts.funnel_material(colours, p_direction)


func _hide_all() -> void:
	ruin.clear(funnel)
	if funnel != null:
		funnel.visible = false
	if flash_quad != null:
		flash_quad.visible = false
	if emitter != null:
		emitter.energy = 0.0


func _join_rig() -> void:
	_rig = LightRig.of(self)
	if _rig != null:
		_rig.add_emitter(emitter)


func _leave_rig() -> void:
	if _rig != null and is_instance_valid(_rig):
		_rig.remove_emitter(emitter)
	_rig = null


# Processes only while open: a hundred closed points cost nothing a tick. A driven one is drawn by its pool.
func _sync_processing() -> void:
	set_physics_process(_active)
	set_process(_active and not driven)
