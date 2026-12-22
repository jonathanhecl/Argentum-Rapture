extends Node3D
## Hinged cabin door that toggles open/closed when interacted with and highlights on range.

@export var interact_area_path: NodePath = NodePath("../DoorInteractArea")
@export var closed_angle_deg: float = 0.0
@export var open_angle_deg: float = -96.0
@export var swing_duration: float = 0.35
@export var open_prompt: String = "Open Door"
@export var close_prompt: String = "Close Door"
@export var key_label: String = "E"

var is_open: bool = false
var is_highlighted: bool = false

var _tween: Tween = null
var _overlay_mat: ShaderMaterial = null
var _door_meshes: Array[MeshInstance3D] = []
var _interact_area: Area3D = null

const SFX_DOOR_OPEN: AudioStream = preload("res://assets/audio/door_open.wav")
const SFX_DOOR_CLOSE: AudioStream = preload("res://assets/audio/door_close.wav")

@onready var _door_model: Node3D = $DoorModel
@onready var _highlight_border: Node3D = $HighlightBorder
@onready var _door_audio: AudioStreamPlayer3D = $DoorAudio


func _ready() -> void:
	var shader := load("res://assets/shaders/interact_highlight.gdshader") as Shader
	if shader != null:
		_overlay_mat = ShaderMaterial.new()
		_overlay_mat.shader = shader

	_collect_meshes(_door_model)
	if _highlight_border != null:
		_highlight_border.visible = false
	rotation.y = deg_to_rad(closed_angle_deg)

	_interact_area = get_node_or_null(interact_area_path) as Area3D
	if _interact_area != null:
		_interact_area.body_entered.connect(_on_body_entered)
		_interact_area.body_exited.connect(_on_body_exited)


func _collect_meshes(root: Node) -> void:
	if root == null:
		return
	if root is MeshInstance3D:
		_door_meshes.append(root)
	for child in root.get_children():
		_collect_meshes(child)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player") and body.has_method("register_interactable"):
		body.register_interactable(self)


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group("player") and body.has_method("unregister_interactable"):
		body.unregister_interactable(self)


func set_highlighted(active: bool) -> void:
	is_highlighted = active
	if _highlight_border != null:
		_highlight_border.visible = active
	var overlay: Material = _overlay_mat if active else null
	for mesh in _door_meshes:
		mesh.material_overlay = overlay


func get_prompt_text() -> String:
	return close_prompt if is_open else open_prompt


func get_key_label() -> String:
	return key_label


func get_interaction_priority() -> int:
	return 10


func get_interaction_position() -> Vector3:
	if _interact_area != null:
		return Vector3(_interact_area.global_position.x, global_position.y, global_position.z)
	return global_position


func interact(actor: Node3D) -> void:
	if actor != null and actor.get("is_mounted") == true:
		return
	is_open = not is_open
	if _door_audio != null:
		_door_audio.stream = SFX_DOOR_OPEN if is_open else SFX_DOOR_CLOSE
		_door_audio.pitch_scale = randf_range(0.95, 1.05)
		_door_audio.play()
	if _tween != null and _tween.is_valid():
		_tween.kill()
	var target_rad := deg_to_rad(open_angle_deg if is_open else closed_angle_deg)
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_CUBIC)
	_tween.set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "rotation:y", target_rad, swing_duration)
	_tween.finished.connect(_notify_nav_grid)


func _notify_nav_grid() -> void:
	await get_tree().physics_frame
	get_tree().call_group("nav_grid", "refresh_region", global_position, 2.6)
