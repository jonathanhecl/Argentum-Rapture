class_name HorseProceduralModifier
extends SkeletonModifier3D
## Procedural secondary motion for the horse skeleton: steering-driven spine/neck/head
## turn, gallop stretch, idle look-around, ear swivels/twitches, and tail streaming.
## Horse skeleton space: +X = right, +Y = up, -Z = forward.

var target_steer_yaw: float = 0.0 # Positive = turning LEFT, negative = turning RIGHT
var speed_ratio: float = 0.0
var is_mounted: bool = false
var is_grounded: bool = true
var vertical_vel: float = 0.0
var accel_delta: float = 0.0

var _smooth_yaw: float = 0.0
var _smooth_speed: float = 0.0
var _smooth_pitch: float = 0.0
var _smooth_head_yaw: float = 0.0
var _idle_time: float = 0.0
var _ear_timer_l: float = 2.4
var _ear_timer_r: float = 3.7
var _ear_twitch_l: float = 0.0
var _ear_twitch_r: float = 0.0
var _rng := RandomNumberGenerator.new()

var _bones_cached: bool = false
var _spine_idx: int = -1
var _chest_idx: int = -1
var _neck1_idx: int = -1
var _neck2_idx: int = -1
var _head_idx: int = -1
var _ear_l_idx: int = -1
var _ear_r_idx: int = -1
var _tail1_idx: int = -1
var _tail2_idx: int = -1
var _tail3_idx: int = -1


func _init() -> void:
	_rng.randomize()


func get_current_head_yaw() -> float:
	return _smooth_head_yaw


func _cache_bones(skel: Skeleton3D) -> void:
	_spine_idx = skel.find_bone("Spine")
	_chest_idx = skel.find_bone("Chest")
	_neck1_idx = skel.find_bone("Neck1")
	_neck2_idx = skel.find_bone("Neck2")
	_head_idx = skel.find_bone("Head")
	_ear_l_idx = skel.find_bone("Ear.L")
	_ear_r_idx = skel.find_bone("Ear.R")
	_tail1_idx = skel.find_bone("Tail1")
	_tail2_idx = skel.find_bone("Tail2")
	_tail3_idx = skel.find_bone("Tail3")
	_bones_cached = true


func _apply_additive_skel_rotation(skel: Skeleton3D, bone_idx: int, skel_delta_rot: Quaternion) -> void:
	if bone_idx < 0:
		return
	var parent_idx := skel.get_bone_parent(bone_idx)
	var parent_g := Basis.IDENTITY if parent_idx < 0 else skel.get_bone_global_pose(parent_idx).basis.orthonormalized()
	var anim_g := Quaternion(skel.get_bone_global_pose(bone_idx).basis.orthonormalized())
	var target_g := (skel_delta_rot * anim_g).normalized()
	var local_q := (Quaternion(parent_g).inverse() * target_g).normalized()
	skel.set_bone_pose_rotation(bone_idx, local_q)


func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if skel == null:
		return
	if not _bones_cached:
		_cache_bones(skel)

	var dt := maxf(delta, 0.0001)
	_idle_time += dt

	var clamped_steer := clampf(target_steer_yaw, -0.65, 0.65)
	_smooth_yaw = lerpf(_smooth_yaw, clamped_steer, 1.0 - exp(-7.5 * dt))
	_smooth_speed = lerpf(_smooth_speed, clampf(speed_ratio, 0.0, 1.0), 1.0 - exp(-6.0 * dt))

	var gallop_t := clampf((_smooth_speed - 0.35) / 0.65, 0.0, 1.0)
	var idle_weight := clampf(1.0 - _smooth_speed * 5.0, 0.0, 1.0)
	var idle_yaw := (sin(_idle_time * 0.43) * 0.14 + sin(_idle_time * 0.19) * 0.08) * idle_weight
	var idle_nod := sin(_idle_time * 0.71) * 0.035 * idle_weight

	var target_jump_pitch := clampf(-vertical_vel * 0.04, -0.22, 0.22) if not is_grounded else 0.0
	var target_brake_pitch := clampf(-accel_delta * 0.008, -0.10, 0.12)
	_smooth_pitch = lerpf(_smooth_pitch, target_jump_pitch + target_brake_pitch, 1.0 - exp(-6.5 * dt))

	var yaw := _smooth_yaw + idle_yaw
	_smooth_head_yaw = yaw

	# Strict parent-to-child order: Spine -> Chest -> Neck1 -> Neck2 -> Head
	_apply_additive_skel_rotation(skel, _spine_idx, Quaternion(Vector3.UP, yaw * 0.12))
	_apply_additive_skel_rotation(skel, _chest_idx, Quaternion(Vector3.UP, yaw * 0.14))

	var neck1_rot := (
		Quaternion(Vector3.UP, yaw * 0.28)
		* Quaternion(Vector3.RIGHT, lerpf(0.0, -0.14, gallop_t) + _smooth_pitch * 0.35)
		* Quaternion(Vector3.BACK, yaw * 0.12)
	)
	_apply_additive_skel_rotation(skel, _neck1_idx, neck1_rot)

	var neck2_rot := (
		Quaternion(Vector3.UP, yaw * 0.28)
		* Quaternion(Vector3.RIGHT, lerpf(0.0, -0.10, gallop_t) + _smooth_pitch * 0.35)
	)
	_apply_additive_skel_rotation(skel, _neck2_idx, neck2_rot)

	var head_rot := (
		Quaternion(Vector3.UP, yaw * 0.42)
		* Quaternion(Vector3.RIGHT, lerpf(0.0, 0.12, gallop_t) + idle_nod - target_brake_pitch * 0.25)
		* Quaternion(Vector3.BACK, yaw * 0.14)
	)
	_apply_additive_skel_rotation(skel, _head_idx, head_rot)

	# Ears: pin slightly back at gallop, swivel slightly toward turn, occasional idle twitch
	_ear_timer_l -= dt
	if _ear_timer_l <= 0.0:
		_ear_twitch_l = _rng.randf_range(-0.22, 0.18) * (0.4 + 0.6 * idle_weight)
		_ear_timer_l = _rng.randf_range(1.6, 4.5)
	_ear_twitch_l = lerpf(_ear_twitch_l, 0.0, 1.0 - exp(-9.0 * dt))

	_ear_timer_r -= dt
	if _ear_timer_r <= 0.0:
		_ear_twitch_r = _rng.randf_range(-0.22, 0.18) * (0.4 + 0.6 * idle_weight)
		_ear_timer_r = _rng.randf_range(1.9, 5.2)
	_ear_twitch_r = lerpf(_ear_twitch_r, 0.0, 1.0 - exp(-9.0 * dt))

	var ear_pin := -0.26 * gallop_t
	_apply_additive_skel_rotation(
		skel,
		_ear_l_idx,
		Quaternion(Vector3.UP, yaw * 0.20) * Quaternion(Vector3.RIGHT, ear_pin + _ear_twitch_l)
	)
	_apply_additive_skel_rotation(
		skel,
		_ear_r_idx,
		Quaternion(Vector3.UP, yaw * 0.20) * Quaternion(Vector3.RIGHT, ear_pin + _ear_twitch_r)
	)

	# Tail: gentle swish at idle, streams back and swings outward in turns at speed
	var tail_swish_1 := sin(_idle_time * 1.15) * 0.08 * (0.35 + 0.65 * idle_weight)
	var tail_swish_2 := sin(_idle_time * 1.15 - 0.55) * 0.10 * (0.35 + 0.65 * idle_weight)
	var tail_swish_3 := sin(_idle_time * 1.15 - 1.10) * 0.12 * (0.35 + 0.65 * idle_weight)
	var tail_stream := 0.18 * _smooth_speed
	var tail_centrifugal := -yaw * 0.30

	_apply_additive_skel_rotation(
		skel,
		_tail1_idx,
		Quaternion(Vector3.UP, tail_centrifugal * 0.45 + tail_swish_1) * Quaternion(Vector3.RIGHT, tail_stream * 0.55)
	)
	_apply_additive_skel_rotation(
		skel,
		_tail2_idx,
		Quaternion(Vector3.UP, tail_centrifugal * 0.35 + tail_swish_2) * Quaternion(Vector3.RIGHT, tail_stream * 0.35)
	)
	_apply_additive_skel_rotation(
		skel,
		_tail3_idx,
		Quaternion(Vector3.UP, tail_centrifugal * 0.25 + tail_swish_3) * Quaternion(Vector3.RIGHT, tail_stream * 0.25)
	)
