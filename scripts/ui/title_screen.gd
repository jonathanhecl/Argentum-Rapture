extends Node3D
## Welcome/Title screen for Argentum Rapture with a live 3D twilight backdrop
## and menu wired to SceneLoader.

@onready var _camera_pivot: Node3D = $CameraPivot
@onready var _ambient_wind: AudioStreamPlayer = $AmbientWind
@onready var _play_btn: Button = $TitleUI/Root/CenterWrap/VBox/MenuPanel/Margin/Buttons/PlayButton
@onready var _open_world_btn: Button = $TitleUI/Root/CenterWrap/VBox/MenuPanel/Margin/Buttons/OpenWorldButton
@onready var _quit_btn: Button = $TitleUI/Root/CenterWrap/VBox/MenuPanel/Margin/Buttons/QuitButton
@onready var _fade_overlay: ColorRect = $TitleUI/FadeOverlay

var _base_pivot_rot: Vector3 = Vector3.ZERO
var _base_pivot_pos: Vector3 = Vector3.ZERO
var _time: float = 0.0
var _transitioning: bool = false


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if _camera_pivot != null:
		_base_pivot_rot = _camera_pivot.rotation
		_base_pivot_pos = _camera_pivot.position

	_configure_menu_buttons()

	if _fade_overlay != null:
		_fade_overlay.color = Color(0.02, 0.02, 0.04, 1.0)
		var tw := create_tween()
		tw.tween_property(_fade_overlay, "color:a", 0.0, 0.65).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


func _process(delta: float) -> void:
	_time += delta
	if _camera_pivot != null:
		_camera_pivot.rotation = _base_pivot_rot + Vector3(
			sin(_time * 0.22) * 0.018,
			sin(_time * 0.14) * 0.085,
			0.0
		)
		_camera_pivot.position = _base_pivot_pos + Vector3(
			sin(_time * 0.18) * 0.45,
			cos(_time * 0.26) * 0.14,
			0.0
		)


func _unhandled_input(event: InputEvent) -> void:
	if _transitioning:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_on_quit_pressed()
			get_viewport().set_input_as_handled()


func _configure_menu_buttons() -> void:
	if _play_btn != null:
		_play_btn.pressed.connect(_on_play_pressed)
		_play_btn.grab_focus()

	if _open_world_btn != null:
		var ow_enabled: bool = false
		var loader: Node = get_node_or_null("/root/SceneLoader")
		if loader != null and loader.has_method("get_world_info"):
			var ow_info: Dictionary = loader.call("get_world_info", "open_world")
			ow_enabled = bool(ow_info.get("enabled", false))
		_open_world_btn.disabled = not ow_enabled
		_open_world_btn.text = "MUNDO ABIERTO  —  Tierras de Argentum" if ow_enabled else "MUNDO ABIERTO  (Próximamente)"
		_open_world_btn.pressed.connect(_on_open_world_pressed)

	if _quit_btn != null:
		_quit_btn.pressed.connect(_on_quit_pressed)


func _on_play_pressed() -> void:
	_start_world_transition("medieval_clearing")


func _on_open_world_pressed() -> void:
	_start_world_transition("open_world")


func _on_quit_pressed() -> void:
	if _transitioning:
		return
	get_tree().quit()


func _start_world_transition(world_id: String) -> void:
	if _transitioning:
		return
	_transitioning = true

	if _play_btn != null:
		_play_btn.disabled = true
	if _open_world_btn != null:
		_open_world_btn.disabled = true
	if _quit_btn != null:
		_quit_btn.disabled = true

	if DisplayServer.get_name() == "headless":
		_trigger_scene_load(world_id)
		return

	var tw := create_tween().set_parallel(true)
	if _fade_overlay != null:
		tw.tween_property(_fade_overlay, "color:a", 1.0, 0.45).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	if _ambient_wind != null:
		tw.tween_property(_ambient_wind, "volume_db", -42.0, 0.45)
	tw.chain().tween_callback(_trigger_scene_load.bind(world_id))


func _trigger_scene_load(world_id: String) -> void:
	var loader: Node = get_node_or_null("/root/SceneLoader")
	if loader != null and loader.has_method("load_world"):
		var ok: bool = bool(loader.call("load_world", world_id))
		if not ok:
			_transitioning = false
			if _play_btn != null:
				_play_btn.disabled = false
			if _quit_btn != null:
				_quit_btn.disabled = false
			if _fade_overlay != null:
				_fade_overlay.color.a = 0.0
	else:
		push_error("SceneLoader autoload not found.")
		_transitioning = false
