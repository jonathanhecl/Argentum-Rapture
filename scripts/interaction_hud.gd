extends PanelContainer
## Displays the active interaction key badge and prompt when the player approaches an interactable.

@onready var _key_label: Label = $HBoxContainer/KeyBadge/KeyLabel
@onready var _action_label: Label = $HBoxContainer/ActionLabel


func _ready() -> void:
	visible = false
	var player := get_node_or_null("../../Player")
	if player != null and player.has_signal("interactable_changed"):
		player.interactable_changed.connect(_on_interactable_changed)


func _on_interactable_changed(active: bool, key_label: String, prompt_text: String) -> void:
	if active:
		if _key_label != null:
			_key_label.text = key_label
		if _action_label != null:
			_action_label.text = prompt_text
	visible = active
