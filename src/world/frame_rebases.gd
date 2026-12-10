class_name FrameRebases
extends RefCounted
## The `WorldFrame`'s bookkeeping for its two rebases: which nodes the end-of-tick interpolation reset reaches after a position
## rebase, and the velocity rebases asked for and taken.
##
## Physics interpolation: the whole world stalls together for the one tick of a rebase. A rebase inside a physics tick leaves
## the interpolation alone and resets it last in that tick (`WorldFrame.SETTLE_PRIORITY`), after every node has moved, on every
## visible, interpolated shiftable node; so the frames until the next tick draw everything at its tick pose with no blend
## (bodies, bolts, debris, effects and the cameras alike: what the HUD projects is what is drawn, and view-relative positions
## keep their motion), and nothing blends across the jump. The reset walks the nodes the rebase moved, not the group again, and
## a body parked for the low-attention tier is left where it stands: its row moves with the core and promotion places it. The
## cost is at most one tick of stalled motion per rebase (AC22 (H)). Not resetting at all would draw every node sweeping by the
## offset over that tick: smooth on screen, but anything that mixes drawn and tick positions (the HUD's markers through the
## chase camera, the sky in the cockpit, nodes spawned in that tick) is kilometres off for that tick. Hidden (parked) nodes and
## silent voices are skipped: they are re-placed and reset when they come back; so are the nodes that are not interpolated (a
## far dot's ship). A rebase outside a tick (the console between frames) resets at once.
##
## The velocity rebase (D64, Q8): float32 speeds stay small because the frame takes the focus's velocity when it passes
## `auto_boost_speed_mps`. A boost by `dv` adds `dv` to `origin_velocity` and takes it off every local velocity: the core's
## rows, tier rows and bolts, every body, every shiftable node with `frame_boost(dv)`, and the holders that listen to
## `boosted`. No position changes, so nothing is reset and nothing is seen. A boost is asked for at any time (`boost`, the
## automatic rule in the World's slot at priority 0, after the position rebase) and taken in the frame's last slot of the
## tick, between the movers that step themselves (bolts, debris, the tier) and Jolt's step, so that all of them fly a tick
## in one frame. From then on the local origin falls by itself: `origin` moves every tick, and what is tied to the anchor and
## has no velocity of its own (group `world_anchored`, the static rows, the listeners of `drifted`) moves the other way. The
## core steps the origin in the frame's last slot; `origin` and the anchor-tied things take that step when the next tick
## starts, as the bodies take Jolt's. Under half the threshold against the anchor the frame boosts back onto it and rides
## again. So a shiftable node is one of three things: a mover (a body, or it has `frame_boost`), tied to the anchor (also in
## `world_anchored`), or placed from other nodes every frame (a camera, the far dots), which needs neither. A local speed is a
## speed against the anchor only while the frame rides: readers take `rest_velocity()` off.

## The frame boosts back onto its anchor when the focus is under this part of the threshold against the anchor (Q8).
const RETURN_PART: float = 0.5

## The nodes the last rebase moved: the end-of-tick reset walks this list, not the group again. Never reassigned: the World
## appends to it directly.
var shifted: Array[Node3D] = []
var settle_pending: bool = false
var settled_frame: int = -1
## Nodes the last interpolation reset reached: a node that is not interpolated, such as a far dot's ship, is left out.
var settle_resets: int = 0
## The velocity rebases asked for and not yet taken: a boost (summed), or the way back onto the anchor.
var boost_asked := Vector3.ZERO
var return_asked: bool = false
## Every boost so far, summed (64-bit): what a body that sat out some boosts (parked for the tier) still owes.
var boost_sum: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])
## Velocity rebases so far (automatic and console alike), and the wall-clock cost of the last one in microseconds (a
## profiling readout, never gameplay time).
var boosts: int = 0
var last_boost_us: int = 0


## The nodes a new rebase must not add to the settle list again: a second rebase before the settle keeps the first one's
## nodes, so the settle still reaches each of them once.
func keep_shifted() -> Dictionary[Node3D, bool]:
	var kept: Dictionary[Node3D, bool] = {}
	if settle_pending:
		for node: Node3D in shifted:
			if is_instance_valid(node):
				kept[node] = true
	else:
		shifted.clear()
	return kept


## Drops the interpolation history of every visible, interpolated node the rebase moved (class notes). Hidden nodes (parked
## pool ships and debris) and silent voices are skipped: nothing draws or hears them, and `acquire`, `launch` and
## `AudioDirector.play` place and reset them when they come back.
func settle() -> void:
	settle_pending = false
	settle_resets = 0
	for node: Node3D in shifted:
		if not is_instance_valid(node) or not node.is_inside_tree() or not node.is_visible_in_tree() \
				or not node.is_physics_interpolated_and_enabled():
			continue
		var voice := node as AudioStreamPlayer3D
		if voice == null or voice.playing:
			node.reset_physics_interpolation()
			settle_resets += 1
	shifted.clear()


## Asks for a velocity rebase of `dv` (see `WorldFrame.boost`); several asked in one tick add up.
func boost(dv: Vector3) -> void:
	if dv.is_finite():
		boost_asked += dv
		return_asked = false


## Asks for the velocity rebase back onto the anchor; nothing to do while the frame `riding`.
func boost_to_anchor(riding: bool) -> void:
	boost_asked = Vector3.ZERO
	return_asked = not riding


## The rule of Q8: onto the focus (its local velocity `local`) above `threshold` against the frame, back onto the anchor
## under half of it against the anchor (`rest`, the anchor's velocity in the local frame).
func auto_boost(local: Vector3, rest: Vector3, riding: bool, threshold: float) -> void:
	if not riding and (local - rest).length() < threshold * RETURN_PART:
		boost_to_anchor(riding)
	elif local.length() > threshold:
		return_asked = false
		boost_asked = local  # onto the focus, whatever was asked before


## The nodes' part of a boost the core has already taken (the shiftables `in_play`): bodies and the nodes that keep a
## velocity; counted in `boost_sum`.
func boost_nodes(in_play: Dictionary, dv: Vector3) -> void:
	for node: Node3D in in_play:
		if node.process_mode == Node.PROCESS_MODE_DISABLED:
			continue  # parked: a tier row holds its velocity (the director settles the body), a pooled one gets a new one
		if node.has_method(WorldFrame.BOOST_METHOD):
			node.call(WorldFrame.BOOST_METHOD, dv)
		elif node is RigidBody3D:
			(node as RigidBody3D).linear_velocity -= dv
	for axis: int in 3:
		boost_sum[axis] += dv[axis]


## What the boosts since `mark` (an earlier copy of `boost_sum`) took off every local velocity.
func boost_since(mark: PackedFloat64Array) -> Vector3:
	if mark.size() != 3:
		return Vector3.ZERO
	return Vector3(boost_sum[0] - mark[0], boost_sum[1] - mark[1], boost_sum[2] - mark[2])
