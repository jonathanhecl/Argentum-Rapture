extends Control
## Interactive Class Selector overlay allowing Warrior, Hunter, or Mage selection at startup or via [C].

@onready var _warrior_btn: Button = $CenterContainer/PanelContainer/MarginContainer/VBoxContainer/CardsRow/WarriorCard
@onready var _hunter_btn: Button = $CenterContainer/PanelContainer/MarginContainer/VBoxContainer/CardsRow/HunterCard
@onready var _mage_btn: Button = $CenterContainer/PanelContainer/MarginContainer/VBoxContainer/CardsRow/MageCard

var _player: Node = null
var _wave_manager: Node = null
var _has_picked_initial: bool = false


func _ready() -> void:
	_player = get_node_or_null("../../Player")
	_wave_manager = get_node_or_null("../../WaveManager")

	if _warrior_btn != null:
		_warrior_btn.pressed.connect(_select_class.bind("warrior"))
	if _hunter_btn != null:
		_hunter_btn.pressed.connect(_select_class.bind("hunter"))
	if _mage_btn != null:
		_mage_btn.pressed.connect(_select_class.bind("mage"))

	_open_selector()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_C:
			if visible:
				if _has_picked_initial:
					_close_selector()
			else:
				_open_selector()
			get_viewport().set_input_as_handled()
			return
		if visible:
			if event.keycode == KEY_1 or event.keycode == KEY_KP_1:
				_select_class("warrior")
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_2 or event.keycode == KEY_KP_2:
				_select_class("hunter")
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_3 or event.keycode == KEY_KP_3:
				_select_class("mage")
				get_viewport().set_input_as_handled()


func _open_selector() -> void:
	visible = true
	if _player != null:
		_player.set("is_class_selector_open", true)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_selector() -> void:
	visible = false
	if _player != null:
		_player.set("is_class_selector_open", false)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _select_class(class_id: String) -> void:
	if _player != null and _player.has_method("set_character_class"):
		_player.set_character_class(class_id, _has_picked_initial)
	var first_pick := not _has_picked_initial
	_has_picked_initial = true
	_close_selector()
	if first_pick and _wave_manager != null and _wave_manager.has_method("start_waves"):
		_wave_manager.start_waves()
