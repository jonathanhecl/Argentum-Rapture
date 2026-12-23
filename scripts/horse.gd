class_name Horse
extends StaticBody3D
## Mountable RPG horse with solid projectile collision, interact highlight, skeletal animations,
## and procedural steering/secondary motion.

const HorseProceduralModifier := preload("res://scripts/horse_procedural_modifier.gd")

@export var mount_prompt: String = "Mount Horse"
@export var dismount_prompt: String = "Dismount Horse"
@export var key_label: String = "E"
@export var horse_model_path: String = "res://assets/models/characters/horse_rpg.glb"
@export var saddle_height: float = 1.578
@export var rider_hip_height: float = 0.74
@export var idle_anim_name: String = "Idle"
@export var walk_anim_name: String = "Walk"
@export var gallop_anim_name: String = "Gallop"
@export var walk_ref_speed: float = 5.5
@export var gallop_ref_speed: float = 12.0

var is_mounted: bool = false
var is_highlighted: bool = false
var _rider: Node3D = null
var _overlay_mat: ShaderMaterial = null
var _horse_meshes: Array[MeshInstance3D] = []
var _bob_time: float = 0.0
var _base_model_y: float = 0.0
var _anim_player: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _proc_modifier: HorseProceduralModifier = null
var _spine_bone_idx: int = -1
var _spine_rest_y: float = 1.37
var _resolved_anims := {"idle": "", "walk": "", "gallop": ""}
var _current_anim: String = ""

var _prev_yaw: float = 0.0
var _has_prev_yaw: bool = false
var _turn_rate: float = 0.0
var _steer_input_angle: float = 0.0
var _rider_vel: Vector3 = Vector3.ZERO
var _rider_grounded: bool = true
var _prev_horiz_speed: float = 0.0
var _bank_roll: float = 0.0
var _body_pitch: float = 0.0
var _live_saddle_bob_y: float = 0.0
var _speed_ratio: float = 0.0

@onready var _model_pivot: Node3D = $ModelPivot
@onready var _interact_area: Area3D = $InteractArea
@onready var _saddle_anchor: Marker3D = $SaddleAnchor


func _ready() -> void:
	add_to_group("horses")
	collision_layer = 1 # LAYER_WORLD: solid for player movement and arrow/magic collisions
	collision_mask = 0

	var shader := load("res://assets/shaders/interact_highlight.gdshader") as Shader
	if shader != null:
		_overlay_mat = ShaderMaterial.new()
		_overlay_mat.shader = shader

	if _model_pivot != null:
		_base_model_y = _model_pivot.position.y
		_ensure_model_loaded()
		_collect_meshes(_model_pivot)
		_setup_animations()

	if _interact_area != null:
		_interact_area.body_entered.connect(_on_body_entered)
		_interact_area.body_exited.connect(_on_body_exited)


func _ensure_model_loaded() -> void:
	if _model_pivot.get_node_or_null("HorseModel") != null:
		return
	if ResourceLoader.exists(horse_model_path):
		var scene := load(horse_model_path) as PackedScene
		if scene != null:
			var inst := scene.instantiate()
			inst.name = "HorseModel"
			_model_pivot.add_child(inst)
			var placeholder := _model_pivot.get_node_or_null("PlaceholderVisual")
			if placeholder != null:
				placeholder.visible = false


func _collect_meshes(root: Node) -> void:
	if root == null:
		return
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		mi.lod_bias = 0.55
		if mi.mesh != null and mi.mesh.get_aabb().get_longest_axis_size() < 0.14:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_horse_meshes.append(mi)
	for child in root.get_children():
		_collect_meshes(child)


func _find_animation_player(root: Node) -> AnimationPlayer:
	if root == null:
		return null
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child in root.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _find_skeleton(root: Node) -> Skeleton3D:
	if root == null:
		return null
	if root is Skeleton3D:
		return root as Skeleton3D
	for child in root.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


func _setup_procedural_modifier() -> void:
	_skeleton = _find_skeleton(_model_pivot)
	if _skeleton == null:
		return
	_spine_bone_idx = _skeleton.find_bone("Spine")
	if _spine_bone_idx >= 0:
		_spine_rest_y = _skeleton.get_bone_global_rest(_spine_bone_idx).origin.y
	var existing := _skeleton.get_node_or_null("HorseProceduralModifier")
	if existing is HorseProceduralModifier:
		_proc_modifier = existing as HorseProceduralModifier
		return
	_proc_modifier = HorseProceduralModifier.new()
	_proc_modifier.name = "HorseProceduralModifier"
	_skeleton.add_child(_proc_modifier)


func _setup_animations() -> void:
	_setup_procedural_modifier()
	_anim_player = _find_animation_player(_model_pivot)
	_resolved_anims = {"idle": "", "walk": "", "gallop": ""}
	_current_anim = ""
	if _anim_player == null:
		return

	var anim_list := _anim_player.get_animation_list()
	_resolved_anims["idle"] = _match_anim_name(anim_list, idle_anim_name, ["idle", "stand", "breath"])
	_resolved_anims["walk"] = _match_anim_name(anim_list, walk_anim_name, ["walk", "trot"])
	_resolved_anims["gallop"] = _match_anim_name(anim_list, gallop_anim_name, ["gallop", "run", "canter"])

	for key in _resolved_anims.keys():
		var anim_name: String = _resolved_anims[key]
		if anim_name.is_empty():
			continue
		var anim := _anim_player.get_animation(anim_name)
		if anim != null:
			anim.loop_mode = Animation.LOOP_LINEAR

	if not String(_resolved_anims["idle"]).is_empty():
		_play_anim(_resolved_anims["idle"], 0.0, 1.0)


func _match_anim_name(anim_list: PackedStringArray, preferred: String, fallbacks: Array[String]) -> String:
	for anim_name in anim_list:
		if anim_name == preferred:
			return anim_name
	for anim_name in anim_list:
		if anim_name.to_lower() == preferred.to_lower():
			return anim_name
	for token in fallbacks:
		for anim_name in anim_list:
			if token in anim_name.to_lower():
				return anim_name
	return ""


func _play_anim(anim_name: String, blend: float, speed_scale: float) -> void:
	if _anim_player == null or anim_name.is_empty():
		return
	if _current_anim != anim_name:
		_current_anim = anim_name
		_anim_player.play(anim_name, blend)
	_anim_player.speed_scale = speed_scale


func has_skeletal_animations() -> bool:
	return _anim_player != null and (
		not String(_resolved_anims["idle"]).is_empty()
		or not String(_resolved_anims["walk"]).is_empty()
		or not String(_resolved_anims["gallop"]).is_empty()
	)


func set_rider_motion(steer_angle: float, rider_velocity: Vector3, grounded: bool) -> void:
	_steer_input_angle = steer_angle
	_rider_vel = rider_velocity
	_rider_grounded = grounded


func get_saddle_motion() -> Dictionary:
	return {
		"bob_y": _live_saddle_bob_y,
		"bank_roll": _bank_roll,
		"pitch": _body_pitch,
		"turn_rate": _turn_rate,
		"steer_yaw": _proc_modifier.get_current_head_yaw() if _proc_modifier != null else 0.0,
		"speed_ratio": _speed_ratio,
	}


func _physics_process(delta: float) -> void:
	if _model_pivot == null:
		return

	var dt := maxf(delta, 0.0001)
	if _has_prev_yaw:
		var inst_turn := clampf(angle_difference(_prev_yaw, rotation.y) / dt, -4.5, 4.5)
		_turn_rate = lerpf(_turn_rate, inst_turn, 1.0 - exp(-10.0 * dt))
	else:
		_has_prev_yaw = true
	_prev_yaw = rotation.y

	var horiz_speed: float = 0.0
	if is_mounted and _rider != null and is_instance_valid(_rider):
		var vel_v: Variant = _rider.get("velocity")
		if vel_v is Vector3:
			var vel := vel_v as Vector3
			horiz_speed = Vector2(vel.x, vel.z).length()
		elif _rider_vel.length_squared() > 0.0:
			horiz_speed = Vector2(_rider_vel.x, _rider_vel.z).length()
	else:
		_steer_input_angle = 0.0
		_rider_vel = Vector3.ZERO
		_rider_grounded = true

	_speed_ratio = clampf(horiz_speed / maxf(gallop_ref_speed, 0.1), 0.0, 1.0)
	var accel_delta := (horiz_speed - _prev_horiz_speed) / dt
	_prev_horiz_speed = horiz_speed

	var steer_yaw := clampf(_turn_rate * 0.16 + _steer_input_angle * 0.42, -0.62, 0.62) if is_mounted else 0.0
	if _proc_modifier != null:
		_proc_modifier.target_steer_yaw = steer_yaw
		_proc_modifier.speed_ratio = _speed_ratio
		_proc_modifier.is_mounted = is_mounted
		_proc_modifier.is_grounded = _rider_grounded
		_proc_modifier.vertical_vel = _rider_vel.y
		_proc_modifier.accel_delta = accel_delta

	var target_bank := clampf(_turn_rate * 0.045 * clampf(_speed_ratio * 1.4, 0.0, 1.0), -0.12, 0.12) if is_mounted else 0.0
	_bank_roll = lerpf(_bank_roll, target_bank, 1.0 - exp(-8.0 * dt))
	_model_pivot.rotation.z = _bank_roll

	var target_pitch := 0.0
	if is_mounted:
		if not _rider_grounded:
			target_pitch = clampf(_rider_vel.y * 0.028, -0.14, 0.16)
		else:
			target_pitch = clampf(accel_delta * 0.004, -0.045, 0.045)
	_body_pitch = lerpf(_body_pitch, target_pitch, 1.0 - exp(-7.5 * dt))
	_model_pivot.rotation.x = _body_pitch

	if has_skeletal_animations():
		_model_pivot.position.y = move_toward(_model_pivot.position.y, _base_model_y, delta * 4.0)
		_update_skeletal_animation(horiz_speed)
	else:
		if is_mounted and horiz_speed > 0.5:
			_bob_time += delta * lerpf(6.0, 12.5, clampf(horiz_speed / 13.5, 0.0, 1.0))
			_model_pivot.position.y = _base_model_y + absf(sin(_bob_time)) * 0.06
		else:
			_model_pivot.position.y = move_toward(_model_pivot.position.y, _base_model_y, delta * 2.0)

	if _skeleton != null and _spine_bone_idx >= 0:
		var raw_dy := clampf(_skeleton.get_bone_global_pose(_spine_bone_idx).origin.y - _spine_rest_y, -0.10, 0.10)
		_live_saddle_bob_y = lerpf(_live_saddle_bob_y, raw_dy, 1.0 - exp(-18.0 * dt))
	else:
		_live_saddle_bob_y = lerpf(_live_saddle_bob_y, _model_pivot.position.y - _base_model_y, 1.0 - exp(-18.0 * dt))


func _update_skeletal_animation(horiz_speed: float) -> void:
	var idle_name: String = _resolved_anims["idle"]
	var walk_name: String = _resolved_anims["walk"]
	var gallop_name: String = _resolved_anims["gallop"]

	if horiz_speed < 0.35:
		if not idle_name.is_empty():
			_play_anim(idle_name, 0.22, 1.0)
		elif _anim_player != null and not _current_anim.is_empty():
			_anim_player.speed_scale = 0.0
		return

	var use_gallop := (horiz_speed >= 9.2 or walk_name.is_empty()) and not gallop_name.is_empty()
	if use_gallop:
		var gallop_scale := clampf(horiz_speed / maxf(gallop_ref_speed, 0.1), 0.72, 1.55)
		_play_anim(gallop_name, 0.18, gallop_scale)
	elif not walk_name.is_empty():
		var walk_scale := clampf(horiz_speed / maxf(walk_ref_speed, 0.1), 0.55, 1.85)
		_play_anim(walk_name, 0.18, walk_scale)
	elif not idle_name.is_empty():
		_play_anim(idle_name, 0.22, 1.0)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player") and body.has_method("register_interactable"):
		body.register_interactable(self)


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group("player") and body.has_method("unregister_interactable"):
		body.unregister_interactable(self)


func set_highlighted(active: bool) -> void:
	is_highlighted = active
	var overlay: Material = _overlay_mat if (active and not is_mounted) else null
	for mesh in _horse_meshes:
		if is_instance_valid(mesh):
			mesh.material_overlay = overlay


func get_prompt_text() -> String:
	return dismount_prompt if is_mounted else mount_prompt


func get_prompt_text_for(actor: Node3D) -> String:
	if is_mounted and actor == _rider:
		return dismount_prompt
	return mount_prompt


func get_key_label() -> String:
	return key_label


func get_interaction_priority() -> int:
	return 20


func get_interaction_position() -> Vector3:
	return global_position


func interact(actor: Node3D) -> void:
	if actor != null and actor.has_method("toggle_mount"):
		actor.toggle_mount(self)


func set_mounted(active: bool, rider: Node3D = null) -> void:
	is_mounted = active
	_rider = rider
	if active:
		set_highlighted(false)
	else:
		_steer_input_angle = 0.0
		_rider_vel = Vector3.ZERO
		_rider_grounded = true


func get_rider() -> Node3D:
	if is_mounted and _rider != null and is_instance_valid(_rider):
		return _rider
	return null


func get_saddle_surface_y() -> float:
	if _saddle_anchor != null:
		return _saddle_anchor.position.y
	return saddle_height


func get_saddle_height() -> float:
	return maxf(0.0, get_saddle_surface_y() - rider_hip_height)


func get_current_animation() -> String:
	return _current_anim


func get_resolved_animations() -> Dictionary:
	return _resolved_anims.duplicate()
