extends CharacterBody3D
## Third-person character controller for the modular Gladiator Knight.

signal interactable_changed(active: bool, key_label: String, prompt_text: String)
signal health_changed(current: int, maximum: int)
signal armor_changed(display_name: String)
signal weapon_changed(display_name: String)
signal shield_changed(display_name: String)
signal class_changed(class_id: String, display_name: String)
signal aim_state_changed(active: bool, mode: String, charge: float)
signal power_changed(level: int, focus: float, max_focus: float)
signal meditation_changed(active: bool)
signal block_changed(active: bool)
signal blocked()
signal damaged()
signal hit_landed(is_headshot: bool, is_kill: bool, attack_type: String)

const SFX_STEPS := {
	"grass": [
		preload("res://assets/audio/step_grass_1.wav"),
		preload("res://assets/audio/step_grass_2.wav"),
		preload("res://assets/audio/step_grass_3.wav"),
	],
	"wood": [
		preload("res://assets/audio/step_wood_1.wav"),
		preload("res://assets/audio/step_wood_2.wav"),
		preload("res://assets/audio/step_wood_3.wav"),
	],
	"stone": [
		preload("res://assets/audio/step_stone_1.wav"),
		preload("res://assets/audio/step_stone_2.wav"),
		preload("res://assets/audio/step_stone_3.wav"),
	],
	"sand": [
		preload("res://assets/audio/step_sand_1.wav"),
		preload("res://assets/audio/step_sand_2.wav"),
		preload("res://assets/audio/step_sand_3.wav"),
	],
}
const SFX_SWORD_SWINGS: Array[AudioStream] = [
	preload("res://assets/audio/sword_swing_1.wav"),
	preload("res://assets/audio/sword_swing_2.wav"),
]
const SFX_JUMPS: Array[AudioStream] = [
	preload("res://assets/audio/jump_1.wav"),
	preload("res://assets/audio/jump_2.wav"),
]
const SFX_LAND_ARMOR: AudioStream = preload("res://assets/audio/land_armor.wav")
const SFX_HIT_IMPACT: AudioStream = preload("res://assets/audio/hit_impact.wav")
const SFX_PLAYER_HURT: AudioStream = preload("res://assets/audio/player_hurt.wav")
const SFX_SHIELD_BLOCK: AudioStream = preload("res://assets/audio/shield_block.wav")
const SFX_SHIELD_RAISE: AudioStream = preload("res://assets/audio/shield_raise.wav")
const SFX_EQUIP_ARMOR: AudioStream = preload("res://assets/audio/equip_armor.wav")
const SFX_MEDITATE_LOOP := preload("res://assets/audio/meditate_loop.wav")
const SFX_POWER_UP: AudioStream = preload("res://assets/audio/power_up.wav")
const SFX_BOW_DRAW: AudioStream = preload("res://assets/audio/bow_draw.wav")
const SFX_BOW_RELEASE: AudioStream = preload("res://assets/audio/bow_release.wav")
const SFX_BOW_BASH: AudioStream = preload("res://assets/audio/bow_bash.wav")
const SFX_ARROW_FLY_LOOP: AudioStream = preload("res://assets/audio/arrow_fly_loop.wav")
const SFX_ARROW_IMPACT: AudioStream = preload("res://assets/audio/arrow_impact.wav")
const SFX_ARROW_HIT_TREE: AudioStream = preload("res://assets/audio/arrow_hit_tree.wav")
const SFX_ARROW_HIT_GROUND: AudioStream = preload("res://assets/audio/arrow_hit_ground.wav")
const SFX_ARROW_HIT_ARMOR: AudioStream = preload("res://assets/audio/arrow_hit_armor.wav")
const SFX_ARROW_HIT_FLESH: AudioStream = preload("res://assets/audio/arrow_hit_flesh.wav")
const SFX_ARROW_HIT_STONE: AudioStream = preload("res://assets/audio/arrow_hit_stone.wav")
const SFX_MAGIC_CHARGE: AudioStream = preload("res://assets/audio/magic_charge.wav")
const SFX_MAGIC_CAST: AudioStream = preload("res://assets/audio/magic_cast.wav")
const BLOOD_SCENE: PackedScene = preload("res://scenes/effects/blood_splatter.tscn")
const WEAPON_LOOT_SCENE: PackedScene = preload("res://scenes/items/weapon_loot.tscn")
const PORTAL_AURA_SHADER: Shader = preload("res://assets/shaders/portal_player_aura.gdshader")
const PORTAL_SPARKLE_SHADER: Shader = preload("res://assets/shaders/portal_sparkle.gdshader")
const ARROW_AIR_TEAR_SHADER: Shader = preload("res://assets/shaders/arrow_air_tear.gdshader")
const ARROW_AIR_REFRACT_SHADER: Shader = preload("res://assets/shaders/arrow_air_refract.gdshader")
const PROJECTILE_TRAIL_SCRIPT: Script = preload("res://scripts/projectile_trail.gd")
const WEAPON_BOW_SCENE: PackedScene = preload("res://assets/models/weapons/weapon_bow.glb")
const WEAPON_STAFF_SCENE: PackedScene = preload("res://assets/models/weapons/weapon_mage_staff.glb")
const HitRig := preload("res://scripts/hit_rig.gd")
const RagdollDeath := preload("res://scripts/ragdoll_death.gd")
const DamageNumber := preload("res://scripts/damage_number.gd")
const ImpactFeedback := preload("res://scripts/impact_feedback.gd")
const CritAudio := preload("res://scripts/crit_audio.gd")
const RiderPoseModifier := preload("res://scripts/rider_pose_modifier.gd")
const PlayerLocomotionModifier := preload("res://scripts/player_locomotion_modifier.gd")
const LAYER_MOUNT_BLOCKER: int = 128
const MAX_POWER_LEVEL: int = 5
const MAX_FOCUS: float = 100.0
const MEDITATE_HEAL_PER_SEC: float = 10.0
const MEDITATE_FOCUS_PER_SEC: float = 28.0
const BOW_FULL_CHARGE_TIME: float = 1.15
const MAGIC_FULL_CHARGE_TIME: float = 1.20
const ARROW_GRAVITY: float = 15.5
const ARROW_HEADSHOT_MULT: float = 2.0
const MAGIC_ORB_MAX_DISTANCE: float = 88.0
const MAGIC_ORB_DISSOLVE_TAIL: float = 6.0

const ARMOR_SET_MESHES := {
	"knight": ["Armor_Chainmail", "Armor_Chestplate", "Armor_Gauntlets", "Armor_Greaves", "Armor_Boots", "Helmet_Knight"],
	"raider": ["Raid_Chainmail", "Raid_Chestplate", "Raid_Gauntlets", "Raid_Greaves", "Raid_Boots", "Raid_Helmet_Viking"],
	"blackguard": ["BG_Chainmail", "BG_Chestplate", "BG_Gauntlets", "BG_Greaves", "BG_Boots", "BG_Helmet_Horned"],
	"paladin": ["Pal_Chainmail", "Pal_Chestplate", "Pal_Gauntlets", "Pal_Greaves", "Pal_Boots", "Pal_Helmet_Winged"],
	"hunter": ["Hunt_Tunic", "Hunt_Cloak", "Hunt_Bracers", "Hunt_Trousers", "Hunt_Boots", "Hunt_Hood"],
	"mage": ["Mage_Robe", "Mage_Mantle", "Mage_Sleeves", "Mage_Trousers", "Mage_Boots", "Mage_Hat"],
}
const ARMOR_SET_NAMES := {
	"knight": "Knight",
	"raider": "Raider",
	"blackguard": "Blackguard",
	"paladin": "Paladin",
	"hunter": "Hunter",
	"mage": "Mage",
}
const FULL_TROUSER_SETS := ["hunter", "mage"]

const WEAPON_MESHES := {
	"none": [],
	"sword": ["Weapon_Sword"],
	"battle_axe": ["Raid_Weapon_BattleAxe"],
	"greatsword": ["BG_Weapon_Greatsword"],
	"warhammer": ["Pal_Weapon_Warhammer"],
	"bow": ["Weapon_Quiver"],
	"mage_staff": ["Weapon_Mage_Staff"],
}
const WEAPON_NAMES := {
	"none": "Unarmed",
	"sword": "Knight Sword",
	"battle_axe": "Battle Axe",
	"greatsword": "Greatsword",
	"warhammer": "Warhammer",
	"bow": "Hunter Bow",
	"mage_staff": "Mage Staff",
}
const TWO_HANDED_WEAPONS := ["bow"]

const SHIELD_MESHES := {
	"none": [],
	"knight_shield": ["Weapon_Shield"],
	"round_shield": ["Raid_Shield_Round"],
	"kite_shield": ["BG_Shield_Kite"],
	"tower_shield": ["Pal_Shield_Tower"],
}
const SHIELD_NAMES := {
	"none": "None",
	"knight_shield": "Heater Shield",
	"round_shield": "Round Shield",
	"kite_shield": "Kite Shield",
	"tower_shield": "Tower Shield",
}

const CLASS_CONFIG := {
	"warrior": {
		"name": "Warrior",
		"default_armor": "knight",
		"default_weapon": "sword",
		"default_shield": "knight_shield",
		"allowed_armors": ["knight", "raider", "blackguard", "paladin"],
		"allowed_weapons": ["sword", "battle_axe", "greatsword", "warhammer"],
		"allowed_shields": ["none", "knight_shield", "round_shield", "kite_shield", "tower_shield"],
		"can_use_shield": true,
	},
	"hunter": {
		"name": "Hunter",
		"default_armor": "hunter",
		"default_weapon": "bow",
		"default_shield": "none",
		"allowed_armors": ["hunter"],
		"allowed_weapons": ["bow"],
		"allowed_shields": ["none"],
		"can_use_shield": false,
	},
	"mage": {
		"name": "Mage",
		"default_armor": "mage",
		"default_weapon": "mage_staff",
		"default_shield": "none",
		"allowed_armors": ["mage"],
		"allowed_weapons": ["mage_staff"],
		"allowed_shields": ["none"],
		"can_use_shield": false,
	},
}

@export var walk_speed: float = 3.8
@export var sprint_speed: float = 6.8
@export var mounted_walk_speed: float = 8.5
@export var mounted_sprint_speed: float = 13.5
@export var mounted_turn_speed: float = 5.4
@export var mounted_acceleration: float = 10.5
@export var mounted_deceleration: float = 12.0
@export var attack_move_scale: float = 0.45
@export var block_move_scale: float = 0.35
@export var block_knockback_scale: float = 0.35
@export var jump_velocity: float = 6.8
@export var gravity: float = 18.0
@export var acceleration: float = 14.0
@export var ground_accel_rate: float = 11.5
@export var ground_decel_rate: float = 13.0
@export var air_control_rate: float = 4.8
@export var turn_speed: float = 11.0
@export var mouse_sensitivity: float = 0.0028
@export var min_pitch_deg: float = -55.0
@export var max_pitch_deg: float = 34.0
@export var walk_step_interval: float = 0.54
@export var run_step_interval: float = 0.34
@export var max_health: int = 100
@export var attack_damage: int = 34
@export var attack_range: float = 2.45
@export var attack_arc_deg: float = 120.0

@onready var model_pivot: Node3D = $ModelPivot
@onready var character_model: Node3D = $ModelPivot/CharacterModel
@onready var camera_rig: Node3D = $CameraRig
@onready var spring_arm: SpringArm3D = $CameraRig/SpringArm3D
@onready var footstep_audio: AudioStreamPlayer3D = $FootstepAudio
@onready var combat_audio: AudioStreamPlayer3D = $CombatAudio
@onready var action_audio: AudioStreamPlayer3D = $ActionAudio
@onready var meditate_audio: AudioStreamPlayer3D = $MeditateAudio
@onready var meditate_aura: Node3D = $MeditateAura
@onready var aura_ring: MeshInstance3D = $MeditateAura/AuraRing
@onready var rune_motes: CPUParticles3D = $MeditateAura/RuneMotes

var health: int = 100
var current_class: String = "warrior"
var current_armor_set: String = "knight"
var current_weapon_id: String = "sword"
var current_shield_id: String = "knight_shield"
var power_level: int = 1
var focus: float = 0.0
var is_meditating: bool = false
var is_blocking: bool = false
var is_teleporting: bool = false
var is_class_selector_open: bool = false
var is_hunter_aiming: bool = false
var is_drawing_bow: bool = false
var is_charging_magic: bool = false
var is_mounted: bool = false
var is_mounting: bool = false
var mounted_horse: Node3D = null
var _mount_tween: Tween = null
var _base_model_pivot_y: float = 0.0
var _mount_cam_blend: float = 0.0
var _mounted_aim_blend: float = 0.0
var _camera_rig_height: float = 1.38
var _was_aiming_emitted: bool = false

var _base_max_health: int = 100
var _base_attack_damage: int = 34
var _base_walk_speed: float = 3.8
var _base_sprint_speed: float = 6.8
var _meditate_heal_accum: float = 0.0
var _portal_cooldown: float = 0.0
var _portal_trail_timer: float = 0.0
var _base_model_pivot_scale: Vector3 = Vector3(0.88, 0.88, 0.88)
var _portal_aura_mat: ShaderMaterial = null
var _portal_trail_particles: GPUParticles3D = null
var _portal_tween: Tween = null
var _portal_aura_meshes: Array[MeshInstance3D] = []
var _portal_horse_pivot: Node3D = null
var _portal_horse_base_scale: Vector3 = Vector3.ONE
var _portal_horse_aura_meshes: Array[MeshInstance3D] = []

var _anim_player: AnimationPlayer = null
var _current_anim: String = ""
var _is_attacking: bool = false
var _attack_hit_pending: bool = false
var _attack_hit_timer: float = 0.0
var _nearby_interactables: Array[Node] = []
var _active_interactable: Node = null
var _spawn_position: Vector3 = Vector3.ZERO

var _step_timer: float = 0.08
var _was_on_floor: bool = true
var _last_step_indices := {"grass": -1, "wood": -1, "stone": -1}
var _last_swing_idx: int = -1
var _last_jump_idx: int = -1
var last_detected_surface: String = "grass"
var last_arrow_impact_material: String = ""
var last_arrow_was_headshot: bool = false
var last_arrow_damage: int = 0
var last_magic_damage: int = 0
var last_magic_dissolved_distance: float = 0.0
var _active_arrows: Array[Dictionary] = []
var _active_air_rings: Array[Dictionary] = []
var _lodged_arrows: Array[Dictionary] = []
var _active_magic_orbs: Array[Dictionary] = []
var _bow_charge: float = 0.0
var _magic_charge: float = 0.0
var _aim_blend: float = 0.0
var _nocked_arrow_attach: BoneAttachment3D = null
var _nocked_arrow_node: Node3D = null
var _bow_hand_attach: BoneAttachment3D = null
var _right_hand_bow_node: Node3D = null
var _right_hand_bow_meshes: Array[MeshInstance3D] = []
var _magic_hand_attach: BoneAttachment3D = null
var _hand_magic_orb: Node3D = null
var _hand_magic_rings: Array[MeshInstance3D] = []
var _aim_cam: Camera3D = null
var _charge_audio: AudioStreamPlayer3D = null
var _arrow_fly_wav_loop: AudioStreamWAV = null
var _aim_release_hold_timer: float = 0.0
var _fp_body_hidden: bool = false
var _fp_aim_rig: Node3D = null
var _fp_bow_rig: Node3D = null
var _fp_bow_pivot: Node3D = null
var _fp_arrow_node: Node3D = null
var _fp_string_upper: MeshInstance3D = null
var _fp_string_lower: MeshInstance3D = null
var _fp_bow_recoil_time: float = -1.0
var _fp_mage_rig: Node3D = null
var _fp_staff_pivot: Node3D = null
var _fp_magic_orb: Node3D = null
var _fp_magic_rings: Array[MeshInstance3D] = []
var _fp_mage_recoil_time: float = -1.0
var _interior_camera: Camera3D = null
var _skeleton: Skeleton3D = null
var _locomotion_modifier: PlayerLocomotionModifier = null
var _rider_pose_modifier: RiderPoseModifier = null
var _prev_horiz_vel: Vector3 = Vector3.ZERO
var _prev_facing_yaw: float = 0.0
var _smoothed_turn_rate: float = 0.0
var _smoothed_forward_accel: float = 0.0
var _last_air_vel_y: float = 0.0
var _was_grounded_loco: bool = true
var _anim_speed_scale_smooth: float = 1.0
var _loco_steer_yaw: float = 0.0
var _hit_rig: AnimatableBody3D = null
var _melee_hand_bone_idx: int = -1
var _melee_attack_anim: String = ""
var _melee_prev_tip_world: Vector3 = Vector3.ZERO
var _melee_has_prev_tip: bool = false
var _melee_swing_dir: Vector3 = Vector3.ZERO
var _last_hit_info: Dictionary = {}


func _ready() -> void:
	_spawn_position = global_position
	_base_max_health = max_health
	_base_attack_damage = attack_damage
	_base_walk_speed = walk_speed
	_base_sprint_speed = sprint_speed
	_base_model_pivot_scale = model_pivot.scale
	_prev_facing_yaw = model_pivot.rotation.y
	_setup_portal_vfx()
	_aim_cam = get_node_or_null("CameraRig/SpringArm3D/Camera3D") as Camera3D
	if camera_rig != null:
		camera_rig.top_level = true
		camera_rig.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		camera_rig.global_position = global_position + Vector3(0.0, _camera_rig_height, 0.0)
		camera_rig.rotation = Vector3.ZERO
	if _aim_cam != null:
		_aim_cam.near = 0.04
		ImpactFeedback.register_camera(_aim_cam)
	_setup_aim_visuals()
	_skeleton = _find_skeleton(character_model)
	if _skeleton != null:
		_melee_hand_bone_idx = _skeleton.find_bone("Hand.R")
		_locomotion_modifier = PlayerLocomotionModifier.new()
		_locomotion_modifier.name = "PlayerLocomotionModifier"
		_skeleton.add_child(_locomotion_modifier)
		_rider_pose_modifier = RiderPoseModifier.new()
		_rider_pose_modifier.name = "RiderPoseModifier"
		_skeleton.add_child(_rider_pose_modifier)
		_hit_rig = HitRig.attach(self, _skeleton)
		if _hit_rig != null:
			_hit_rig.sync_now()
	health = max_health
	_ensure_input_actions()
	_anim_player = _find_animation_player(character_model)
	_configure_animations()
	if _anim_player != null:
		_anim_player.animation_finished.connect(_on_animation_finished)
	if meditate_audio != null and SFX_MEDITATE_LOOP != null:
		var wav := SFX_MEDITATE_LOOP.duplicate() as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * float(wav.mix_rate))
		meditate_audio.stream = wav
	if SFX_ARROW_FLY_LOOP != null:
		_arrow_fly_wav_loop = SFX_ARROW_FLY_LOOP.duplicate() as AudioStreamWAV
		if _arrow_fly_wav_loop != null:
			_arrow_fly_wav_loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
			_arrow_fly_wav_loop.loop_begin = 0
			_arrow_fly_wav_loop.loop_end = int(_arrow_fly_wav_loop.get_length() * float(_arrow_fly_wav_loop.mix_rate))
	set_character_class(current_class, false)
	if _hit_rig != null and is_instance_valid(_hit_rig):
		_hit_rig.sync_now()
	health_changed.emit(health, max_health)
	power_changed.emit(power_level, focus, MAX_FOCUS)
	_play_anim("Idle", 0.0)

	if DisplayServer.get_name() != "headless" and not is_class_selector_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	if _aim_cam != null:
		ImpactFeedback.unregister_camera(_aim_cam)


func _process(_delta: float) -> void:
	if camera_rig != null:
		camera_rig.global_position = get_global_transform_interpolated().origin + Vector3(0.0, _camera_rig_height, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if is_class_selector_open:
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if _interior_camera != null and is_instance_valid(_interior_camera) and _interior_camera.current:
			return
		var motion := event as InputEventMouseMotion
		camera_rig.rotate_y(-motion.relative.x * mouse_sensitivity)
		var next_pitch: float = spring_arm.rotation.x - motion.relative.y * mouse_sensitivity
		var fp_pitch := _is_first_person_view()
		var mounted_aim_pitch := _is_mounted_aim_view()
		var min_p := -68.0 if fp_pitch else (-60.0 if mounted_aim_pitch else min_pitch_deg)
		var max_p := 72.0 if fp_pitch else (58.0 if mounted_aim_pitch else max_pitch_deg)
		spring_arm.rotation.x = clampf(
			next_pitch,
			deg_to_rad(min_p),
			deg_to_rad(max_p)
		)


func _physics_process(delta: float) -> void:
	if _portal_cooldown > 0.0:
		_portal_cooldown = maxf(0.0, _portal_cooldown - delta)
	if _portal_trail_timer > 0.0:
		_portal_trail_timer -= delta
		if _portal_trail_timer <= 0.0 and _portal_trail_particles != null:
			_portal_trail_particles.emitting = false

	if is_teleporting:
		velocity = Vector3.ZERO
		return

	if not _active_arrows.is_empty():
		_update_arrows(delta)
	if not _active_air_rings.is_empty():
		_update_air_rings(delta)
	if not _lodged_arrows.is_empty():
		_update_lodged_arrows(delta)
	if not _active_magic_orbs.is_empty():
		_update_magic_orbs(delta)
	if _aim_release_hold_timer > 0.0:
		_aim_release_hold_timer = maxf(0.0, _aim_release_hold_timer - delta)

	if is_class_selector_open:
		_cancel_class_actions()
		_update_locomotion_modifier(delta)
		_update_rider_pose_modifier()
		_update_aim_camera(delta)
		if not is_on_floor():
			velocity.y -= gravity * delta
		velocity.x = move_toward(velocity.x, 0.0, acceleration * delta)
		velocity.z = move_toward(velocity.z, 0.0, acceleration * delta)
		move_and_slide()
		_update_animation()
		return

	var wants_secondary := Input.is_action_pressed("block")

	if current_class == "warrior":
		if wants_secondary and not is_blocking:
			_start_block()
		elif not wants_secondary and is_blocking:
			_stop_block()
	elif current_class == "hunter":
		if is_blocking:
			_stop_block()
		if wants_secondary and not is_drawing_bow and not _is_attacking:
			_start_bow_draw()
		elif not wants_secondary and is_drawing_bow:
			_release_bow_draw()
		elif is_drawing_bow:
			_update_bow_draw(delta)
	elif current_class == "mage":
		if is_blocking:
			_stop_block()
		if wants_secondary and not is_charging_magic and not _is_attacking:
			_start_magic_charge()
		elif not wants_secondary and is_charging_magic:
			_release_magic_orb()
		elif is_charging_magic:
			_update_magic_charge(delta)

	if not _nearby_interactables.is_empty():
		_refresh_active_interactable()

	if Input.is_action_just_pressed("interact"):
		if is_mounted and not is_mounting:
			dismount_horse()
		elif _active_interactable != null:
			stop_meditation()
			var target := _active_interactable
			target.interact(self)
			if is_instance_valid(target) and target == _active_interactable:
				var key_lbl: String = target.get_key_label()
				var prompt: String = target.get_prompt_text_for(self) if target.has_method("get_prompt_text_for") else target.get_prompt_text()
				interactable_changed.emit(true, key_lbl, prompt)

	if Input.is_action_just_pressed("meditate") and not is_blocking and not is_aiming() and not is_mounted:
		toggle_meditation()

	if _attack_hit_pending:
		_sample_melee_swing_motion()
		_attack_hit_timer -= delta
		if _attack_hit_timer <= 0.0:
			_attack_hit_pending = false
			_perform_melee_hit()

	if not is_on_floor():
		stop_meditation()
		velocity.y -= gravity * delta
	elif Input.is_action_just_pressed("jump"):
		stop_meditation()
		velocity.y = jump_velocity
		_play_jump()

	if Input.is_action_just_pressed("attack") and not _is_attacking and not is_blocking and not is_drawing_bow and not is_charging_magic:
		stop_meditation()
		_start_attack()

	var input_vec := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if is_meditating and input_vec.length_squared() > 0.01:
		stop_meditation()

	if is_meditating:
		_process_meditation(delta)
		_update_locomotion_modifier(delta)
		_update_rider_pose_modifier()
		_update_aim_camera(delta)
		velocity.x = move_toward(velocity.x, 0.0, acceleration * delta)
		velocity.z = move_toward(velocity.z, 0.0, acceleration * delta)
		move_and_slide()
		_update_animation()
		return

	var active_cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	var cam_basis: Basis = active_cam.global_transform.basis if (active_cam != null and active_cam != _aim_cam) else camera_rig.global_transform.basis
	var cam_forward := Vector3(cam_basis.z.x, 0.0, cam_basis.z.z).normalized()
	var cam_right := Vector3(cam_basis.x.x, 0.0, cam_basis.x.z).normalized()
	var move_dir := (cam_right * input_vec.x + cam_forward * input_vec.y)
	if move_dir.length_squared() > 1.0:
		move_dir = move_dir.normalized()

	var active_walk := mounted_walk_speed if is_mounted else walk_speed
	var active_sprint := mounted_sprint_speed if is_mounted else sprint_speed
	var target_speed := active_sprint if (Input.is_action_pressed("sprint") and not is_blocking and not is_aiming()) else active_walk
	if is_blocking:
		target_speed *= block_move_scale
	elif is_aiming():
		target_speed *= 0.50
	elif _is_attacking:
		target_speed *= attack_move_scale
	var target_vel := move_dir * target_speed
	var steer_angle: float = 0.0

	if is_mounted:
		var cur_horiz_speed := Vector2(velocity.x, velocity.z).length()
		var cur_speed_ratio := clampf(cur_horiz_speed / maxf(mounted_sprint_speed, 0.1), 0.0, 1.0)
		if is_blocking or _is_mounted_aim_view():
			var look_dir := -cam_forward
			if look_dir.length_squared() > 0.001:
				var look_yaw := atan2(-look_dir.x, -look_dir.z)
				steer_angle = angle_difference(model_pivot.rotation.y, look_yaw)
				var aim_turn := turn_speed * 2.2
				model_pivot.rotation.y = lerp_angle(model_pivot.rotation.y, look_yaw, minf(1.0, aim_turn * delta))
		elif move_dir.length_squared() > 0.001:
			var target_yaw := atan2(-move_dir.x, -move_dir.z)
			steer_angle = angle_difference(model_pivot.rotation.y, target_yaw)
			var horse_turn := lerpf(mounted_turn_speed * 1.12, mounted_turn_speed * 0.80, cur_speed_ratio)
			model_pivot.rotation.y = lerp_angle(model_pivot.rotation.y, target_yaw, minf(1.0, horse_turn * delta))
			var horse_fwd := -model_pivot.global_transform.basis.z
			horse_fwd.y = 0.0
			horse_fwd = horse_fwd.normalized() if horse_fwd.length_squared() > 0.0001 else Vector3.FORWARD
			var desired_dir := move_dir.normalized()
			var align := clampf(horse_fwd.dot(desired_dir), 0.25, 1.0)
			var travel_dir := horse_fwd.lerp(desired_dir, 0.28).normalized()
			target_vel = travel_dir * (target_speed * lerpf(0.58, 1.0, align))

		var accel_rate := mounted_acceleration if target_vel.length_squared() > (velocity.x * velocity.x + velocity.z * velocity.z) else mounted_deceleration
		velocity.x = move_toward(velocity.x, target_vel.x, accel_rate * delta)
		velocity.z = move_toward(velocity.z, target_vel.z, accel_rate * delta)
	else:
		var on_floor_now: bool = is_on_floor()
		if not on_floor_now:
			_last_air_vel_y = minf(_last_air_vel_y, velocity.y)
		var has_move_input: bool = move_dir.length_squared() > 0.001

		if has_move_input and not is_blocking and not _is_first_person_view():
			var cur_fwd: Vector3 = -model_pivot.global_transform.basis.z
			cur_fwd.y = 0.0
			cur_fwd = cur_fwd.normalized() if cur_fwd.length_squared() > 0.0001 else Vector3.FORWARD
			var move_dir_n: Vector3 = move_dir.normalized()
			var align: float = clampf((cur_fwd.dot(move_dir_n) + 1.0) * 0.5, 0.0, 1.0)
			target_vel *= lerpf(0.76, 1.0, align)

		var vel_rate: float = air_control_rate if not on_floor_now else (ground_accel_rate if has_move_input else ground_decel_rate)
		var vel_alpha: float = 1.0 - exp(-vel_rate * delta)
		velocity.x = lerpf(velocity.x, target_vel.x, vel_alpha)
		velocity.z = lerpf(velocity.z, target_vel.z, vel_alpha)
		if not has_move_input and (velocity.x * velocity.x + velocity.z * velocity.z) < 0.0004:
			velocity.x = 0.0
			velocity.z = 0.0

		if is_blocking or _is_first_person_view():
			var look_dir: Vector3 = -cam_forward
			if look_dir.length_squared() > 0.001:
				var look_yaw: float = atan2(-look_dir.x, -look_dir.z)
				var aim_turn: float = turn_speed * (2.6 if _is_first_person_view() else 1.9)
				_loco_steer_yaw = angle_difference(model_pivot.rotation.y, look_yaw)
				model_pivot.rotation.y = lerp_angle(model_pivot.rotation.y, look_yaw, 1.0 - exp(-aim_turn * delta))
			else:
				_loco_steer_yaw = 0.0
		elif has_move_input:
			var target_yaw: float = atan2(-move_dir.x, -move_dir.z)
			var speed_t: float = clampf(Vector2(velocity.x, velocity.z).length() / maxf(sprint_speed, 0.1), 0.0, 1.0)
			var eff_turn: float = lerpf(turn_speed * 1.15, turn_speed * 0.88, speed_t)
			_loco_steer_yaw = angle_difference(model_pivot.rotation.y, target_yaw)
			model_pivot.rotation.y = lerp_angle(model_pivot.rotation.y, target_yaw, 1.0 - exp(-eff_turn * delta))
		else:
			_loco_steer_yaw = 0.0

	move_and_slide()
	if is_on_floor():
		if not _was_grounded_loco and not is_mounted and _locomotion_modifier != null and _last_air_vel_y < -2.2:
			_locomotion_modifier.trigger_landing_impact(-_last_air_vel_y)
		_last_air_vel_y = 0.0
	_was_grounded_loco = is_on_floor()
	_sync_mounted_horse_now(false)
	if is_mounted and mounted_horse != null and is_instance_valid(mounted_horse) and mounted_horse.has_method("set_rider_motion"):
		mounted_horse.set_rider_motion(steer_angle, velocity, is_on_floor())
	_update_locomotion_modifier(delta)
	_update_rider_pose_modifier()
	_update_aim_camera(delta)
	_update_first_person_rig(delta)
	if is_drawing_bow and not _fp_body_hidden:
		_sync_nocked_arrow_transform()
	_update_footsteps(delta)
	_update_animation()


func is_aiming() -> bool:
	return is_hunter_aiming or is_drawing_bow or is_charging_magic


func _is_first_person_view() -> bool:
	return (not is_mounted) and (is_aiming() or _aim_release_hold_timer > 0.0)


func _is_mounted_aim_view() -> bool:
	return is_mounted and (is_aiming() or _aim_release_hold_timer > 0.0)


func set_interior_camera(cam: Camera3D) -> void:
	if cam != null:
		_interior_camera = cam
		if not _is_first_person_view():
			cam.current = true
	else:
		_interior_camera = null
		if _aim_cam != null:
			if camera_rig != null:
				camera_rig.rotation.y = model_pivot.rotation.y
			_aim_cam.current = true


func can_equip_armor(set_id: String) -> bool:
	var cfg: Dictionary = CLASS_CONFIG.get(current_class, CLASS_CONFIG["warrior"])
	return set_id in cfg["allowed_armors"]


func can_equip_weapon(weapon_id: String) -> bool:
	var cfg: Dictionary = CLASS_CONFIG.get(current_class, CLASS_CONFIG["warrior"])
	return weapon_id in cfg["allowed_weapons"]


func can_equip_shield(shield_id: String) -> bool:
	var cfg: Dictionary = CLASS_CONFIG.get(current_class, CLASS_CONFIG["warrior"])
	return bool(cfg["can_use_shield"]) and (shield_id in cfg["allowed_shields"])


func get_required_class_label_for_armor(set_id: String) -> String:
	for cid in ["warrior", "hunter", "mage"]:
		if set_id in CLASS_CONFIG[cid]["allowed_armors"]:
			return CLASS_CONFIG[cid]["name"]
	return "Warrior"


func get_required_class_label_for_weapon(weapon_id: String) -> String:
	for cid in ["warrior", "hunter", "mage"]:
		if weapon_id in CLASS_CONFIG[cid]["allowed_weapons"]:
			return CLASS_CONFIG[cid]["name"]
	return "Warrior"


func get_required_class_label_for_shield(_shield_id: String) -> String:
	return "Warrior"


func set_character_class(class_id: String, drop_old_shield: bool = true) -> void:
	var target_class := class_id if CLASS_CONFIG.has(class_id) else "warrior"
	var old_cfg: Dictionary = CLASS_CONFIG.get(current_class, CLASS_CONFIG["warrior"])
	var new_cfg: Dictionary = CLASS_CONFIG[target_class]

	_cancel_class_actions()
	stop_meditation()
	_is_attacking = false
	_attack_hit_pending = false
	_attack_hit_timer = 0.0

	if drop_old_shield and bool(old_cfg["can_use_shield"]) and not bool(new_cfg["can_use_shield"]) and current_shield_id != "none":
		_drop_shield_to_ground(current_shield_id)

	current_class = target_class
	equip_armor_set(new_cfg["default_armor"], false, true)
	equip_weapon(new_cfg["default_weapon"], false, true)
	equip_shield(new_cfg["default_shield"], false, true)
	class_changed.emit(current_class, new_cfg["name"])
	_refresh_active_interactable(true)


func _drop_shield_to_ground(shield_id: String) -> void:
	var host := get_parent()
	if host == null or WEAPON_LOOT_SCENE == null:
		return
	var right_dir := model_pivot.global_transform.basis.x
	right_dir.y = 0.0
	if right_dir.length_squared() < 0.001:
		right_dir = Vector3.RIGHT
	right_dir = right_dir.normalized()
	var drop := WEAPON_LOOT_SCENE.instantiate() as Node3D
	drop.set("item_id", shield_id)
	host.add_child(drop)
	drop.global_position = Vector3(global_position.x + right_dir.x * 1.15, maxf(0.0, global_position.y), global_position.z + right_dir.z * 1.15)


func equip_armor_set(set_id: String, play_sfx: bool = true, force: bool = false) -> bool:
	var target_id := set_id if ARMOR_SET_MESHES.has(set_id) else "knight"
	if not force and not can_equip_armor(target_id):
		return false
	current_armor_set = target_id
	_refresh_equipment_visibility()

	if play_sfx and action_audio != null:
		action_audio.stream = SFX_EQUIP_ARMOR
		action_audio.pitch_scale = randf_range(0.95, 1.05)
		action_audio.volume_db = -1.0
		action_audio.play()

	armor_changed.emit(ARMOR_SET_NAMES.get(target_id, "Knight"))
	return true


func equip_weapon(weapon_id: String, play_sfx: bool = true, force: bool = false) -> bool:
	var target_id := weapon_id if WEAPON_MESHES.has(weapon_id) else "sword"
	if not force and not can_equip_weapon(target_id):
		return false
	current_weapon_id = target_id
	_refresh_equipment_visibility()

	if play_sfx and action_audio != null:
		action_audio.stream = SFX_EQUIP_ARMOR
		action_audio.pitch_scale = randf_range(1.04, 1.14)
		action_audio.volume_db = -1.5
		action_audio.play()

	weapon_changed.emit(WEAPON_NAMES.get(target_id, "Knight Sword"))
	return true


func equip_shield(shield_id: String, play_sfx: bool = true, force: bool = false) -> bool:
	var target_id := shield_id if SHIELD_MESHES.has(shield_id) else "knight_shield"
	if not force and not can_equip_shield(target_id):
		return false
	current_shield_id = target_id
	_refresh_equipment_visibility()

	if play_sfx and action_audio != null and target_id != "none":
		action_audio.stream = SFX_EQUIP_ARMOR
		action_audio.pitch_scale = randf_range(0.90, 1.00)
		action_audio.volume_db = -1.5
		action_audio.play()

	shield_changed.emit(SHIELD_NAMES.get(target_id, "None"))
	return true


func _mesh_matches_any(mesh_name: String, target_names: Array) -> bool:
	for t in target_names:
		var s := String(t)
		if mesh_name == s or mesh_name.begins_with(s + "."):
			return true
	return false


func _refresh_equipment_visibility() -> void:
	var armor_list: Array = ARMOR_SET_MESHES.get(current_armor_set, [])
	var weapon_list: Array = WEAPON_MESHES.get(current_weapon_id, [])
	var can_shield := bool(CLASS_CONFIG.get(current_class, CLASS_CONFIG["warrior"])["can_use_shield"])
	var shield_list: Array = [] if (not can_shield or (current_weapon_id in TWO_HANDED_WEAPONS)) else SHIELD_MESHES.get(current_shield_id, [])
	var hide_briefs := current_armor_set in FULL_TROUSER_SETS

	var all_meshes: Array[MeshInstance3D] = []
	_collect_meshes(character_model, all_meshes)
	for mesh in all_meshes:
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if _fp_body_hidden else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if mesh in _right_hand_bow_meshes:
			mesh.visible = true
		elif mesh.name.begins_with("Base_Body"):
			mesh.visible = true
		elif mesh.name.begins_with("Base_Leather_Briefs"):
			mesh.visible = not hide_briefs
		else:
			mesh.visible = (
				_mesh_matches_any(mesh.name, armor_list)
				or _mesh_matches_any(mesh.name, weapon_list)
				or _mesh_matches_any(mesh.name, shield_list)
			)
	if _right_hand_bow_node != null and is_instance_valid(_right_hand_bow_node):
		_right_hand_bow_node.visible = (current_weapon_id == "bow")


func _collect_meshes(root: Node, out: Array[MeshInstance3D]) -> void:
	if root == null:
		return
	if root is MeshInstance3D:
		out.append(root)
	for c in root.get_children():
		_collect_meshes(c, out)


func _get_melee_tip_world() -> Vector3:
	if _skeleton == null or _melee_hand_bone_idx < 0:
		return global_position + Vector3(0.0, 1.25, 0.0) - model_pivot.global_transform.basis.z.normalized() * 0.75
	var hand_world: Transform3D = _skeleton.global_transform * _skeleton.get_bone_global_pose(_melee_hand_bone_idx)
	# In player_knight.glb, weapon blades extend roughly along Hand.R -Z axis.
	var blade_dir: Vector3 = (-hand_world.basis.z).normalized()
	return hand_world.origin + blade_dir * 0.85


func _sample_melee_swing_motion() -> void:
	if _melee_attack_anim != "Attack":
		return
	var tip_now := _get_melee_tip_world()
	if _melee_has_prev_tip:
		var delta_tip := tip_now - _melee_prev_tip_world
		if delta_tip.length_squared() > 0.0001:
			_melee_swing_dir = delta_tip.normalized()
	_melee_prev_tip_world = tip_now
	_melee_has_prev_tip = true


func _get_melee_impulse_strength(attack_type: String) -> float:
	if attack_type == "bash":
		return 165.0
	match current_weapon_id:
		"warhammer":
			return 172.0
		"greatsword":
			return 162.0
		"battle_axe":
			return 155.0
		_:
			return 152.0 if attack_type == "sword_overhead" else 136.0


func _resolve_melee_hit_on_enemy(enemy: Node3D, forward: Vector3, right_axis: Vector3, attack_type: String, space: PhysicsDirectSpaceState3D, base_exclude: Array[RID]) -> Dictionary:
	var enemy_rig := enemy.get_node_or_null("HitRig")
	if space == null or enemy_rig == null:
		return {
			"hit_pos": enemy.global_position + Vector3(0.0, 1.12, 0.0),
			"hit_normal": -forward,
			"bone_name": "Chest",
			"hit_zone": "torso",
			"is_headshot": false,
			"damage_multiplier": 1.0,
		}
	var to_enemy := enemy.global_position - global_position
	var flat_to := Vector3(to_enemy.x, 0.0, to_enemy.z)
	var dist := flat_to.length()
	var dir_to := flat_to / maxf(dist, 0.001)
	var rays: Array[Array] = []
	if attack_type == "sword_overhead" and (dist < 0.7 or forward.dot(dir_to) >= 0.88):
		var overhead_start := global_position + Vector3(0.0, 1.72, 0.0) + right_axis * 0.08
		var downward_fwd := (forward * 0.90 + Vector3(0.0, -0.44, 0.0)).normalized()
		rays.append([overhead_start, overhead_start + downward_fwd * (attack_range + 0.25)])
		rays.append([overhead_start - right_axis * 0.16, overhead_start - right_axis * 0.16 + downward_fwd * (attack_range + 0.25)])
		rays.append([overhead_start + right_axis * 0.16, overhead_start + right_axis * 0.16 + downward_fwd * (attack_range + 0.25)])
	var chest_start := global_position + Vector3(0.0, 1.22 if attack_type != "sword_overhead" else 1.48, 0.0)
	var chest_target := enemy.global_position + Vector3(0.0, 1.15, 0.0) + dir_to * 0.28
	rays.append([chest_start, chest_target])

	var best_hit: Dictionary = {}
	var best_dist_sq := INF
	for seg in rays:
		var r_from: Vector3 = seg[0]
		var r_to: Vector3 = seg[1]
		var h: Dictionary = HitRig.resolve_hit(space, r_from, r_to, base_exclude, HitRig.LAYER_PROJECTILE_MASK)
		if h.is_empty():
			continue
		if bool(h.get("is_hitbox", false)) and h.get("owner_entity") == enemy:
			var hp: Vector3 = h["position"]
			var d2 := r_from.distance_squared_to(hp)
			if hp.distance_to(global_position) <= attack_range + 0.45 and d2 < best_dist_sq:
				best_dist_sq = d2
				best_hit = h
				if bool(h.get("is_headshot", false)):
					return best_hit
	return best_hit


func _perform_melee_hit() -> void:
	var forward := -model_pivot.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right_axis := model_pivot.global_transform.basis.x
	right_axis.y = 0.0
	right_axis = right_axis.normalized() if right_axis.length_squared() > 0.0001 else Vector3.RIGHT
	var cos_half_arc := cos(deg_to_rad(attack_arc_deg * 0.5))

	var is_bow_bash := (_melee_attack_anim == "BowBash")
	var attack_type := "bash"
	var swing_dir := (forward + Vector3(0.0, 0.06, 0.0)).normalized()
	if not is_bow_bash:
		if _melee_swing_dir.length_squared() > 0.01 and _melee_swing_dir.y < -0.25:
			attack_type = "sword_overhead"
			swing_dir = (_melee_swing_dir + forward * 0.55).normalized()
		elif _melee_swing_dir.length_squared() > 0.01:
			attack_type = "sword_slash"
			swing_dir = (_melee_swing_dir + forward * 0.45).normalized()
		else:
			attack_type = "sword_overhead"
			swing_dir = (forward * 0.72 + Vector3(0.0, -0.69, 0.0)).normalized()

	var impulse := _get_melee_impulse_strength(attack_type)
	var world := get_world_3d()
	var space := world.direct_space_state if world != null else null
	var base_exclude := _get_projectile_exclude_rids()

	var hit_any := false
	var any_hs := false
	var any_kill := false
	for node in get_tree().get_nodes_in_group("enemies"):
		if not (node is Node3D) or node.get("is_dead") == true:
			continue
		var enemy := node as Node3D
		var delta_pos := enemy.global_position - global_position
		var flat := Vector3(delta_pos.x, 0.0, delta_pos.z)
		var dist := flat.length()
		if dist > attack_range:
			continue
		var dir := flat / maxf(dist, 0.001)
		var in_attack_arc := false
		if is_mounted and current_class == "warrior" and not is_bow_bash:
			# While mounted, warrior swings strictly to the left/right flanks, never forward.
			var side_dot := absf(right_axis.dot(dir))
			in_attack_arc = side_dot >= cos(deg_to_rad(55.0))
		else:
			in_attack_arc = dist < 0.7 or forward.dot(dir) >= cos_half_arc
		if in_attack_arc:
			var resolved := _resolve_melee_hit_on_enemy(enemy, forward, right_axis, attack_type, space, base_exclude)
			if resolved.is_empty():
				continue
			var hit_pos: Vector3 = resolved.get("position", enemy.global_position + Vector3(0.0, 1.12, 0.0))
			var hit_normal: Vector3 = resolved.get("normal", -forward)
			var bone_name := String(resolved.get("bone_name", "Chest"))
			var hit_zone := String(resolved.get("hit_zone", "torso"))
			var is_hs := bool(resolved.get("is_headshot", false))
			var dmg_mult := float(resolved.get("damage_multiplier", 1.0))
			var final_dmg := maxi(1, int(round(float(attack_damage) * (dmg_mult if is_hs else 1.0))))
			var hit_dir := swing_dir
			if attack_type == "sword_overhead":
				hit_dir = (Vector3(dir.x, 0.0, dir.z) * 0.60 + swing_dir * 0.75 + Vector3(0.0, -0.35, 0.0)).normalized()
			elif attack_type == "sword_slash":
				hit_dir = (Vector3(dir.x, 0.0, dir.z) * 0.55 + swing_dir * 0.65).normalized()
			else:
				hit_dir = (Vector3(dir.x, 0.0, dir.z) * 0.92 + Vector3(0.0, 0.08, 0.0)).normalized()
			var surf := _classify_arrow_enemy_surface(enemy, hit_pos, bone_name, hit_zone)
			var hit_info := {
				"hit_pos": hit_pos,
				"hit_dir": hit_dir,
				"hit_normal": hit_normal,
				"bone_name": bone_name,
				"hit_zone": hit_zone,
				"is_headshot": is_hs,
				"is_crit": is_hs,
				"damage_multiplier": dmg_mult if is_hs else 1.0,
				"attack_type": attack_type,
				"impulse_strength": impulse * (1.2 if is_hs else 1.0),
				"swing_dir": swing_dir,
				"is_armored": surf == "armor",
				"victim_is_player": false,
				"source_is_player": true,
				"camera": _aim_cam,
			}
			if enemy.has_method("take_damage"):
				enemy.take_damage(final_dmg, dir, true, hit_info)
				hit_any = true
				if is_hs:
					any_hs = true
				if (not is_instance_valid(enemy)) or enemy.get("is_dead") == true:
					any_kill = true

	_melee_has_prev_tip = false
	_melee_swing_dir = Vector3.ZERO
	_melee_attack_anim = ""
	if hit_any:
		hit_landed.emit(any_hs, any_kill, attack_type)
		if combat_audio != null:
			combat_audio.stream = SFX_HIT_IMPACT
			combat_audio.pitch_scale = randf_range(0.94, 1.08)
			combat_audio.play()


func take_damage(amount: int, from_dir: Vector3, hit_info: Dictionary = {}) -> void:
	if is_teleporting:
		return
	var hit_pos: Vector3 = hit_info.get("hit_pos", global_position + Vector3(0.0, 1.12, 0.0))
	var hit_dir: Vector3 = hit_info.get("hit_dir", from_dir)
	if hit_dir.length_squared() < 0.0001:
		hit_dir = from_dir
	var flat_from := Vector3(from_dir.x, 0.0, from_dir.z)
	if hit_dir.length_squared() < 0.0001:
		hit_dir = -model_pivot.global_transform.basis.z
	hit_dir = hit_dir.normalized()
	var hit_normal: Vector3 = hit_info.get("hit_normal", -hit_dir)
	var is_hs: bool = bool(hit_info.get("is_headshot", false))
	var bone_name: String = String(hit_info.get("bone_name", "Head" if is_hs else "Chest"))
	var hit_zone: String = String(hit_info.get("hit_zone", "head" if is_hs else "torso"))
	var attack_type: String = String(hit_info.get("attack_type", "sword_slash"))
	var swing_dir: Vector3 = hit_info.get("swing_dir", hit_dir)
	var is_armored: bool = bool(hit_info.get("is_armored", current_armor_set in ["knight", "raider", "blackguard", "paladin"]))
	var host: Node = get_parent()

	var can_shield := bool(CLASS_CONFIG.get(current_class, CLASS_CONFIG["warrior"])["can_use_shield"]) and current_shield_id != "none"
	if is_blocking or (can_shield and Input.is_action_pressed("block")):
		if not is_blocking:
			_start_block()
		var blk_dir := flat_from.normalized() if flat_from.length_squared() > 0.0001 else Vector3(hit_dir.x, 0.0, hit_dir.z)
		velocity.x += blk_dir.x * 3.8 * block_knockback_scale
		velocity.z += blk_dir.z * 3.8 * block_knockback_scale
		if combat_audio != null:
			combat_audio.stream = SFX_SHIELD_BLOCK
			combat_audio.pitch_scale = randf_range(0.92, 1.08)
			combat_audio.volume_db = 0.0
			combat_audio.play()
		DamageNumber.spawn(self, hit_pos, 0, {
			"is_blocked": true,
			"is_player_victim": true,
			"hit_dir": hit_dir,
		})
		if host != null:
			ImpactFeedback.play_hit(host, {
				"hit_pos": hit_pos,
				"hit_normal": hit_normal,
				"hit_dir": hit_dir,
				"is_blocked": true,
				"is_armored": true,
				"is_player_victim": true,
				"attack_type": attack_type,
				"flash": false,
				"hitstop": false,
				"camera": _aim_cam,
				"shake_scale": 0.45,
			})
		blocked.emit()
		return

	stop_meditation()
	health = maxi(0, health - amount)
	var is_kill: bool = health <= 0
	var full_hit_info := hit_info.duplicate()
	full_hit_info["hit_pos"] = hit_pos
	full_hit_info["hit_dir"] = hit_dir
	full_hit_info["hit_normal"] = hit_normal
	full_hit_info["bone_name"] = bone_name
	full_hit_info["hit_zone"] = hit_zone
	full_hit_info["is_headshot"] = is_hs
	full_hit_info["is_crit"] = is_hs or bool(hit_info.get("is_crit", false))
	full_hit_info["is_kill"] = is_kill
	full_hit_info["attack_type"] = attack_type
	full_hit_info["swing_dir"] = swing_dir
	full_hit_info["is_armored"] = is_armored
	full_hit_info["victim_is_player"] = true
	full_hit_info["is_player_victim"] = true
	full_hit_info["target"] = self
	full_hit_info["camera"] = _aim_cam
	full_hit_info["flash"] = not is_kill
	_last_hit_info = full_hit_info

	health_changed.emit(health, max_health)
	damaged.emit()
	_spawn_blood(-hit_dir, hit_pos, is_hs)
	DamageNumber.spawn(self, hit_pos, amount, {
		"is_headshot": is_hs,
		"is_crit": bool(full_hit_info["is_crit"]),
		"is_kill": is_kill,
		"is_player_victim": true,
		"is_armored": is_armored,
		"hit_dir": hit_dir,
	})
	if host != null:
		ImpactFeedback.play_hit(host, full_hit_info)
	if is_hs:
		CritAudio.play_from_hit_info(self, full_hit_info, is_kill)

	velocity.x += from_dir.x * 3.8
	velocity.z += from_dir.z * 3.8

	if action_audio != null:
		action_audio.stream = SFX_PLAYER_HURT
		action_audio.pitch_scale = randf_range(0.94, 1.06)
		action_audio.volume_db = -1.5
		action_audio.play()

	if is_kill:
		_cancel_class_actions()
		if _skeleton != null:
			var ragdoll_info := full_hit_info.duplicate()
			ragdoll_info["clone_visual"] = true
			ragdoll_info["parent"] = host
			ragdoll_info["initial_velocity"] = velocity
			RagdollDeath.trigger(self, _skeleton, ragdoll_info)
		ImpactFeedback.clear_flash(self)
		_is_attacking = false
		_attack_hit_pending = false
		_attack_hit_timer = 0.0
		_melee_has_prev_tip = false
		_melee_swing_dir = Vector3.ZERO
		_melee_attack_anim = ""
		if is_blocking:
			_stop_block()
		velocity = Vector3.ZERO
		global_position = _spawn_position
		_sync_mounted_horse_now(true)
		reset_physics_interpolation()
		if camera_rig != null:
			camera_rig.global_position = global_position + Vector3(0.0, _camera_rig_height, 0.0)
			camera_rig.reset_physics_interpolation()
		if spring_arm != null:
			spring_arm.reset_physics_interpolation()
		if _hit_rig != null and is_instance_valid(_hit_rig):
			_hit_rig.sync_now()
		health = max_health
		health_changed.emit(health, max_health)
		var wm := host.get_node_or_null("WaveManager") if host != null else null
		if wm != null and wm.has_method("reset_waves"):
			wm.reset_waves()


func _spawn_blood(hit_dir: Vector3, hit_pos: Vector3 = Vector3.INF, is_headshot: bool = false) -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var fx := BLOOD_SCENE.instantiate() as Node3D
	host.add_child(fx)
	fx.global_position = hit_pos if hit_pos.is_finite() else (global_position + Vector3(0.0, 1.12, 0.0))
	if fx.has_method("emit_burst"):
		fx.emit_burst(hit_dir, is_headshot, false)


func heal(amount: int) -> void:
	health = mini(max_health, health + amount)
	health_changed.emit(health, max_health)


func heal_with_heart(amount: float) -> bool:
	if health >= max_health:
		return false
	heal(int(round(amount)))
	return true


func toggle_meditation() -> void:
	if is_meditating:
		stop_meditation()
	else:
		start_meditation()


func start_meditation() -> void:
	if is_meditating or _is_attacking or is_blocking or not is_on_floor():
		return
	is_meditating = true
	_meditate_heal_accum = 0.0
	if meditate_aura != null:
		meditate_aura.visible = true
	if rune_motes != null:
		rune_motes.emitting = true
	if meditate_audio != null and meditate_audio.stream != null and not meditate_audio.playing:
		meditate_audio.play()
	meditation_changed.emit(true)
	_play_anim("Meditate", 0.18)


func stop_meditation() -> void:
	if not is_meditating:
		return
	is_meditating = false
	if meditate_aura != null:
		meditate_aura.visible = false
	if rune_motes != null:
		rune_motes.emitting = false
	if meditate_audio != null and meditate_audio.playing:
		meditate_audio.stop()
	meditation_changed.emit(false)


func _process_meditation(delta: float) -> void:
	if aura_ring != null:
		aura_ring.rotation.y += 1.4 * delta
	if health < max_health:
		_meditate_heal_accum += MEDITATE_HEAL_PER_SEC * delta
		if _meditate_heal_accum >= 1.0:
			var whole_hp: int = int(floor(_meditate_heal_accum))
			_meditate_heal_accum -= float(whole_hp)
			heal(whole_hp)
	if power_level < MAX_POWER_LEVEL:
		add_focus(MEDITATE_FOCUS_PER_SEC * delta)


func add_focus(amount: float) -> void:
	if amount <= 0.0:
		return
	if power_level >= MAX_POWER_LEVEL:
		focus = MAX_FOCUS
		power_changed.emit(power_level, focus, MAX_FOCUS)
		return
	focus += amount
	while focus >= MAX_FOCUS and power_level < MAX_POWER_LEVEL:
		focus -= MAX_FOCUS
		_level_up_power()
	if power_level >= MAX_POWER_LEVEL:
		focus = MAX_FOCUS
	power_changed.emit(power_level, focus, MAX_FOCUS)


func _level_up_power() -> void:
	power_level = mini(MAX_POWER_LEVEL, power_level + 1)
	var steps: int = power_level - 1
	max_health = _base_max_health + steps * 20
	attack_damage = _base_attack_damage + steps * 12
	walk_speed = _base_walk_speed * (1.0 + 0.06 * float(steps))
	sprint_speed = _base_sprint_speed * (1.0 + 0.06 * float(steps))
	heal(35)
	if action_audio != null:
		action_audio.stream = SFX_POWER_UP
		action_audio.pitch_scale = 1.0 + 0.03 * float(steps)
		action_audio.volume_db = -1.0
		action_audio.play()


func _update_footsteps(delta: float) -> void:
	var on_floor := is_on_floor()
	if on_floor and not _was_on_floor:
		if is_mounted:
			_play_footstep(1.5)
		else:
			_play_footstep(2.0)
			if action_audio != null:
				action_audio.stream = SFX_LAND_ARMOR
				action_audio.pitch_scale = randf_range(0.94, 1.06)
				action_audio.volume_db = -8.0
				action_audio.play()
		_step_timer = 0.25
	elif on_floor:
		var horiz_speed := Vector2(velocity.x, velocity.z).length()
		if horiz_speed > 0.35:
			_step_timer -= delta
			if _step_timer <= 0.0:
				_play_footstep()
				if is_mounted:
					_step_timer = lerpf(0.46, 0.23, clampf(horiz_speed / maxf(mounted_sprint_speed, 0.1), 0.0, 1.0))
				elif _current_anim in ["Walk", "Run"] and _anim_player != null:
					_step_timer = clampf((_anim_player.current_animation_length * 0.5) / maxf(_anim_player.speed_scale, 0.5), 0.24, 0.68)
				else:
					_step_timer = run_step_interval if horiz_speed > walk_speed + 0.6 else walk_step_interval
		else:
			_step_timer = 0.08
	_was_on_floor = on_floor


func detect_ground_surface() -> String:
	var world := get_world_3d()
	if world == null:
		return "grass"
	var space := world.direct_space_state
	if space == null:
		return "grass"

	# 1. Check non-blocking surface sensor zones (e.g. stepping stone path) on layer 8
	var pt_query := PhysicsPointQueryParameters3D.new()
	pt_query.position = global_position + Vector3(0.0, 0.12, 0.0)
	pt_query.collision_mask = 8
	pt_query.collide_with_areas = true
	pt_query.collide_with_bodies = false
	for hit in space.intersect_point(pt_query, 4):
		var col: Object = hit.get("collider")
		if col is Node:
			var sn := col as Node
			if sn.is_in_group("surface_stone"):
				return "stone"
			if sn.is_in_group("surface_sand"):
				return "sand"

	# 2. Raycast downward to solid floor colliders on layer 1
	var ray_query := PhysicsRayQueryParameters3D.create(
		global_position + Vector3(0.0, 0.30, 0.0),
		global_position + Vector3(0.0, -0.45, 0.0),
		1,
		[get_rid()]
	)
	ray_query.collide_with_areas = false
	ray_query.collide_with_bodies = true
	var res := space.intersect_ray(ray_query)
	if not res.is_empty():
		var col: Object = res.get("collider")
		if col is Node:
			var n := col as Node
			if n.is_in_group("surface_wood"):
				return "wood"
			if n.is_in_group("surface_stone"):
				return "stone"
			if n.is_in_group("surface_sand"):
				return "sand"
			if n.is_in_group("surface_grass"):
				return "grass"

	return "grass"


func _play_footstep(volume_offset_db: float = 0.0) -> void:
	if footstep_audio == null:
		return
	var surface := detect_ground_surface()
	last_detected_surface = surface
	var clips: Array = SFX_STEPS.get(surface, SFX_STEPS["grass"])
	var idx := randi() % clips.size()
	if clips.size() > 1 and idx == _last_step_indices.get(surface, -1):
		idx = (idx + 1) % clips.size()
	_last_step_indices[surface] = idx

	footstep_audio.stream = clips[idx]
	footstep_audio.pitch_scale = randf_range(0.68, 0.82) if is_mounted else randf_range(0.92, 1.08)
	footstep_audio.volume_db = -3.0 + volume_offset_db
	footstep_audio.play()


func register_interactable(target: Node) -> void:
	if target == null or target in _nearby_interactables:
		return
	_nearby_interactables.append(target)
	_refresh_active_interactable()


func unregister_interactable(target: Node) -> void:
	_nearby_interactables.erase(target)
	_refresh_active_interactable()


func _refresh_active_interactable(force_emit: bool = false) -> void:
	var valid: Array[Node] = []
	for item in _nearby_interactables:
		if is_instance_valid(item) and not item.is_queued_for_deletion():
			valid.append(item)
	_nearby_interactables = valid

	var best: Node = null
	if is_mounted and mounted_horse != null and is_instance_valid(mounted_horse):
		best = mounted_horse
	else:
		var best_priority: int = -999999
		var best_dist := INF
		for item in _nearby_interactables:
			var prio: int = int(item.get_interaction_priority()) if item.has_method("get_interaction_priority") else 0
			var pos: Vector3 = item.get_interaction_position() if item.has_method("get_interaction_position") else (item as Node3D).global_position
			var dx: float = pos.x - global_position.x
			var dz: float = pos.z - global_position.z
			var dist := dx * dx + dz * dz
			if prio > best_priority or (prio == best_priority and dist < best_dist):
				best_priority = prio
				best_dist = dist
				best = item

	if best == _active_interactable and not force_emit:
		return

	if best != _active_interactable and _active_interactable != null and is_instance_valid(_active_interactable) and _active_interactable.has_method("set_highlighted"):
		_active_interactable.set_highlighted(false)

	_active_interactable = best

	if _active_interactable != null:
		if _active_interactable.has_method("set_highlighted"):
			_active_interactable.set_highlighted(true)
		var key_lbl: String = _active_interactable.get_key_label()
		var prompt: String = _active_interactable.get_prompt_text_for(self) if _active_interactable.has_method("get_prompt_text_for") else _active_interactable.get_prompt_text()
		interactable_changed.emit(true, key_lbl, prompt)
	else:
		interactable_changed.emit(false, "", "")


func _setup_aim_visuals() -> void:
	var skel := _find_skeleton(character_model)
	if skel != null:
		_nocked_arrow_attach = BoneAttachment3D.new()
		_nocked_arrow_attach.name = "BowArrowAttachment"
		_nocked_arrow_attach.bone_name = "Hand.R"
		skel.add_child(_nocked_arrow_attach)

		_bow_hand_attach = BoneAttachment3D.new()
		_bow_hand_attach.name = "BowHandAttachment"
		_bow_hand_attach.bone_name = "Hand.R"
		skel.add_child(_bow_hand_attach)

		if WEAPON_BOW_SCENE != null:
			_right_hand_bow_node = WEAPON_BOW_SCENE.instantiate() as Node3D
			if _right_hand_bow_node != null:
				_right_hand_bow_node.name = "RightHandBow"
				_right_hand_bow_node.position = Vector3(0.0, 0.08, 0.0)
				_right_hand_bow_node.rotation = Vector3(deg_to_rad(63.0), deg_to_rad(22.8), deg_to_rad(149.2))
				_bow_hand_attach.add_child(_right_hand_bow_node)
				_right_hand_bow_meshes.clear()
				_collect_meshes(_right_hand_bow_node, _right_hand_bow_meshes)
				_right_hand_bow_node.visible = (current_weapon_id == "bow")

		_nocked_arrow_node = _create_arrow_visual(false)
		_nocked_arrow_node.name = "NockedArrow"
		_nocked_arrow_node.visible = false
		add_child(_nocked_arrow_node)

		_magic_hand_attach = BoneAttachment3D.new()
		_magic_hand_attach.name = "MagicOrbAttachment"
		_magic_hand_attach.bone_name = "Hand.R"
		skel.add_child(_magic_hand_attach)
		_hand_magic_orb = _create_magic_orb_visual(true)
		_hand_magic_orb.name = "HandMagicOrb"
		_hand_magic_orb.position = Vector3(0.0, 0.72, 0.04)
		_hand_magic_orb.visible = false
		_magic_hand_attach.add_child(_hand_magic_orb)

	_charge_audio = AudioStreamPlayer3D.new()
	_charge_audio.name = "ChargeAudio"
	_charge_audio.position = Vector3(0.0, 1.3, 0.0)
	_charge_audio.volume_db = -1.5
	_charge_audio.unit_size = 8.0
	_charge_audio.max_distance = 18.0
	add_child(_charge_audio)
	_setup_first_person_rig()


func _disable_mesh_shadows(root: Node) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(root, meshes)
	for m in meshes:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _set_first_person_body_hidden(hidden: bool) -> void:
	if _fp_body_hidden == hidden:
		return
	_fp_body_hidden = hidden
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(character_model, meshes)
	var setting := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if hidden else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for m in meshes:
		m.cast_shadow = setting


func _setup_first_person_rig() -> void:
	if _aim_cam == null:
		return
	_fp_aim_rig = Node3D.new()
	_fp_aim_rig.name = "FirstPersonAimRig"
	_fp_aim_rig.visible = false
	_aim_cam.add_child(_fp_aim_rig)

	# Hunter Bow sub-rig
	_fp_bow_rig = Node3D.new()
	_fp_bow_rig.name = "FPBowRig"
	_fp_bow_rig.visible = false
	_fp_aim_rig.add_child(_fp_bow_rig)

	_fp_bow_pivot = Node3D.new()
	_fp_bow_pivot.name = "FPBowPivot"
	_fp_bow_pivot.position = Vector3(0.175, -0.14, -0.57)
	_fp_bow_pivot.rotation = Vector3(deg_to_rad(2.5), deg_to_rad(10.0), deg_to_rad(16.0))
	_fp_bow_pivot.scale = Vector3.ONE * 0.66
	_fp_bow_rig.add_child(_fp_bow_pivot)

	if WEAPON_BOW_SCENE != null:
		var bow_model := WEAPON_BOW_SCENE.instantiate() as Node3D
		if bow_model != null:
			bow_model.name = "FPBowModel"
			bow_model.rotation.y = PI
			_fp_bow_pivot.add_child(bow_model)
			var bow_meshes: Array[MeshInstance3D] = []
			_collect_meshes(bow_model, bow_meshes)
			var hide_string_mat := StandardMaterial3D.new()
			hide_string_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			hide_string_mat.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
			for bm in bow_meshes:
				bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if bm.mesh != null and bm.mesh.get_surface_count() >= 5:
					bm.set_surface_override_material(4, hide_string_mat)

	var str_mat := StandardMaterial3D.new()
	str_mat.albedo_color = Color(0.92, 0.87, 0.74)
	str_mat.roughness = 0.5
	var str_mesh := CylinderMesh.new()
	str_mesh.top_radius = 0.0045
	str_mesh.bottom_radius = 0.0045
	str_mesh.height = 1.0
	str_mesh.material = str_mat

	_fp_string_upper = MeshInstance3D.new()
	_fp_string_upper.name = "FPStringUpper"
	_fp_string_upper.mesh = str_mesh
	_fp_string_upper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fp_bow_pivot.add_child(_fp_string_upper)

	_fp_string_lower = MeshInstance3D.new()
	_fp_string_lower.name = "FPStringLower"
	_fp_string_lower.mesh = str_mesh
	_fp_string_lower.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fp_bow_pivot.add_child(_fp_string_lower)
	_update_fp_bowstring(0.02)

	_fp_arrow_node = _create_arrow_visual(false)
	_fp_arrow_node.name = "FPNockedArrow"
	_fp_arrow_node.visible = false
	_disable_mesh_shadows(_fp_arrow_node)
	_fp_bow_pivot.add_child(_fp_arrow_node)

	# Mage Staff + Orb sub-rig
	_fp_mage_rig = Node3D.new()
	_fp_mage_rig.name = "FPMageRig"
	_fp_mage_rig.visible = false
	_fp_aim_rig.add_child(_fp_mage_rig)

	_fp_staff_pivot = Node3D.new()
	_fp_staff_pivot.name = "FPStaffPivot"
	_fp_staff_pivot.position = Vector3(0.22, -0.59, -0.56)
	_fp_staff_pivot.rotation = Vector3(deg_to_rad(-16.0), 0.0, deg_to_rad(8.0))
	_fp_staff_pivot.scale = Vector3.ONE * 0.62
	_fp_mage_rig.add_child(_fp_staff_pivot)

	if WEAPON_STAFF_SCENE != null:
		var staff_model := WEAPON_STAFF_SCENE.instantiate() as Node3D
		if staff_model != null:
			staff_model.name = "FPStaffModel"
			_disable_mesh_shadows(staff_model)
			_fp_staff_pivot.add_child(staff_model)

	_fp_magic_orb = _create_magic_orb_visual(false, false)
	_fp_magic_orb.name = "FPMagicOrb"
	_fp_magic_orb.position = Vector3(0.0, 0.80, 0.0)
	_fp_magic_orb.visible = false
	_disable_mesh_shadows(_fp_magic_orb)
	_fp_magic_rings.clear()
	for r_name in ["RingA", "RingB"]:
		var ring_node := _fp_magic_orb.get_node_or_null(r_name) as MeshInstance3D
		if ring_node != null:
			_fp_magic_rings.append(ring_node)
	_fp_staff_pivot.add_child(_fp_magic_orb)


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


func _create_arrow_visual(with_air_vfx: bool = false) -> Node3D:
	var arrow_root := Node3D.new()

	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.0095
	shaft_mesh.bottom_radius = 0.0095
	shaft_mesh.height = 0.76
	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = Color(0.76, 0.56, 0.32)
	shaft_mat.roughness = 0.55
	shaft_mesh.material = shaft_mat
	var shaft := MeshInstance3D.new()
	shaft.name = "Shaft"
	shaft.mesh = shaft_mesh
	shaft.rotation.x = PI * 0.5
	arrow_root.add_child(shaft)

	var ferrule_mesh := CylinderMesh.new()
	ferrule_mesh.top_radius = 0.013
	ferrule_mesh.bottom_radius = 0.013
	ferrule_mesh.height = 0.026
	var ferrule_mat := StandardMaterial3D.new()
	ferrule_mat.albedo_color = Color(0.84, 0.64, 0.24)
	ferrule_mat.metallic = 0.85
	ferrule_mat.roughness = 0.32
	ferrule_mesh.material = ferrule_mat
	var ferrule := MeshInstance3D.new()
	ferrule.name = "Ferrule"
	ferrule.mesh = ferrule_mesh
	ferrule.rotation.x = PI * 0.5
	ferrule.position.z = -0.37
	arrow_root.add_child(ferrule)

	var tip_mesh := CylinderMesh.new()
	tip_mesh.top_radius = 0.0015
	tip_mesh.bottom_radius = 0.021
	tip_mesh.height = 0.115
	var tip_mat := StandardMaterial3D.new()
	tip_mat.albedo_color = Color(0.92, 0.96, 1.0)
	tip_mat.metallic = 0.92
	tip_mat.roughness = 0.20
	tip_mesh.material = tip_mat
	var tip := MeshInstance3D.new()
	tip.name = "Broadhead"
	tip.mesh = tip_mesh
	tip.rotation.x = -PI * 0.5
	tip.position.z = -0.44
	arrow_root.add_child(tip)

	var fletch_mesh := BoxMesh.new()
	fletch_mesh.size = Vector3(0.054, 0.004, 0.135)
	var fletch_mat := StandardMaterial3D.new()
	fletch_mat.albedo_color = Color(0.95, 0.98, 0.92)
	fletch_mat.emission_enabled = true
	fletch_mat.emission = Color(0.85, 0.98, 0.88)
	fletch_mat.emission_energy_multiplier = 0.18
	fletch_mesh.material = fletch_mat

	var spine_mesh := BoxMesh.new()
	spine_mesh.size = Vector3(0.017, 0.006, 0.138)
	var spine_mat := StandardMaterial3D.new()
	spine_mat.albedo_color = Color(0.18, 0.72, 0.34)
	spine_mesh.material = spine_mat

	for i in range(3):
		var rot_z := float(i) * (TAU / 3.0)
		var fl := MeshInstance3D.new()
		fl.mesh = fletch_mesh
		fl.position.z = 0.285
		fl.rotation.z = rot_z
		arrow_root.add_child(fl)
		var sp := MeshInstance3D.new()
		sp.mesh = spine_mesh
		sp.position.z = 0.285
		sp.rotation.z = rot_z
		arrow_root.add_child(sp)

	var nock_mesh := CylinderMesh.new()
	nock_mesh.top_radius = 0.011
	nock_mesh.bottom_radius = 0.009
	nock_mesh.height = 0.022
	nock_mesh.material = fletch_mat
	var nock := MeshInstance3D.new()
	nock.name = "Nock"
	nock.mesh = nock_mesh
	nock.rotation.x = PI * 0.5
	nock.position.z = 0.385
	arrow_root.add_child(nock)

	if with_air_vfx:
		var vfx_root := Node3D.new()
		vfx_root.name = "AirTearVFX"
		arrow_root.add_child(vfx_root)

		if ARROW_AIR_TEAR_SHADER != null:
			var outer_cone := MeshInstance3D.new()
			outer_cone.name = "OuterSlipstreamCone"
			var outer_mesh := CylinderMesh.new()
			outer_mesh.top_radius = 0.012
			outer_mesh.bottom_radius = 0.115
			outer_mesh.height = 1.18
			outer_mesh.radial_segments = 20
			outer_mesh.rings = 8
			outer_mesh.cap_top = false
			outer_mesh.cap_bottom = false
			outer_cone.mesh = outer_mesh
			outer_cone.rotation.x = -PI * 0.5
			outer_cone.position.z = 0.22
			outer_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var outer_mat := ShaderMaterial.new()
			outer_mat.shader = ARROW_AIR_TEAR_SHADER
			outer_mat.set_shader_parameter("cone_length", 1.18)
			outer_mat.set_shader_parameter("flow_speed", 22.0)
			outer_mat.set_shader_parameter("intensity", 1.05)
			outer_cone.material_override = outer_mat
			vfx_root.add_child(outer_cone)

			var inner_cone := MeshInstance3D.new()
			inner_cone.name = "InnerVortexSheath"
			var inner_mesh := CylinderMesh.new()
			inner_mesh.top_radius = 0.008
			inner_mesh.bottom_radius = 0.052
			inner_mesh.height = 0.78
			inner_mesh.radial_segments = 18
			inner_mesh.rings = 6
			inner_mesh.cap_top = false
			inner_mesh.cap_bottom = false
			inner_cone.mesh = inner_mesh
			inner_cone.rotation.x = -PI * 0.5
			inner_cone.position.z = 0.04
			inner_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var inner_mat := ShaderMaterial.new()
			inner_mat.shader = ARROW_AIR_TEAR_SHADER
			inner_mat.set_shader_parameter("cone_length", 0.78)
			inner_mat.set_shader_parameter("flow_speed", 28.0)
			inner_mat.set_shader_parameter("intensity", 1.25)
			inner_mat.set_shader_parameter("core_color", Color(1.0, 1.0, 1.0))
			inner_cone.material_override = inner_mat
			vfx_root.add_child(inner_cone)

		if ARROW_AIR_REFRACT_SHADER != null:
			var bow_wave := MeshInstance3D.new()
			bow_wave.name = "BowWaveRefract"
			var wave_quad := QuadMesh.new()
			wave_quad.size = Vector2(0.30, 0.30)
			bow_wave.mesh = wave_quad
			bow_wave.position.z = -0.26
			bow_wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var wave_mat := ShaderMaterial.new()
			wave_mat.shader = ARROW_AIR_REFRACT_SHADER
			wave_mat.set_shader_parameter("ring_progress", 0.12)
			wave_mat.set_shader_parameter("refract_strength", 0.018)
			wave_mat.set_shader_parameter("rim_intensity", 0.85)
			bow_wave.material_override = wave_mat
			vfx_root.add_child(bow_wave)

		var wisps := CPUParticles3D.new()
		wisps.name = "WindWisps"
		wisps.amount = 14
		wisps.lifetime = 0.18
		wisps.local_coords = false
		wisps.position.z = 0.22
		wisps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var wisp_mesh := BoxMesh.new()
		wisp_mesh.size = Vector3(0.008, 0.008, 0.10)
		var wisp_mat := StandardMaterial3D.new()
		wisp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wisp_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wisp_mat.albedo_color = Color(0.86, 0.95, 1.0, 0.50)
		wisp_mesh.material = wisp_mat
		wisps.mesh = wisp_mesh
		wisps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		wisps.emission_sphere_radius = 0.032
		wisps.gravity = Vector3.ZERO
		wisps.initial_velocity_min = 0.4
		wisps.initial_velocity_max = 1.6
		vfx_root.add_child(wisps)

	return arrow_root


func _create_magic_orb_visual(is_hand_preview: bool, is_projectile: bool = false) -> Node3D:
	var orb_root := Node3D.new()

	var core_mesh := SphereMesh.new()
	core_mesh.radius = 0.115
	core_mesh.height = 0.23
	var core_mat := StandardMaterial3D.new()
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.albedo_color = Color(0.65, 0.96, 1.0, 1.0)
	core_mesh.material = core_mat
	var core := MeshInstance3D.new()
	core.name = "Core"
	core.mesh = core_mesh
	orb_root.add_child(core)

	var aura_mesh := SphereMesh.new()
	aura_mesh.radius = 0.175
	aura_mesh.height = 0.35
	var aura_mat := StandardMaterial3D.new()
	aura_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	aura_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	aura_mat.albedo_color = Color(0.24, 0.62, 1.0, 0.36)
	aura_mesh.material = aura_mat
	var aura := MeshInstance3D.new()
	aura.name = "Aura"
	aura.mesh = aura_mesh
	orb_root.add_child(aura)

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.19
	ring_mesh.outer_radius = 0.22
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 8
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(0.55, 0.85, 1.0, 0.85)
	ring_mesh.material = ring_mat

	var ring_a := MeshInstance3D.new()
	ring_a.name = "RingA"
	ring_a.mesh = ring_mesh
	ring_a.rotation = Vector3(0.45, 0.0, 0.3)
	orb_root.add_child(ring_a)

	var ring_b := MeshInstance3D.new()
	ring_b.name = "RingB"
	ring_b.mesh = ring_mesh
	ring_b.rotation = Vector3(-0.55, 0.4, -0.35)
	orb_root.add_child(ring_b)

	if is_hand_preview:
		_hand_magic_rings = [ring_a, ring_b]

	if is_projectile and ARROW_AIR_TEAR_SHADER != null:
		var wake := MeshInstance3D.new()
		wake.name = "OrbAirWake"
		var wake_mesh := CylinderMesh.new()
		wake_mesh.top_radius = 0.035
		wake_mesh.bottom_radius = 0.28
		wake_mesh.height = 1.65
		wake_mesh.radial_segments = 24
		wake_mesh.rings = 8
		wake_mesh.cap_top = false
		wake_mesh.cap_bottom = false
		wake.mesh = wake_mesh
		wake.rotation.x = -PI * 0.5
		wake.position.z = 0.62
		wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var wake_mat := ShaderMaterial.new()
		wake_mat.shader = ARROW_AIR_TEAR_SHADER
		wake_mat.set_shader_parameter("core_color", Color(0.84, 0.99, 1.0))
		wake_mat.set_shader_parameter("wake_color", Color(0.20, 0.65, 1.0))
		wake_mat.set_shader_parameter("cone_length", 1.65)
		wake_mat.set_shader_parameter("flow_speed", 22.0)
		wake_mat.set_shader_parameter("intensity", 1.45)
		wake.material_override = wake_mat
		orb_root.add_child(wake)

	var light := OmniLight3D.new()
	light.name = "OrbLight"
	light.light_color = Color(0.35, 0.82, 1.0)
	light.light_energy = 2.2
	light.omni_range = 3.6
	orb_root.add_child(light)

	var motes := CPUParticles3D.new()
	motes.name = "OrbMotes"
	motes.amount = 14
	motes.lifetime = 0.5
	var mote_mesh := SphereMesh.new()
	mote_mesh.radius = 0.020
	mote_mesh.height = 0.040
	mote_mesh.material = core_mat
	motes.mesh = mote_mesh
	motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	motes.emission_sphere_radius = 0.20
	motes.gravity = Vector3.ZERO
	motes.initial_velocity_min = 0.1
	motes.initial_velocity_max = 0.45
	orb_root.add_child(motes)
	return orb_root


func _cancel_class_actions() -> void:
	is_hunter_aiming = false
	_aim_release_hold_timer = 0.0
	_fp_bow_recoil_time = -1.0
	_fp_mage_recoil_time = -1.0
	if is_drawing_bow:
		is_drawing_bow = false
		_bow_charge = 0.0
		if _nocked_arrow_node != null:
			_nocked_arrow_node.visible = false
	if is_charging_magic:
		is_charging_magic = false
		_magic_charge = 0.0
		if _hand_magic_orb != null:
			_hand_magic_orb.visible = false
	if _fp_arrow_node != null:
		_fp_arrow_node.visible = false
	if _fp_magic_orb != null:
		_fp_magic_orb.visible = false
	if _fp_aim_rig != null:
		_fp_aim_rig.visible = false
	_set_first_person_body_hidden(false)
	if _charge_audio != null and _charge_audio.playing:
		_charge_audio.stop()
	aim_state_changed.emit(false, "", 0.0)


func _update_aim_camera(delta: float) -> void:
	var fp_active := _is_first_person_view()
	var mounted_aim_active := _is_mounted_aim_view()
	var blend_speed := 12.0 if fp_active else (18.0 if is_mounted else 6.0)
	_aim_blend = move_toward(_aim_blend, 1.0 if fp_active else 0.0, blend_speed * delta)
	_mount_cam_blend = move_toward(_mount_cam_blend, 1.0 if is_mounted else 0.0, 7.0 * delta)
	_mounted_aim_blend = move_toward(_mounted_aim_blend, 1.0 if mounted_aim_active else 0.0, (10.0 if mounted_aim_active else 6.0) * delta)

	var t := _aim_blend * _aim_blend * (3.0 - 2.0 * _aim_blend)
	var mt := _mount_cam_blend * _mount_cam_blend * (3.0 - 2.0 * _mount_cam_blend)
	var mat := _mounted_aim_blend * _mounted_aim_blend * (3.0 - 2.0 * _mounted_aim_blend)

	var base_rig_y := lerpf(1.38, 1.50, t)
	var base_arm_pos := Vector3.ZERO
	var base_spring_len := lerpf(3.9, 0.0, t)
	var base_fov := lerpf(60.0, 52.0, t)

	# Elevated third-person mounted camera & tight over-the-shoulder aim offset (clears rider head & 2.02m ears with minimal parallax).
	var mount_rig_y := lerpf(2.40, 2.62, mat)
	var mount_arm_pos := Vector3.ZERO.lerp(Vector3(0.18, 0.24, 0.0), mat)
	var mount_spring_len := lerpf(5.6, 3.2, mat)
	var mount_fov := lerpf(62.0, 52.0, mat)

	_camera_rig_height = lerpf(base_rig_y, mount_rig_y, mt)
	if spring_arm != null:
		spring_arm.position = base_arm_pos.lerp(mount_arm_pos, mt)
		spring_arm.spring_length = lerpf(base_spring_len, mount_spring_len, mt)
	if _aim_cam != null:
		_aim_cam.fov = lerpf(base_fov, mount_fov, mt)
	_set_first_person_body_hidden((not is_mounted) and (_aim_blend > 0.45))
	var any_aim_cam := fp_active or mounted_aim_active
	if _interior_camera != null and is_instance_valid(_interior_camera) and _aim_cam != null:
		if any_aim_cam and not _aim_cam.current:
			if camera_rig != null and fp_active:
				camera_rig.rotation.y = model_pivot.rotation.y
			_aim_cam.current = true
		elif not any_aim_cam and _aim_blend <= 0.01 and _mounted_aim_blend <= 0.01 and not _interior_camera.current:
			_interior_camera.current = true

	if is_aiming():
		var mode := "magic" if is_charging_magic else "bow"
		var charge := _magic_charge if is_charging_magic else _bow_charge
		aim_state_changed.emit(true, mode, charge)
		_was_aiming_emitted = true
	elif _was_aiming_emitted:
		aim_state_changed.emit(false, "", 0.0)
		_was_aiming_emitted = false


func _align_string_segment(seg: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	if seg == null:
		return
	var d := b - a
	var seg_len := d.length()
	if seg_len < 0.001:
		return
	var y_axis := d / seg_len
	var ref := Vector3.RIGHT if absf(y_axis.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var z_axis := ref.cross(y_axis).normalized()
	var x_axis := y_axis.cross(z_axis).normalized()
	seg.transform = Transform3D(Basis(x_axis, y_axis, z_axis), (a + b) * 0.5)
	seg.scale = Vector3(1.0, seg_len, 1.0)


func _update_fp_bowstring(pull_z: float) -> void:
	var nock_pt := Vector3(0.0, 0.0, 0.146 + pull_z)
	_align_string_segment(_fp_string_upper, Vector3(0.0, 0.548, 0.146), nock_pt)
	_align_string_segment(_fp_string_lower, Vector3(0.0, -0.548, 0.146), nock_pt)


func _update_first_person_rig(delta: float) -> void:
	if _fp_aim_rig == null:
		return
	var show_fp := (not is_mounted) and (_aim_blend > 0.42) and (current_class == "hunter" or current_class == "mage")
	_fp_aim_rig.visible = show_fp
	if not show_fp:
		if _fp_bow_rig != null:
			_fp_bow_rig.visible = false
		if _fp_mage_rig != null:
			_fp_mage_rig.visible = false
		return

	var enter_t := clampf((_aim_blend - 0.42) / 0.58, 0.0, 1.0)
	if _nocked_arrow_node != null:
		_nocked_arrow_node.visible = false
	if _hand_magic_orb != null:
		_hand_magic_orb.visible = false

	var is_hunter := (current_class == "hunter")
	if _fp_bow_rig != null:
		_fp_bow_rig.visible = is_hunter
	if _fp_mage_rig != null:
		_fp_mage_rig.visible = not is_hunter

	if is_hunter and _fp_bow_pivot != null:
		var string_pull := 0.02
		if is_drawing_bow:
			string_pull = lerpf(0.02, 0.38, _bow_charge)
			if _fp_arrow_node != null:
				_fp_arrow_node.visible = true
				var tremor := Vector2.ZERO
				if _bow_charge > 0.80:
					var tick := Time.get_ticks_msec() * 0.045
					tremor = Vector2(sin(tick), cos(tick * 1.37)) * (0.0025 * ((_bow_charge - 0.80) / 0.20))
				_fp_arrow_node.position = Vector3(-0.028 + tremor.x, 0.016 + tremor.y, 0.146 + string_pull - 0.385)
			_fp_bow_pivot.position = Vector3(
				lerpf(0.20, 0.145, _bow_charge),
				lerpf(-0.19, -0.125, _bow_charge) - (1.0 - enter_t) * 0.14,
				lerpf(-0.60, -0.54, _bow_charge)
			)
			_fp_bow_pivot.rotation = Vector3(
				deg_to_rad(2.0),
				deg_to_rad(lerpf(8.0, 12.0, _bow_charge)),
				deg_to_rad(lerpf(14.0, 18.0, _bow_charge))
			)
		else:
			if _fp_arrow_node != null:
				_fp_arrow_node.visible = false
			if _fp_bow_recoil_time >= 0.0:
				_fp_bow_recoil_time += delta
				string_pull = sin(_fp_bow_recoil_time * 95.0) * exp(-_fp_bow_recoil_time * 13.0) * 0.085
				var kick := exp(-_fp_bow_recoil_time * 10.5) * sin(minf(_fp_bow_recoil_time * 18.0, PI * 0.5))
				_fp_bow_pivot.position = Vector3(0.145 + kick * 0.03, -0.125 + kick * 0.05 - (1.0 - enter_t) * 0.14, -0.54 + kick * 0.07)
				_fp_bow_pivot.rotation = Vector3(deg_to_rad(2.0 + kick * 16.0), deg_to_rad(12.0 - kick * 6.0), deg_to_rad(18.0 + kick * 10.0))
				if _fp_bow_recoil_time > 0.45:
					_fp_bow_recoil_time = -1.0
			else:
				_fp_bow_pivot.position = Vector3(0.175, -0.14 - (1.0 - enter_t) * 0.14, -0.57)
				_fp_bow_pivot.rotation = Vector3(deg_to_rad(2.5), deg_to_rad(10.0), deg_to_rad(16.0))
		_update_fp_bowstring(string_pull)
	elif not is_hunter and _fp_staff_pivot != null:
		if is_charging_magic:
			if _fp_magic_orb != null:
				_fp_magic_orb.visible = true
				var orb_s := lerpf(0.24, 0.92, _magic_charge) + 0.04 * sin(Time.get_ticks_msec() * 0.015)
				_fp_magic_orb.scale = Vector3.ONE * orb_s
				_fp_magic_orb.position = Vector3(0.0, 0.80, 0.0)
				var ring_spin := lerpf(5.0, 18.0, _magic_charge)
				for idx in range(_fp_magic_rings.size()):
					var r := _fp_magic_rings[idx]
					if is_instance_valid(r):
						r.rotation.y += delta * (ring_spin if idx == 0 else -ring_spin * 1.15)
						r.rotation.x += delta * (ring_spin * 0.55)
			_fp_staff_pivot.position = Vector3(
				lerpf(0.23, 0.18, _magic_charge),
				lerpf(-0.60, -0.55, _magic_charge) - (1.0 - enter_t) * 0.15,
				lerpf(-0.57, -0.54, _magic_charge)
			)
			_fp_staff_pivot.rotation = Vector3(
				deg_to_rad(lerpf(-14.0, -20.0, _magic_charge)),
				0.0,
				deg_to_rad(lerpf(6.0, 10.0, _magic_charge))
			)
		else:
			if _fp_magic_orb != null:
				_fp_magic_orb.visible = false
			if _fp_mage_recoil_time >= 0.0:
				_fp_mage_recoil_time += delta
				var thrust := exp(-_fp_mage_recoil_time * 9.0) * sin(minf(_fp_mage_recoil_time * 16.0, PI))
				_fp_staff_pivot.position = Vector3(0.18 - thrust * 0.06, -0.55 + thrust * 0.08 - (1.0 - enter_t) * 0.15, -0.54 - thrust * 0.18)
				_fp_staff_pivot.rotation = Vector3(deg_to_rad(-20.0 - thrust * 24.0), 0.0, deg_to_rad(10.0 - thrust * 4.0))
				if _fp_mage_recoil_time > 0.50:
					_fp_mage_recoil_time = -1.0
			else:
				_fp_staff_pivot.position = Vector3(0.22, -0.59 - (1.0 - enter_t) * 0.15, -0.56)
				_fp_staff_pivot.rotation = Vector3(deg_to_rad(-16.0), 0.0, deg_to_rad(8.0))


func _get_projectile_exclude_rids() -> Array[RID]:
	var rids: Array[RID] = _hit_rig.get_exclude_rids() if (_hit_rig != null and is_instance_valid(_hit_rig)) else [get_rid()]
	if is_mounted and mounted_horse != null and is_instance_valid(mounted_horse) and mounted_horse is CollisionObject3D:
		rids.append((mounted_horse as CollisionObject3D).get_rid())
	var host := get_parent()
	if host != null:
		var wb := host.get_node_or_null("WorldBounds")
		if wb is CollisionObject3D:
			rids.append((wb as CollisionObject3D).get_rid())
	return rids


func _get_aim_ray() -> Dictionary:
	if _aim_cam == null:
		var fwd := -model_pivot.global_transform.basis.z
		fwd.y = 0.0
		var fallback_dir := fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD
		var fallback_orig := global_position + Vector3(0.0, 1.38, 0.0)
		return {"orig": fallback_orig, "start": fallback_orig, "dir": fallback_dir}
	var vp := get_viewport()
	var center := (vp.get_visible_rect().size * 0.5) if vp != null else Vector2(960.0, 540.0)
	var ray_orig := _aim_cam.project_ray_origin(center)
	var ray_dir := _aim_cam.project_ray_normal(center)
	var ray_start := ray_orig
	if is_mounted or (spring_arm != null and spring_arm.spring_length > 0.08):
		# Advance ray origin to the player plane so objects behind the player/horse never steal the reticle ray
		# and close targets directly in front are never rejected.
		var forward_to_player := (global_position - ray_orig).dot(ray_dir)
		if forward_to_player > 0.0:
			ray_start = ray_orig + ray_dir * maxf(0.0, forward_to_player - 0.10)
	return {"orig": ray_orig, "start": ray_start, "dir": ray_dir}


func _get_aim_target_point(max_dist: float = 80.0) -> Vector3:
	var aim := _get_aim_ray()
	var ray_orig: Vector3 = aim["orig"]
	var ray_start: Vector3 = aim["start"]
	var ray_dir: Vector3 = aim["dir"]
	var world := get_world_3d()
	if world != null and world.direct_space_state != null:
		var hit := _resolve_live_hit(world.direct_space_state, ray_start, ray_orig + ray_dir * max_dist, _get_projectile_exclude_rids())
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			if bool(hit.get("is_hitbox", false)):
				return hit_pos
			if ray_start.distance_to(hit_pos) > 0.15:
				return hit_pos
	return ray_orig + ray_dir * max_dist


func _resolve_live_hit(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, base_exclude: Array[RID], radius: float = 0.0, mask: int = HitRig.LAYER_PROJECTILE_MASK) -> Dictionary:
	var exclude := base_exclude.duplicate()
	for _attempt in range(3):
		var hit: Dictionary = HitRig.sweep_sphere(space, from, to, radius, exclude, mask) if radius > 0.0 else HitRig.resolve_hit(space, from, to, exclude, mask)
		if hit.is_empty():
			return {}
		if bool(hit.get("is_hitbox", false)):
			var ent: Variant = hit.get("owner_entity")
			if ent == null or not is_instance_valid(ent) or ent.get("is_dead") == true:
				var bad_rid: RID = hit.get("rid", RID())
				if bad_rid.is_valid():
					exclude.append(bad_rid)
					continue
				return {}
		return hit
	return {}


func _safe_look_at(node: Node3D, origin: Vector3, dir: Vector3) -> void:
	var safe_dir := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	var up_vec := Vector3.RIGHT if absf(safe_dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	node.look_at(origin + safe_dir, up_vec)


func _get_bow_grip_world_pos() -> Vector3:
	if _right_hand_bow_node != null and is_instance_valid(_right_hand_bow_node) and _right_hand_bow_node.visible:
		return _right_hand_bow_node.global_position
	if _nocked_arrow_attach != null:
		return _nocked_arrow_attach.global_position
	return global_position + Vector3(0.0, 1.32 + (model_pivot.position.y if is_mounted and model_pivot != null else 0.0), 0.0)


func _sync_nocked_arrow_transform() -> void:
	if _nocked_arrow_node == null or not _nocked_arrow_node.visible:
		return
	var bow_pos := _get_bow_grip_world_pos()
	var target_pt := _get_aim_target_point(80.0)
	var aim_dir := (target_pt - bow_pos).normalized()
	if aim_dir.length_squared() < 0.0001:
		aim_dir = -model_pivot.global_transform.basis.z.normalized()
	var pos := bow_pos + aim_dir * lerpf(0.18, -0.06, _bow_charge) + Vector3(0.0, 0.03, 0.0)
	_nocked_arrow_node.global_position = pos
	_safe_look_at(_nocked_arrow_node, pos, aim_dir)


func _start_bow_draw() -> void:
	if is_drawing_bow or _is_attacking or is_teleporting:
		return
	stop_meditation()
	is_drawing_bow = true
	is_hunter_aiming = true
	_bow_charge = 0.0
	_current_anim = ""
	_play_anim("BowDraw", 0.06)
	if _nocked_arrow_node != null:
		_nocked_arrow_node.visible = true
		_sync_nocked_arrow_transform()
	if _charge_audio != null and SFX_BOW_DRAW != null:
		_charge_audio.stream = SFX_BOW_DRAW
		_charge_audio.volume_db = -1.5
		_charge_audio.pitch_scale = randf_range(0.96, 1.04)
		_charge_audio.play()


func _update_bow_draw(delta: float) -> void:
	_bow_charge = clampf(_bow_charge + delta / BOW_FULL_CHARGE_TIME, 0.0, 1.0)
	_sync_nocked_arrow_transform()


func _release_bow_draw() -> void:
	if not is_drawing_bow:
		return
	var released_charge := _bow_charge
	var launch_pos := Vector3.INF
	if _fp_arrow_node != null and _fp_aim_rig != null and _fp_aim_rig.visible:
		launch_pos = _fp_arrow_node.global_position
	elif _nocked_arrow_node != null and _nocked_arrow_node.visible:
		launch_pos = _nocked_arrow_node.global_position
	is_drawing_bow = false
	is_hunter_aiming = false
	_bow_charge = 0.0
	_aim_release_hold_timer = 0.38
	_fp_bow_recoil_time = 0.0
	if _fp_arrow_node != null:
		_fp_arrow_node.visible = false
	if _nocked_arrow_node != null:
		_nocked_arrow_node.visible = false
	if _charge_audio != null and _charge_audio.playing:
		_charge_audio.stop()

	_is_attacking = true
	_current_anim = ""
	if _anim_player != null and _anim_player.has_animation("BowRelease"):
		_play_anim("BowRelease", 0.04)
	elif _anim_player != null and _anim_player.has_animation("BowAttack"):
		_play_anim("BowAttack", 0.04)
	else:
		_is_attacking = false

	_fire_bow_arrow(clampf(released_charge, 0.0, 1.0), launch_pos)
	if combat_audio != null and SFX_BOW_RELEASE != null:
		combat_audio.stream = SFX_BOW_RELEASE
		combat_audio.volume_db = 1.5
		combat_audio.pitch_scale = randf_range(0.96, 1.05)
		combat_audio.play()


func _start_magic_charge() -> void:
	if is_charging_magic or _is_attacking or is_teleporting:
		return
	stop_meditation()
	is_charging_magic = true
	_magic_charge = 0.0
	_current_anim = ""
	_play_anim("MageCharge", 0.10)
	if _hand_magic_orb != null:
		_hand_magic_orb.visible = true
		_hand_magic_orb.scale = Vector3.ONE * 0.18
	if _charge_audio != null and SFX_MAGIC_CHARGE != null:
		var wav := SFX_MAGIC_CHARGE.duplicate() as AudioStreamWAV
		if wav != null:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(wav.get_length() * float(wav.mix_rate))
			_charge_audio.stream = wav
		else:
			_charge_audio.stream = SFX_MAGIC_CHARGE
		_charge_audio.pitch_scale = 1.0
		_charge_audio.play()


func _update_magic_charge(delta: float) -> void:
	_magic_charge = clampf(_magic_charge + delta / MAGIC_FULL_CHARGE_TIME, 0.0, 1.0)
	if _hand_magic_orb != null:
		var s := lerpf(0.22, 1.05, _magic_charge) + 0.05 * sin(Time.get_ticks_msec() * 0.012)
		_hand_magic_orb.scale = Vector3.ONE * s
		for idx in range(_hand_magic_rings.size()):
			var r := _hand_magic_rings[idx]
			if is_instance_valid(r):
				r.rotation.y += delta * (4.5 if idx == 0 else -5.5)
				r.rotation.x += delta * 2.4


func _release_magic_orb() -> void:
	if not is_charging_magic:
		return
	var released_charge := _magic_charge
	var spawn_pos := global_position + Vector3(0.0, 1.32 + (model_pivot.position.y if is_mounted and model_pivot != null else 0.0), 0.0)
	if _fp_magic_orb != null and _fp_aim_rig != null and _fp_aim_rig.visible:
		spawn_pos = _fp_magic_orb.global_position
	elif _hand_magic_orb != null:
		spawn_pos = _hand_magic_orb.global_position
	is_charging_magic = false
	_magic_charge = 0.0
	_aim_release_hold_timer = 0.42
	_fp_mage_recoil_time = 0.0
	if _fp_magic_orb != null:
		_fp_magic_orb.visible = false
	if _hand_magic_orb != null:
		_hand_magic_orb.visible = false
	if _charge_audio != null and _charge_audio.playing:
		_charge_audio.stop()

	_is_attacking = true
	_current_anim = ""
	if _anim_player != null and _anim_player.has_animation("MageCast"):
		_play_anim("MageCast", 0.05)
	elif _anim_player != null and _anim_player.has_animation("Attack"):
		_play_anim("Attack", 0.05)
	else:
		_is_attacking = false

	_fire_magic_orb(spawn_pos, clampf(released_charge, 0.0, 1.0))
	if combat_audio != null and SFX_MAGIC_CAST != null:
		combat_audio.stream = SFX_MAGIC_CAST
		combat_audio.pitch_scale = randf_range(0.96, 1.08)
		combat_audio.play()


func _start_attack() -> void:
	if _anim_player == null:
		return
	var is_bow_bash := (current_class == "hunter" or current_weapon_id == "bow") and _anim_player.has_animation("BowBash")
	var anim_name := "BowBash" if is_bow_bash else "Attack"
	if not _anim_player.has_animation(anim_name):
		return
	_is_attacking = true
	_attack_hit_pending = true
	_attack_hit_timer = 0.25
	_melee_attack_anim = anim_name
	_melee_has_prev_tip = false
	_melee_swing_dir = Vector3.ZERO
	_current_anim = anim_name
	_anim_player.play(anim_name, 0.08)
	_sample_melee_swing_motion()
	if is_bow_bash and combat_audio != null and SFX_BOW_BASH != null:
		combat_audio.stream = SFX_BOW_BASH
		combat_audio.volume_db = -0.5
		combat_audio.pitch_scale = randf_range(0.94, 1.08)
		combat_audio.play()
	else:
		_play_sword_swing()


func _fire_bow_arrow(charge: float = 1.0, launch_pos_override: Vector3 = Vector3.INF) -> void:
	var host := get_parent()
	if host == null:
		return
	var fallback_pos := _get_bow_grip_world_pos()
	var spawn_pos := launch_pos_override if launch_pos_override.is_finite() else fallback_pos
	var aim := _get_aim_ray()
	var sim_start: Vector3 = aim["start"]
	var aim_dir: Vector3 = aim["dir"]
	var target_pt := _get_aim_target_point(80.0)
	var to_target := target_pt - sim_start
	var target_dist := to_target.length()
	var dir := (to_target / target_dist) if target_dist > 0.05 else aim_dir
	if dir.dot(aim_dir) < 0.5:
		dir = aim_dir
	var raw_vis_off: Vector3 = spawn_pos - sim_start
	var fwd_off: float = clampf(raw_vis_off.dot(dir), 0.0, maxf(0.0, target_dist - 0.15))
	var lat_off: Vector3 = raw_vis_off - dir * raw_vis_off.dot(dir)
	var visual_offset: Vector3 = lat_off + dir * fwd_off

	var c := clampf(charge, 0.0, 1.0)
	var arrow_root := _create_arrow_visual(true)
	arrow_root.name = "FiredArrow"
	var charge_pwr := lerpf(0.35, 1.35, c)
	var vfx_root := arrow_root.get_node_or_null("AirTearVFX")
	if vfx_root != null:
		for child in vfx_root.get_children():
			if child is MeshInstance3D:
				var smat := (child as MeshInstance3D).material_override as ShaderMaterial
				if smat != null:
					smat.set_shader_parameter("charge_power", charge_pwr)

	var flight_audio := AudioStreamPlayer3D.new()
	flight_audio.name = "ArrowFlightAudio"
	flight_audio.stream = _arrow_fly_wav_loop if _arrow_fly_wav_loop != null else SFX_ARROW_FLY_LOOP
	flight_audio.volume_db = 1.5
	flight_audio.unit_size = 10.0
	flight_audio.max_distance = 36.0
	flight_audio.pitch_scale = lerpf(0.84, 1.26, c)
	flight_audio.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	flight_audio.autoplay = false
	arrow_root.add_child(flight_audio)

	host.add_child(arrow_root)
	var start_pos := sim_start + visual_offset
	arrow_root.global_position = start_pos
	_safe_look_at(arrow_root, start_pos, dir)
	if flight_audio.stream != null:
		flight_audio.play()

	_spawn_arrow_air_ring(start_pos, dir, c)

	var arrow_trail := PROJECTILE_TRAIL_SCRIPT.new() as Node3D
	arrow_trail.name = "ProjectileTrail"
	arrow_trail.call(
		"setup",
		lerpf(0.22, 0.34, c),
		lerpf(0.065, 0.115, c),
		Color(1.0, 0.96, 0.84, lerpf(0.58, 0.88, c)),
		Color(0.75, 0.88, 1.0, 0.0),
		0.006,
		0.08
	)
	arrow_root.add_child(arrow_trail)

	var launch_speed := lerpf(10.5, 34.0, pow(c, 0.85))
	var dmg := maxi(5, int(round(float(attack_damage) * lerpf(0.35, 1.95, pow(c, 1.15)))))
	_active_arrows.append({
		"node": arrow_root,
		"sim_pos": sim_start,
		"visual_offset": visual_offset,
		"visual_blend": 0.0,
		"visual_blend_dur": 0.08,
		"vel": dir * launch_speed,
		"dir": dir,
		"speed": launch_speed,
		"gravity": ARROW_GRAVITY,
		"roll": 0.0,
		"life": 6.5,
		"damage": dmg,
		"charge": c,
		"ring_timer": 0.04,
	})


func _fire_magic_orb(spawn_pos: Vector3, charge: float) -> void:
	var host := get_parent()
	if host == null:
		return
	var aim := _get_aim_ray()
	var sim_start: Vector3 = aim["start"]
	var aim_dir: Vector3 = aim["dir"]
	var target_pt := _get_aim_target_point(80.0)
	var to_target := target_pt - sim_start
	var target_dist := to_target.length()
	var dir := (to_target / target_dist) if target_dist > 0.05 else aim_dir
	if dir.dot(aim_dir) < 0.5:
		dir = aim_dir
	var raw_vis_off: Vector3 = spawn_pos - sim_start
	var fwd_off: float = clampf(raw_vis_off.dot(dir), 0.0, maxf(0.0, target_dist - 0.15))
	var lat_off: Vector3 = raw_vis_off - dir * raw_vis_off.dot(dir)
	var visual_offset: Vector3 = lat_off + dir * fwd_off

	var c := clampf(charge, 0.0, 1.0)
	var base_scale := lerpf(0.48, 1.35, c)
	var orb_root := _create_magic_orb_visual(false, true)
	orb_root.name = "FiredMagicOrb"
	orb_root.scale = Vector3.ONE * base_scale
	host.add_child(orb_root)
	var start_pos := sim_start + visual_offset
	orb_root.global_position = start_pos
	_safe_look_at(orb_root, start_pos, dir)
	_spawn_arrow_air_ring(start_pos, dir, c, Color(0.42, 0.92, 1.0), 0.85)

	var orb_trail := PROJECTILE_TRAIL_SCRIPT.new() as Node3D
	orb_trail.name = "ProjectileTrail"
	orb_trail.call(
		"setup",
		lerpf(0.30, 0.42, c),
		lerpf(0.18, 0.34, c),
		Color(0.62, 0.96, 1.0, lerpf(0.72, 0.94, c)),
		Color(0.18, 0.48, 1.0, 0.0),
		0.02,
		0.07
	)
	orb_root.add_child(orb_trail)

	var dmg := maxi(6, int(round(float(attack_damage) * lerpf(0.35, 2.15, pow(c, 1.20)))))
	_active_magic_orbs.append({
		"node": orb_root,
		"sim_pos": sim_start,
		"visual_offset": visual_offset,
		"visual_blend": 0.0,
		"visual_blend_dur": 0.10,
		"dir": dir,
		"speed": lerpf(18.0, 26.0, c),
		"life": 7.5,
		"traveled": 0.0,
		"max_distance": MAGIC_ORB_MAX_DISTANCE,
		"base_scale": base_scale,
		"damage": dmg,
		"splash_radius": lerpf(1.1, 2.8, c),
		"ring_timer": 0.07,
		"charge": c,
	})


func _update_arrows(delta: float) -> void:
	var world := get_world_3d()
	var space := world.direct_space_state if world != null else null
	var remaining: Array[Dictionary] = []

	for arrow in _active_arrows:
		var node := arrow["node"] as Node3D
		if node == null or not is_instance_valid(node):
			continue
		arrow["life"] = float(arrow["life"]) - delta
		if float(arrow["life"]) <= 0.0:
			_detach_projectile_trail(node)
			node.queue_free()
			continue

		var vel: Vector3 = arrow.get("vel", (arrow["dir"] as Vector3) * float(arrow.get("speed", 25.0)))
		var vel_prev := vel
		var grav: float = float(arrow.get("gravity", ARROW_GRAVITY))
		vel.y -= grav * delta
		arrow["vel"] = vel
		var flight_dir := vel.normalized() if vel.length_squared() > 0.0001 else Vector3.DOWN
		arrow["dir"] = flight_dir

		var charge: float = float(arrow.get("charge", 1.0))
		var step: Vector3 = (vel_prev + vel) * 0.5 * delta
		var step_len := step.length()
		var p0: Vector3 = arrow.get("sim_pos", node.global_position)
		var p1 := p0 + step
		arrow["sim_pos"] = p1
		FoliageInteraction.push_frame_interactor(p1, flight_dir, 1.45, 0.72 * lerpf(0.65, 1.15, charge))

		arrow["ring_timer"] = float(arrow.get("ring_timer", 0.0)) - delta
		if float(arrow["ring_timer"]) <= 0.0:
			arrow["ring_timer"] = 0.055
			_spawn_arrow_air_ring(p0 - flight_dir * 0.18, flight_dir, charge)

		var world_hit: Dictionary = {}
		var world_hit_dist_sq := INF
		if space != null:
			var exclude := _get_projectile_exclude_rids()
			world_hit = _resolve_live_hit(space, p0, p1, exclude)
			if not world_hit.is_empty():
				world_hit_dist_sq = p0.distance_squared_to(world_hit["position"])
			if world_hit.is_empty() or not bool(world_hit.get("is_hitbox", false)):
				var hb_hit := _resolve_live_hit(space, p0, p1, exclude, 0.055, HitRig.LAYER_HITBOX)
				if not hb_hit.is_empty():
					var hb_dist_sq := p0.distance_squared_to(hb_hit["position"])
					if world_hit.is_empty() or hb_dist_sq <= world_hit_dist_sq:
						world_hit = hb_hit
						world_hit_dist_sq = hb_dist_sq

		var hit_loot: Node3D = null
		var hit_loot_pos := Vector3.ZERO
		var best_loot_dist := INF
		for loot_obj in get_tree().get_nodes_in_group("loot_drops"):
			if not (loot_obj is Node3D) or loot_obj.is_queued_for_deletion():
				continue
			var l3 := loot_obj as Node3D
			var target_pt := l3.global_position + Vector3(0.0, 0.72, 0.0)
			var seg_t := clampf((target_pt - p0).dot(flight_dir) / maxf(step_len, 0.001), 0.0, 1.0)
			var closest := p0 + flight_dir * (seg_t * step_len)
			if closest.distance_to(target_pt) <= 0.48:
				var d2 := p0.distance_squared_to(closest)
				if d2 < best_loot_dist:
					best_loot_dist = d2
					hit_loot = l3
					hit_loot_pos = closest

		if hit_loot != null and best_loot_dist < world_hit_dist_sq:
			var loot_surface := _classify_arrow_loot_surface(hit_loot)
			last_arrow_was_headshot = false
			last_arrow_damage = 0
			_play_arrow_impact_at(hit_loot_pos, loot_surface)
			if loot_surface == "armor":
				_spawn_metal_sparks(hit_loot_pos, -flight_dir)
			_detach_projectile_trail(node)
			node.queue_free()
			continue

		if not world_hit.is_empty():
			var hit_pos: Vector3 = world_hit["position"]
			var hit_normal: Vector3 = world_hit.get("normal", -flight_dir)
			if bool(world_hit.get("is_hitbox", false)):
				var owner_obj: Variant = world_hit.get("owner_entity")
				if owner_obj is Node3D and (owner_obj as Node).is_in_group("enemies") and owner_obj.get("is_dead") != true:
					var hit_enemy := owner_obj as Node3D
					var bone_name := String(world_hit.get("bone_name", "Chest"))
					var hit_zone := String(world_hit.get("hit_zone", "torso"))
					var is_hs := bool(world_hit.get("is_headshot", false))
					var dmg_mult := float(world_hit.get("damage_multiplier", ARROW_HEADSHOT_MULT if is_hs else 1.0))
					var surface := _classify_arrow_enemy_surface(hit_enemy, hit_pos, bone_name, hit_zone)
					var final_dmg := maxi(1, int(round(float(arrow["damage"]) * dmg_mult)))
					last_arrow_was_headshot = is_hs
					last_arrow_damage = final_dmg
					var flat_dir := Vector3(flight_dir.x, 0.0, flight_dir.z)
					flat_dir = flat_dir.normalized() if flat_dir.length_squared() > 0.0001 else flight_dir
					var hit_info := {
						"hit_pos": hit_pos,
						"hit_dir": flight_dir,
						"hit_normal": hit_normal,
						"bone_name": bone_name,
						"hit_zone": hit_zone,
						"is_headshot": is_hs,
						"is_crit": is_hs,
						"damage_multiplier": dmg_mult,
						"attack_type": "arrow",
						"impulse_strength": lerpf(78.0, 128.0, charge) * (1.28 if is_hs else 1.0),
						"swing_dir": flight_dir,
						"is_armored": surface == "armor",
						"victim_is_player": false,
						"source_is_player": true,
						"camera": _aim_cam,
					}
					if hit_enemy.has_method("take_damage"):
						hit_enemy.take_damage(final_dmg, flat_dir, false, hit_info)
					var is_kill: bool = (not is_instance_valid(hit_enemy)) or (hit_enemy.get("is_dead") == true)
					_play_arrow_impact_at(hit_pos, surface, 1.5 if is_hs else 0.0)
					_spawn_arrow_air_ring(hit_pos, flight_dir, charge * (1.35 if is_hs else 1.15))
					hit_landed.emit(is_hs, is_kill, "arrow")
					if is_instance_valid(hit_enemy) and hit_enemy.get("is_dead") != true:
						_lodge_arrow_in_enemy(node, hit_enemy, hit_pos, flight_dir, bone_name)
					else:
						_detach_projectile_trail(node)
						node.queue_free()
					continue
			var collider: Object = world_hit.get("collider")
			var static_surface := _classify_arrow_static_surface(collider, hit_pos, hit_normal)
			FoliageInteraction.add_impulse(
				hit_pos,
				flight_dir,
				2.8 if static_surface == "tree" else 2.2,
				1.25 if static_surface == "tree" else 0.85,
				0.90,
				18.0
			)
			last_arrow_was_headshot = false
			last_arrow_damage = 0
			_play_arrow_impact_at(hit_pos, static_surface)
			if static_surface == "stone":
				_spawn_metal_sparks(hit_pos, hit_normal)
				_detach_projectile_trail(node)
				node.queue_free()
			else:
				_lodge_arrow(node, hit_pos, flight_dir, collider as Node3D, 12.0)
			continue

		var vis_blend: float = minf(float(arrow.get("visual_blend", 0.0)) + delta, float(arrow.get("visual_blend_dur", 0.08)))
		arrow["visual_blend"] = vis_blend
		var vis_t: float = clampf(vis_blend / maxf(float(arrow.get("visual_blend_dur", 0.08)), 0.001), 0.0, 1.0)
		var vis_rem: float = (1.0 - vis_t) * (1.0 - vis_t)
		var vis_off: Vector3 = arrow.get("visual_offset", Vector3.ZERO)
		node.global_position = p1 + vis_off * vis_rem
		_safe_look_at(node, node.global_position, flight_dir)
		var roll: float = float(arrow.get("roll", 0.0)) + 10.0 * delta
		arrow["roll"] = roll
		node.rotate_object_local(Vector3.FORWARD, roll)
		remaining.append(arrow)

	_active_arrows = remaining


func _spawn_arrow_air_ring(pos: Vector3, dir: Vector3, charge: float, rim_color: Color = Color(0.86, 0.95, 1.0), ring_scale: float = 0.48) -> void:
	var host := get_parent()
	if host == null or ARROW_AIR_REFRACT_SHADER == null:
		return
	var ring := MeshInstance3D.new()
	ring.name = "AirBreakRing"
	var quad := QuadMesh.new()
	var s := lerpf(0.28, 0.44, clampf(charge, 0.25, 1.35)) * (ring_scale / 0.48)
	quad.size = Vector2(s, s)
	ring.mesh = quad
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = ARROW_AIR_REFRACT_SHADER
	mat.set_shader_parameter("ring_progress", 0.0)
	mat.set_shader_parameter("refract_strength", lerpf(0.012, 0.022, clampf(charge, 0.25, 1.35)))
	mat.set_shader_parameter("rim_intensity", 0.85)
	mat.set_shader_parameter("rim_color", rim_color)
	ring.material_override = mat
	host.add_child(ring)
	ring.global_position = pos
	_safe_look_at(ring, pos, dir)
	_active_air_rings.append({
		"node": ring,
		"mat": mat,
		"age": 0.0,
		"duration": 0.20,
	})


func _update_air_rings(delta: float) -> void:
	var remaining: Array[Dictionary] = []
	for entry in _active_air_rings:
		var node := entry["node"] as MeshInstance3D
		if node == null or not is_instance_valid(node):
			continue
		var age: float = float(entry["age"]) + delta
		var duration: float = float(entry["duration"])
		if age >= duration:
			node.queue_free()
			continue
		entry["age"] = age
		var prog := clampf(age / maxf(duration, 0.001), 0.0, 1.0)
		var mat := entry["mat"] as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("ring_progress", prog)
		remaining.append(entry)
	_active_air_rings = remaining


func _classify_arrow_static_surface(collider: Object, hit_pos: Vector3, hit_normal: Vector3) -> String:
	if collider is Node:
		var cur: Node = collider as Node
		for _depth in range(3):
			if cur == null:
				break
			if cur.is_in_group("surface_tree") or cur.is_in_group("surface_wood"):
				return "tree"
			if cur.is_in_group("surface_grass") or cur.is_in_group("surface_ground") or cur.is_in_group("surface_sand"):
				return "ground"
			if cur.is_in_group("surface_stone"):
				return "stone"
			var lname := cur.name.to_lower()
			if "tree" in lname or "wood" in lname or "cabin" in lname or "door" in lname or "barrel" in lname:
				return "tree"
			if "ground" in lname or "meadow" in lname or "grass" in lname or "terrain" in lname:
				return "ground"
			if "rock" in lname or "stone" in lname or "fountain" in lname:
				return "stone"
			cur = cur.get_parent()
	if hit_normal.y > 0.72 and hit_pos.y < 0.30:
		return "ground"
	return "tree"


func _classify_arrow_enemy_surface(enemy: Node3D, hit_pos: Vector3, bone_name: String = "", hit_zone: String = "") -> String:
	var armor_val: Variant = enemy.get("armor_set_id")
	var armor_id := String(armor_val) if armor_val != null else ""
	if armor_id in ["", "none", "hunter", "mage"]:
		return "flesh"
	if hit_zone != "":
		if hit_zone == "head" or hit_zone == "torso":
			return "armor"
		if armor_id == "raider":
			return "flesh"
		if bone_name in ["Thigh.L", "Thigh.R", "Shin.L", "Shin.R", "Foot.L", "Foot.R", "Forearm.L", "Forearm.R", "Hand.L", "Hand.R"]:
			return "armor"
		return "flesh"
	var local_y := hit_pos.y - enemy.global_position.y
	var lateral := Vector2(hit_pos.x - enemy.global_position.x, hit_pos.z - enemy.global_position.z).length()
	if armor_id == "raider":
		if (local_y >= 1.00 and local_y <= 1.38 and lateral < 0.36) or local_y >= 1.50:
			return "armor"
		return "flesh"
	if (local_y >= 0.85 and local_y <= 1.40) or local_y >= 1.48:
		return "armor"
	return "flesh"


func _classify_arrow_loot_surface(loot: Node3D) -> String:
	var armor_val: Variant = loot.get("armor_set_id")
	if armor_val != null:
		var aset := String(armor_val)
		if aset in ["hunter", "mage"]:
			return "ground"
		return "armor"
	var item_val: Variant = loot.get("item_id")
	if item_val != null:
		var iid := String(item_val)
		if iid in ["bow", "mage_staff"]:
			return "tree"
		return "armor"
	return "armor"


func _spawn_metal_sparks(pos: Vector3, normal: Vector3) -> void:
	var host := get_parent()
	if host == null:
		return
	var fx := CPUParticles3D.new()
	fx.name = "ArrowMetalSparks"
	fx.one_shot = true
	fx.explosiveness = 1.0
	fx.amount = 14
	fx.lifetime = 0.26
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := BoxMesh.new()
	m.size = Vector3(0.018, 0.018, 0.055)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.86, 0.42)
	m.material = mat
	fx.mesh = m
	var d := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	fx.direction = d
	fx.spread = 58.0
	fx.gravity = Vector3(0.0, -9.8, 0.0)
	fx.initial_velocity_min = 3.0
	fx.initial_velocity_max = 6.8
	host.add_child(fx)
	fx.global_position = pos
	fx.emitting = true
	get_tree().create_timer(0.45).timeout.connect(fx.queue_free)


func _is_arrow_headshot(enemy: Node3D, hit_pos: Vector3) -> bool:
	var local_y := hit_pos.y - enemy.global_position.y
	var lateral := Vector2(hit_pos.x - enemy.global_position.x, hit_pos.z - enemy.global_position.z).length()
	return local_y >= 1.42 and local_y <= 1.88 and lateral <= 0.34


func _spawn_headshot_flash(pos: Vector3) -> void:
	var host := get_parent()
	if host == null:
		return
	var fx := CPUParticles3D.new()
	fx.name = "ArrowHeadshotFlash"
	fx.one_shot = true
	fx.explosiveness = 1.0
	fx.amount = 18
	fx.lifetime = 0.28
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := SphereMesh.new()
	m.radius = 0.022
	m.height = 0.044
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.36, 0.18)
	m.material = mat
	fx.mesh = m
	fx.spread = 160.0
	fx.gravity = Vector3(0.0, -4.0, 0.0)
	fx.initial_velocity_min = 2.6
	fx.initial_velocity_max = 5.8
	host.add_child(fx)
	fx.global_position = pos
	fx.emitting = true
	get_tree().create_timer(0.48).timeout.connect(fx.queue_free)


func _spawn_magic_dissolve(pos: Vector3) -> void:
	var host := get_parent()
	if host == null:
		return
	var fx := CPUParticles3D.new()
	fx.name = "MagicOrbDissolve"
	fx.one_shot = true
	fx.explosiveness = 0.85
	fx.amount = 16
	fx.lifetime = 0.55
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := SphereMesh.new()
	m.radius = 0.026
	m.height = 0.052
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.55, 0.92, 1.0, 0.72)
	m.material = mat
	fx.mesh = m
	fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fx.emission_sphere_radius = 0.22
	fx.spread = 180.0
	fx.gravity = Vector3(0.0, 1.2, 0.0)
	fx.initial_velocity_min = 0.4
	fx.initial_velocity_max = 1.6
	host.add_child(fx)
	fx.global_position = pos
	fx.emitting = true
	get_tree().create_timer(0.75).timeout.connect(fx.queue_free)


func _play_arrow_impact_at(pos: Vector3, material: String = "tree", extra_vol_db: float = 0.0) -> void:
	last_arrow_impact_material = material
	var host := get_parent()
	if host == null:
		return
	var stream: AudioStream = SFX_ARROW_IMPACT
	var vol_db := 1.5
	match material:
		"tree":
			stream = SFX_ARROW_HIT_TREE if SFX_ARROW_HIT_TREE != null else SFX_ARROW_IMPACT
			vol_db = 1.5
		"ground":
			stream = SFX_ARROW_HIT_GROUND if SFX_ARROW_HIT_GROUND != null else SFX_ARROW_IMPACT
			vol_db = 1.5
		"armor":
			stream = SFX_ARROW_HIT_ARMOR if SFX_ARROW_HIT_ARMOR != null else SFX_ARROW_IMPACT
			vol_db = 2.0
		"flesh":
			stream = SFX_ARROW_HIT_FLESH if SFX_ARROW_HIT_FLESH != null else SFX_ARROW_IMPACT
			vol_db = 2.0
		"stone":
			stream = SFX_ARROW_HIT_STONE if SFX_ARROW_HIT_STONE != null else SFX_ARROW_IMPACT
			vol_db = 1.5
	if stream == null:
		return
	var player := AudioStreamPlayer3D.new()
	player.name = "ArrowImpactAudio"
	player.stream = stream
	player.volume_db = vol_db + extra_vol_db
	player.unit_size = 11.0
	player.max_distance = 36.0
	player.pitch_scale = randf_range(0.93, 1.07)
	host.add_child(player)
	player.global_position = pos
	player.finished.connect(player.queue_free)
	player.play()


func _stop_arrow_flight_fx(arrow_node: Node3D) -> void:
	_detach_projectile_trail(arrow_node)
	var flight_audio := arrow_node.get_node_or_null("ArrowFlightAudio") as AudioStreamPlayer3D
	if flight_audio != null:
		flight_audio.autoplay = false
		flight_audio.stop()
		flight_audio.stream = null
		if flight_audio.get_parent() == arrow_node:
			arrow_node.remove_child(flight_audio)
		flight_audio.queue_free()
	var vfx_root := arrow_node.get_node_or_null("AirTearVFX")
	if vfx_root != null:
		var wisps := vfx_root.get_node_or_null("WindWisps") as CPUParticles3D
		if wisps != null:
			wisps.emitting = false
		if vfx_root is Node3D:
			(vfx_root as Node3D).visible = false


func _detach_projectile_trail(proj_node: Node3D) -> void:
	if proj_node == null or not is_instance_valid(proj_node):
		return
	var trail := proj_node.get_node_or_null("ProjectileTrail")
	if trail != null and is_instance_valid(trail) and trail.has_method("detach_and_fade"):
		trail.call("detach_and_fade")


func _lodge_arrow(arrow_node: Node3D, hit_pos: Vector3, dir: Vector3, attach_parent: Node3D = null, life_sec: float = 12.0) -> void:
	_stop_arrow_flight_fx(arrow_node)
	var stick_pos := hit_pos - dir * 0.14
	arrow_node.global_position = stick_pos
	_safe_look_at(arrow_node, stick_pos, dir)
	if attach_parent != null and is_instance_valid(attach_parent) and attach_parent != arrow_node.get_parent():
		arrow_node.reparent(attach_parent, true)
	_lodged_arrows.append({
		"node": arrow_node,
		"attach_host": null,
		"life": life_sec,
	})


func _lodge_arrow_in_enemy(arrow_node: Node3D, enemy: Node3D, hit_pos: Vector3, dir: Vector3, bone_name_override: String = "") -> void:
	_stop_arrow_flight_fx(arrow_node)
	var stick_pos := hit_pos - dir * 0.12
	arrow_node.global_position = stick_pos
	_safe_look_at(arrow_node, stick_pos, dir)

	var bone_name := bone_name_override
	if bone_name == "":
		var local_y := hit_pos.y - enemy.global_position.y
		bone_name = "Chest"
		if local_y >= 1.44:
			bone_name = "Head"
		elif local_y >= 1.12:
			bone_name = "Chest"
		elif local_y >= 0.82:
			bone_name = "Pelvis"
		else:
			var enemy_pivot := enemy.get_node_or_null("ModelPivot") as Node3D
			var right_axis := enemy_pivot.global_transform.basis.x if enemy_pivot != null else enemy.global_transform.basis.x
			var to_hit := hit_pos - enemy.global_position
			bone_name = "Thigh.L" if to_hit.dot(right_axis) < 0.0 else "Thigh.R"

	var skel := _find_skeleton(enemy)
	if skel != null:
		var bone_idx := skel.find_bone(bone_name)
		if bone_idx >= 0:
			var ba := BoneAttachment3D.new()
			ba.name = "LodgedArrowAttach"
			ba.bone_name = bone_name
			skel.add_child(ba)
			ba.global_transform = skel.global_transform * skel.get_bone_global_pose(bone_idx)
			arrow_node.reparent(ba, true)
			_lodged_arrows.append({
				"node": arrow_node,
				"attach_host": ba,
				"enemy": enemy,
				"life": 12.0,
			})
			return

	var fallback_parent := enemy.get_node_or_null("ModelPivot") as Node3D
	if fallback_parent == null:
		fallback_parent = enemy
	arrow_node.reparent(fallback_parent, true)
	_lodged_arrows.append({
		"node": arrow_node,
		"attach_host": null,
		"enemy": enemy,
		"life": 12.0,
	})


func _update_lodged_arrows(delta: float) -> void:
	var remaining: Array[Dictionary] = []
	for entry in _lodged_arrows:
		var node := entry["node"] as Node3D
		var attach_host := entry.get("attach_host") as Node
		var has_enemy := entry.has("enemy")
		var enemy_node := entry.get("enemy") as Node
		var enemy_gone: bool = has_enemy and (enemy_node == null or not is_instance_valid(enemy_node) or enemy_node.get("is_dead") == true)
		var life: float = float(entry["life"]) - delta
		if node == null or not is_instance_valid(node) or enemy_gone or life <= 0.0:
			if attach_host != null and is_instance_valid(attach_host):
				attach_host.queue_free()
			elif node != null and is_instance_valid(node):
				node.queue_free()
			continue
		entry["life"] = life
		remaining.append(entry)
	_lodged_arrows = remaining


func _update_magic_orbs(delta: float) -> void:
	var world := get_world_3d()
	var space := world.direct_space_state if world != null else null
	var remaining: Array[Dictionary] = []

	for orb in _active_magic_orbs:
		var node := orb["node"] as Node3D
		if node == null or not is_instance_valid(node):
			continue
		orb["life"] = float(orb["life"]) - delta
		if float(orb["life"]) <= 0.0:
			_detach_projectile_trail(node)
			node.queue_free()
			continue

		node.rotate_object_local(Vector3.FORWARD, 9.0 * delta)
		var ring_a := node.get_node_or_null("RingA") as Node3D
		if ring_a != null:
			ring_a.rotate_y(11.0 * delta)
		var ring_b := node.get_node_or_null("RingB") as Node3D
		if ring_b != null:
			ring_b.rotate_x(-12.0 * delta)
		var dir: Vector3 = orb["dir"]
		var orb_charge: float = float(orb.get("charge", 1.0))
		orb["ring_timer"] = float(orb.get("ring_timer", 0.0)) - delta
		if float(orb["ring_timer"]) <= 0.0:
			orb["ring_timer"] = 0.065
			_spawn_arrow_air_ring(node.global_position, dir, orb_charge, Color(0.42, 0.92, 1.0), 0.85)
		var step: Vector3 = dir * float(orb["speed"]) * delta
		var p0: Vector3 = orb.get("sim_pos", node.global_position)
		var p1 := p0 + step
		orb["sim_pos"] = p1
		FoliageInteraction.push_frame_interactor(p1, dir, 2.15, 0.92)
		var traveled: float = float(orb.get("traveled", 0.0)) + step.length()
		var max_dist: float = float(orb.get("max_distance", MAGIC_ORB_MAX_DISTANCE))
		orb["traveled"] = traveled

		var impact_pt := p1
		var exploded := false
		var sweep_hit: Dictionary = {}
		if space != null:
			var orb_radius := lerpf(0.11, 0.22, orb_charge)
			sweep_hit = _resolve_live_hit(space, p0, p1, _get_projectile_exclude_rids(), orb_radius)
			if not sweep_hit.is_empty():
				impact_pt = sweep_hit["position"]
				exploded = true

		if exploded:
			var splash_r: float = float(orb["splash_radius"])
			var dmg: int = int(orb["damage"])
			last_magic_damage = dmg
			var direct_enemy: Node3D = null
			var direct_is_hs := false
			var direct_bone := String(sweep_hit.get("bone_name", "Chest"))
			var direct_zone := String(sweep_hit.get("hit_zone", "torso"))
			var direct_mult := float(sweep_hit.get("damage_multiplier", 1.0))
			if bool(sweep_hit.get("is_hitbox", false)):
				var owner_obj: Variant = sweep_hit.get("owner_entity")
				if owner_obj is Node3D and (owner_obj as Node).is_in_group("enemies") and owner_obj.get("is_dead") != true:
					direct_enemy = owner_obj as Node3D
					direct_is_hs = bool(sweep_hit.get("is_headshot", false))
			var hit_normal: Vector3 = sweep_hit.get("normal", -dir)
			var hit_any := false
			var any_kill := false
			for en in get_tree().get_nodes_in_group("enemies"):
				if not (en is Node3D) or en.get("is_dead") == true:
					continue
				var e3 := en as Node3D
				var is_direct := (e3 == direct_enemy)
				var dist_to_impact := minf(
					e3.global_position.distance_to(impact_pt),
					(e3.global_position + Vector3(0.0, 1.0, 0.0)).distance_to(impact_pt)
				)
				if not is_direct and dist_to_impact > splash_r:
					continue
				var kb := e3.global_position - impact_pt
				kb.y = 0.0
				kb = kb.normalized() if kb.length_squared() > 0.001 else Vector3(dir.x, 0.0, dir.z).normalized()
				var hit_pos := impact_pt if is_direct else (e3.global_position + Vector3(0.0, 1.05, 0.0))
				var hit_dir := dir if is_direct else (kb + Vector3(0.0, 0.22, 0.0)).normalized()
				var e_is_hs := is_direct and direct_is_hs
				var e_bone := direct_bone if is_direct else "Chest"
				var e_zone := direct_zone if is_direct else "torso"
				var e_mult := direct_mult if e_is_hs else 1.0
				var e_dmg := maxi(1, int(round(float(dmg) * e_mult)))
				var falloff := 1.0 if is_direct else lerpf(0.65, 1.0, clampf(1.0 - dist_to_impact / maxf(splash_r, 0.01), 0.0, 1.0))
				var surf := _classify_arrow_enemy_surface(e3, hit_pos, e_bone, e_zone)
				var hit_info := {
					"hit_pos": hit_pos,
					"hit_dir": hit_dir,
					"hit_normal": hit_normal if is_direct else -hit_dir,
					"bone_name": e_bone,
					"hit_zone": e_zone,
					"is_headshot": e_is_hs,
					"is_crit": e_is_hs,
					"damage_multiplier": e_mult,
					"attack_type": "magic",
					"impulse_strength": lerpf(165.0, 245.0, orb_charge) * falloff * (1.15 if e_is_hs else 1.0),
					"swing_dir": hit_dir,
					"is_armored": surf == "armor",
					"victim_is_player": false,
					"source_is_player": true,
					"camera": _aim_cam,
				}
				if e3.has_method("take_damage"):
					e3.take_damage(e_dmg, kb, true, hit_info)
					hit_any = true
					if (not is_instance_valid(e3)) or e3.get("is_dead") == true:
						any_kill = true
			_spawn_magic_impact(impact_pt)
			FoliageInteraction.add_impulse(impact_pt, Vector3.ZERO, splash_r + 2.4, 1.55, 1.05, 14.0)
			if hit_any:
				hit_landed.emit(direct_is_hs, any_kill, "magic")
				if combat_audio != null:
					combat_audio.stream = SFX_HIT_IMPACT
					combat_audio.pitch_scale = randf_range(0.85, 1.02)
					combat_audio.play()
			_detach_projectile_trail(node)
			node.queue_free()
			continue

		if traveled >= max_dist:
			last_magic_dissolved_distance = traveled
			_spawn_magic_dissolve(p1)
			_detach_projectile_trail(node)
			node.queue_free()
			continue

		if traveled > max_dist - MAGIC_ORB_DISSOLVE_TAIL:
			var fade_t := clampf((traveled - (max_dist - MAGIC_ORB_DISSOLVE_TAIL)) / MAGIC_ORB_DISSOLVE_TAIL, 0.0, 1.0)
			var base_s: float = float(orb.get("base_scale", 1.0))
			node.scale = Vector3.ONE * lerpf(base_s, base_s * 0.12, fade_t)
			var orb_light := node.get_node_or_null("OrbLight") as OmniLight3D
			if orb_light != null:
				orb_light.light_energy = lerpf(2.2, 0.0, fade_t)

		var orb_vis_blend: float = minf(float(orb.get("visual_blend", 0.0)) + delta, float(orb.get("visual_blend_dur", 0.10)))
		orb["visual_blend"] = orb_vis_blend
		var orb_vis_t: float = clampf(orb_vis_blend / maxf(float(orb.get("visual_blend_dur", 0.10)), 0.001), 0.0, 1.0)
		var orb_vis_rem: float = (1.0 - orb_vis_t) * (1.0 - orb_vis_t)
		var orb_vis_off: Vector3 = orb.get("visual_offset", Vector3.ZERO)
		node.global_position = p1 + orb_vis_off * orb_vis_rem
		remaining.append(orb)

	_active_magic_orbs = remaining


func _spawn_magic_impact(pos: Vector3) -> void:
	var host := get_parent()
	if host == null:
		return
	var fx := CPUParticles3D.new()
	fx.name = "MagicImpactBurst"
	fx.one_shot = true
	fx.explosiveness = 1.0
	fx.amount = 24
	fx.lifetime = 0.45
	var m := SphereMesh.new()
	m.radius = 0.045
	m.height = 0.090
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.55, 0.92, 1.0)
	m.material = mat
	fx.mesh = m
	fx.spread = 180.0
	fx.gravity = Vector3(0.0, -2.0, 0.0)
	fx.initial_velocity_min = 2.2
	fx.initial_velocity_max = 5.4
	host.add_child(fx)
	fx.global_position = pos
	fx.emitting = true
	get_tree().create_timer(0.75).timeout.connect(fx.queue_free)


func _start_block() -> void:
	if is_blocking:
		return
	stop_meditation()
	_is_attacking = false
	_attack_hit_pending = false
	_attack_hit_timer = 0.0
	is_blocking = true
	block_changed.emit(true)
	_play_anim("Block", 0.04)
	if action_audio != null and SFX_SHIELD_RAISE != null:
		action_audio.stream = SFX_SHIELD_RAISE
		action_audio.pitch_scale = randf_range(0.95, 1.06)
		action_audio.volume_db = -7.0
		action_audio.play()


func _stop_block() -> void:
	if not is_blocking:
		return
	is_blocking = false
	block_changed.emit(false)
	_current_anim = ""


func _play_sword_swing() -> void:
	if combat_audio == null or SFX_SWORD_SWINGS.is_empty():
		return
	var idx := randi() % SFX_SWORD_SWINGS.size()
	if SFX_SWORD_SWINGS.size() > 1 and idx == _last_swing_idx:
		idx = (idx + 1) % SFX_SWORD_SWINGS.size()
	_last_swing_idx = idx
	combat_audio.stream = SFX_SWORD_SWINGS[idx]
	combat_audio.volume_db = -1.5
	combat_audio.pitch_scale = randf_range(0.94, 1.07)
	combat_audio.play()


func _play_jump() -> void:
	if action_audio == null or SFX_JUMPS.is_empty():
		return
	var idx := randi() % SFX_JUMPS.size()
	if SFX_JUMPS.size() > 1 and idx == _last_jump_idx:
		idx = (idx + 1) % SFX_JUMPS.size()
	_last_jump_idx = idx
	action_audio.stream = SFX_JUMPS[idx]
	action_audio.pitch_scale = randf_range(0.94, 1.07)
	action_audio.volume_db = -2.0
	action_audio.play()


func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name in [&"Attack", &"BowBash", &"BowAttack", &"BowRelease", &"MageCast"]:
		_is_attacking = false
		_current_anim = ""


func _update_rider_pose_modifier() -> void:
	if _rider_pose_modifier == null:
		return
	_rider_pose_modifier.is_mounted = is_mounted
	_rider_pose_modifier.upper_body_free = is_blocking or _is_attacking or is_aiming()
	_rider_pose_modifier.has_bow = (current_weapon_id == "bow")
	_rider_pose_modifier.mirror_bow_pose = (
		(current_weapon_id == "bow")
		and (
			is_drawing_bow
			or is_hunter_aiming
			or (_current_anim in ["BowDraw", "BowRelease", "BowAttack", "BowBash"])
		)
	)
	_rider_pose_modifier.aim_pitch = spring_arm.rotation.x if (spring_arm != null and _is_mounted_aim_view()) else 0.0
	_rider_pose_modifier.has_shield = (
		current_class == "warrior"
		and current_shield_id != "none"
		and not (current_weapon_id in TWO_HANDED_WEAPONS)
	)
	if is_mounted and mounted_horse != null and is_instance_valid(mounted_horse) and mounted_horse.has_method("get_saddle_motion"):
		var motion: Dictionary = mounted_horse.get_saddle_motion()
		_rider_pose_modifier.saddle_bob_y = float(motion.get("bob_y", 0.0))
		_rider_pose_modifier.bank_roll = float(motion.get("bank_roll", 0.0))
		_rider_pose_modifier.horse_pitch = float(motion.get("pitch", 0.0))
		_rider_pose_modifier.turn_yaw = float(motion.get("steer_yaw", 0.0))
		_rider_pose_modifier.speed_ratio = float(motion.get("speed_ratio", 0.0))
	else:
		_rider_pose_modifier.saddle_bob_y = 0.0
		_rider_pose_modifier.bank_roll = 0.0
		_rider_pose_modifier.horse_pitch = 0.0
		_rider_pose_modifier.turn_yaw = 0.0
		_rider_pose_modifier.speed_ratio = 0.0


func _update_locomotion_modifier(delta: float) -> void:
	if _locomotion_modifier == null:
		return
	var dt: float = maxf(delta, 0.0001)
	var cur_hvel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var accel_vec: Vector3 = (cur_hvel - _prev_horiz_vel) / dt
	var fwd: Vector3 = -model_pivot.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD
	var right: Vector3 = model_pivot.global_transform.basis.x
	right.y = 0.0
	right = right.normalized() if right.length_squared() > 0.0001 else Vector3.RIGHT

	var raw_fwd_accel: float = accel_vec.dot(fwd)
	var raw_turn_rate: float = angle_difference(_prev_facing_yaw, model_pivot.rotation.y) / dt
	var damp: float = 1.0 - exp(-10.0 * dt)
	_smoothed_forward_accel = lerpf(_smoothed_forward_accel, raw_fwd_accel, damp)
	_smoothed_turn_rate = lerpf(_smoothed_turn_rate, raw_turn_rate, damp)

	var horiz_speed: float = cur_hvel.length()
	var stride_phase: float = 0.0
	if _anim_player != null and _current_anim in ["Walk", "Run"]:
		var anim_len: float = maxf(_anim_player.current_animation_length, 0.001)
		stride_phase = (_anim_player.current_animation_position / anim_len) * TAU

	_locomotion_modifier.speed_ratio = clampf(horiz_speed / maxf(sprint_speed, 0.1), 0.0, 1.25)
	_locomotion_modifier.forward_accel = _smoothed_forward_accel
	_locomotion_modifier.turn_rate = _smoothed_turn_rate
	_locomotion_modifier.steer_look_yaw = _loco_steer_yaw
	_locomotion_modifier.local_strafe = clampf(cur_hvel.dot(right) / maxf(walk_speed, 0.1), -1.0, 1.0)
	_locomotion_modifier.vertical_vel = velocity.y
	_locomotion_modifier.is_on_floor = is_on_floor()
	_locomotion_modifier.is_mounted = is_mounted
	_locomotion_modifier.is_meditating = is_meditating
	_locomotion_modifier.is_dead = (health <= 0)
	_locomotion_modifier.upper_body_busy = is_blocking or _is_attacking or is_drawing_bow or is_charging_magic or is_hunter_aiming
	_locomotion_modifier.has_shield = (
		current_class == "warrior"
		and current_shield_id != "none"
		and not (current_weapon_id in TWO_HANDED_WEAPONS)
	)
	_locomotion_modifier.has_two_handed = (current_weapon_id in TWO_HANDED_WEAPONS)
	_locomotion_modifier.stride_phase = stride_phase

	_prev_horiz_vel = cur_hvel
	_prev_facing_yaw = model_pivot.rotation.y


func _update_animation() -> void:
	if _anim_player == null:
		return

	if is_blocking:
		_anim_speed_scale_smooth = 1.0
		_anim_player.speed_scale = 1.0
		_play_anim("Block", 0.04)
		return

	if _is_attacking:
		_anim_speed_scale_smooth = 1.0
		_anim_player.speed_scale = 1.0
		return

	if is_drawing_bow or is_hunter_aiming:
		_anim_speed_scale_smooth = 1.0
		_anim_player.speed_scale = 1.0
		_play_anim("BowDraw", 0.08)
		return

	if is_charging_magic:
		_anim_speed_scale_smooth = 1.0
		_anim_player.speed_scale = 1.0
		_play_anim("MageCharge", 0.10)
		return

	if is_meditating:
		_anim_speed_scale_smooth = 1.0
		_anim_player.speed_scale = 1.0
		_play_anim("Meditate", 0.18)
		return

	if is_mounted:
		_anim_speed_scale_smooth = 0.65
		_play_anim("Idle", 0.16)
		_anim_player.speed_scale = 0.65
		return

	if not is_on_floor():
		_anim_speed_scale_smooth = 1.0
		_anim_player.speed_scale = 1.0
		_play_anim("Jump", 0.10)
		return

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var run_enter: float = walk_speed + 0.75
	var run_exit: float = walk_speed + 0.35
	var walk_enter: float = 0.28
	var walk_exit: float = 0.16

	var next_anim: String = "Idle"
	if _current_anim == "Run":
		if horiz_speed > run_exit:
			next_anim = "Run"
		elif horiz_speed > walk_exit:
			next_anim = "Walk"
	elif _current_anim == "Walk":
		if horiz_speed > run_enter:
			next_anim = "Run"
		elif horiz_speed > walk_exit:
			next_anim = "Walk"
	else:
		if horiz_speed > run_enter:
			next_anim = "Run"
		elif horiz_speed > walk_enter:
			next_anim = "Walk"

	if next_anim != _current_anim:
		var prev_anim: String = _current_anim
		var blend: float = 0.14 if prev_anim == "Jump" else 0.20
		var phase_lock: bool = (prev_anim == "Walk" and next_anim == "Run") or (prev_anim == "Run" and next_anim == "Walk")
		var norm_phase: float = 0.0
		if phase_lock:
			norm_phase = _anim_player.current_animation_position / maxf(_anim_player.current_animation_length, 0.001)
		_play_anim(next_anim, blend)
		if phase_lock and _anim_player.has_animation(next_anim):
			var next_len: float = _anim_player.get_animation(next_anim).length
			_anim_player.seek(norm_phase * next_len, false)

	var target_scale: float = 1.0
	if next_anim == "Walk":
		target_scale = clampf(horiz_speed / 2.55, 0.62, 1.55)
	elif next_anim == "Run":
		target_scale = clampf(horiz_speed / 5.45, 0.82, 1.38)
	var dt: float = maxf(get_physics_process_delta_time(), 0.0001)
	_anim_speed_scale_smooth = lerpf(_anim_speed_scale_smooth, target_scale, 1.0 - exp(-12.0 * dt))
	_anim_player.speed_scale = _anim_speed_scale_smooth


func _play_anim(anim_name: String, blend: float) -> void:
	if _anim_player == null or _current_anim == anim_name:
		return
	if not _anim_player.has_animation(anim_name):
		return
	_current_anim = anim_name
	_anim_player.play(anim_name, blend)


func _configure_animations() -> void:
	if _anim_player == null:
		return
	for loop_name in ["Idle", "Walk", "Run", "Meditate", "Block", "MageCharge"]:
		if _anim_player.has_animation(loop_name):
			_anim_player.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
	for once_name in ["Jump", "Attack", "BowBash", "BowAttack", "BowDraw", "BowRelease", "MageCast", "Death"]:
		if _anim_player.has_animation(once_name):
			_anim_player.get_animation(once_name).loop_mode = Animation.LOOP_NONE


func _find_animation_player(root: Node) -> AnimationPlayer:
	if root == null:
		return null
	if root is AnimationPlayer:
		return root
	for child in root.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _ensure_input_actions() -> void:
	var key_bindings := {
		"move_forward": [KEY_W, KEY_UP],
		"move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT],
		"move_right": [KEY_D, KEY_RIGHT],
		"jump": [KEY_SPACE],
		"sprint": [KEY_SHIFT],
		"attack": [KEY_CTRL],
		"interact": [KEY_E],
		"meditate": [KEY_R],
		"class_menu": [KEY_C],
	}
	for action_name in key_bindings.keys():
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name)
		for keycode in key_bindings[action_name]:
			var ev := InputEventKey.new()
			ev.keycode = keycode
			if not InputMap.action_has_event(action_name, ev):
				InputMap.action_add_event(action_name, ev)

	# Remove legacy Q/E camera bindings if they exist in InputMap
	for legacy_action in ["camera_left", "camera_right"]:
		if InputMap.has_action(legacy_action):
			InputMap.erase_action(legacy_action)

	# Left click for attack, Right click for block (remove legacy Right click from interact)
	var mb_attack := InputEventMouseButton.new()
	mb_attack.button_index = MOUSE_BUTTON_LEFT
	if not InputMap.action_has_event("attack", mb_attack):
		InputMap.action_add_event("attack", mb_attack)

	var mb_right := InputEventMouseButton.new()
	mb_right.button_index = MOUSE_BUTTON_RIGHT
	if InputMap.action_has_event("interact", mb_right):
		InputMap.action_erase_event("interact", mb_right)

	if not InputMap.has_action("block"):
		InputMap.add_action("block")
	if not InputMap.action_has_event("block", mb_right):
		InputMap.action_add_event("block", mb_right)


func _setup_portal_vfx() -> void:
	if PORTAL_AURA_SHADER != null:
		_portal_aura_mat = ShaderMaterial.new()
		_portal_aura_mat.shader = PORTAL_AURA_SHADER
		_portal_aura_mat.set_shader_parameter("intensity", 0.0)
		_portal_aura_mat.set_shader_parameter("dissolve_wave", 0.0)

	if PORTAL_SPARKLE_SHADER == null:
		return
	var trail := GPUParticles3D.new()
	trail.name = "PortalTrailSparkles"
	trail.position = Vector3(0.0, 1.0, 0.0)
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail.emitting = false
	trail.amount = 32
	trail.lifetime = 0.95
	trail.visibility_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))

	var p_mat := ParticleProcessMaterial.new()
	p_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	p_mat.emission_sphere_radius = 0.58
	p_mat.direction = Vector3(0.0, 1.0, 0.0)
	p_mat.spread = 160.0
	p_mat.initial_velocity_min = 0.15
	p_mat.initial_velocity_max = 0.55
	p_mat.gravity = Vector3(0.0, 0.65, 0.0)
	p_mat.damping_min = 0.6
	p_mat.damping_max = 1.2
	p_mat.scale_min = 0.08
	p_mat.scale_max = 0.18

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.2, 0.75, 1.0])
	grad.colors = PackedColorArray([
		Color(0.75, 0.95, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 1.0),
		Color(0.28, 0.78, 1.0, 0.85),
		Color(0.08, 0.42, 1.0, 0.0),
	])
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	p_mat.color_ramp = grad_tex
	trail.process_material = p_mat

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	trail.draw_pass_1 = quad

	var smat := ShaderMaterial.new()
	smat.shader = PORTAL_SPARKLE_SHADER
	smat.set_shader_parameter("hdr_boost", 2.4)
	smat.set_shader_parameter("sparkle_style", 0)
	trail.material_override = smat

	add_child(trail)
	_portal_trail_particles = trail


func can_use_portal() -> bool:
	return not is_teleporting and _portal_cooldown <= 0.0


func _sync_mounted_horse_now(reset_interp: bool = false) -> void:
	if is_mounted and mounted_horse != null and is_instance_valid(mounted_horse):
		mounted_horse.global_position = Vector3(global_position.x, global_position.y, global_position.z)
		if model_pivot != null:
			mounted_horse.rotation.y = model_pivot.rotation.y
		if reset_interp:
			mounted_horse.reset_physics_interpolation()


func _set_portal_unit_position(pos: Vector3) -> void:
	global_position = pos
	_sync_mounted_horse_now(false)


func begin_portal_teleport(source_portal: Node3D, target_portal: Node3D) -> void:
	if source_portal == null or target_portal == null or not can_use_portal():
		return

	is_teleporting = true
	_portal_cooldown = 1.65
	stop_meditation()
	_cancel_class_actions()
	_is_attacking = false
	_attack_hit_pending = false
	_attack_hit_timer = 0.0
	if is_blocking:
		_stop_block()
	velocity = Vector3.ZERO

	# Settle any mid-mount arc immediately so rider and horse enter the portal locked together.
	if is_mounted and mounted_horse != null and is_instance_valid(mounted_horse):
		if _mount_tween != null and _mount_tween.is_valid():
			_mount_tween.kill()
		is_mounting = false
		if model_pivot != null:
			var saddle_y: float = mounted_horse.get_saddle_height() if mounted_horse.has_method("get_saddle_height") else 0.84
			model_pivot.position.y = saddle_y
		_sync_mounted_horse_now(true)

	_portal_aura_meshes.clear()
	_collect_meshes(character_model, _portal_aura_meshes)
	for mesh in _portal_aura_meshes:
		if mesh.visible and _portal_aura_mat != null:
			mesh.material_overlay = _portal_aura_mat

	_portal_horse_aura_meshes.clear()
	_portal_horse_pivot = null
	_portal_horse_base_scale = Vector3.ONE
	if is_mounted and mounted_horse != null and is_instance_valid(mounted_horse):
		_portal_horse_pivot = mounted_horse.get_node_or_null("ModelPivot") as Node3D
		if _portal_horse_pivot != null:
			_portal_horse_base_scale = _portal_horse_pivot.scale
			_collect_meshes(_portal_horse_pivot, _portal_horse_aura_meshes)
		else:
			_collect_meshes(mounted_horse, _portal_horse_aura_meshes)
		for mesh in _portal_horse_aura_meshes:
			if mesh.visible and _portal_aura_mat != null:
				mesh.material_overlay = _portal_aura_mat

	if _portal_aura_mat != null:
		_portal_aura_mat.set_shader_parameter("intensity", 0.0)
		_portal_aura_mat.set_shader_parameter("dissolve_wave", 0.0)

	if _portal_trail_particles != null:
		_portal_trail_particles.emitting = true
		_portal_trail_timer = 2.6

	if source_portal.has_method("play_departure_surge"):
		source_portal.play_departure_surge()

	var overlay_rect := get_parent().get_node_or_null("ControlsHUD/PortalTransitionOverlay") as ColorRect
	if overlay_rect != null:
		overlay_rect.visible = true
	var overlay_mat: ShaderMaterial = overlay_rect.material as ShaderMaterial if overlay_rect != null else null
	var cam := get_node_or_null("CameraRig/SpringArm3D/Camera3D") as Camera3D

	if _portal_tween != null and _portal_tween.is_valid():
		_portal_tween.kill()

	var pull_pos := Vector3(
		source_portal.global_position.x,
		source_portal.global_position.y + (0.05 if is_mounted else 0.24),
		source_portal.global_position.z
	)
	var depart_scale := Vector3(
		_base_model_pivot_scale.x * 0.06,
		_base_model_pivot_scale.y * 1.35,
		_base_model_pivot_scale.z * 0.06
	)

	_portal_tween = create_tween()
	_portal_tween.set_parallel(true)
	_portal_tween.tween_method(_set_portal_unit_position, global_position, pull_pos, 0.40).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_portal_tween.tween_property(model_pivot, "scale", depart_scale, 0.40).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if _portal_horse_pivot != null and is_instance_valid(_portal_horse_pivot):
		var horse_depart_scale := Vector3(
			_portal_horse_base_scale.x * 0.08,
			_portal_horse_base_scale.y * 1.25,
			_portal_horse_base_scale.z * 0.08
		)
		_portal_tween.tween_property(_portal_horse_pivot, "scale", horse_depart_scale, 0.40).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if _portal_aura_mat != null:
		_portal_tween.tween_property(_portal_aura_mat, "shader_parameter/intensity", 1.0, 0.34).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_portal_tween.tween_property(_portal_aura_mat, "shader_parameter/dissolve_wave", 1.0, 0.40)
	if cam != null:
		_portal_tween.tween_property(cam, "fov", 70.0, 0.40).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	if overlay_mat != null:
		_portal_tween.tween_property(overlay_mat, "shader_parameter/progress", 1.0, 0.38).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)

	_portal_tween.finished.connect(_on_portal_depart_finished.bind(target_portal))


func _on_portal_depart_finished(target_portal: Node3D) -> void:
	if not is_instance_valid(target_portal):
		_finish_portal_teleport()
		return

	var exit_dir: Vector3 = target_portal.get_exit_direction() if target_portal.has_method("get_exit_direction") else Vector3(0.0, 0.0, 1.0)
	var extra_clearance := 0.95 if is_mounted else 0.0
	var emerge_pos := target_portal.global_position + exit_dir * (0.95 + extra_clearance * 0.4) + Vector3(0.0, 0.05 if is_mounted else 0.22, 0.0)
	var base_arrival: Vector3 = target_portal.get_arrival_position() if target_portal.has_method("get_arrival_position") else (target_portal.global_position + Vector3(0.0, 0.05, 1.65))
	var arrival_pos := base_arrival + exit_dir * extra_clearance
	var exit_yaw := atan2(-exit_dir.x, -exit_dir.z)
	model_pivot.rotation.y = exit_yaw
	camera_rig.rotation.y = exit_yaw
	_set_portal_unit_position(emerge_pos)
	_sync_mounted_horse_now(true)
	reset_physics_interpolation()
	if camera_rig != null:
		camera_rig.global_position = global_position + Vector3(0.0, _camera_rig_height, 0.0)
		camera_rig.reset_physics_interpolation()
	if spring_arm != null:
		spring_arm.reset_physics_interpolation()
	if _hit_rig != null and is_instance_valid(_hit_rig):
		_hit_rig.sync_now()

	if target_portal.has_method("play_arrival_surge"):
		target_portal.play_arrival_surge()
	if _portal_trail_particles != null:
		_portal_trail_particles.emitting = true
		_portal_trail_timer = 2.2

	var overlay_rect := get_parent().get_node_or_null("ControlsHUD/PortalTransitionOverlay") as ColorRect
	if overlay_rect != null:
		overlay_rect.visible = true
	var overlay_mat: ShaderMaterial = overlay_rect.material as ShaderMaterial if overlay_rect != null else null
	var cam := get_node_or_null("CameraRig/SpringArm3D/Camera3D") as Camera3D

	_portal_tween = create_tween()
	_portal_tween.set_parallel(true)
	_portal_tween.tween_method(_set_portal_unit_position, emerge_pos, arrival_pos, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_portal_tween.tween_property(model_pivot, "scale", _base_model_pivot_scale, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _portal_horse_pivot != null and is_instance_valid(_portal_horse_pivot):
		_portal_tween.tween_property(_portal_horse_pivot, "scale", _portal_horse_base_scale, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if cam != null:
		_portal_tween.tween_property(cam, "fov", 62.0 if is_mounted else 60.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if overlay_mat != null:
		_portal_tween.tween_property(overlay_mat, "shader_parameter/progress", 0.0, 0.42).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if _portal_aura_mat != null:
		_portal_tween.tween_property(_portal_aura_mat, "shader_parameter/intensity", 0.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	_portal_tween.finished.connect(_finish_portal_teleport)


func _finish_portal_teleport() -> void:
	for mesh in _portal_aura_meshes:
		if is_instance_valid(mesh):
			mesh.material_overlay = null
	_portal_aura_meshes.clear()
	for mesh in _portal_horse_aura_meshes:
		if is_instance_valid(mesh):
			mesh.material_overlay = null
	_portal_horse_aura_meshes.clear()
	if model_pivot != null:
		model_pivot.scale = _base_model_pivot_scale
	if _portal_horse_pivot != null and is_instance_valid(_portal_horse_pivot):
		_portal_horse_pivot.scale = _portal_horse_base_scale
	_portal_horse_pivot = null
	_sync_mounted_horse_now(true)
	reset_physics_interpolation()
	if camera_rig != null:
		camera_rig.global_position = global_position + Vector3(0.0, _camera_rig_height, 0.0)
		camera_rig.reset_physics_interpolation()
	if spring_arm != null:
		spring_arm.reset_physics_interpolation()
	if _hit_rig != null and is_instance_valid(_hit_rig):
		_hit_rig.sync_now()
	var overlay_rect := get_parent().get_node_or_null("ControlsHUD/PortalTransitionOverlay") as ColorRect
	if overlay_rect != null:
		overlay_rect.visible = false
	velocity = Vector3.ZERO
	is_teleporting = false
	_portal_trail_timer = 1.8


func toggle_mount(horse: Node3D) -> void:
	if is_mounting or is_teleporting:
		return
	if is_mounted and mounted_horse == horse:
		dismount_horse()
	elif not is_mounted and horse != null and is_instance_valid(horse):
		mount_horse(horse)


func mount_horse(horse: Node3D) -> void:
	if is_mounted or is_mounting or is_teleporting or horse == null or not is_instance_valid(horse):
		return
	stop_meditation()
	_stop_block()
	_cancel_class_actions()

	is_mounting = true
	is_mounted = true
	mounted_horse = horse
	collision_mask |= LAYER_MOUNT_BLOCKER
	if _base_model_pivot_y == 0.0 and model_pivot != null:
		_base_model_pivot_y = model_pivot.position.y

	if horse is CollisionObject3D:
		var horse_obj := horse as CollisionObject3D
		add_collision_exception_with(horse_obj)
		if spring_arm != null:
			spring_arm.add_excluded_object(horse_obj.get_rid())
	if horse.has_method("set_mounted"):
		horse.set_mounted(true, self)

	global_position = Vector3(horse.global_position.x, horse.global_position.y, horse.global_position.z)
	if model_pivot != null:
		model_pivot.rotation.y = horse.rotation.y

	var saddle_y: float = horse.get_saddle_height() if horse.has_method("get_saddle_height") else 0.84
	if _mount_tween != null and _mount_tween.is_valid():
		_mount_tween.kill()
	_mount_tween = create_tween()
	_mount_tween.set_trans(Tween.TRANS_CUBIC)
	_mount_tween.set_ease(Tween.EASE_OUT)
	if model_pivot != null:
		var apex_y := saddle_y + 0.34
		_mount_tween.tween_property(model_pivot, "position:y", apex_y, 0.18)
		_mount_tween.tween_property(model_pivot, "position:y", saddle_y, 0.16)
	_mount_tween.finished.connect(func() -> void:
		is_mounting = false
		_refresh_active_interactable(true)
	)
	interactable_changed.emit(true, "E", "Dismount Horse")


func _find_safe_dismount_position(horse: Node3D) -> Vector3:
	var basis := horse.global_transform.basis
	var candidates: Array[Vector3] = [
		basis.x * 1.15,
		-basis.x * 1.15,
		basis.z * 1.35,
		-basis.z * 1.35,
		basis.x * 0.85,
		-basis.x * 0.85,
	]
	var world := get_world_3d()
	var space := world.direct_space_state if world != null else null
	var exclude: Array[RID] = [get_rid()]
	if horse is CollisionObject3D:
		exclude.append((horse as CollisionObject3D).get_rid())

	var origin_pos := horse.global_position + Vector3(0.0, 0.9, 0.0)
	if space != null:
		var sphere := SphereShape3D.new()
		sphere.radius = 0.30
		var shape_query := PhysicsShapeQueryParameters3D.new()
		shape_query.shape = sphere
		shape_query.collision_mask = 1
		shape_query.exclude = exclude
		shape_query.collide_with_bodies = true
		shape_query.collide_with_areas = false

		for offset in candidates:
			var flat_off := Vector3(offset.x, 0.0, offset.z)
			var target_pos := horse.global_position + flat_off
			var ray_query := PhysicsRayQueryParameters3D.create(origin_pos, target_pos + Vector3(0.0, 0.9, 0.0), 1, exclude)
			ray_query.collide_with_bodies = true
			ray_query.collide_with_areas = false
			if not space.intersect_ray(ray_query).is_empty():
				continue
			shape_query.transform = Transform3D(Basis.IDENTITY, target_pos + Vector3(0.0, 0.9, 0.0))
			if space.intersect_shape(shape_query, 1).is_empty():
				return target_pos

	var fallback := basis.x * 1.15
	return Vector3(horse.global_position.x + fallback.x, horse.global_position.y, horse.global_position.z + fallback.z)


func dismount_horse() -> void:
	if not is_mounted or is_mounting or is_teleporting:
		return
	is_mounting = true
	var horse := mounted_horse
	if horse != null and is_instance_valid(horse):
		if horse is CollisionObject3D:
			var horse_obj := horse as CollisionObject3D
			remove_collision_exception_with(horse_obj)
			if spring_arm != null:
				spring_arm.remove_excluded_object(horse_obj.get_rid())
		if horse.has_method("set_mounted"):
			horse.set_mounted(false, null)
		global_position = _find_safe_dismount_position(horse)

	mounted_horse = null
	is_mounted = false
	collision_mask &= ~LAYER_MOUNT_BLOCKER

	if _mount_tween != null and _mount_tween.is_valid():
		_mount_tween.kill()
	_mount_tween = create_tween()
	_mount_tween.set_trans(Tween.TRANS_CUBIC)
	_mount_tween.set_ease(Tween.EASE_OUT)
	if model_pivot != null:
		var apex_y := model_pivot.position.y + 0.25
		_mount_tween.tween_property(model_pivot, "position:y", apex_y, 0.12)
		_mount_tween.tween_property(model_pivot, "position:y", _base_model_pivot_y, 0.16)
	_mount_tween.finished.connect(func() -> void:
		is_mounting = false
		_refresh_active_interactable(true)
	)
