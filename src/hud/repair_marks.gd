class_name RepairMarks
extends RefCounted
## The hull bars a tender's pilot sees under every damaged ship around (`TenderWelder.needs`), and on the sections of a big one close by.
## A bar is the game's one hull bar (`ShipLife`); gray, there is nothing to weld on the ship (an enemy, or only lost sections). The
## selected target has its bar already.

const BAR_PX: Vector2 = Vector2(56.0, 5.0)
const WIDEST_PX: float = 160.0
const GAP_PX: float = 8.0
## A bar under a ship that fills the view stays this near its middle, share of the view's height.
const LOWEST: float = 0.3
const CLOSED_COLOR := Color(0.6, 0.62, 0.65, 0.8)


## One bar on the window; `word` stands beside it.
class Mark extends RefCounted:
	var rect: Rect2 = Rect2()
	var share: float = 1.0
	var healable: float = 0.0
	var color: Color = Color.WHITE
	var word: String = ""


## What the welder's `needs` come to this frame: each `{position, radius_m, share, healable, word, open, id}`, World frame.
static func gather(needs: Array[TenderWelder.Need]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for need: TenderWelder.Need in needs:
		if not is_instance_valid(need.body) or not need.body.is_inside_tree():
			continue
		out.append({"position": TierDirector.flying_position(need.body), "radius_m": need.radius_m, "share": need.life.share,
				"healable": need.life.healable, "word": ShipLife.word_of(need.life.part), "open": need.open, "id": need.marker_id})
		for s: Array in need.sections:
			if is_instance_valid(s[1]):
				out.append({"position": (s[1] as Node3D).global_transform * (s[2] as Vector3), "radius_m": 0.0, "share": s[3], "healable": 0.0,
						"word": String(s[0]).replace("_", " ").to_upper(), "open": true, "id": 0})
	return out


static func compute(input: HudInput, f: HudFrame) -> void:
	for ship: Dictionary in input.repairs:
		var at: Vector3 = ship["position"]
		var shown: Dictionary = HudLayout.project(input, at)
		var middle: Vector2 = shown["pos"]
		if not bool(shown["in_front"]) or not HudLayout.on_screen(input, middle):
			continue
		if int(ship["id"]) != 0 and int(ship["id"]) == input.selected_id and f.target_on_screen:
			continue
		var half: float = 0.0
		if float(ship["radius_m"]) > 0.0:
			var edge: Dictionary = HudLayout.project(input, at + input.camera_transform.basis.x * float(ship["radius_m"]))
			half = (edge["pos"] as Vector2).distance_to(middle) if bool(edge["in_front"]) else input.viewport_size.y
		var mark := Mark.new()
		var size := Vector2(clampf(half * 2.0, BAR_PX.x * f.scale, WIDEST_PX * f.scale), BAR_PX.y * f.scale)
		var below: float = minf(half + GAP_PX * f.scale, LOWEST * input.viewport_size.y)
		mark.rect = Rect2(middle + Vector2(-0.5 * size.x, below), size)
		mark.share = clampf(float(ship["share"]), 0.0, 1.0)
		mark.healable = clampf(float(ship["healable"]), 0.0, 1.0)
		mark.color = HudLayout.hull_color(mark.share) if bool(ship["open"]) else CLOSED_COLOR
		mark.word = ship["word"]
		f.repair_marks.append(mark)
