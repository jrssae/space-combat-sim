extends Node
## The RendererSwitches autoload: the player's settings that are project-wide switches of the renderer. They count in every
## scene, with or without a light rig, so they are applied at start-up and on each change.

## Screen-space contact shadows. The renderer reads it every frame; a light's own flag only counts while it is on.
const CONTACT_SHADOWS_PROJECT_SETTING: String = "rendering/lights_and_shadows/contact_shadow/enabled"


func _ready() -> void:
	Settings.changed.connect(_on_setting_changed)
	_apply_contact_shadows()


func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key == &"contact_shadows":
		_apply_contact_shadows()


func _apply_contact_shadows() -> void:
	ProjectSettings.set_setting(CONTACT_SHADOWS_PROJECT_SETTING, bool(Settings.get_value(&"contact_shadows")))
