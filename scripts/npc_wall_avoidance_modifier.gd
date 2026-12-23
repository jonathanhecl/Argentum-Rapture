class_name NpcWallAvoidanceModifier
extends SkeletonModifier3D
## Procedurally tucks an NPC's weapon and shield close to the body when near walls or obstacles
## so meshes do not clip through geometry, and reports live weapon obstruction.

const WALL_COLLISION_MASK: int = 1
const FLOOR_NORMAL_THRESHOLD: float = 0.7
const TUCK_HOLD_DURATION: float = 0.16
const PROBE_INTERVAL: float = 0.06

var weapon_blocked_this_frame: bool = false
var weapon_tuck: float = 0.0
var shield_tuck: float = 0.0

var _owner_body: CharacterBody3D = null
var _player_ref: Node3D = null
var _probe_timer: float = 0.0
var _last_weapon_probe_hit: bool = false
var _last_weapon_actual_hit: bool = false
var _last_shield_hit: bool = false
var _chest_idx: int = -1
var _upper_arm_r_idx: int = -1
var _forearm_r_idx: int = -1
var _hand_r_idx: int = -1
var _upper_arm_l_idx: int = -1
var _forearm_l_idx: int = -1
var _hand_l_idx: int = -1

var _weapon_tip_local: Vector3 = Vector3(0.0, 0.0, -1.0)
var _weapon_mid_local: Vector3 = Vector3(0.0, 0.0, -0.55)
var _weapon_len: float = 1.0
var _shield_samples_local: Array[Vector3] = []

var _weapon_hold_timer: float = 0.0
var _shield_hold_timer: float = 0.0


func setup(
	owner_body: CharacterBody3D,
	skeleton: Skeleton3D,
	weapon_mesh: MeshInstance3D,
	shield_mesh: MeshInstance3D
) -> void:
	_owner_body = owner_body
	_probe_timer = randf_range(0.0, PROBE_INTERVAL)
	if skeleton == null:
		return

	_chest_idx = skeleton.find_bone("Chest")
	_upper_arm_r_idx = skeleton.find_bone("UpperArm.R")
	_forearm_r_idx = skeleton.find_bone("Forearm.R")
	_hand_r_idx = skeleton.find_bone("Hand.R")
	_upper_arm_l_idx = skeleton.find_bone("UpperArm.L")
	_forearm_l_idx = skeleton.find_bone("Forearm.L")
	_hand_l_idx = skeleton.find_bone("Hand.L")

	if weapon_mesh != null and _hand_r_idx >= 0:
		var hand_rest: Transform3D = skeleton.get_bone_global_rest(_hand_r_idx)
		var hand_inv: Transform3D = hand_rest.affine_inverse()
		var waabb: AABB = weapon_mesh.get_aabb()
		var tip_rest: Vector3 = _farthest_aabb_corner(waabb, hand_rest.origin)
		_weapon_tip_local = hand_inv * tip_rest
		_weapon_mid_local = _weapon_tip_local * 0.55
		_weapon_len = maxf(0.4, _weapon_tip_local.length())

	_shield_samples_local.clear()
	if shield_mesh != null and _forearm_l_idx >= 0:
		var fa_l_inv: Transform3D = skeleton.get_bone_global_rest(_forearm_l_idx).affine_inverse()
		var saabb: AABB = shield_mesh.get_aabb()
		var center_rest: Vector3 = saabb.get_center()
		var max_x: float = saabb.position.x + saabb.size.x
		var min_z: float = saabb.position.z
		var max_z: float = saabb.position.z + saabb.size.z
		_shield_samples_local.append(fa_l_inv * center_rest)
		_shield_samples_local.append(fa_l_inv * Vector3(max_x, center_rest.y, min_z))
		_shield_samples_local.append(fa_l_inv * Vector3(max_x, center_rest.y, max_z))


func _process_modification_with_delta(delta: float) -> void:
	weapon_blocked_this_frame = false
	if _owner_body == null or not is_instance_valid(_owner_body):
		return
	if _owner_body.get("is_dead") == true:
		weapon_tuck = 0.0
		shield_tuck = 0.0
		return

	var skel: Skeleton3D = get_skeleton()
	if skel == null or _chest_idx < 0:
		return
	var world: World3D = skel.get_world_3d()
	if world == null:
		return
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if space_state == null:
		return

	var exclude: Array[RID] = [_owner_body.get_rid()]
	if _player_ref == null or not is_instance_valid(_player_ref):
		var tree: SceneTree = skel.get_tree()
		if tree != null:
			_player_ref = tree.get_first_node_in_group("player") as Node3D
	if _player_ref != null and is_instance_valid(_player_ref) and _player_ref.get("is_mounted") == true:
		var mount: Variant = _player_ref.get("mounted_horse")
		if mount is CollisionObject3D and is_instance_valid(mount):
			var mrid: RID = (mount as CollisionObject3D).get_rid()
			if mrid.is_valid() and not exclude.has(mrid):
				exclude.append(mrid)
	var skel_xform: Transform3D = skel.global_transform
	var chest_world: Vector3 = skel_xform * skel.get_bone_global_pose(_chest_idx).origin

	# Model child inside ModelPivot is rotated PI around Y: skeleton +Z is visual forward, -X is right.
	var fwd_xz := Vector3(skel_xform.basis.z.x, 0.0, skel_xform.basis.z.z)
	if fwd_xz.length_squared() < 0.0001:
		fwd_xz = Vector3(0.0, 0.0, -1.0)
	else:
		fwd_xz = fwd_xz.normalized()

	var right_xz := Vector3(-skel_xform.basis.x.x, 0.0, -skel_xform.basis.x.z)
	if right_xz.length_squared() < 0.0001:
		right_xz = fwd_xz.cross(Vector3.UP).normalized()
	else:
		right_xz = right_xz.normalized()
	var left_xz: Vector3 = -right_xz

	_probe_timer -= delta
	var run_probes := _probe_timer <= 0.0
	if run_probes:
		_probe_timer = PROBE_INTERVAL
	_evaluate_weapon_wall_state(skel, skel_xform, chest_world, fwd_xz, right_xz, space_state, exclude, delta, run_probes)
	_evaluate_shield_wall_state(skel, skel_xform, chest_world, fwd_xz, left_xz, space_state, exclude, delta, run_probes)

	if weapon_tuck > 0.001 and _upper_arm_r_idx >= 0 and _forearm_r_idx >= 0 and _hand_r_idx >= 0:
		var r_chain: Array[int] = [_upper_arm_r_idx, _forearm_r_idx, _hand_r_idx]
		_rotate_bone_chain_to_aim(skel, r_chain, Vector3(-0.08, -0.94, 0.33).normalized(), weapon_tuck)
		var r_fore_chain: Array[int] = [_forearm_r_idx, _hand_r_idx]
		_rotate_bone_chain_to_aim(skel, r_fore_chain, Vector3(0.32, 0.78, 0.54).normalized(), weapon_tuck)

		var hr_g: Transform3D = skel.get_bone_global_pose(_hand_r_idx)
		var cur_blade: Vector3 = (hr_g.basis * _weapon_tip_local).normalized()
		if cur_blade.length_squared() > 0.0001:
			var desired_blade := Vector3(0.08, 0.99, -0.10).normalized()
			var q_align := Quaternion.IDENTITY.slerp(Quaternion(cur_blade, desired_blade), clampf(weapon_tuck, 0.0, 1.0))
			skel.set_bone_global_pose(_hand_r_idx, Transform3D(Basis(q_align) * hr_g.basis, hr_g.origin))

	if shield_tuck > 0.001 and _upper_arm_l_idx >= 0 and _forearm_l_idx >= 0 and _hand_l_idx >= 0:
		var l_chain: Array[int] = [_upper_arm_l_idx, _forearm_l_idx, _hand_l_idx]
		_rotate_bone_chain_to_aim(skel, l_chain, Vector3(0.04, -0.98, -0.20).normalized(), shield_tuck)
		var l_fore_chain: Array[int] = [_forearm_l_idx, _hand_l_idx]
		_rotate_bone_chain_to_aim(skel, l_fore_chain, Vector3(-0.22, -0.75, -0.62).normalized(), shield_tuck)


func _evaluate_weapon_wall_state(
	skel: Skeleton3D,
	skel_xform: Transform3D,
	chest_world: Vector3,
	fwd_xz: Vector3,
	right_xz: Vector3,
	space_state: PhysicsDirectSpaceState3D,
	exclude: Array[RID],
	delta: float,
	run_probes: bool
) -> void:
	if run_probes:
		var probe_hit: bool = false
		var actual_hit: bool = false

		# Probe A: Live animated weapon rays
		if _hand_r_idx >= 0:
			var hand_r_global: Transform3D = skel_xform * skel.get_bone_global_pose(_hand_r_idx)
			var hand_r_world: Vector3 = hand_r_global.origin
			var tip_world: Vector3 = hand_r_global * _weapon_tip_local
			var mid_world: Vector3 = hand_r_global * _weapon_mid_local
			var tip_vec: Vector3 = tip_world - hand_r_world
			var tip_dir: Vector3 = tip_vec.normalized() if tip_vec.length_squared() > 0.0001 else fwd_xz
			var tip_margin_world: Vector3 = tip_world + tip_dir * 0.16

			if not _ray_hits_wall(space_state, chest_world, hand_r_world, exclude).is_empty():
				probe_hit = true
				actual_hit = true
			if not _ray_hits_wall(space_state, chest_world, mid_world, exclude).is_empty():
				probe_hit = true
				actual_hit = true
			if not _ray_hits_wall(space_state, hand_r_world, tip_world, exclude).is_empty():
				probe_hit = true
				actual_hit = true
			if not _ray_hits_wall(space_state, chest_world, tip_world, exclude).is_empty():
				probe_hit = true
				actual_hit = true
			if not _ray_hits_wall(space_state, chest_world, tip_margin_world, exclude).is_empty():
				probe_hit = true
			if not _ray_hits_wall(space_state, hand_r_world, tip_margin_world, exclude).is_empty():
				probe_hit = true

		# Probe B: Pose-independent body-relative guard rays to prevent oscillation/flicker
		var skel_scale: float = skel_xform.basis.get_scale().y
		var guard_len: float = maxf(0.95, _weapon_len * skel_scale * 0.92)
		var waist_world: Vector3 = chest_world - Vector3(0.0, 0.30, 0.0)
		var guard_rays: Array[Vector3] = [
			fwd_xz * guard_len,
			(fwd_xz * 0.85 + right_xz * 0.52).normalized() * guard_len,
			(fwd_xz * 0.45 + right_xz * 0.89).normalized() * (guard_len * 0.82),
		]

		for i in range(guard_rays.size()):
			var offset: Vector3 = guard_rays[i]
			for origin_pt in [chest_world, waist_world]:
				var hit: Dictionary = _ray_hits_wall(space_state, origin_pt, origin_pt + offset, exclude)
				if not hit.is_empty():
					probe_hit = true
					if i == 0:
						var hit_dist: float = origin_pt.distance_to(hit["position"])
						if hit_dist < 0.78:
							actual_hit = true

		_last_weapon_probe_hit = probe_hit
		_last_weapon_actual_hit = actual_hit

	var cached_probe_hit := _last_weapon_probe_hit
	var cached_actual_hit := _last_weapon_actual_hit
	weapon_blocked_this_frame = cached_actual_hit

	if cached_probe_hit:
		_weapon_hold_timer = TUCK_HOLD_DURATION
		weapon_tuck = move_toward(weapon_tuck, 1.0, maxf(0.35, 22.0 * delta))
		if cached_actual_hit:
			weapon_tuck = maxf(weapon_tuck, 0.88)
	elif _weapon_hold_timer > 0.0:
		_weapon_hold_timer -= delta
	else:
		weapon_tuck = move_toward(weapon_tuck, 0.0, 5.5 * delta)


func _evaluate_shield_wall_state(
	skel: Skeleton3D,
	skel_xform: Transform3D,
	chest_world: Vector3,
	fwd_xz: Vector3,
	left_xz: Vector3,
	space_state: PhysicsDirectSpaceState3D,
	exclude: Array[RID],
	delta: float,
	run_probes: bool
) -> void:
	if run_probes:
		var shield_hit: bool = false

		# Probe A: Live shield sample points
		if _forearm_l_idx >= 0 and not _shield_samples_local.is_empty():
			var fa_l_global: Transform3D = skel_xform * skel.get_bone_global_pose(_forearm_l_idx)
			for sample_local in _shield_samples_local:
				var pt_world: Vector3 = fa_l_global * sample_local
				var radial: Vector3 = pt_world - chest_world
				var dir: Vector3 = radial.normalized() if radial.length_squared() > 0.0001 else left_xz
				if not _ray_hits_wall(space_state, chest_world, pt_world + dir * 0.12, exclude).is_empty():
					shield_hit = true
					break

		# Probe B: Left-side guard rays
		if not shield_hit:
			var left_rays: Array[Vector3] = [
				left_xz * 0.78,
				(fwd_xz * 0.55 + left_xz * 0.83).normalized() * 0.78,
			]
			for offset in left_rays:
				if not _ray_hits_wall(space_state, chest_world, chest_world + offset, exclude).is_empty():
					shield_hit = true
					break

		_last_shield_hit = shield_hit

	if _last_shield_hit:
		_shield_hold_timer = TUCK_HOLD_DURATION
		shield_tuck = move_toward(shield_tuck, 1.0, maxf(0.30, 18.0 * delta))
	elif _shield_hold_timer > 0.0:
		_shield_hold_timer -= delta
	else:
		shield_tuck = move_toward(shield_tuck, 0.0, 5.5 * delta)


func _ray_hits_wall(
	space_state: PhysicsDirectSpaceState3D,
	from_pt: Vector3,
	to_pt: Vector3,
	exclude: Array[RID]
) -> Dictionary:
	if from_pt.distance_squared_to(to_pt) < 0.0001:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from_pt, to_pt, WALL_COLLISION_MASK, exclude)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.hit_from_inside = true
	var hit: Dictionary = space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	var normal: Vector3 = hit.get("normal", Vector3.UP)
	if absf(normal.y) >= FLOOR_NORMAL_THRESHOLD:
		return {}
	return hit


func _rotate_bone_chain_to_aim(
	skel: Skeleton3D,
	chain: Array[int],
	target_dir_skel: Vector3,
	weight: float
) -> void:
	if chain.size() < 2 or weight <= 0.001:
		return
	var g_bone: Transform3D = skel.get_bone_global_pose(chain[0])
	var g_next: Transform3D = skel.get_bone_global_pose(chain[1])
	var cur_dir: Vector3 = (g_next.origin - g_bone.origin).normalized()
	if cur_dir.length_squared() < 0.0001:
		return
	var target_norm: Vector3 = target_dir_skel.normalized()
	var q_full := Quaternion(cur_dir, target_norm)
	var q_blended := Quaternion.IDENTITY.slerp(q_full, clampf(weight, 0.0, 1.0))
	var new_g_bone := Transform3D(Basis(q_blended) * g_bone.basis, g_bone.origin)
	var delta_xform: Transform3D = new_g_bone * g_bone.affine_inverse()

	skel.set_bone_global_pose(chain[0], new_g_bone)
	for i in range(1, chain.size()):
		var child_idx: int = chain[i]
		skel.set_bone_global_pose(child_idx, delta_xform * skel.get_bone_global_pose(child_idx))


func _farthest_aabb_corner(aabb: AABB, from_pt: Vector3) -> Vector3:
	var best: Vector3 = aabb.position
	var best_dist_sq: float = -1.0
	for i in range(8):
		var corner: Vector3 = aabb.get_endpoint(i)
		var d2: float = corner.distance_squared_to(from_pt)
		if d2 > best_dist_sq:
			best_dist_sq = d2
			best = corner
	return best
