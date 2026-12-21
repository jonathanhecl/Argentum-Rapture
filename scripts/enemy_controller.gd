extends CharacterBody3D
## Enemy warrior AI with A* obstacle navigation, archetype war cries, blood splatter, and melee combat.

signal died(enemy: Node3D, armor_set_id: String, drop_pos: Vector3)

const SFX_SWINGS: Array[AudioStream] = [
	preload("res://assets/audio/sword_swing_1.wav"),
	preload("res://assets/audio/sword_swing_2.wav"),
]
const SFX_WAR_CRIES: Array[AudioStream] = [
	preload("res://assets/audio/war_cry_1.wav"),
	preload("res://assets/audio/war_cry_2.wav"),
	preload("res://assets/audio/war_cry_3.wav"),
]
const SFX_HIT := preload("res://assets/audio/hit_impact.wav")
const SFX_DEATH := preload("res://assets/audio/enemy_death.wav")
const BLOOD_SCENE: PackedScene = preload("res://scenes/effects/blood_splatter.tscn")
const APOCALIPSIS_SCENE: PackedScene = preload("res://scenes/effects/apocalipsis_vfx.tscn")
const WALL_AVOIDANCE_SCRIPT := preload("res://scripts/npc_wall_avoidance_modifier.gd")
const ENEMY_PROJECTILE_SCRIPT := preload("res://scripts/enemy_projectile.gd")
const SFX_BOW_DRAW := preload("res://assets/audio/bow_draw.wav")
const SFX_BOW_RELEASE := preload("res://assets/audio/bow_release.wav")
const SFX_MAGIC_CHARGE := preload("res://assets/audio/magic_charge.wav")
const SFX_MAGIC_CAST := preload("res://assets/audio/magic_cast.wav")

const ARCHETYPES := {
	"raider": {
		"scene": "res://assets/models/characters/enemy_raider.glb",
		"armor_set_id": "raider",
		"max_health": 70,
		"move_speed": 3.4,
		"attack_damage": 12,
		"attack_cooldown": 1.35,
		"model_scale": 0.88,
		"war_cry_pitch": 1.12,
		"combat_role": "melee",
	},
	"paladin": {
		"scene": "res://assets/models/characters/enemy_paladin.glb",
		"armor_set_id": "paladin",
		"max_health": 100,
		"move_speed": 3.0,
		"attack_damage": 16,
		"attack_cooldown": 1.55,
		"model_scale": 0.90,
		"war_cry_pitch": 0.98,
		"combat_role": "melee",
	},
	"blackguard": {
		"scene": "res://assets/models/characters/enemy_blackguard.glb",
		"armor_set_id": "blackguard",
		"max_health": 135,
		"move_speed": 2.75,
		"attack_damage": 22,
		"attack_cooldown": 1.75,
		"model_scale": 0.94,
		"war_cry_pitch": 0.82,
		"combat_role": "melee",
	},
	"archer": {
		"scene": "res://assets/models/characters/char_archer.glb",
		"armor_set_id": "hunter",
		"max_health": 58,
		"move_speed": 3.55,
		"attack_damage": 14,
		"attack_cooldown": 2.05,
		"model_scale": 0.88,
		"war_cry_pitch": 1.18,
		"combat_role": "archer",
		"preferred_min_dist": 6.8,
		"preferred_max_dist": 14.5,
		"ranged_charge_time": 0.78,
	},
	"mage": {
		"scene": "res://assets/models/characters/char_mage.glb",
		"armor_set_id": "mage",
		"max_health": 52,
		"move_speed": 3.15,
		"attack_damage": 18,
		"attack_cooldown": 2.35,
		"model_scale": 0.89,
		"war_cry_pitch": 0.90,
		"combat_role": "mage",
		"preferred_min_dist": 7.8,
		"preferred_max_dist": 17.5,
		"ranged_charge_time": 0.92,
	},
}

@export var archetype_id: String = "raider"
@export var gravity: float = 18.0
@export var attack_range: float = 1.95
@export var hit_reach: float = 2.40
@export var turn_speed: float = 9.0

var armor_set_id: String = "raider"
var max_health: int = 70
var health: int = 70
var move_speed: float = 3.4
var attack_damage: int = 12
var attack_cooldown_duration: float = 1.35
var war_cry_pitch: float = 1.0
var combat_role: String = "melee"
var preferred_min_dist: float = 0.0
var preferred_max_dist: float = 0.0
var ranged_charge_time: float = 0.8
var is_dead: bool = false

var _is_charging_ranged: bool = false
var _ranged_charge_timer: float = 0.0
var _strafe_sign: float = 1.0
var _strafe_flip_timer: float = 2.0
var _hand_l_attach: BoneAttachment3D = null
var _hand_r_attach: BoneAttachment3D = null
var _ranged_preview_node: Node3D = null

var _anim_player: AnimationPlayer = null
var _current_anim: String = ""
var _is_attacking: bool = false
var _attack_cd: float = 0.0
var _hit_pending: bool = false
var _hit_timer: float = 0.0
var _flash_timer: float = 0.0
var _meshes: Array[MeshInstance3D] = []
var _flash_mat: StandardMaterial3D = null

var _nav_path: PackedVector3Array = PackedVector3Array()
var _nav_idx: int = 0
var _repath_timer: float = 0.0
var _last_path_target: Vector3 = Vector3.ZERO
var _last_progress_pos: Vector3 = Vector3.ZERO
var _stuck_timer: float = 0.0
var _wall_modifier: WALL_AVOIDANCE_SCRIPT = null
var _path_reachable: bool = true

@onready var _model_pivot: Node3D = $ModelPivot
@onready var _health_bar: Node3D = $HealthBar
@onready var _hp_fill: MeshInstance3D = $HealthBar/Fill
@onready var _enemy_audio: AudioStreamPlayer3D = $EnemyAudio
@onready var _voice_audio: AudioStreamPlayer3D = $VoiceAudio


func _ready() -> void:
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.albedo_color = Color(1.0, 0.22, 0.18, 0.75)
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_last_progress_pos = global_position
	setup_archetype(archetype_id)


func setup_archetype(id: String) -> void:
	archetype_id = id if ARCHETYPES.has(id) else "raider"
	var cfg: Dictionary = ARCHETYPES[archetype_id]
	armor_set_id = cfg["armor_set_id"]
	max_health = cfg["max_health"]
	health = max_health
	move_speed = cfg["move_speed"]
	attack_damage = cfg["attack_damage"]
	attack_cooldown_duration = cfg["attack_cooldown"]
	war_cry_pitch = cfg.get("war_cry_pitch", 1.0)
	combat_role = String(cfg.get("combat_role", "melee"))
	preferred_min_dist = float(cfg.get("preferred_min_dist", 0.0))
	preferred_max_dist = float(cfg.get("preferred_max_dist", 0.0))
	ranged_charge_time = float(cfg.get("ranged_charge_time", 0.8))
	_strafe_sign = 1.0 if randf() >= 0.5 else -1.0
	_strafe_flip_timer = randf_range(1.6, 2.8)

	if _model_pivot == null:
		return
	for c in _model_pivot.get_children():
		c.queue_free()
	_meshes.clear()
	_anim_player = null
	_current_anim = ""
	_wall_modifier = null

	var s: float = cfg["model_scale"]
	_model_pivot.scale = Vector3(s, s, s)

	var ps := load(cfg["scene"]) as PackedScene
	if ps != null:
		var inst := ps.instantiate() as Node3D
		inst.rotation = Vector3(0.0, PI, 0.0)
		_model_pivot.add_child(inst)
		_collect_meshes(inst)
		var skel := _find_skeleton(inst)
		if skel != null:
			var weapon_mesh := _find_mesh_by_substring(inst, "Weapon")
			var shield_mesh := _find_mesh_by_substring(inst, "Shield")
			_wall_modifier = WALL_AVOIDANCE_SCRIPT.new()
			skel.add_child(_wall_modifier)
			_wall_modifier.setup(self, skel, weapon_mesh, shield_mesh)
			if combat_role != "melee":
				_setup_ranged_attachments(skel)
		if combat_role != "melee":
			_setup_ranged_charge_visual()
		_anim_player = _find_animation_player(inst)
		if _anim_player != null:
			_configure_animations()
			if not _anim_player.animation_finished.is_connected(_on_animation_finished):
				_anim_player.animation_finished.connect(_on_animation_finished)
			_play_anim("Idle", 0.0)

	_update_health_bar()


func _collect_meshes(root: Node) -> void:
	if root == null:
		return
	if root is MeshInstance3D:
		_meshes.append(root)
	for c in root.get_children():
		_collect_meshes(c)


func _find_animation_player(root: Node) -> AnimationPlayer:
	if root == null:
		return null
	if root is AnimationPlayer:
		return root
	for c in root.get_children():
		var found := _find_animation_player(c)
		if found != null:
			return found
	return null


func _find_skeleton(root: Node) -> Skeleton3D:
	if root == null:
		return null
	if root is Skeleton3D:
		return root
	for c in root.get_children():
		var found := _find_skeleton(c)
		if found != null:
			return found
	return null


func _find_mesh_by_substring(root: Node, sub: String) -> MeshInstance3D:
	if root == null:
		return null
	if root is MeshInstance3D and sub in root.name:
		return root
	for c in root.get_children():
		var found := _find_mesh_by_substring(c, sub)
		if found != null:
			return found
	return null


func _configure_animations() -> void:
	if _anim_player == null:
		return
	for loop_name in ["Idle", "Walk", "Run"]:
		if _anim_player.has_animation(loop_name):
			_anim_player.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
	for once_name in ["Attack", "Death", "Jump", "BowBash", "BowDraw", "BowRelease", "BowAttack", "MageCharge", "MageCast"]:
		if _anim_player.has_animation(once_name):
			_anim_player.get_animation(once_name).loop_mode = Animation.LOOP_NONE


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta

	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			for m in _meshes:
				if is_instance_valid(m):
					m.material_overlay = null

	if _health_bar != null and _health_bar.visible:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			_health_bar.look_at(cam.global_position, Vector3.UP)

	if is_dead:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
		move_and_slide()
		return

	if _attack_cd > 0.0:
		_attack_cd -= delta

	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
		move_and_slide()
		_play_anim("Idle", 0.16)
		return

	var to_player := player.global_position - global_position
	var flat_dir := Vector3(to_player.x, 0.0, to_player.z)
	var dist := flat_dir.length()
	var dir_norm := flat_dir / maxf(dist, 0.001)

	var clear_los: bool = _has_clear_attack_path(player)

	if _hit_pending:
		_hit_timer -= delta
		if _hit_timer <= 0.0:
			_hit_pending = false
			if dist <= hit_reach and clear_los and not _is_weapon_wall_blocked() and player.has_method("take_damage"):
				player.take_damage(attack_damage, dir_norm)

	if combat_role != "melee":
		_process_ranged_ai(delta, player, dist, dir_norm)
		move_and_slide()
		return

	if _is_attacking:
		velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
		_face_direction(dir_norm, delta)
		if not clear_los or _is_weapon_wall_blocked():
			_hit_pending = false
			_is_attacking = false
			_attack_cd = maxf(_attack_cd, 0.55)
			_play_anim("Idle", 0.14)
	elif dist <= attack_range and clear_los and _has_weapon_swing_clearance(dir_norm, dist):
		velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
		_face_direction(dir_norm, delta)
		if _attack_cd <= 0.0:
			_start_attack()
		else:
			_play_anim("Idle", 0.16)
	else:
		var steer_dir: Vector3 = _compute_chase_steer_dir(player.global_position, dir_norm, delta)
		if steer_dir.length_squared() < 0.01:
			velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
			_face_direction(dir_norm, delta)
			_play_anim("Idle", 0.16)
		else:
			_face_direction(steer_dir, delta)
			velocity.x = move_toward(velocity.x, steer_dir.x * move_speed, 13.0 * delta)
			velocity.z = move_toward(velocity.z, steer_dir.z * move_speed, 13.0 * delta)
			_play_anim("Run" if move_speed >= 3.1 else "Walk", 0.16)

	move_and_slide()


func _face_direction(dir_xz: Vector3, delta: float) -> void:
	if Vector2(dir_xz.x, dir_xz.z).length() > 0.05:
		var target_yaw: float = atan2(-dir_xz.x, -dir_xz.z)
		_model_pivot.rotation.y = lerp_angle(_model_pivot.rotation.y, target_yaw, minf(1.0, turn_speed * delta))


func _compute_chase_steer_dir(target_pos: Vector3, fallback_dir: Vector3, delta: float) -> Vector3:
	_repath_timer -= delta
	var moved_sq: float = Vector2(global_position.x - _last_progress_pos.x, global_position.z - _last_progress_pos.z).length_squared()
	if moved_sq < 0.008:
		_stuck_timer += delta
	else:
		_stuck_timer = 0.0
		_last_progress_pos = global_position

	var need_repath: bool = _repath_timer <= 0.0 or _nav_idx >= _nav_path.size()
	if not need_repath and _last_path_target.distance_to(target_pos) > 1.2:
		need_repath = true
	if _stuck_timer >= 0.42:
		need_repath = true

	var nav_grid: Node = get_tree().get_first_node_in_group("nav_grid")
	if need_repath and nav_grid != null:
		if nav_grid.has_method("find_path_info"):
			var info: Dictionary = nav_grid.find_path_info(global_position, target_pos)
			_nav_path = info.get("path", PackedVector3Array())
			_path_reachable = bool(info.get("reachable", true))
		elif nav_grid.has_method("find_path"):
			_nav_path = nav_grid.find_path(global_position, target_pos)
			_path_reachable = true
		_nav_idx = 0
		_repath_timer = 0.45
		_last_path_target = target_pos

	while _nav_idx < _nav_path.size():
		var wp: Vector3 = _nav_path[_nav_idx]
		var to_wp: Vector2 = Vector2(wp.x - global_position.x, wp.z - global_position.z)
		if to_wp.length() <= 0.42 and _nav_idx < _nav_path.size() - 1:
			_nav_idx += 1
		else:
			break

	if not _path_reachable:
		if _nav_path.is_empty():
			return Vector3.ZERO
		if _nav_idx >= _nav_path.size() - 1:
			var final_wp: Vector3 = _nav_path[_nav_path.size() - 1]
			var dist_to_hold: float = Vector2(final_wp.x - global_position.x, final_wp.z - global_position.z).length()
			if dist_to_hold <= 0.55:
				return Vector3.ZERO

	var desired_dir: Vector3 = fallback_dir
	if _nav_idx < _nav_path.size():
		var wp_now: Vector3 = _nav_path[_nav_idx]
		var delta_wp: Vector3 = Vector3(wp_now.x - global_position.x, 0.0, wp_now.z - global_position.z)
		if delta_wp.length_squared() > 0.002:
			desired_dir = delta_wp.normalized()

	# Soft lateral separation from fellow living enemies
	var sep: Vector3 = Vector3.ZERO
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == self or not (other is Node3D) or other.get("is_dead") == true:
			continue
		var diff: Vector3 = global_position - (other as Node3D).global_position
		diff.y = 0.0
		var d: float = diff.length()
		if d > 0.001 and d < 1.10:
			sep += (diff / d) * ((1.10 - d) / 1.10) * 0.65

	if is_on_wall():
		var wn: Vector3 = get_wall_normal()
		wn.y = 0.0
		if wn.length_squared() > 0.01:
			var wn_norm: Vector3 = wn.normalized()
			var slid: Vector3 = desired_dir.slide(wn_norm) + wn_norm * 0.25
			slid.y = 0.0
			if slid.length_squared() > 0.002:
				desired_dir = slid.normalized()
		_stuck_timer = 0.0
	elif _stuck_timer >= 0.42:
		var tangent: Vector3 = Vector3(-desired_dir.z, 0.0, desired_dir.x)
		desired_dir = (desired_dir * 0.65 + tangent * 0.60).normalized()
		_stuck_timer = 0.0

	var combined: Vector3 = desired_dir + sep
	combined.y = 0.0
	if combined.length_squared() > 0.001:
		return combined.normalized()
	return desired_dir


func _is_weapon_wall_blocked() -> bool:
	return _wall_modifier != null and _wall_modifier.weapon_blocked_this_frame


func _has_clear_attack_path(target: Node3D) -> bool:
	if target == null:
		return false
	if absf(target.global_position.y - global_position.y) > 1.6:
		return false
	var world := get_world_3d()
	if world == null:
		return true
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if space_state == null:
		return true

	var flat := Vector3(target.global_position.x - global_position.x, 0.0, target.global_position.z - global_position.z)
	if flat.length_squared() < 0.001:
		return true
	var dir_xz: Vector3 = flat.normalized()
	var right_xz: Vector3 = dir_xz.cross(Vector3.UP).normalized()
	var exclude: Array[RID] = [get_rid()]

	var rays: Array[Array] = [
		[global_position + Vector3(0.0, 1.05, 0.0), target.global_position + Vector3(0.0, 1.05, 0.0)],
		[global_position + Vector3(0.0, 0.78, 0.0), target.global_position + Vector3(0.0, 0.78, 0.0)],
		[global_position + right_xz * 0.28 + Vector3(0.0, 1.00, 0.0), target.global_position + Vector3(0.0, 1.00, 0.0)],
	]
	for r in rays:
		if not _ray_hits_obstacle(space_state, r[0], r[1], exclude, false).is_empty():
			return false
	return true


func _has_weapon_swing_clearance(dir_xz: Vector3, target_dist: float) -> bool:
	var world := get_world_3d()
	if world == null:
		return true
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if space_state == null:
		return true

	var max_len: float = minf(0.95, maxf(0.45, target_dist - 0.15))
	var right_xz: Vector3 = dir_xz.cross(Vector3.UP).normalized()
	var origin: Vector3 = global_position + Vector3(0.0, 1.05, 0.0)
	var exclude: Array[RID] = [get_rid()]

	for probe_dir in [dir_xz, (dir_xz * 0.85 + right_xz * 0.52).normalized()]:
		if not _ray_hits_obstacle(space_state, origin, origin + probe_dir * max_len, exclude, true).is_empty():
			return false
	return true


func _ray_hits_obstacle(
	space_state: PhysicsDirectSpaceState3D,
	from_pt: Vector3,
	to_pt: Vector3,
	exclude: Array[RID],
	ignore_floors: bool
) -> Dictionary:
	if from_pt.distance_squared_to(to_pt) < 0.0001:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from_pt, to_pt, 1, exclude)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.hit_from_inside = true
	var hit: Dictionary = space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	if ignore_floors and absf(hit.get("normal", Vector3.UP).y) >= 0.7:
		return {}
	return hit


func _start_attack() -> void:
	_is_attacking = true
	_attack_cd = attack_cooldown_duration
	_hit_pending = true
	_hit_timer = 0.28
	_play_anim("Attack", 0.08)
	if _enemy_audio != null and not SFX_SWINGS.is_empty():
		_enemy_audio.stream = SFX_SWINGS[randi() % SFX_SWINGS.size()]
		_enemy_audio.pitch_scale = randf_range(0.88, 1.02)
		_enemy_audio.play()
	if _voice_audio != null and not SFX_WAR_CRIES.is_empty():
		_voice_audio.stream = SFX_WAR_CRIES[randi() % SFX_WAR_CRIES.size()]
		_voice_audio.pitch_scale = war_cry_pitch * randf_range(0.95, 1.05)
		_voice_audio.play()


func take_damage(amount: int, knockback_dir: Vector3, play_hit_sfx: bool = true) -> void:
	if is_dead:
		return
	health = maxi(0, health - amount)
	_update_health_bar()

	velocity.x += knockback_dir.x * 4.5
	velocity.z += knockback_dir.z * 4.5

	_flash_timer = 0.14
	for m in _meshes:
		if is_instance_valid(m):
			m.material_overlay = _flash_mat

	_spawn_blood(knockback_dir, health <= 0, health <= 0)

	if health <= 0:
		_die()
	elif play_hit_sfx and _enemy_audio != null:
		_enemy_audio.stream = SFX_HIT
		_enemy_audio.pitch_scale = randf_range(0.92, 1.08)
		_enemy_audio.play()


func _spawn_blood(hit_dir: Vector3, heavy: bool, spawn_pool: bool) -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var fx := BLOOD_SCENE.instantiate() as Node3D
	host.add_child(fx)
	fx.global_position = global_position + Vector3(0.0, 1.12, 0.0)
	if fx.has_method("emit_burst"):
		fx.emit_burst(hit_dir, heavy, spawn_pool)


func _die() -> void:
	is_dead = true
	_is_attacking = false
	_hit_pending = false
	_cancel_ranged_charge()
	collision_layer = 0
	if _health_bar != null:
		_health_bar.visible = false
	_play_anim("Death", 0.08)
	_spawn_apocalipsis()
	if _enemy_audio != null:
		_enemy_audio.stream = SFX_DEATH
		_enemy_audio.pitch_scale = randf_range(0.94, 1.04)
		_enemy_audio.play()
	died.emit(self, armor_set_id, global_position)
	get_tree().create_timer(1.6).timeout.connect(queue_free)


func _spawn_apocalipsis() -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var fx := APOCALIPSIS_SCENE.instantiate() as Node3D
	if fx == null:
		return
	fx.position = global_position
	host.add_child(fx)
	fx.global_position = global_position
	if fx.has_method("align_to_spawn"):
		fx.align_to_spawn()


func _update_health_bar() -> void:
	if _hp_fill == null:
		return
	var ratio := clampf(float(health) / float(maxi(1, max_health)), 0.0, 1.0)
	_hp_fill.scale.x = maxf(0.01, ratio)
	_hp_fill.position.x = -0.45 * (1.0 - ratio)


func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name in [&"Attack", &"BowBash", &"BowRelease", &"BowAttack", &"MageCast"]:
		_is_attacking = false
		_current_anim = ""


func _play_anim(anim_name: String, blend: float) -> void:
	if _anim_player == null or _current_anim == anim_name:
		return
	if not _anim_player.has_animation(anim_name):
		return
	_current_anim = anim_name
	_anim_player.play(anim_name, blend)


func _setup_ranged_attachments(skel: Skeleton3D) -> void:
	var idx_l: int = skel.find_bone("Hand.L")
	if idx_l >= 0:
		_hand_l_attach = BoneAttachment3D.new()
		_hand_l_attach.name = "RangedHandL"
		_hand_l_attach.bone_name = "Hand.L"
		skel.add_child(_hand_l_attach)
	var idx_r: int = skel.find_bone("Hand.R")
	if idx_r >= 0:
		_hand_r_attach = BoneAttachment3D.new()
		_hand_r_attach.name = "RangedHandR"
		_hand_r_attach.bone_name = "Hand.R"
		skel.add_child(_hand_r_attach)


func _setup_ranged_charge_visual() -> void:
	if _ranged_preview_node != null and is_instance_valid(_ranged_preview_node):
		_ranged_preview_node.queue_free()
	var holder := Node3D.new()
	holder.name = "RangedChargePreview"
	holder.visible = false
	add_child(holder)
	_ranged_preview_node = holder

	if combat_role == "archer":
		var shaft := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.011
		cyl.bottom_radius = 0.012
		cyl.height = 0.72
		cyl.radial_segments = 8
		shaft.mesh = cyl
		shaft.rotation.x = deg_to_rad(90.0)
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.18, 0.11, 0.09)
		smat.roughness = 0.72
		shaft.material_override = smat
		holder.add_child(shaft)

		var tip := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.001
		cone.bottom_radius = 0.028
		cone.height = 0.13
		cone.radial_segments = 4
		tip.mesh = cone
		tip.rotation.x = deg_to_rad(-90.0)
		tip.position = Vector3(0.0, 0.0, -0.40)
		var tmat := StandardMaterial3D.new()
		tmat.albedo_color = Color(0.84, 0.86, 0.90)
		tmat.metallic = 0.92
		tmat.roughness = 0.24
		tip.material_override = tmat
		holder.add_child(tip)

		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(0.88, 0.18, 0.14)
		fmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		for i in range(3):
			var vane := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(0.004, 0.045, 0.11)
			vane.mesh = box
			var ang: float = float(i) * (TAU / 3.0)
			vane.position = Vector3(sin(ang) * 0.014, cos(ang) * 0.014, 0.29)
			vane.rotation.z = -ang
			vane.material_override = fmat
			holder.add_child(vane)
	else:
		var orb := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.13
		sphere.height = 0.26
		orb.mesh = sphere
		var omat := StandardMaterial3D.new()
		omat.albedo_color = Color(0.94, 0.44, 1.0)
		omat.emission_enabled = true
		omat.emission = Color(0.80, 0.22, 1.0)
		omat.emission_energy_multiplier = 3.2
		orb.material_override = omat
		holder.add_child(orb)

		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.17
		torus.outer_radius = 0.21
		ring.mesh = torus
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color(1.0, 0.56, 0.96, 0.85)
		rmat.emission_enabled = true
		rmat.emission = Color(0.88, 0.30, 1.0)
		rmat.emission_energy_multiplier = 2.2
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring.material_override = rmat
		holder.add_child(ring)


func _process_ranged_ai(delta: float, player: Node3D, dist: float, dir_norm: Vector3) -> void:
	_strafe_flip_timer -= delta
	if _strafe_flip_timer <= 0.0:
		_strafe_flip_timer = randf_range(1.7, 3.0)
		_strafe_sign = -_strafe_sign

	var clear_ranged_los: bool = _has_clear_ranged_los(player)

	if _is_attacking:
		velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
		_face_direction(dir_norm, delta)
		return

	if _is_charging_ranged:
		velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
		_face_direction(dir_norm, delta)
		if not clear_ranged_los:
			_cancel_ranged_charge()
			_attack_cd = maxf(_attack_cd, 0.35)
			_play_anim("Idle", 0.14)
			return
		if combat_role == "archer" and dist <= 2.1:
			_cancel_ranged_charge()
			if _attack_cd <= 0.0:
				_start_archer_bash()
			else:
				_play_anim("Idle", 0.12)
			return
		_ranged_charge_timer += delta
		_update_ranged_charge_visual(player)
		if _ranged_charge_timer >= ranged_charge_time:
			_fire_ranged_projectile(player, dist, dir_norm)
		return

	# Defensive bash only when archer is cornered at very close range
	if combat_role == "archer" and dist <= 2.15 and clear_ranged_los:
		var escape_dir: Vector3 = _pick_kite_dir(dir_norm)
		if escape_dir.length_squared() < 0.01 or dist <= 1.70:
			velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
			_face_direction(dir_norm, delta)
			if _attack_cd <= 0.0:
				_start_archer_bash()
			else:
				_play_anim("Idle", 0.14)
			return

	# Too close: kite away from player while scanning for clear retreat paths
	if dist < preferred_min_dist:
		var kite_dir: Vector3 = _pick_kite_dir(dir_norm)
		if kite_dir.length_squared() > 0.01:
			_face_direction(dir_norm if dist < 4.2 else kite_dir, delta)
			velocity.x = move_toward(velocity.x, kite_dir.x * move_speed, 13.0 * delta)
			velocity.z = move_toward(velocity.z, kite_dir.z * move_speed, 13.0 * delta)
			_play_anim("Run" if move_speed >= 3.3 else "Walk", 0.15)
			return
		# Backed into a corner/wall: hold ground and fire if possible
		velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
		_face_direction(dir_norm, delta)
		if clear_ranged_los and _attack_cd <= 0.0:
			_start_ranged_charge(player)
		else:
			_play_anim("Idle", 0.14)
		return

	# Optimal combat band with unobstructed sightline
	if dist <= preferred_max_dist and clear_ranged_los:
		if _attack_cd <= 0.0:
			velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
			_face_direction(dir_norm, delta)
			_start_ranged_charge(player)
		else:
			var strafe_dir: Vector3 = _pick_strafe_dir(dir_norm)
			if strafe_dir.length_squared() > 0.01:
				_face_direction(dir_norm, delta)
				var strafe_speed: float = move_speed * 0.68
				velocity.x = move_toward(velocity.x, strafe_dir.x * strafe_speed, 12.0 * delta)
				velocity.z = move_toward(velocity.z, strafe_dir.z * strafe_speed, 12.0 * delta)
				_play_anim("Walk", 0.16)
			else:
				velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
				velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
				_face_direction(dir_norm, delta)
				_play_anim("Idle", 0.16)
		return

	# Too far or LOS blocked: navigate toward firing lane using A* steering
	var steer_dir: Vector3 = _compute_chase_steer_dir(player.global_position, dir_norm, delta)
	if steer_dir.length_squared() < 0.01:
		velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
		_face_direction(dir_norm, delta)
		_play_anim("Idle", 0.16)
	else:
		_face_direction(steer_dir, delta)
		velocity.x = move_toward(velocity.x, steer_dir.x * move_speed, 13.0 * delta)
		velocity.z = move_toward(velocity.z, steer_dir.z * move_speed, 13.0 * delta)
		_play_anim("Run" if move_speed >= 3.3 else "Walk", 0.16)


func _has_clear_ranged_los(player: Node3D) -> bool:
	var space_state := get_world_3d().direct_space_state
	var origin: Vector3 = global_position + Vector3(0.0, 1.38, 0.0)
	var target: Vector3 = player.global_position + Vector3(0.0, 1.25, 0.0)
	var exclude: Array[RID] = [get_rid()]
	if player is CollisionObject3D:
		exclude.append((player as CollisionObject3D).get_rid())
	var root := get_tree().current_scene
	if root != null:
		var wb := root.find_child("WorldBounds", true, false)
		if wb is CollisionObject3D:
			exclude.append((wb as CollisionObject3D).get_rid())
	var hit: Dictionary = _ray_hits_obstacle(space_state, origin, target, exclude, true)
	return hit.is_empty()


func _is_step_blocked(step_dir: Vector3, probe_dist: float) -> bool:
	if step_dir.length_squared() < 0.001:
		return true
	var space_state := get_world_3d().direct_space_state
	var origin: Vector3 = global_position + Vector3(0.0, 0.90, 0.0)
	var exclude: Array[RID] = [get_rid()]
	var hit: Dictionary = _ray_hits_obstacle(space_state, origin, origin + step_dir.normalized() * probe_dist, exclude, true)
	return not hit.is_empty()


func _pick_kite_dir(to_player_dir: Vector3) -> Vector3:
	var away: Vector3 = Vector3(-to_player_dir.x, 0.0, -to_player_dir.z).normalized()
	if away.length_squared() < 0.001:
		away = Vector3.BACK
	var angles: Array[float] = [
		0.0,
		deg_to_rad(35.0) * _strafe_sign,
		deg_to_rad(-35.0) * _strafe_sign,
		deg_to_rad(68.0) * _strafe_sign,
		deg_to_rad(-68.0) * _strafe_sign,
		deg_to_rad(95.0) * _strafe_sign,
		deg_to_rad(-95.0) * _strafe_sign,
	]
	for ang in angles:
		var cand: Vector3 = away.rotated(Vector3.UP, ang).normalized()
		if not _is_step_blocked(cand, 1.45):
			return cand
	return Vector3.ZERO


func _pick_strafe_dir(to_player_dir: Vector3) -> Vector3:
	var right_xz: Vector3 = to_player_dir.cross(Vector3.UP).normalized()
	if right_xz.length_squared() < 0.001:
		right_xz = Vector3.RIGHT
	var first_dir: Vector3 = right_xz * _strafe_sign
	if not _is_step_blocked(first_dir, 1.25):
		return first_dir
	_strafe_sign = -_strafe_sign
	var alt_dir: Vector3 = right_xz * _strafe_sign
	if not _is_step_blocked(alt_dir, 1.25):
		return alt_dir
	return Vector3.ZERO


func _start_archer_bash() -> void:
	_is_attacking = true
	_attack_cd = 1.15
	_hit_pending = true
	_hit_timer = 0.24
	if _anim_player != null and _anim_player.has_animation("BowBash"):
		_current_anim = ""
		_play_anim("BowBash", 0.08)
	else:
		_play_anim("Attack", 0.08)
	if _enemy_audio != null and not SFX_SWINGS.is_empty():
		_enemy_audio.stream = SFX_SWINGS[randi() % SFX_SWINGS.size()]
		_enemy_audio.pitch_scale = randf_range(0.95, 1.08)
		_enemy_audio.play()


func _start_ranged_charge(player: Node3D) -> void:
	_is_charging_ranged = true
	_ranged_charge_timer = 0.0
	_current_anim = ""
	if combat_role == "archer":
		_play_anim("BowDraw" if _anim_player != null and _anim_player.has_animation("BowDraw") else "BowAttack", 0.10)
		if _enemy_audio != null:
			_enemy_audio.stream = SFX_BOW_DRAW
			_enemy_audio.pitch_scale = randf_range(0.94, 1.06)
			_enemy_audio.play()
	else:
		_play_anim("MageCharge" if _anim_player != null and _anim_player.has_animation("MageCharge") else "MageCast", 0.10)
		if _enemy_audio != null:
			_enemy_audio.stream = SFX_MAGIC_CHARGE
			_enemy_audio.pitch_scale = randf_range(0.94, 1.06)
			_enemy_audio.play()
	_update_ranged_charge_visual(player)


func _update_ranged_charge_visual(player: Node3D) -> void:
	if _ranged_preview_node == null or not is_instance_valid(_ranged_preview_node):
		return
	_ranged_preview_node.visible = true
	var t: float = clampf(_ranged_charge_timer / maxf(0.1, ranged_charge_time), 0.0, 1.0)
	var hand_pos: Vector3 = _get_ranged_muzzle_origin(player.global_position - global_position)
	_ranged_preview_node.global_position = hand_pos
	if combat_role == "archer":
		var target_pt: Vector3 = player.global_position + Vector3(0.0, 1.25, 0.0)
		var dir: Vector3 = (target_pt - hand_pos).normalized()
		if dir.length_squared() > 0.001:
			var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.96 else Vector3.FORWARD
			_ranged_preview_node.look_at(hand_pos + dir, up_ref)
		_ranged_preview_node.scale = Vector3.ONE
	else:
		_ranged_preview_node.scale = Vector3.ONE * (0.45 + 0.65 * t)
		_ranged_preview_node.rotate_y(0.14)


func _cancel_ranged_charge() -> void:
	_is_charging_ranged = false
	_ranged_charge_timer = 0.0
	if _ranged_preview_node != null and is_instance_valid(_ranged_preview_node):
		_ranged_preview_node.visible = false


func _get_ranged_muzzle_origin(to_player: Vector3) -> Vector3:
	if combat_role == "archer" and _hand_l_attach != null and is_instance_valid(_hand_l_attach):
		return _hand_l_attach.global_position + Vector3(0.0, 0.08, 0.0)
	if combat_role == "mage" and _hand_r_attach != null and is_instance_valid(_hand_r_attach):
		return _hand_r_attach.global_position + Vector3(0.0, 0.14, 0.0)
	var flat: Vector3 = Vector3(to_player.x, 0.0, to_player.z).normalized()
	if flat.length_squared() < 0.001:
		flat = Vector3.FORWARD
	return global_position + Vector3(0.0, 1.42, 0.0) + flat * 0.48


func _fire_ranged_projectile(player: Node3D, _dist: float, dir_norm: Vector3) -> void:
	_cancel_ranged_charge()
	_is_attacking = true
	_attack_cd = attack_cooldown_duration * randf_range(0.92, 1.12)
	_current_anim = ""
	if combat_role == "archer":
		_play_anim("BowRelease" if _anim_player != null and _anim_player.has_animation("BowRelease") else "BowAttack", 0.06)
		if _enemy_audio != null:
			_enemy_audio.stream = SFX_BOW_RELEASE
			_enemy_audio.pitch_scale = randf_range(0.95, 1.07)
			_enemy_audio.play()
	else:
		_play_anim("MageCast", 0.06)
		if _enemy_audio != null:
			_enemy_audio.stream = SFX_MAGIC_CAST
			_enemy_audio.pitch_scale = randf_range(0.92, 1.04)
			_enemy_audio.play()

	if _voice_audio != null and not SFX_WAR_CRIES.is_empty() and randf() < 0.45:
		_voice_audio.stream = SFX_WAR_CRIES[randi() % SFX_WAR_CRIES.size()]
		_voice_audio.pitch_scale = war_cry_pitch * randf_range(0.95, 1.05)
		_voice_audio.play()

	var host: Node = get_parent()
	if host == null:
		return
	var origin: Vector3 = _get_ranged_muzzle_origin(player.global_position - global_position)
	var target: Vector3 = player.global_position + Vector3(0.0, 1.24, 0.0)
	var launch_vel: Vector3 = dir_norm * 22.0
	if combat_role == "archer":
		var arrow_speed: float = 28.0
		var flight_t: float = clampf(origin.distance_to(target) / arrow_speed, 0.05, 2.0)
		var compensated: Vector3 = target + Vector3(0.0, 0.5 * 15.5 * flight_t * flight_t, 0.0)
		launch_vel = (compensated - origin).normalized() * arrow_speed
	else:
		var magic_speed: float = 19.5
		launch_vel = (target - origin).normalized() * magic_speed

	var proj: Node3D = ENEMY_PROJECTILE_SCRIPT.new()
	host.add_child(proj)
	var p_kind: String = "magic" if combat_role == "mage" else "arrow"
	proj.setup(p_kind, origin, launch_vel, attack_damage, get_rid())
