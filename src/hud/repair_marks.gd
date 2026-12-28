class_name RepairMarks
extends RefCounted
## The hull bars a tender's pilot sees under every damaged ship around (`TenderWelder.needs`), and on the sections of a big one close by.
## A bar is the game's one hull bar (`ShipLife`); gray, there is nothing to weld on the ship (an enemy, or only lost sections). The
## selected target has its bar already. The ship at hand (`TenderWelder.at_hand`) is often too near for either bar: then its name and its
## one bar stand right below the crosshair (`HudFrame.at_hand`).

const BAR_PX: Vector2 = Vector2(56.0, 5.0)
const WIDEST_PX: float = 160.0
const GAP_PX: float = 8.0
## A bar under a ship that fills the view stays this near its middle, share of the view's height.
const LOWEST: float = 0.3
## The ship at hand: its bar, and how far below the crosshair it and the name over it stand, at 1080p.
const HAND_BAR_PX: Vector2 = Vector2(160.0, 6.0)
const HAND_BELOW_PX: float = 52.0
const HAND_NAME_UP_PX: float = 8.0
## The target box's name and bar under it reach this far down and to the side, at 1080p (`HudPainter`).
const TARGET_LABEL_PX: Vector2 = Vector2(60.0, 33.0)
const CLOSED_COLOR := Color(0.6, 0.62, 0.65, 0.8)


## One bar on the window; `word` stands beside it.
class Mark extends RefCounted:
	var rect: Rect2 = Rect2()
	var share: float = 1.0
	var healable: float = 0.0
	var color: Color = Color.WHITE
	var word: String = ""
	var name: String = ""


## What the welder's `needs` come to this frame: each `{at, box, share, healable, word, open, id}`: `at`
## the place of its frame in the World's, `box` its outline there.
static func gather(needs: Array[TenderWelder.Need]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for need: TenderWelder.Need in needs:
		if not is_instance_valid(need.body) or not need.body.is_inside_tree():
			continue
		var at := Transform3D(TierDirector.flying_basis(need.body), TierDirector.flying_position(need.body))
		out.append({"at": at, "box": need.box, "share": need.life.share,
				"healable": need.life.healable, "word": ShipLife.word_of(need.life.part), "open": need.open, "id": need.marker_id})
		for s: Array in need.sections:
			if is_instance_valid(s[1]):
				out.append({"at": (s[1] as Node3D).global_transform, "box": AABB(s[2], Vector3.ZERO), "share": s[3], "healable": 0.0,
						"word": String(s[0]).replace("_", " ").to_upper(), "open": true, "id": 0})
	return out


static func compute(input: HudInput, f: HudFrame) -> void:
	var hand: int = int(input.at_hand.get("id", 0))
	var hand_seen: bool = hand == 0 or hand == input.selected_id and _target_label_shows(input, f)
	for ship: Dictionary in input.repairs:
		var at: Transform3D = ship["at"]
		var box: AABB = ship["box"]
		var shown: Dictionary = HudLayout.project(input, at * box.get_center())
		var middle: Vector2 = shown["pos"]
		if not bool(shown["in_front"]) or not HudLayout.on_screen(input, middle):
			continue
		if int(ship["id"]) != 0 and int(ship["id"]) == input.selected_id and f.target_on_screen:
			continue
		var half := Vector2.ZERO  # how far the outline reaches to the side and down
		for k: int in 8:
			var corner: Dictionary = HudLayout.project(input, at * box.get_endpoint(k))
			var off: Vector2 = (corner["pos"] as Vector2) - middle if bool(corner["in_front"]) else input.viewport_size
			half = half.max(Vector2(absf(off.x), off.y))
		var mark := Mark.new()
		var size := Vector2(clampf(half.x * 2.0, BAR_PX.x * f.scale, WIDEST_PX * f.scale), BAR_PX.y * f.scale)
		var below: float = half.y + GAP_PX * f.scale
		if int(ship["id"]) != 0 and int(ship["id"]) == hand:
			if below > LOWEST * input.viewport_size.y or middle.y + below + size.y > input.viewport_size.y:
				continue  # too near: it has the one below the crosshair
			hand_seen = true
		below = minf(below, LOWEST * input.viewport_size.y)
		mark.rect = Rect2(middle + Vector2(-0.5 * size.x, below), size)
		mark.share = clampf(float(ship["share"]), 0.0, 1.0)
		mark.healable = clampf(float(ship["healable"]), 0.0, 1.0)
		mark.color = HudLayout.hull_color(mark.share) if bool(ship["open"]) else CLOSED_COLOR
		mark.word = ship["word"]
		f.repair_marks.append(mark)
	if not hand_seen:
		f.at_hand = _below_crosshair(input, f)


# Whether the selected target's name and bar, under its box, are on the window.
static func _target_label_shows(input: HudInput, f: HudFrame) -> bool:
	if not f.target_on_screen:
		return false
	var corner := Vector2(f.target_box.position.x, f.target_box.end.y)
	return HudLayout.on_screen(input, corner) and HudLayout.on_screen(input, corner + TARGET_LABEL_PX * f.scale)


static func _below_crosshair(input: HudInput, f: HudFrame) -> Mark:
	var mark := Mark.new()
	var at: Vector2 = f.boresight_pos if f.boresight_visible else 0.5 * input.viewport_size
	var size: Vector2 = HAND_BAR_PX * f.scale
	mark.rect = Rect2(at + Vector2(-0.5 * size.x, HAND_BELOW_PX * f.scale), size)
	mark.share = clampf(float(input.at_hand["share"]), 0.0, 1.0)
	mark.healable = clampf(float(input.at_hand["healable"]), 0.0, 1.0)
	mark.color = HudLayout.hull_color(mark.share)
	mark.word = input.at_hand["word"]
	mark.name = input.at_hand["name"]
	return mark
