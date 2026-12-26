class_name PlayerLocomotionModifier
extends SkeletonModifier3D
## Procedural on-foot locomotion secondary-motion modifier for the player skeleton.
## Adds natural weight shift, forward speed/accel lean, turn banking, stride
## counter-rotation, head look-ahead, elbow/arm relaxation, idle breathing,
## midair dynamics, and cushioned landing recovery without touching combat/mounted poses.
## Player skeleton space: +X = left, +Y = up, +Z = forward.

var speed_ratio: float = 0.0
var forward_accel: float = 0.0
var turn_rate: float = 0.0
var steer_look_yaw: float = 0.0
var local_strafe: float = 0.0
var vertical_vel: float = 0.0
var is_on_floor: bool = true
var is_mounted: bool = false
var is_meditating: bool = false
var is_dead: bool = false
var upper_body_busy: bool = false
var has_shield: bool = false
var has_two_handed: bool = false
var stride_phase: float = 0.0

var _loco_blend: float = 1.0
var _upper_blend: float = 1.0
var _idle_time: float = 0.0

var _s_speed: float = 0.0
var _s_accel: float = 0.0
var _s_turn: float = 0.0
var _s_look: float = 0.0
var _s_strafe: float = 0.0
var _s_air_blend: float = 0.0

var _land_pos: float = 0.0
var _land_vel: float = 0.0

var _bones_cached: bool = false
var _pelvis_idx: int = -1
var _spine1_idx: int = -1
var _spine2_idx: int = -1
var _chest_idx: int = -1
var _neck_idx: int = -1
var _head_idx: int = -1
var _upper_arm_l_idx: int = -1
var _upper_arm_r_idx: int = -1
var _forearm_l_idx: int = -1
var _forearm_r_idx: int = -1
var _thigh_l_idx: int = -1
var _thigh_r_idx: int = -1
var _shin_l_idx: int = -1
var _shin_r_idx: int = -1


func trigger_landing_impact(impact_speed: float) -> void:
	var strength: float = clampf((impact_speed - 2.0) / 9.0, 0.18, 1.0)
	_land_vel = maxf(_land_vel, strength * 8.2)


func get_bone_cache_summary() -> Dictionary:
	return {
		"Pelvis": _pelvis_idx,
		"Spine_01": _spine1_idx,
		"Spine_02": _spine2_idx,
		"Chest": _chest_idx,
		"Neck": _neck_idx,
		"Head": _head_idx,
		"UpperArm.L": _upper_arm_l_idx,
		"UpperArm.R": _upper_arm_r_idx,
		"Forearm.L": _forearm_l_idx,
		"Forearm.R": _forearm_r_idx,
		"Thigh.L": _thigh_l_idx,
		"Thigh.R": _thigh_r_idx,
		"Shin.L": _shin_l_idx,
		"Shin.R": _shin_r_idx,
	}


func ensure_bones_cached() -> void:
	if _bones_cached:
		return
	var skel: Skeleton3D = get_skeleton()
	if skel != null:
		_cache_bones(skel)


func _cache_bones(skel: Skeleton3D) -> void:
	_pelvis_idx = skel.find_bone("Pelvis")
	_spine1_idx = skel.find_bone("Spine_01")
	_spine2_idx = skel.find_bone("Spine_02")
	_chest_idx = skel.find_bone("Chest")
	_neck_idx = skel.find_bone("Neck")
	_head_idx = skel.find_bone("Head")
	_upper_arm_l_idx = skel.find_bone("UpperArm.L")
	_upper_arm_r_idx = skel.find_bone("UpperArm.R")
	_forearm_l_idx = skel.find_bone("Forearm.L")
	_forearm_r_idx = skel.find_bone("Forearm.R")
	_thigh_l_idx = skel.find_bone("Thigh.L")
	_thigh_r_idx = skel.find_bone("Thigh.R")
	_shin_l_idx = skel.find_bone("Shin.L")
	_shin_r_idx = skel.find_bone("Shin.R")
	_bones_cached = true


func _apply_additive_skel_rotation(skel: Skeleton3D, bone_idx: int, skel_delta_rot: Quaternion, weight: float) -> void:
	if bone_idx < 0 or weight <= 0.001:
		return
	var parent_idx: int = skel.get_bone_parent(bone_idx)
	var parent_g: Basis = Basis.IDENTITY if parent_idx < 0 else skel.get_bone_global_pose(parent_idx).basis.orthonormalized()
	var anim_g: Quaternion = Quaternion(skel.get_bone_global_pose(bone_idx).basis.orthonormalized())
	var target_g: Quaternion = (skel_delta_rot * anim_g).normalized()
	var target_local: Quaternion = (Quaternion(parent_g).inverse() * target_g).normalized()
	var current_local: Quaternion = skel.get_bone_pose_rotation(bone_idx)
	skel.set_bone_pose_rotation(bone_idx, current_local.slerp(target_local, clampf(weight, 0.0, 1.0)))


func _process_modification_with_delta(delta: float) -> void:
	var dt: float = maxf(delta, 0.0001)
	_idle_time += dt

	var active_target: float = 1.0 if (not is_mounted and not is_meditating and not is_dead) else 0.0
	_loco_blend = move_toward(_loco_blend, active_target, dt * 10.0)
	if _loco_blend <= 0.001:
		_land_pos = 0.0
		_land_vel = 0.0
		return

	var upper_target: float = 0.0 if upper_body_busy else 1.0
	var upper_rate: float = 18.0 if upper_body_busy else 7.5
	_upper_blend = move_toward(_upper_blend, upper_target, dt * upper_rate)

	# Critically-damped landing cushion spring
	var spring_accel: float = -190.0 * _land_pos - 24.0 * _land_vel
	_land_vel += spring_accel * dt
	_land_pos += _land_vel * dt
	if _land_pos < 0.0:
		_land_pos = 0.0
		if _land_vel < 0.0:
			_land_vel = 0.0
	elif _land_pos > 1.0:
		_land_pos = 1.0
		if _land_vel > 0.0:
			_land_vel = 0.0
	if _land_pos < 0.001 and absf(_land_vel) < 0.005:
		_land_pos = 0.0
		_land_vel = 0.0

	# Smooth locomotion signals (frame-rate independent)
	_s_speed = lerpf(_s_speed, clampf(speed_ratio, 0.0, 1.25), 1.0 - exp(-11.0 * dt))
	_s_accel = lerpf(_s_accel, clampf(forward_accel, -20.0, 20.0), 1.0 - exp(-10.0 * dt))
	_s_turn = lerpf(_s_turn, clampf(turn_rate, -4.5, 4.5), 1.0 - exp(-8.0 * dt))
	_s_look = lerpf(_s_look, clampf(steer_look_yaw, -1.2, 1.2), 1.0 - exp(-10.0 * dt))
	_s_strafe = lerpf(_s_strafe, clampf(local_strafe, -1.0, 1.0), 1.0 - exp(-10.0 * dt))
	var air_target: float = 0.0 if is_on_floor else 1.0
	_s_air_blend = lerpf(_s_air_blend, air_target, 1.0 - exp(-14.0 * dt))

	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	if not _bones_cached:
		_cache_bones(skel)

	var ground_w: float = 1.0 - _s_air_blend
	var move_w: float = clampf((_s_speed - 0.03) / 0.22, 0.0, 1.0) * ground_w
	var run_w: float = clampf((_s_speed - 0.32) / 0.58, 0.0, 1.0) * ground_w
	var idle_w: float = clampf(1.0 - _s_speed * 6.5, 0.0, 1.0) * ground_w
	var sin_stride: float = sin(stride_phase)
	var cos_stride2: float = cos(stride_phase * 2.0)

	var bank: float = clampf(_s_turn * 0.022 * run_w - _s_strafe * 0.028 * move_w, -0.085, 0.085)
	var look_yaw: float = clampf(_s_look * 0.34 + _s_turn * 0.042, -0.32, 0.32)
	var idle_breath: float = sin(_idle_time * 1.75)

	# 1. Pelvis weight-shift, vertical elasticity, and landing drop
	if _pelvis_idx >= 0:
		var pelvis_pos: Vector3 = skel.get_bone_pose_position(_pelvis_idx)
		pelvis_pos.x += sin_stride * 0.018 * move_w * _loco_blend
		pelvis_pos.y += ((cos_stride2 - 1.0) * 0.011 * move_w - _land_pos * 0.095) * _loco_blend
		skel.set_bone_pose_position(_pelvis_idx, pelvis_pos)

		var pelvis_roll: float = (
			sin_stride * 0.036 * move_w
			+ sin(_idle_time * 0.72) * 0.014 * idle_w * _upper_blend
			- bank * 0.35
		)
		_apply_additive_skel_rotation(skel, _pelvis_idx, Quaternion(Vector3.BACK, pelvis_roll), _loco_blend)

	# 2. Landing knee cushion
	if _land_pos > 0.004:
		var thigh_flex: Quaternion = Quaternion(Vector3.RIGHT, -_land_pos * 0.26)
		var shin_flex: Quaternion = Quaternion(Vector3.RIGHT, _land_pos * 0.44)
		_apply_additive_skel_rotation(skel, _thigh_l_idx, thigh_flex, _loco_blend)
		_apply_additive_skel_rotation(skel, _thigh_r_idx, thigh_flex, _loco_blend)
		_apply_additive_skel_rotation(skel, _shin_l_idx, shin_flex, _loco_blend)
		_apply_additive_skel_rotation(skel, _shin_r_idx, shin_flex, _loco_blend)

	# 3. Spine & Chest dynamic lean, subtle athletic turn banking, and counter-rotation
	var spine_pitch: float = (
		deg_to_rad(lerpf(0.0, 7.5, clampf(_s_speed, 0.0, 1.0))) * ground_w
		+ clampf(_s_accel * 0.010, -0.08, 0.10)
		+ _land_pos * 0.14
		+ clampf(vertical_vel * 0.016, -0.10, 0.12) * _s_air_blend
		+ idle_breath * 0.020 * idle_w
	)
	var spine_yaw: float = -sin_stride * 0.048 * move_w + look_yaw * 0.18
	var ub_w: float = _loco_blend * lerpf(0.22, 1.0, _upper_blend)

	if ub_w > 0.001:
		var s1_rot: Quaternion = (
			Quaternion(Vector3.RIGHT, spine_pitch * 0.30)
			* Quaternion(Vector3.BACK, -bank * 0.22)
			* Quaternion(Vector3.UP, spine_yaw * 0.25)
		)
		var s2_rot: Quaternion = (
			Quaternion(Vector3.RIGHT, spine_pitch * 0.35)
			* Quaternion(Vector3.BACK, -bank * 0.13)
			* Quaternion(Vector3.UP, spine_yaw * 0.35)
		)
		var ch_rot: Quaternion = (
			Quaternion(Vector3.RIGHT, spine_pitch * 0.35)
			* Quaternion(Vector3.UP, spine_yaw * 0.40)
		)
		_apply_additive_skel_rotation(skel, _spine1_idx, s1_rot, ub_w)
		_apply_additive_skel_rotation(skel, _spine2_idx, s2_rot, ub_w)
		_apply_additive_skel_rotation(skel, _chest_idx, ch_rot, ub_w)

	# 4. Neck & Head horizon stabilization + turn look-ahead
	var head_w: float = _loco_blend * _upper_blend
	if head_w > 0.001:
		var counter_pitch: float = -spine_pitch * 0.85
		var counter_roll: float = bank * 0.60
		var ambient_look: float = sin(_idle_time * 0.55) * 0.036 * idle_w
		var head_yaw: float = look_yaw + ambient_look
		var neck_rot: Quaternion = (
			Quaternion(Vector3.UP, head_yaw * 0.42)
			* Quaternion(Vector3.RIGHT, counter_pitch * 0.40)
			* Quaternion(Vector3.BACK, counter_roll * 0.40)
		)
		var head_rot: Quaternion = (
			Quaternion(Vector3.UP, head_yaw * 0.58)
			* Quaternion(Vector3.RIGHT, counter_pitch * 0.60)
			* Quaternion(Vector3.BACK, counter_roll * 0.60)
		)
		_apply_additive_skel_rotation(skel, _neck_idx, neck_rot, head_w)
		_apply_additive_skel_rotation(skel, _head_idx, head_rot, head_w)

		# 5. Athletic Arm & Elbow relaxation (disabled when upper_body_busy)
		var breath_roll: float = 0.022 * idle_breath * idle_w
		var air_spread: float = 0.14 * _s_air_blend
		if absf(breath_roll) > 0.0005 or air_spread > 0.001:
			_apply_additive_skel_rotation(skel, _upper_arm_l_idx, Quaternion(Vector3.BACK, breath_roll + air_spread), head_w)
			_apply_additive_skel_rotation(skel, _upper_arm_r_idx, Quaternion(Vector3.BACK, -breath_roll - air_spread), head_w)

		var elbow_flex: float = deg_to_rad(lerpf(6.0, 22.0, clampf(_s_speed, 0.0, 1.0))) * move_w
		if elbow_flex > 0.001:
			var left_scale: float = 0.35 if has_shield else 1.0
			var right_scale: float = 0.45 if has_two_handed else 1.0
			_apply_additive_skel_rotation(skel, _forearm_l_idx, Quaternion(Vector3.RIGHT, -elbow_flex * left_scale), head_w)
			_apply_additive_skel_rotation(skel, _forearm_r_idx, Quaternion(Vector3.RIGHT, -elbow_flex * right_scale), head_w)
