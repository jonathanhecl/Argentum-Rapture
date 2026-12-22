class_name RiderPoseModifier
extends SkeletonModifier3D
## Procedural mounted rider posture modifier for the player skeleton.
## Splits and positions the rider's legs straddling the horse barrel/stirrups,
## settles the pelvis into the saddle synced with spine bob, stabilizes the
## upper body calmly when not attacking, blocking, or aiming, and mirrors
## bow animations L<->R so the player holds the bow in Hand.R.
## Player skeleton space: +X = left, +Y = up, +Z = forward.

var is_mounted: bool = false
var upper_body_free: bool = false
var has_shield: bool = false
var has_bow: bool = false
var mirror_bow_pose: bool = false
var aim_pitch: float = 0.0 # Camera pitch in radians (positive = looking UP)
var speed_ratio: float = 0.0
var saddle_bob_y: float = 0.0
var bank_roll: float = 0.0 # Horse space: positive = leaning LEFT
var horse_pitch: float = 0.0 # Horse space: positive = nose UP
var turn_yaw: float = 0.0 # Positive = turning LEFT

var _mount_blend: float = 0.0
var _upper_blend: float = 1.0

var _bones_cached: bool = false
var _pelvis_idx: int = -1
var _thigh_l_idx: int = -1
var _thigh_r_idx: int = -1
var _shin_l_idx: int = -1
var _shin_r_idx: int = -1
var _foot_l_idx: int = -1
var _foot_r_idx: int = -1
var _spine1_idx: int = -1
var _spine2_idx: int = -1
var _chest_idx: int = -1
var _neck_idx: int = -1
var _head_idx: int = -1
var _upper_arm_l_idx: int = -1
var _upper_arm_r_idx: int = -1
var _forearm_l_idx: int = -1
var _forearm_r_idx: int = -1
var _hand_l_idx: int = -1
var _hand_r_idx: int = -1


func get_mount_blend() -> float:
	return _mount_blend


func _cache_bones(skel: Skeleton3D) -> void:
	_pelvis_idx = skel.find_bone("Pelvis")
	_thigh_l_idx = skel.find_bone("Thigh.L")
	_thigh_r_idx = skel.find_bone("Thigh.R")
	_shin_l_idx = skel.find_bone("Shin.L")
	_shin_r_idx = skel.find_bone("Shin.R")
	_foot_l_idx = skel.find_bone("Foot.L")
	_foot_r_idx = skel.find_bone("Foot.R")
	_spine1_idx = skel.find_bone("Spine_01")
	_spine2_idx = skel.find_bone("Spine_02")
	_chest_idx = skel.find_bone("Chest")
	_neck_idx = skel.find_bone("Neck")
	_head_idx = skel.find_bone("Head")
	_upper_arm_l_idx = skel.find_bone("UpperArm.L")
	_upper_arm_r_idx = skel.find_bone("UpperArm.R")
	_forearm_l_idx = skel.find_bone("Forearm.L")
	_forearm_r_idx = skel.find_bone("Forearm.R")
	_hand_l_idx = skel.find_bone("Hand.L")
	_hand_r_idx = skel.find_bone("Hand.R")
	_bones_cached = true


func _mirror_quat_x(q: Quaternion) -> Quaternion:
	return Quaternion(q.x, -q.y, -q.z, q.w).normalized()


func _set_bone_skel_global_rot(skel: Skeleton3D, bone_idx: int, target_g: Quaternion) -> void:
	if bone_idx < 0:
		return
	var parent_idx := skel.get_bone_parent(bone_idx)
	var parent_g := Basis.IDENTITY if parent_idx < 0 else skel.get_bone_global_pose(parent_idx).basis.orthonormalized()
	var local_q := (Quaternion(parent_g).inverse() * target_g.normalized()).normalized()
	skel.set_bone_pose_rotation(bone_idx, local_q)


func _set_bone_skel_rot_from_rest(skel: Skeleton3D, bone_idx: int, skel_rot_delta: Quaternion, weight: float) -> void:
	if bone_idx < 0 or weight <= 0.001:
		return
	var parent_idx := skel.get_bone_parent(bone_idx)
	var parent_g := Basis.IDENTITY if parent_idx < 0 else skel.get_bone_global_pose(parent_idx).basis.orthonormalized()
	var rest_g := Quaternion(skel.get_bone_global_rest(bone_idx).basis.orthonormalized())
	var target_g := (skel_rot_delta * rest_g).normalized()
	var target_local := (Quaternion(parent_g).inverse() * target_g).normalized()
	var current_local := skel.get_bone_pose_rotation(bone_idx)
	skel.set_bone_pose_rotation(bone_idx, current_local.slerp(target_local, clampf(weight, 0.0, 1.0)))


func _apply_additive_skel_rotation(skel: Skeleton3D, bone_idx: int, skel_delta_rot: Quaternion, weight: float) -> void:
	if bone_idx < 0 or weight <= 0.001:
		return
	var parent_idx := skel.get_bone_parent(bone_idx)
	var parent_g := Basis.IDENTITY if parent_idx < 0 else skel.get_bone_global_pose(parent_idx).basis.orthonormalized()
	var anim_g := Quaternion(skel.get_bone_global_pose(bone_idx).basis.orthonormalized())
	var target_g := (skel_delta_rot * anim_g).normalized()
	var target_local := (Quaternion(parent_g).inverse() * target_g).normalized()
	var current_local := skel.get_bone_pose_rotation(bone_idx)
	skel.set_bone_pose_rotation(bone_idx, current_local.slerp(target_local, clampf(weight, 0.0, 1.0)))


func _snapshot_bow_pose(skel: Skeleton3D, include_legs: bool) -> Dictionary:
	var indices: Array[int] = [
		_pelvis_idx, _spine1_idx, _spine2_idx, _chest_idx, _neck_idx, _head_idx,
		_upper_arm_l_idx, _upper_arm_r_idx, _forearm_l_idx, _forearm_r_idx, _hand_l_idx, _hand_r_idx,
	]
	if include_legs:
		indices.append_array([
			_thigh_l_idx, _thigh_r_idx, _shin_l_idx, _shin_r_idx, _foot_l_idx, _foot_r_idx,
		])
	var snap_g: Dictionary = {}
	var rest_g: Dictionary = {}
	for idx in indices:
		if idx >= 0:
			snap_g[idx] = Quaternion(skel.get_bone_global_pose(idx).basis.orthonormalized())
			rest_g[idx] = Quaternion(skel.get_bone_global_rest(idx).basis.orthonormalized())
	return {"snap": snap_g, "rest": rest_g}


func _apply_mirrored_bone(skel: Skeleton3D, dst_idx: int, src_idx: int, snap_g: Dictionary, rest_g: Dictionary, extra_skel_rot: Quaternion = Quaternion.IDENTITY) -> void:
	if dst_idx < 0 or src_idx < 0:
		return
	if not snap_g.has(src_idx) or not rest_g.has(src_idx) or not rest_g.has(dst_idx):
		return
	var anim_delta := ((snap_g[src_idx] as Quaternion) * (rest_g[src_idx] as Quaternion).inverse()).normalized()
	var mir_delta := _mirror_quat_x(anim_delta)
	var target_g := (extra_skel_rot * mir_delta * (rest_g[dst_idx] as Quaternion)).normalized()
	_set_bone_skel_global_rot(skel, dst_idx, target_g)


func _apply_mirrored_upper_and_optional_legs(skel: Skeleton3D, snapshot: Dictionary, include_pelvis_and_legs: bool, apply_aim_pitch: bool) -> void:
	var snap_g: Dictionary = snapshot["snap"]
	var rest_g: Dictionary = snapshot["rest"]

	if include_pelvis_and_legs:
		_apply_mirrored_bone(skel, _pelvis_idx, _pelvis_idx, snap_g, rest_g)

	var pitch_clamped := clampf(aim_pitch, -0.60, 0.65) if apply_aim_pitch else 0.0
	var pitch_s2 := Quaternion(Vector3.RIGHT, -pitch_clamped * 0.40) if apply_aim_pitch else Quaternion.IDENTITY
	var pitch_full := Quaternion(Vector3.RIGHT, -pitch_clamped) if apply_aim_pitch else Quaternion.IDENTITY

	_apply_mirrored_bone(skel, _spine1_idx, _spine1_idx, snap_g, rest_g)
	_apply_mirrored_bone(skel, _spine2_idx, _spine2_idx, snap_g, rest_g, pitch_s2)
	_apply_mirrored_bone(skel, _chest_idx, _chest_idx, snap_g, rest_g, pitch_full)
	_apply_mirrored_bone(skel, _neck_idx, _neck_idx, snap_g, rest_g, pitch_full)
	_apply_mirrored_bone(skel, _head_idx, _head_idx, snap_g, rest_g, pitch_full)

	_apply_mirrored_bone(skel, _upper_arm_l_idx, _upper_arm_r_idx, snap_g, rest_g, pitch_full)
	_apply_mirrored_bone(skel, _upper_arm_r_idx, _upper_arm_l_idx, snap_g, rest_g, pitch_full)
	_apply_mirrored_bone(skel, _forearm_l_idx, _forearm_r_idx, snap_g, rest_g, pitch_full)
	_apply_mirrored_bone(skel, _forearm_r_idx, _forearm_l_idx, snap_g, rest_g, pitch_full)
	_apply_mirrored_bone(skel, _hand_l_idx, _hand_r_idx, snap_g, rest_g, pitch_full)
	_apply_mirrored_bone(skel, _hand_r_idx, _hand_l_idx, snap_g, rest_g, pitch_full)

	if include_pelvis_and_legs:
		_apply_mirrored_bone(skel, _thigh_l_idx, _thigh_r_idx, snap_g, rest_g)
		_apply_mirrored_bone(skel, _thigh_r_idx, _thigh_l_idx, snap_g, rest_g)
		_apply_mirrored_bone(skel, _shin_l_idx, _shin_r_idx, snap_g, rest_g)
		_apply_mirrored_bone(skel, _shin_r_idx, _shin_l_idx, snap_g, rest_g)
		_apply_mirrored_bone(skel, _foot_l_idx, _foot_r_idx, snap_g, rest_g)
		_apply_mirrored_bone(skel, _foot_r_idx, _foot_l_idx, snap_g, rest_g)


func _process_modification_with_delta(delta: float) -> void:
	var dt := maxf(delta, 0.0001)
	if is_mounted:
		_mount_blend = move_toward(_mount_blend, 1.0, dt * 7.5)
	else:
		_mount_blend = move_toward(_mount_blend, 0.0, dt * 8.5)

	if upper_body_free:
		_upper_blend = move_toward(_upper_blend, 0.0, dt * 14.0)
	else:
		_upper_blend = move_toward(_upper_blend, 1.0, dt * 7.0)

	if not mirror_bow_pose and _mount_blend <= 0.001:
		return

	var skel := get_skeleton()
	if skel == null:
		return
	if not _bones_cached:
		_cache_bones(skel)

	# Snapshot animated poses before mutating any parent bone.
	var bow_snapshot: Dictionary = {}
	if mirror_bow_pose:
		bow_snapshot = _snapshot_bow_pose(skel, _mount_blend <= 0.001)

	# On-foot bow mirroring only (keeps normal legs & full animation mirrored).
	if _mount_blend <= 0.001:
		if mirror_bow_pose:
			_apply_mirrored_upper_and_optional_legs(skel, bow_snapshot, true, false)
		return

	# 1. Mounted Pelvis: settle cleanly into the saddle and absorb vertical spine bob.
	if _pelvis_idx >= 0:
		var pelvis_pos := skel.get_bone_pose_position(_pelvis_idx)
		pelvis_pos.y += (-0.07 + saddle_bob_y * 0.70 / 0.88) * _mount_blend
		skel.set_bone_pose_position(_pelvis_idx, pelvis_pos)
		var pelvis_bank := Quaternion(Vector3.BACK, -bank_roll * 0.45)
		_set_bone_skel_rot_from_rest(skel, _pelvis_idx, pelvis_bank, _mount_blend)

	# 2. If drawing/attacking with the bow while mounted, mirror upper body preserving global aiming axes.
	if mirror_bow_pose:
		_apply_mirrored_upper_and_optional_legs(skel, bow_snapshot, false, true)

	# 3. Straddling legs (always applied while mounted, overriding combat/idle leg poses).
	var leg_absorb := saddle_bob_y * 0.35

	var thigh_l_rot := (
		Quaternion(Vector3.BACK, deg_to_rad(50.0))
		* Quaternion(Vector3.RIGHT, deg_to_rad(-36.0) - leg_absorb)
		* Quaternion(Vector3.UP, deg_to_rad(6.0))
	)
	var thigh_r_rot := (
		Quaternion(Vector3.BACK, deg_to_rad(-50.0))
		* Quaternion(Vector3.RIGHT, deg_to_rad(-36.0) - leg_absorb)
		* Quaternion(Vector3.UP, deg_to_rad(-6.0))
	)
	var shin_l_rot := Quaternion(Vector3.BACK, deg_to_rad(-6.0)) * Quaternion(Vector3.RIGHT, deg_to_rad(14.0) + leg_absorb * 1.4)
	var shin_r_rot := Quaternion(Vector3.BACK, deg_to_rad(6.0)) * Quaternion(Vector3.RIGHT, deg_to_rad(14.0) + leg_absorb * 1.4)
	var foot_l_rot := Quaternion(Vector3.UP, deg_to_rad(10.0)) * Quaternion(Vector3.RIGHT, deg_to_rad(-12.0))
	var foot_r_rot := Quaternion(Vector3.UP, deg_to_rad(-10.0)) * Quaternion(Vector3.RIGHT, deg_to_rad(-12.0))

	_set_bone_skel_rot_from_rest(skel, _thigh_l_idx, thigh_l_rot, _mount_blend)
	_set_bone_skel_rot_from_rest(skel, _thigh_r_idx, thigh_r_rot, _mount_blend)
	_set_bone_skel_rot_from_rest(skel, _shin_l_idx, shin_l_rot, _mount_blend)
	_set_bone_skel_rot_from_rest(skel, _shin_r_idx, shin_r_rot, _mount_blend)
	_set_bone_skel_rot_from_rest(skel, _foot_l_idx, foot_l_rot, _mount_blend)
	_set_bone_skel_rot_from_rest(skel, _foot_r_idx, foot_r_rot, _mount_blend)

	# 4. Calm seated upper body (disabled smoothly while blocking/attacking/aiming).
	if mirror_bow_pose:
		return
	var ub_w := _mount_blend * _upper_blend
	if ub_w <= 0.001:
		return

	var lean := deg_to_rad(lerpf(2.0, 13.0, clampf(speed_ratio, 0.0, 1.0))) - horse_pitch * 0.35 + saddle_bob_y * 0.45
	var bank_upper := -bank_roll * 0.55

	_apply_additive_skel_rotation(
		skel,
		_spine1_idx,
		Quaternion(Vector3.RIGHT, lean * 0.30) * Quaternion(Vector3.BACK, bank_upper * 0.30),
		ub_w
	)
	_apply_additive_skel_rotation(
		skel,
		_spine2_idx,
		Quaternion(Vector3.RIGHT, lean * 0.35) * Quaternion(Vector3.BACK, bank_upper * 0.35),
		ub_w
	)
	_apply_additive_skel_rotation(
		skel,
		_chest_idx,
		Quaternion(Vector3.RIGHT, lean * 0.35) * Quaternion(Vector3.BACK, bank_upper * 0.35),
		ub_w
	)

	var look_yaw := clampf(turn_yaw * 0.45, -0.24, 0.24)
	_apply_additive_skel_rotation(
		skel,
		_neck_idx,
		Quaternion(Vector3.UP, look_yaw * 0.45) * Quaternion(Vector3.RIGHT, -lean * 0.25),
		ub_w
	)
	_apply_additive_skel_rotation(
		skel,
		_head_idx,
		Quaternion(Vector3.UP, look_yaw * 0.55) * Quaternion(Vector3.RIGHT, -lean * 0.30),
		ub_w
	)

	# Arms: left hand holds reins steadily when no shield is equipped (bow is now in Hand.R).
	if not has_shield:
		var upper_l_rein := Quaternion(Vector3.RIGHT, deg_to_rad(-28.0)) * Quaternion(Vector3.BACK, deg_to_rad(-10.0))
		var forearm_l_rein := Quaternion(Vector3.RIGHT, deg_to_rad(-42.0)) * Quaternion(Vector3.UP, deg_to_rad(-18.0))
		_apply_additive_skel_rotation(skel, _upper_arm_l_idx, upper_l_rein, ub_w)
		_apply_additive_skel_rotation(skel, _forearm_l_idx, forearm_l_rein, ub_w)

	if has_bow:
		var upper_r_bow := Quaternion(Vector3.RIGHT, deg_to_rad(-22.0)) * Quaternion(Vector3.BACK, deg_to_rad(-16.0))
		var forearm_r_bow := Quaternion(Vector3.RIGHT, deg_to_rad(-28.0))
		_apply_additive_skel_rotation(skel, _upper_arm_r_idx, upper_r_bow, ub_w)
		_apply_additive_skel_rotation(skel, _forearm_r_idx, forearm_r_bow, ub_w)
	else:
		var upper_r_poise := Quaternion(Vector3.RIGHT, deg_to_rad(-16.0)) * Quaternion(Vector3.BACK, deg_to_rad(-12.0))
		var forearm_r_poise := Quaternion(Vector3.RIGHT, deg_to_rad(-22.0))
		_apply_additive_skel_rotation(skel, _upper_arm_r_idx, upper_r_poise, ub_w)
		_apply_additive_skel_rotation(skel, _forearm_r_idx, forearm_r_poise, ub_w)
