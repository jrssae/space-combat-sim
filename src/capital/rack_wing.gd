class_name RackWing
extends RefCounted
## One wing of a carrier's warships (`RackWings`): the racks it hangs on, its order, and how many of it are about to drop or are lost.

const Order = CarrierWing.Order

var index: int = 0
## Its racks, from port to starboard.
var racks := PackedInt32Array()
var order: Order = Order.AT_WILL:
	set(wanted):
		order = wanted
		if wanted != Order.RECALL:
			recall.call_off()
## What it was told before its ship called a jump, should that stay.
var order_before: Order = Order.AT_WILL
## The `Targetable` id it was sent at where nothing else names one, and the one it goes for now; 0 for none.
var sent_at: int = 0
var target_id: int = 0
var waiting: int = 0
## How many are home since it was recalled.
var recall: RecallCount = RecallCount.new()
var lost: int = 0


## What it attacks, null for none.
func target() -> Targetable:
	return instance_from_id(target_id) as Targetable if order == Order.ATTACK and is_instance_id_valid(target_id) else null
