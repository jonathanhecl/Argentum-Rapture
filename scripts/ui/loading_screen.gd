extends Control
## Loading screen UI overlaid on a high-priority CanvasLayer while SceneLoader
## loads scenes asynchronously or streams initial open-world chunks.

const TIPS: Array[String] = [
	"Modo Oleada es la arena de pruebas por oleadas; Mundo Libre reunirá el gran mundo abierto de Argentum.",
	"Podés cambiar de clase en cualquier momento en Modo Oleada presionando [C].",
	"Cada clase tiene sus propias reglas de equipamiento: Guerrero, Cazador y Mago.",
	"Usá el botón derecho para bloquear con escudo, tensar el arco o canalizar un orbe arcano.",
	"Presioná [Esc] durante la partida para liberar o volver a capturar el cursor.",
]
const TIP_INTERVAL: float = 4.5

@onready var _destination_label: Label = $CanvasLayer/Root/Header/DestinationLabel
@onready var _subtitle_label: Label = $CanvasLayer/Root/Header/SubtitleLabel
@onready var _status_label: Label = $CanvasLayer/Root/BottomMargin/FooterPanel/MarginContainer/VBoxContainer/StatusRow/StatusLabel
@onready var _percent_label: Label = $CanvasLayer/Root/BottomMargin/FooterPanel/MarginContainer/VBoxContainer/StatusRow/PercentLabel
@onready var _progress_bar: ProgressBar = $CanvasLayer/Root/BottomMargin/FooterPanel/MarginContainer/VBoxContainer/ProgressBar
@onready var _tip_label: Label = $CanvasLayer/Root/BottomMargin/FooterPanel/MarginContainer/VBoxContainer/TipLabel
@onready var _error_panel: PanelContainer = $CanvasLayer/Root/ErrorCenter/ErrorPanel
@onready var _error_label: Label = $CanvasLayer/Root/ErrorCenter/ErrorPanel/MarginContainer/VBoxContainer/ErrorLabel
@onready var _back_button: Button = $CanvasLayer/Root/ErrorCenter/ErrorPanel/MarginContainer/VBoxContainer/BackToTitleButton

var _target_progress: float = 0.0
var _display_progress: float = 0.0
var _tip_index: int = 0
var _tip_timer: float = 0.0
var _tip_tween: Tween = null


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if _error_panel != null:
		_error_panel.visible = false
	if _back_button != null:
		_back_button.pressed.connect(_on_back_to_title_pressed)

	if _tip_label != null and not TIPS.is_empty():
		_tip_index = randi() % TIPS.size()
		_tip_label.text = TIPS[_tip_index]

	var loader: Node = get_node_or_null("/root/SceneLoader")
	if loader != null:
		if loader.has_signal("load_progress"):
			loader.load_progress.connect(_on_load_progress)
		if loader.has_signal("load_failed"):
			loader.load_failed.connect(_on_load_failed)
		if loader.has_method("get_current_metadata"):
			var meta: Dictionary = loader.call("get_current_metadata")
			_apply_metadata(meta)
		if loader.has_method("get_current_progress") and loader.has_method("get_current_status"):
			_on_load_progress(
				float(loader.call("get_current_progress")),
				str(loader.call("get_current_status"))
			)
		if loader.has_method("get_last_error"):
			var err_text: String = str(loader.call("get_last_error"))
			if err_text != "":
				_show_error(err_text)


func _process(delta: float) -> void:
	if _target_progress >= 0.99:
		_display_progress = _target_progress
	else:
		_display_progress = move_toward(_display_progress, _target_progress, maxf(delta * 3.0, absf(_target_progress - _display_progress) * delta * 10.0))
	if _progress_bar != null:
		_progress_bar.value = _display_progress * 100.0
	if _percent_label != null:
		_percent_label.text = "%d%%" % int(round(_display_progress * 100.0))

	if _error_panel != null and _error_panel.visible:
		return

	_tip_timer += delta
	if _tip_timer >= TIP_INTERVAL:
		_tip_timer = 0.0
		_cycle_tip()


func _apply_metadata(meta: Dictionary) -> void:
	if _destination_label != null:
		_destination_label.text = str(meta.get("title", "Cargando mundo..."))
	if _subtitle_label != null:
		var sub: String = str(meta.get("subtitle", ""))
		_subtitle_label.text = sub
		_subtitle_label.visible = sub != ""


func _on_load_progress(progress: float, status_text: String) -> void:
	_target_progress = clampf(progress, 0.0, 1.0)
	if _status_label != null:
		_status_label.text = status_text


func _on_load_failed(_target_path: String, error_text: String) -> void:
	_show_error(error_text)


func _show_error(error_text: String) -> void:
	if _error_label != null:
		_error_label.text = error_text
	if _error_panel != null:
		_error_panel.visible = true
	if _back_button != null:
		_back_button.grab_focus()
	if _status_label != null:
		_status_label.text = "No se pudo completar la carga."


func _cycle_tip() -> void:
	if _tip_label == null or TIPS.size() <= 1:
		return
	_tip_index = (_tip_index + 1) % TIPS.size()
	if _tip_tween != null and _tip_tween.is_valid():
		_tip_tween.kill()
	_tip_tween = create_tween()
	_tip_tween.tween_property(_tip_label, "modulate:a", 0.0, 0.25)
	_tip_tween.tween_callback(func() -> void:
		if _tip_label != null:
			_tip_label.text = TIPS[_tip_index]
	)
	_tip_tween.tween_property(_tip_label, "modulate:a", 1.0, 0.35)


func _on_back_to_title_pressed() -> void:
	var loader: Node = get_node_or_null("/root/SceneLoader")
	if loader != null and loader.has_method("return_to_title"):
		loader.call("return_to_title")
