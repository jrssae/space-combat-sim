class_name ShipChangeScreen
extends MenuScreen
## The pause menu's Change ship page in free flight (M10-T98, Q116): the Free flight page's ship row and turning wireframe
## (`ShipPicker`), then Confirm, which asks for the chosen ship in place of the one flying, and Back.

signal confirmed(type: StringName)

const TEXT: String = "Confirm swaps your ship where it flies: the same place, heading and speed, with a full hull.\nTraffic and encounters carry on; ships after you turn on the new one."

var picker: ShipPicker = null


## `flying` is the ship the player is in now, where the row starts.
func setup_ship_change(flying: StringName) -> void:
	title = "Change ship"
	compact = true
	wide_right = true
	show_pad = false
	picker = ShipPicker.new(flying)
	picker.add_row(self)
	add_option("Confirm", func() -> void: confirmed.emit(picker.type))
	add_back_option()


func info() -> Dictionary:
	return picker.panel(TEXT) if picker != null else {}


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and picker != null:
		picker.release()
