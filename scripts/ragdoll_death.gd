class_name RagdollDeath
extends Node3D
## Shared realistic directional ragdoll death controller for Godot 4.7 + Jolt Physics.
## Detaches (or clones for respawning players) the character model at its exact animated
## pose, builds an unscaled articulated RigidBody3D rig with anatomical joint limits on a
## dedicated debris layer, applies attack-type-specific directional impulses/torques at
## the real impact position, syncs skeleton poses back each physics tick, and fades out.

const RAGDOLL_COLLISION_LAYER: int = 64
const RAGDOLL_COLLISION_MASK: int = 1
const DEFAULT_LIFETIME: float = 6.5
const DEFAULT_FADE_DURATION: float = 1.2
const DEFAULT_MODEL_SCALE: float = 0.88
const MAX_LINEAR_SPEED: float = 18.0
const MAX_ANGULAR_SPEED: float = 20.0
const DEFAULT_FRICTION: float = 0.72
const DEFAULT_BOUNCE: float = 0.04
const DEFAULT_GRAVITY_SCALE: float = 1.15
const DEFAULT_LINEAR_DAMP: float = 0.28
const DEFAULT_ANGULAR_DAMP: float = 1.85

# Anatomical body specifications for the shared 19-bone humanoid skeleton.
# Mass totals ~75.6 kg before archetype mass scaling.
const BODY_SPECS: Array[Dictionary] = [
	{"bone": "Pelvis", "parent": "", "mass": 14.0, "shape": "box", "size": Vector3(0.30, 0.16, 0.21), "offset": Vector3(0.0, 0.04, 0.0), "ccd": true},
	{"bone": "Spine_01", "parent": "Pelvis", "mass": 10.0, "shape": "box", "size": Vector3(0.28, 0.20, 0.19), "offset": Vector3(0.0, 0.09, 0.0), "ccd": false},
	{"bone": "Chest", "parent": "Spine_01", "mass": 18.0, "shape": "box", "size": Vector3(0.34, 0.28, 0.22), "offset": Vector3(0.0, 0.08, 0.0), "ccd": true},
	{"bone": "Head", "parent": "Chest", "mass": 5.0, "shape": "sphere", "radius": 0.135, "offset": Vector3(0.0, 0.11, 0.01), "ccd": true},
	{"bone": "UpperArm.L", "parent": "Chest", "child_hint": "Forearm.L", "mass": 3.2, "shape": "capsule", "radius": 0.068, "length_pad": 0.03, "ccd": false},
	{"bone": "Forearm.L", "parent": "UpperArm.L", "child_hint": "Hand.L", "mass": 2.4, "shape": "capsule", "radius": 0.060, "length_pad": 0.11, "ccd": false},
	{"bone": "UpperArm.R", "parent": "Chest", "child_hint": "Forearm.R", "mass": 3.2, "shape": "capsule", "radius": 0.068, "length_pad": 0.03, "ccd": false},
	{"bone": "Forearm.R", "parent": "UpperArm.R", "child_hint": "Hand.R", "mass": 2.4, "shape": "capsule", "radius": 0.060, "length_pad": 0.11, "ccd": false},
	{"bone": "Thigh.L", "parent": "Pelvis", "child_hint": "Shin.L", "mass": 7.5, "shape": "capsule", "radius": 0.085, "length_pad": 0.04, "ccd": false},
	{"bone": "Shin.L", "parent": "Thigh.L", "child_hint": "Foot.L", "mass": 4.2, "shape": "capsule", "radius": 0.068, "length_pad": 0.04, "foot_bone": "Foot.L", "ccd": false},
	{"bone": "Thigh.R", "parent": "Pelvis", "child_hint": "Shin.R", "mass": 7.5, "shape": "capsule", "radius": 0.085, "length_pad": 0.04, "ccd": false},
	{"bone": "Shin.R", "parent": "Thigh.R", "child_hint": "Foot.R", "mass": 4.2, "shape": "capsule", "radius": 0.068, "length_pad": 0.04, "foot_bone": "Foot.R", "ccd": false},
]

# Topological update order so parent skeleton-space transforms are always computed first.
const POSE_UPDATE_ORDER: Array[String] = [
	"Pelvis", "Spine_01", "Spine_02", "Chest", "Neck", "Head",
	"UpperArm.L", "Forearm.L", "UpperArm.R", "Forearm.R",
	"Thigh.L", "Shin.L", "Thigh.R", "Shin.R",
]

# Fallback bone mapping for non-simulated hit bones.
const BONE_REDIRECT: Dictionary = {
	"Root": "Pelvis",
	"Spine_02": "Chest",
	"Neck": "Head",
	"Hand.L": "Forearm.L",
	"Hand.R": "Forearm.R",
	"Foot.L": "Shin.L",
	"Foot.R": "Shin.R",
}

# Attack-type default physical impulse magnitudes (Newton-seconds for ~75 kg humanoid).
const ATTACK_IMPULSE_DEFAULTS: Dictionary = {
	"arrow": 112.0,
	"projectile": 112.0,
	"sword_overhead": 148.0,
	"melee_down": 148.0,
	"sword_slash": 134.0,
	"melee_side": 134.0,
	"bash": 168.0,
	"magic": 218.0,
	"explosion": 265.0,
}

var _skeleton: Skeleton3D = null
var _model_root: Node3D = null
var _meshes: Array[GeometryInstance3D] = []
var _bodies: Dictionary = {} # bone_name -> RigidBody3D
var _body_to_bone: Dictionary = {} # bone_name -> Transform3D (body local -> bone world)
var _bone_indices: Dictionary = {} # bone_name -> int
var _bone_parents: Dictionary = {} # bone_name -> String
var _base_local_poses: Dictionary = {} # bone_name -> Transform3D
var _base_bone_world_rots: Dictionary = {} # bone_name -> Basis
var _char_rest_basis: Basis = Basis.IDENTITY
var _joints: Array[Joint3D] = []
var _pending_impulses: Array[Dictionary] = []
var _pending_torques: Array[Dictionary] = []
var _impulses_applied: bool = false
var _apply_retry_frames: int = 0

var _lifetime: float = DEFAULT_LIFETIME
var _fade_duration: float = DEFAULT_FADE_DURATION
var _elapsed: float = 0.0
var _fading: bool = false
var _fade_elapsed: float = 0.0
var _on_cleanup: Callable = Callable()
var _cleaned_up: bool = false
var _model_scale: float = DEFAULT_MODEL_SCALE
var _ragdoll_layer: int = RAGDOLL_COLLISION_LAYER
var _ragdoll_mask: int = RAGDOLL_COLLISION_MASK
var _hit_info: Dictionary = {}
var _initial_velocity: Vector3 = Vector3.ZERO
var _mass_scale: float = 1.0


static func trigger(
	character_root: Node3D,
	skeleton: Skeleton3D,
	hit_info: Dictionary = {}
) -> Node3D:
	if character_root == null or not is_instance_valid(character_root):
		return null
	if skeleton == null or not is_instance_valid(skeleton):
		skeleton = _find_skeleton(character_root)
	if skeleton == null or skeleton.get_bone_count() == 0:
		return null

	var host: Node = hit_info.get("parent", null) as Node
	if host == null or not is_instance_valid(host):
		host = character_root.get_parent()
	if host == null or not is_instance_valid(host):
		return null

	var model_root := _find_model_instance(character_root, skeleton)
	if model_root == null:
		return null

	var clone_visual: bool = bool(hit_info.get("clone_visual", false))
	var model_global_xf: Transform3D = model_root.global_transform
	var char_global_xf: Transform3D = character_root.global_transform
	var model_scale: float = model_global_xf.basis.get_scale().y
	if not is_finite(model_scale) or model_scale <= 0.05:
		model_scale = DEFAULT_MODEL_SCALE

	# Snapshot exact animated skeleton local + global poses before touching the hierarchy.
	var bone_count: int = skeleton.get_bone_count()
	var pose_globals: Dictionary = {}
	var pose_locals: Dictionary = {}
	var bone_names_list: Array[String] = []
	for bi in range(bone_count):
		var bname: String = skeleton.get_bone_name(bi)
		bone_names_list.append(bname)
		pose_locals[bname] = Transform3D(
			Basis(skeleton.get_bone_pose_rotation(bi)),
			skeleton.get_bone_pose_position(bi)
		)
		pose_globals[bname] = skeleton.get_bone_global_pose(bi)

	var skel_global_xf: Transform3D = skeleton.global_transform
	var base_char_velocity := Vector3.ZERO
	if hit_info.has("initial_velocity") and hit_info["initial_velocity"] is Vector3:
		base_char_velocity = hit_info["initial_velocity"]
	elif character_root is CharacterBody3D:
		base_char_velocity = (character_root as CharacterBody3D).velocity * 0.65

	var ragdoll_script := load("res://scripts/ragdoll_death.gd") as GDScript
	var ragdoll := ragdoll_script.new() as Node3D
	ragdoll.name = "Ragdoll_" + character_root.name
	ragdoll.top_level = true
	ragdoll._hit_info = hit_info.duplicate()
	ragdoll._model_scale = model_scale
	ragdoll._lifetime = maxf(0.1, float(hit_info.get("lifetime", DEFAULT_LIFETIME)))
	ragdoll._fade_duration = maxf(0.0, float(hit_info.get("fade_duration", DEFAULT_FADE_DURATION)))
	ragdoll._ragdoll_layer = int(hit_info.get("collision_layer", RAGDOLL_COLLISION_LAYER))
	ragdoll._ragdoll_mask = int(hit_info.get("collision_mask", RAGDOLL_COLLISION_MASK))
	ragdoll._initial_velocity = base_char_velocity
	var auto_mass_scale: float = pow(clampf(model_scale / DEFAULT_MODEL_SCALE, 0.5, 2.0), 2.0)
	ragdoll._mass_scale = maxf(0.2, float(hit_info.get("mass_scale", auto_mass_scale)))
	var cleanup_cb: Variant = hit_info.get("on_cleanup", Callable())
	if cleanup_cb is Callable:
		ragdoll._on_cleanup = cleanup_cb

	# Character rest-space basis in world space (X = Left, Y = Up, Z = Forward inside GLB).
	ragdoll._char_rest_basis = skel_global_xf.basis.orthonormalized()

	host.add_child(ragdoll)
	ragdoll.global_transform = Transform3D.IDENTITY

	# Detach or clone the visual model subtree so enemy queue_free() / player respawn
	# never destroys or teleports the active ragdoll corpse.
	var target_model: Node3D = null
	var target_skel: Skeleton3D = null
	if clone_visual:
		target_model = model_root.duplicate(0) as Node3D
		if target_model == null:
			ragdoll.queue_free()
			return null
		_strip_non_visual_nodes(target_model)
		ragdoll.add_child(target_model)
		target_model.global_transform = model_global_xf
		target_skel = _find_skeleton(target_model)
		_sync_visibility_recursive(model_root, target_model)
		if target_skel != null:
			_apply_pose_snapshot(target_skel, pose_locals)
	else:
		_disable_model_drivers(model_root)
		var orig_parent: Node = model_root.get_parent()
		if orig_parent != null:
			orig_parent.remove_child(model_root)
		ragdoll.add_child(model_root)
		model_root.global_transform = model_global_xf
		target_model = model_root
		target_skel = skeleton

	if target_skel == null:
		ragdoll.queue_free()
		return null

	ragdoll._model_root = target_model
	ragdoll._skeleton = target_skel
	ragdoll._collect_geometry_instances(target_model)
	ragdoll._build_rig(skel_global_xf, pose_globals, pose_locals, char_global_xf)
	ragdoll._queue_death_impulses(char_global_xf)
	ragdoll._try_apply_pending_impulses()
	# Ensure death flash overlays never remain stuck permanently on detached/cloned corpses.
	var clear_timer: SceneTreeTimer = ragdoll.get_tree().create_timer(0.16)
	clear_timer.timeout.connect(ragdoll._clear_flash_overlays)
	return ragdoll


func _physics_process(delta: float) -> void:
	if _cleaned_up:
		return

	if not _impulses_applied:
		_apply_retry_frames += 1
		_try_apply_pending_impulses()
		if not _impulses_applied and _apply_retry_frames > 4:
			_impulses_applied = true

	_clamp_body_velocities()
	_sync_skeleton_from_bodies()

	_elapsed += delta
	if not _fading and _elapsed >= _lifetime:
		_fading = true
		_fade_elapsed = 0.0

	if _fading:
		if _fade_duration <= 0.001:
			_finish_cleanup()
			return
		_fade_elapsed += delta
		var alpha: float = clampf(_fade_elapsed / _fade_duration, 0.0, 1.0)
		for g in _meshes:
			if is_instance_valid(g):
				g.transparency = alpha
		if _fade_elapsed >= _fade_duration:
			_finish_cleanup()


func fade_and_free(duration: float = 0.6) -> void:
	if _cleaned_up:
		return
	_fade_duration = maxf(0.0, duration)
	_fading = true
	_fade_elapsed = 0.0


func get_body(bone_name: String) -> RigidBody3D:
	var mapped: String = String(BONE_REDIRECT.get(bone_name, bone_name))
	return _bodies.get(mapped, null) as RigidBody3D


func get_bodies() -> Dictionary:
	return _bodies


func get_pelvis_position() -> Vector3:
	var rb := _bodies.get("Pelvis", null) as RigidBody3D
	return rb.global_position if rb != null and is_instance_valid(rb) else global_position


func get_head_position() -> Vector3:
	var rb := _bodies.get("Head", null) as RigidBody3D
	return rb.global_position if rb != null and is_instance_valid(rb) else global_position


func is_finite_pose() -> bool:
	for bname in _bodies.keys():
		var rb := _bodies[bname] as RigidBody3D
		if rb == null or not is_instance_valid(rb):
			return false
		if not rb.global_transform.is_finite():
			return false
	return not _bodies.is_empty()


func _build_rig(
	skel_global_xf: Transform3D,
	pose_globals: Dictionary,
	pose_locals: Dictionary,
	char_global_xf: Transform3D
) -> void:
	_base_local_poses = pose_locals.duplicate()
	_bone_indices.clear()
	_bone_parents.clear()
	_base_bone_world_rots.clear()

	for bi in range(_skeleton.get_bone_count()):
		var bname: String = _skeleton.get_bone_name(bi)
		_bone_indices[bname] = bi
		var p_idx: int = _skeleton.get_bone_parent(bi)
		_bone_parents[bname] = _skeleton.get_bone_name(p_idx) if p_idx >= 0 else ""
		if pose_globals.has(bname):
			var bone_world_xf: Transform3D = skel_global_xf * (pose_globals[bname] as Transform3D)
			_base_bone_world_rots[bname] = bone_world_xf.basis.orthonormalized()

	var phys_mat := PhysicsMaterial.new()
	phys_mat.friction = DEFAULT_FRICTION
	phys_mat.bounce = DEFAULT_BOUNCE

	var bone_world_xforms: Dictionary = {}
	for bname in pose_globals.keys():
		bone_world_xforms[bname] = _orthonormal_world(skel_global_xf * (pose_globals[bname] as Transform3D))

	var rest_globals: Dictionary = {}
	for bi in range(_skeleton.get_bone_count()):
		var bname: String = _skeleton.get_bone_name(bi)
		rest_globals[bname] = _skeleton.get_bone_global_rest(bi)

	# 1. Create unscaled RigidBody3D segments positioned at the exact animated pose.
	for spec in BODY_SPECS:
		var bname: String = spec["bone"]
		if not bone_world_xforms.has(bname):
			continue
		var bone_world: Transform3D = bone_world_xforms[bname]
		var rb := RigidBody3D.new()
		rb.name = "RB_" + bname.replace(".", "_")
		rb.mass = float(spec["mass"]) * _mass_scale
		rb.gravity_scale = DEFAULT_GRAVITY_SCALE
		rb.linear_damp = DEFAULT_LINEAR_DAMP
		rb.angular_damp = DEFAULT_ANGULAR_DAMP
		rb.linear_damp_mode = RigidBody3D.DAMP_MODE_COMBINE
		rb.angular_damp_mode = RigidBody3D.DAMP_MODE_COMBINE
		rb.can_sleep = true
		rb.continuous_cd = bool(spec.get("ccd", false))
		rb.physics_material_override = phys_mat
		rb.collision_layer = _ragdoll_layer
		rb.collision_mask = _ragdoll_mask

		var body_world: Transform3D = _compute_body_transform_and_shapes(rb, spec, bone_world, bone_world_xforms)
		add_child(rb)
		rb.global_transform = body_world
		rb.linear_velocity = _initial_velocity

		_bodies[bname] = rb
		_body_to_bone[bname] = body_world.affine_inverse() * bone_world

	# 2. Build anatomical joints between parent and child RigidBody3D segments.
	_build_anatomical_joints(bone_world_xforms, rest_globals, skel_global_xf, char_global_xf)


func _compute_body_transform_and_shapes(
	rb: RigidBody3D,
	spec: Dictionary,
	bone_world: Transform3D,
	bone_world_xforms: Dictionary
) -> Transform3D:
	var shape_kind: String = String(spec["shape"])
	var body_world: Transform3D = bone_world

	if shape_kind == "box":
		var sz: Vector3 = (spec["size"] as Vector3) * _model_scale
		var offset: Vector3 = (spec["offset"] as Vector3) * _model_scale
		body_world = Transform3D(bone_world.basis, bone_world * offset)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = sz
		cs.shape = box
		rb.add_child(cs)
	elif shape_kind == "sphere":
		var r: float = float(spec["radius"]) * _model_scale
		var offset: Vector3 = (spec["offset"] as Vector3) * _model_scale
		body_world = Transform3D(bone_world.basis, bone_world * offset)
		var cs := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = r
		cs.shape = sph
		rb.add_child(cs)
	else:
		# Segment capsule aligned between this bone and its child hint bone.
		var r: float = float(spec["radius"]) * _model_scale
		var pad: float = float(spec.get("length_pad", 0.03)) * _model_scale
		var child_hint: String = String(spec.get("child_hint", ""))
		var start_p: Vector3 = bone_world.origin
		var end_p: Vector3 = start_p + bone_world.basis.y * (0.34 * _model_scale)
		if child_hint != "" and bone_world_xforms.has(child_hint):
			end_p = (bone_world_xforms[child_hint] as Transform3D).origin
		var seg_vec: Vector3 = end_p - start_p
		var seg_len: float = seg_vec.length()
		var seg_dir: Vector3 = seg_vec / seg_len if seg_len > 0.001 else bone_world.basis.y.normalized()
		var total_len: float = maxf(r * 2.2, seg_len + pad)
		var center: Vector3 = start_p + seg_dir * ((seg_len + pad * 0.5) * 0.5)
		var cap_basis: Basis = _basis_from_y(seg_dir, bone_world.basis.z)
		body_world = Transform3D(cap_basis, center)

		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = r
		cap.height = total_len
		cs.shape = cap
		rb.add_child(cs)

		# Append a compact boot/foot collision box onto the shin so feet rest on the ground.
		var foot_bone: String = String(spec.get("foot_bone", ""))
		if foot_bone != "" and bone_world_xforms.has(foot_bone):
			var foot_world: Transform3D = bone_world_xforms[foot_bone]
			var foot_cs := CollisionShape3D.new()
			var foot_box := BoxShape3D.new()
			foot_box.size = Vector3(0.11, 0.09, 0.24) * _model_scale
			foot_cs.shape = foot_box
			var foot_local_pos: Vector3 = body_world.affine_inverse() * (foot_world.origin + foot_world.basis * (Vector3(0.0, 0.0, 0.06) * _model_scale))
			var foot_local_basis: Basis = body_world.basis.inverse() * foot_world.basis
			foot_cs.transform = Transform3D(foot_local_basis, foot_local_pos)
			rb.add_child(foot_cs)

	return body_world


func _build_anatomical_joints(
	bone_world_xforms: Dictionary,
	rest_globals: Dictionary,
	skel_global_xf: Transform3D,
	_char_global_xf: Transform3D
) -> void:
	var char_rest_basis: Basis = skel_global_xf.basis.orthonormalized()

	# Spine & Neck/Head: Generic6DOFJoint3D with rest-relative limits.
	# Right-hand rule in character space (X=Left, Y=Up, Z=Forward):
	# +X flexes up-pointing bones forward (+Z); -X arches/snaps backward (-Z).
	_add_rest_relative_6dof(
		"Pelvis", "Spine_01", "Spine_01",
		Vector3(deg_to_rad(-22.0), deg_to_rad(-24.0), deg_to_rad(-20.0)),
		Vector3(deg_to_rad(38.0), deg_to_rad(24.0), deg_to_rad(20.0)),
		bone_world_xforms, rest_globals, char_rest_basis
	)
	_add_rest_relative_6dof(
		"Spine_01", "Chest", "Spine_02",
		Vector3(deg_to_rad(-25.0), deg_to_rad(-28.0), deg_to_rad(-22.0)),
		Vector3(deg_to_rad(42.0), deg_to_rad(28.0), deg_to_rad(22.0)),
		bone_world_xforms, rest_globals, char_rest_basis
	)
	_add_rest_relative_6dof(
		"Chest", "Head", "Neck",
		Vector3(deg_to_rad(-62.0), deg_to_rad(-58.0), deg_to_rad(-38.0)),
		Vector3(deg_to_rad(55.0), deg_to_rad(58.0), deg_to_rad(38.0)),
		bone_world_xforms, rest_globals, char_rest_basis
	)

	# Shoulders: ConeTwistJoint3D aligned to the upper arm axis (zero gimbal lock).
	_add_cone_twist("Chest", "UpperArm.L", "UpperArm.L", "Forearm.L", 78.0, 52.0, bone_world_xforms)
	_add_cone_twist("Chest", "UpperArm.R", "UpperArm.R", "Forearm.R", 78.0, 52.0, bone_world_xforms)

	# Elbows: rest-relative hinge bending naturally toward character forward (+Z).
	_add_hinge_6dof("UpperArm.L", "Forearm.L", "Forearm.L", "Hand.L", -10.0, 130.0, bone_world_xforms, rest_globals, char_rest_basis, true)
	_add_hinge_6dof("UpperArm.R", "Forearm.R", "Forearm.R", "Hand.R", -10.0, 130.0, bone_world_xforms, rest_globals, char_rest_basis, true)

	# Hips: asymmetric rest-relative 6DOF (allow forward lift [-100 deg] vs mild back extension [+30 deg]).
	_add_rest_relative_6dof(
		"Pelvis", "Thigh.L", "Thigh.L",
		Vector3(deg_to_rad(-100.0), deg_to_rad(-32.0), deg_to_rad(-48.0)),
		Vector3(deg_to_rad(30.0), deg_to_rad(32.0), deg_to_rad(20.0)),
		bone_world_xforms, rest_globals, char_rest_basis
	)
	_add_rest_relative_6dof(
		"Pelvis", "Thigh.R", "Thigh.R",
		Vector3(deg_to_rad(-100.0), deg_to_rad(-32.0), deg_to_rad(-20.0)),
		Vector3(deg_to_rad(30.0), deg_to_rad(32.0), deg_to_rad(48.0)),
		bone_world_xforms, rest_globals, char_rest_basis
	)

	# Knees: rest-relative hinge (+X bends downward shin backward toward -Z; forbid forward hyperextension).
	_add_hinge_6dof("Thigh.L", "Shin.L", "Shin.L", "Foot.L", 0.0, 132.0, bone_world_xforms, rest_globals, char_rest_basis, false)
	_add_hinge_6dof("Thigh.R", "Shin.R", "Shin.R", "Foot.R", 0.0, 132.0, bone_world_xforms, rest_globals, char_rest_basis, false)


func _add_rest_relative_6dof(
	parent_bone: String,
	child_bone: String,
	anchor_bone: String,
	rest_min: Vector3,
	rest_max: Vector3,
	bone_world_xforms: Dictionary,
	rest_globals: Dictionary,
	char_rest_basis: Basis
) -> void:
	var rb_a := _bodies.get(parent_bone, null) as RigidBody3D
	var rb_b := _bodies.get(child_bone, null) as RigidBody3D
	if rb_a == null or rb_b == null:
		return
	if not bone_world_xforms.has(anchor_bone) or not rest_globals.has(parent_bone) or not rest_globals.has(child_bone):
		return

	var parent_rest_b: Basis = (rest_globals[parent_bone] as Transform3D).basis.orthonormalized()
	var child_rest_b: Basis = (rest_globals[child_bone] as Transform3D).basis.orthonormalized()
	var parent_cur_b: Basis = (bone_world_xforms[parent_bone] as Transform3D).basis.orthonormalized()
	var child_cur_b: Basis = (bone_world_xforms[child_bone] as Transform3D).basis.orthonormalized()

	# Align joint frame to character anatomical axes anchored on the current parent bone.
	var joint_basis: Basis = (parent_cur_b * parent_rest_b.inverse()).orthonormalized()
	var cur_child_char_b: Basis = (child_cur_b * child_rest_b.inverse()).orthonormalized()
	var cur_rel: Basis = (joint_basis.inverse() * cur_child_char_b).orthonormalized()
	var cur_euler: Vector3 = cur_rel.get_euler()

	var rem_min: Vector3 = Vector3(
		minf(rest_min.x - cur_euler.x, -0.02),
		minf(rest_min.y - cur_euler.y, -0.02),
		minf(rest_min.z - cur_euler.z, -0.02)
	)
	var rem_max: Vector3 = Vector3(
		maxf(rest_max.x - cur_euler.x, 0.02),
		maxf(rest_max.y - cur_euler.y, 0.02),
		maxf(rest_max.z - cur_euler.z, 0.02)
	)

	var j := _create_locked_6dof(
		(bone_world_xforms[anchor_bone] as Transform3D).origin,
		joint_basis,
		rb_a,
		rb_b,
		rem_min,
		rem_max
	)
	_joints.append(j)
	# Keep reference unused warning away if needed
	var _unused := char_rest_basis


func _add_hinge_6dof(
	parent_bone: String,
	child_bone: String,
	anchor_bone: String,
	distal_bone: String,
	deg_min: float,
	deg_max: float,
	bone_world_xforms: Dictionary,
	rest_globals: Dictionary,
	char_rest_basis: Basis,
	is_elbow: bool
) -> void:
	var rb_a := _bodies.get(parent_bone, null) as RigidBody3D
	var rb_b := _bodies.get(child_bone, null) as RigidBody3D
	if rb_a == null or rb_b == null:
		return
	if not bone_world_xforms.has(anchor_bone) or not rest_globals.has(parent_bone) or not rest_globals.has(child_bone):
		return

	var parent_rest_b: Basis = (rest_globals[parent_bone] as Transform3D).basis.orthonormalized()
	var child_rest_b: Basis = (rest_globals[child_bone] as Transform3D).basis.orthonormalized()
	var parent_cur_b: Basis = (bone_world_xforms[parent_bone] as Transform3D).basis.orthonormalized()
	var child_cur_b: Basis = (bone_world_xforms[child_bone] as Transform3D).basis.orthonormalized()

	# Build a rest-space hinge frame where local X is the anatomical flexion axis.
	var p_rest_origin: Vector3 = (rest_globals[parent_bone] as Transform3D).origin
	var c_rest_origin: Vector3 = (rest_globals[child_bone] as Transform3D).origin
	var d_rest_origin: Vector3 = (rest_globals[distal_bone] as Transform3D).origin if rest_globals.has(distal_bone) else (c_rest_origin + Vector3(0.0, -0.35, 0.0))
	var limb_dir_rest: Vector3 = (d_rest_origin - c_rest_origin).normalized()
	if limb_dir_rest.length_squared() < 0.001:
		limb_dir_rest = Vector3.DOWN

	var char_fwd: Vector3 = Vector3.BACK # +Z is forward in GLB skeleton space.
	var hinge_x_rest: Vector3 = Vector3.RIGHT
	if is_elbow:
		var upper_dir_rest: Vector3 = (c_rest_origin - p_rest_origin).normalized()
		# For elbows, positive rotation around cross(upper_dir, forward) bends toward forward (+Z).
		hinge_x_rest = upper_dir_rest.cross(char_fwd)
		if hinge_x_rest.length_squared() < 0.01:
			hinge_x_rest = Vector3.RIGHT
		hinge_x_rest = hinge_x_rest.normalized()
	else:
		# For knees, +X (character Left) rotates downward shin backward toward -Z (natural knee bend).
		hinge_x_rest = Vector3.RIGHT

	var hinge_z_rest: Vector3 = hinge_x_rest.cross(limb_dir_rest).normalized()
	var hinge_y_rest: Vector3 = hinge_z_rest.cross(hinge_x_rest).normalized()
	var hinge_rest_in_skel := Basis(hinge_x_rest, hinge_y_rest, hinge_z_rest).orthonormalized()

	var parent_frame_world: Basis = (parent_cur_b * parent_rest_b.inverse() * hinge_rest_in_skel).orthonormalized()
	var child_frame_world: Basis = (child_cur_b * child_rest_b.inverse() * hinge_rest_in_skel).orthonormalized()
	var cur_rel: Basis = (parent_frame_world.inverse() * child_frame_world).orthonormalized()
	var cur_x: float = cur_rel.get_euler().x

	var rem_min_x: float = minf(deg_to_rad(deg_min) - cur_x, -0.02)
	var rem_max_x: float = maxf(deg_to_rad(deg_max) - cur_x, 0.02)
	var tiny: float = deg_to_rad(4.0)

	var j := _create_locked_6dof(
		(bone_world_xforms[anchor_bone] as Transform3D).origin,
		parent_frame_world,
		rb_a,
		rb_b,
		Vector3(rem_min_x, -tiny, -tiny),
		Vector3(rem_max_x, tiny, tiny)
	)
	_joints.append(j)
	var _unused := char_rest_basis


func _create_locked_6dof(
	anchor_world: Vector3,
	basis_world: Basis,
	rb_a: RigidBody3D,
	rb_b: RigidBody3D,
	child_min_rad: Vector3,
	child_max_rad: Vector3
) -> Generic6DOFJoint3D:
	var j := Generic6DOFJoint3D.new()
	j.name = "J6_" + rb_a.name + "_" + rb_b.name
	j.exclude_nodes_from_collision = true

	j.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
	j.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
	j.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
	j.set_param_x(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, 0.0)
	j.set_param_x(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, 0.0)
	j.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, 0.0)
	j.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, 0.0)
	j.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, 0.0)
	j.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, 0.0)

	j.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
	j.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
	j.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)

	# Verified empirically in Godot 4.7.2 + Jolt Physics:
	# Generic6DOFJoint3D constrains node_a relative to node_b, so child_b limits [min, max]
	# must be negated to [-max, -min].
	j.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -child_max_rad.x)
	j.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, -child_min_rad.x)
	j.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -child_max_rad.y)
	j.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, -child_min_rad.y)
	j.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -child_max_rad.z)
	j.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, -child_min_rad.z)

	add_child(j)
	j.global_transform = Transform3D(basis_world.orthonormalized(), anchor_world)
	j.node_a = j.get_path_to(rb_a)
	j.node_b = j.get_path_to(rb_b)
	return j


func _add_cone_twist(
	parent_bone: String,
	child_bone: String,
	anchor_bone: String,
	distal_bone: String,
	swing_deg: float,
	twist_deg: float,
	bone_world_xforms: Dictionary
) -> void:
	var rb_a := _bodies.get(parent_bone, null) as RigidBody3D
	var rb_b := _bodies.get(child_bone, null) as RigidBody3D
	if rb_a == null or rb_b == null or not bone_world_xforms.has(anchor_bone):
		return

	var anchor: Vector3 = (bone_world_xforms[anchor_bone] as Transform3D).origin
	var axis_x: Vector3 = Vector3.DOWN
	if bone_world_xforms.has(distal_bone):
		var d: Vector3 = (bone_world_xforms[distal_bone] as Transform3D).origin - anchor
		if d.length_squared() > 0.001:
			axis_x = d.normalized()

	# ConeTwistJoint3D uses local +X as the twist axis.
	var ref_up: Vector3 = Vector3.UP if absf(axis_x.dot(Vector3.UP)) < 0.92 else Vector3.FORWARD
	var axis_z: Vector3 = axis_x.cross(ref_up).normalized()
	var axis_y: Vector3 = axis_z.cross(axis_x).normalized()
	var ct_basis := Basis(axis_x, axis_y, axis_z).orthonormalized()

	var j := ConeTwistJoint3D.new()
	j.name = "CT_" + rb_a.name + "_" + rb_b.name
	j.exclude_nodes_from_collision = true
	j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(swing_deg))
	j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(twist_deg))
	add_child(j)
	j.global_transform = Transform3D(ct_basis, anchor)
	j.node_a = j.get_path_to(rb_a)
	j.node_b = j.get_path_to(rb_b)
	_joints.append(j)


func _queue_death_impulses(char_global_xf: Transform3D) -> void:
	_pending_impulses.clear()
	_pending_torques.clear()

	var attack_type: String = String(_hit_info.get("attack_type", "arrow")).to_lower()
	var is_headshot: bool = bool(_hit_info.get("is_headshot", false))
	var hit_zone: String = String(_hit_info.get("hit_zone", "")).to_lower()
	var bone_name: String = String(_hit_info.get("bone_name", ""))
	if hit_zone == "head" or bone_name == "Head" or bone_name == "Neck":
		is_headshot = true

	var raw_dir: Vector3 = Vector3.ZERO
	if _hit_info.has("hit_dir") and _hit_info["hit_dir"] is Vector3:
		raw_dir = _hit_info["hit_dir"]
	if raw_dir.length_squared() < 0.0001 and _hit_info.has("hit_normal") and _hit_info["hit_normal"] is Vector3:
		raw_dir = -(_hit_info["hit_normal"] as Vector3)
	if raw_dir.length_squared() < 0.0001:
		# Fallback: knock away from model forward face (model faces -Z in character_root space).
		raw_dir = char_global_xf.basis.z
	if not raw_dir.is_finite() or raw_dir.length_squared() < 0.0001:
		raw_dir = Vector3.BACK
	var hit_dir: Vector3 = raw_dir.normalized()

	var swing_dir: Vector3 = Vector3.ZERO
	if _hit_info.has("swing_dir") and _hit_info["swing_dir"] is Vector3:
		var sd: Vector3 = _hit_info["swing_dir"]
		if sd.is_finite() and sd.length_squared() > 0.0001:
			swing_dir = sd.normalized()

	var default_strength: float = float(ATTACK_IMPULSE_DEFAULTS.get(attack_type, 95.0))
	var strength: float = float(_hit_info.get("impulse_strength", 0.0))
	if not is_finite(strength) or strength <= 0.0:
		strength = default_strength
	var imp_scale: float = clampf(float(_hit_info.get("impulse_scale", 1.0)), 0.1, 4.0)
	strength = clampf(strength * imp_scale, 10.0, 480.0) * _mass_scale

	var target_bone: String = String(BONE_REDIRECT.get(bone_name, bone_name))
	if is_headshot and (target_bone == "" or not _bodies.has(target_bone)):
		target_bone = "Head"

	var hit_pos: Vector3 = Vector3.ZERO
	var has_hit_pos: bool = false
	if _hit_info.has("hit_pos") and _hit_info["hit_pos"] is Vector3:
		var hp: Vector3 = _hit_info["hit_pos"]
		if hp.is_finite():
			hit_pos = hp
			has_hit_pos = true

	if target_bone == "" or not _bodies.has(target_bone):
		if has_hit_pos:
			target_bone = _find_closest_body_bone(hit_pos)
		else:
			target_bone = "Chest"

	var target_rb := _bodies.get(target_bone, null) as RigidBody3D
	if target_rb == null:
		return
	if not has_hit_pos:
		hit_pos = target_rb.global_position

	var dir_xz: Vector3 = Vector3(hit_dir.x, 0.0, hit_dir.z)
	if dir_xz.length_squared() < 0.001:
		dir_xz = Vector3.BACK
	else:
		dir_xz = dir_xz.normalized()

	match attack_type:
		"sword_overhead", "melee_down":
			var slam_dir: Vector3 = swing_dir if swing_dir.length_squared() > 0.001 else Vector3(dir_xz.x * 0.56, -0.82, dir_xz.z * 0.56).normalized()
			if slam_dir.y > -0.35:
				slam_dir = Vector3(slam_dir.x * 0.62, -0.78, slam_dir.z * 0.62).normalized()
			var slam_target: String = "Head" if is_headshot else target_bone
			_queue_impulse(slam_target, slam_dir * (strength * 0.42), hit_pos)
			_queue_impulse("Chest", slam_dir * (strength * 0.34), Vector3.ZERO, true)
			_queue_impulse("Spine_01", Vector3(dir_xz.x * 0.65, -0.76, dir_xz.z * 0.65).normalized() * (strength * 0.14), Vector3.ZERO, true)
			_queue_impulse("Pelvis", Vector3(dir_xz.x * 0.85, -0.52, dir_xz.z * 0.85).normalized() * (strength * 0.10), Vector3.ZERO, true)
			var crunch_axis: Vector3 = Vector3.UP.cross(dir_xz).normalized()
			_queue_torque("Chest", crunch_axis * (strength * 0.16))
			_queue_torque("Head", crunch_axis * (strength * (0.14 if is_headshot else 0.06)))
			_queue_impulse("UpperArm.L", Vector3(0.0, -1.0, 0.0) * (strength * 0.05), Vector3.ZERO, true)
			_queue_impulse("UpperArm.R", Vector3(0.0, -1.0, 0.0) * (strength * 0.05), Vector3.ZERO, true)

		"sword_slash", "melee_side":
			var slash_xz: Vector3 = Vector3(swing_dir.x, 0.0, swing_dir.z)
			if slash_xz.length_squared() < 0.001:
				slash_xz = dir_xz
			else:
				slash_xz = (slash_xz.normalized() * 0.68 + dir_xz * 0.32).normalized()
			var slash_vec: Vector3 = (slash_xz + Vector3(0.0, 0.16, 0.0)).normalized()
			_queue_impulse(target_bone, slash_vec * (strength * 0.56), hit_pos)
			_queue_impulse("Chest", slash_vec * (strength * 0.24), Vector3.ZERO, true)
			_queue_impulse("Pelvis", slash_xz * (strength * 0.20), Vector3.ZERO, true)
			var spin_sign: float = 1.0 if (hit_pos - get_pelvis_position()).cross(slash_xz).y >= 0.0 else -1.0
			_queue_torque("Chest", Vector3.UP * (spin_sign * strength * 0.22))
			_queue_torque("Pelvis", Vector3.UP * (spin_sign * strength * 0.12))
			if is_headshot:
				var snap_axis: Vector3 = Vector3.UP.cross(slash_xz).normalized()
				_queue_impulse("Head", (slash_xz + Vector3(0.0, 0.25, 0.0)).normalized() * (strength * 0.32), hit_pos)
				_queue_torque("Head", snap_axis * (strength * 0.14))

		"bash":
			var bash_vec: Vector3 = (dir_xz + Vector3(0.0, 0.30, 0.0)).normalized()
			_queue_impulse("Chest", bash_vec * (strength * 0.50), hit_pos)
			_queue_impulse("Spine_01", bash_vec * (strength * 0.24), Vector3.ZERO, true)
			_queue_impulse("Pelvis", dir_xz * (strength * 0.26), Vector3.ZERO, true)
			var flip_axis: Vector3 = Vector3.UP.cross(dir_xz).normalized()
			_queue_torque("Chest", flip_axis * (strength * 0.18))
			_queue_torque("Pelvis", flip_axis * (strength * 0.10))

		"magic":
			var magic_vec: Vector3 = (hit_dir * 0.72 + dir_xz * 0.28 + Vector3(0.0, 0.44, 0.0)).normalized()
			_queue_impulse(target_bone, magic_vec * (strength * 0.38), hit_pos)
			_queue_impulse("Chest", magic_vec * (strength * 0.34), Vector3.ZERO, true)
			_queue_impulse("Pelvis", magic_vec * (strength * 0.24), Vector3.ZERO, true)
			var tumble_axis: Vector3 = Vector3.UP.cross(dir_xz).normalized()
			_queue_torque("Chest", tumble_axis * (strength * 0.20) + Vector3.UP * (strength * 0.08))
			_queue_torque("Pelvis", tumble_axis * (strength * 0.14))
			_queue_impulse("Head", magic_vec * (strength * 0.08), Vector3.ZERO, true)

		"explosion":
			var blast_vec: Vector3 = (dir_xz * 0.85 + Vector3(0.0, 0.60, 0.0)).normalized()
			_queue_impulse("Pelvis", blast_vec * (strength * 0.32), Vector3.ZERO, true)
			_queue_impulse("Chest", blast_vec * (strength * 0.34), hit_pos)
			_queue_impulse("Head", blast_vec * (strength * 0.08), Vector3.ZERO, true)
			_queue_impulse("UpperArm.L", (blast_vec + Vector3(-0.35, 0.25, 0.0)).normalized() * (strength * 0.07), Vector3.ZERO, true)
			_queue_impulse("UpperArm.R", (blast_vec + Vector3(0.35, 0.25, 0.0)).normalized() * (strength * 0.07), Vector3.ZERO, true)
			_queue_impulse("Thigh.L", (blast_vec + Vector3(-0.20, -0.15, 0.0)).normalized() * (strength * 0.06), Vector3.ZERO, true)
			_queue_impulse("Thigh.R", (blast_vec + Vector3(0.20, -0.15, 0.0)).normalized() * (strength * 0.06), Vector3.ZERO, true)
			var blast_axis: Vector3 = Vector3.UP.cross(dir_xz).normalized()
			_queue_torque("Chest", blast_axis * (strength * 0.24))
			_queue_torque("Pelvis", blast_axis * (strength * 0.16))

		_:
			# "arrow" / "projectile" and default ballistic punch.
			var shot_vec: Vector3 = (hit_dir + Vector3(0.0, 0.16, 0.0)).normalized()
			if is_headshot:
				var head_vec: Vector3 = (hit_dir + Vector3(0.0, 0.28, 0.0)).normalized()
				_queue_impulse("Head", head_vec * (strength * 0.54), hit_pos)
				_queue_impulse("Chest", shot_vec * (strength * 0.38), Vector3.ZERO, true)
				_queue_impulse("Pelvis", dir_xz * (strength * 0.24), Vector3.ZERO, true)
				var snap_axis: Vector3 = Vector3.UP.cross(dir_xz).normalized()
				_queue_torque("Head", snap_axis * (strength * 0.16))
				_queue_torque("Chest", snap_axis * (strength * 0.11))
			else:
				_queue_impulse(target_bone, shot_vec * (strength * 0.64), hit_pos)
				_queue_impulse("Chest", shot_vec * (strength * 0.28), Vector3.ZERO, true)
				_queue_impulse("Pelvis", dir_xz * (strength * 0.22), Vector3.ZERO, true)
				var recoil_axis: Vector3 = Vector3.UP.cross(dir_xz).normalized()
				_queue_torque("Chest", recoil_axis * (strength * 0.10))


func _queue_impulse(bone_name: String, impulse: Vector3, world_pos: Vector3, central: bool = false) -> void:
	if not impulse.is_finite() or impulse.length_squared() < 0.0001:
		return
	_pending_impulses.append({
		"bone": bone_name,
		"impulse": impulse,
		"world_pos": world_pos,
		"central": central,
	})


func _queue_torque(bone_name: String, torque_impulse: Vector3) -> void:
	if not torque_impulse.is_finite() or torque_impulse.length_squared() < 0.0001:
		return
	_pending_torques.append({
		"bone": bone_name,
		"torque": torque_impulse,
	})


func _try_apply_pending_impulses() -> void:
	if _impulses_applied or not is_inside_tree():
		return
	var world := get_world_3d()
	if world == null or world.space == RID():
		return
	var pelvis := _bodies.get("Pelvis", null) as RigidBody3D
	if pelvis == null or not is_instance_valid(pelvis) or not pelvis.is_inside_tree():
		return
	# When SceneTree is mid-initialization (before first physics step), defer to next physics tick.
	if Engine.get_physics_frames() == 0:
		return

	for item in _pending_impulses:
		var rb := _bodies.get(item["bone"], null) as RigidBody3D
		if rb == null or not is_instance_valid(rb):
			continue
		var imp: Vector3 = item["impulse"]
		if bool(item["central"]):
			rb.apply_central_impulse(imp)
		else:
			var offset: Vector3 = (item["world_pos"] as Vector3) - rb.global_position
			# Clamp lever arm so grazing hits don't create excessive spin explosions.
			if offset.length() > 0.35 * _model_scale:
				offset = offset.normalized() * (0.35 * _model_scale)
			rb.apply_impulse(imp, offset)

	for item in _pending_torques:
		var rb := _bodies.get(item["bone"], null) as RigidBody3D
		if rb == null or not is_instance_valid(rb):
			continue
		rb.apply_torque_impulse(item["torque"] as Vector3)

	_pending_impulses.clear()
	_pending_torques.clear()
	_impulses_applied = true


func _clamp_body_velocities() -> void:
	var max_lin_sq: float = MAX_LINEAR_SPEED * MAX_LINEAR_SPEED
	var max_ang_sq: float = MAX_ANGULAR_SPEED * MAX_ANGULAR_SPEED
	for bname in _bodies.keys():
		var rb := _bodies[bname] as RigidBody3D
		if rb == null or not is_instance_valid(rb):
			continue
		if not rb.global_transform.is_finite():
			continue
		var lv: Vector3 = rb.linear_velocity
		if lv.length_squared() > max_lin_sq:
			rb.linear_velocity = lv.normalized() * MAX_LINEAR_SPEED
		var av: Vector3 = rb.angular_velocity
		if av.length_squared() > max_ang_sq:
			rb.angular_velocity = av.normalized() * MAX_ANGULAR_SPEED


func _sync_skeleton_from_bodies() -> void:
	if _skeleton == null or not is_instance_valid(_skeleton):
		return
	var skel_inv: Transform3D = _skeleton.global_transform.affine_inverse()
	var skel_poses: Dictionary = {}

	# Compute Root transform in skeleton space once.
	var root_idx: int = int(_bone_indices.get("Root", -1))
	if root_idx >= 0:
		skel_poses["Root"] = _skeleton.get_bone_pose(root_idx)

	for bname in POSE_UPDATE_ORDER:
		if not _bone_indices.has(bname):
			continue
		var bi: int = int(_bone_indices[bname])
		var pname: String = String(_bone_parents.get(bname, ""))
		var parent_skel_xf: Transform3D = skel_poses.get(pname, Transform3D.IDENTITY) as Transform3D

		var desired_local: Transform3D = _base_local_poses.get(bname, Transform3D.IDENTITY) as Transform3D
		if _bodies.has(bname):
			var rb := _bodies[bname] as RigidBody3D
			if rb != null and is_instance_valid(rb) and rb.global_transform.is_finite():
				var body_to_bone: Transform3D = _body_to_bone[bname]
				var desired_world: Transform3D = rb.global_transform * body_to_bone
				var desired_skel: Transform3D = skel_inv * desired_world
				desired_local = parent_skel_xf.affine_inverse() * desired_skel
		elif bname == "Spine_02":
			# Keep Spine_02 smoothly blended between Spine_01 and Chest.
			var base_local: Transform3D = _base_local_poses.get("Spine_02", Transform3D.IDENTITY) as Transform3D
			var chest_rb := _bodies.get("Chest", null) as RigidBody3D
			var spine_rb := _bodies.get("Spine_01", null) as RigidBody3D
			if chest_rb != null and spine_rb != null:
				var q_base: Quaternion = base_local.basis.get_rotation_quaternion()
				var chest_delta: Basis = (chest_rb.global_basis * (_body_to_bone["Chest"] as Transform3D).basis).orthonormalized() * (_base_bone_world_rots["Chest"] as Basis).inverse()
				var spine_delta: Basis = (spine_rb.global_basis * (_body_to_bone["Spine_01"] as Transform3D).basis).orthonormalized() * (_base_bone_world_rots["Spine_01"] as Basis).inverse()
				var rel_delta: Quaternion = (spine_delta.inverse() * chest_delta).get_rotation_quaternion().normalized()
				var half_q: Quaternion = Quaternion.IDENTITY.slerp(rel_delta, 0.5)
				desired_local = Transform3D(Basis(half_q * q_base), base_local.origin)
		elif bname == "Neck":
			# Keep Neck halfway between Chest and Head orientation.
			var base_local: Transform3D = _base_local_poses.get("Neck", Transform3D.IDENTITY) as Transform3D
			var chest_rb := _bodies.get("Chest", null) as RigidBody3D
			var head_rb := _bodies.get("Head", null) as RigidBody3D
			if chest_rb != null and head_rb != null:
				var q_base: Quaternion = base_local.basis.get_rotation_quaternion()
				var chest_delta: Basis = (chest_rb.global_basis * (_body_to_bone["Chest"] as Transform3D).basis).orthonormalized() * (_base_bone_world_rots["Chest"] as Basis).inverse()
				var head_delta: Basis = (head_rb.global_basis * (_body_to_bone["Head"] as Transform3D).basis).orthonormalized() * (_base_bone_world_rots["Head"] as Basis).inverse()
				var rel_delta: Quaternion = (chest_delta.inverse() * head_delta).get_rotation_quaternion().normalized()
				var half_q: Quaternion = Quaternion.IDENTITY.slerp(rel_delta, 0.45)
				desired_local = Transform3D(Basis(half_q * q_base), base_local.origin)

		var q_rot: Quaternion = desired_local.basis.orthonormalized().get_rotation_quaternion().normalized()
		if desired_local.origin.is_finite() and q_rot.is_finite():
			_skeleton.set_bone_pose_position(bi, desired_local.origin)
			_skeleton.set_bone_pose_rotation(bi, q_rot)
			_skeleton.set_bone_pose_scale(bi, Vector3.ONE)
			skel_poses[bname] = parent_skel_xf * Transform3D(Basis(q_rot), desired_local.origin)
		else:
			skel_poses[bname] = parent_skel_xf * _skeleton.get_bone_pose(bi)


func _find_closest_body_bone(world_pos: Vector3) -> String:
	var best_bone: String = "Chest"
	var best_dist_sq: float = INF
	for bname in _bodies.keys():
		var rb := _bodies[bname] as RigidBody3D
		if rb == null or not is_instance_valid(rb):
			continue
		var d_sq: float = rb.global_position.distance_squared_to(world_pos)
		if d_sq < best_dist_sq:
			best_dist_sq = d_sq
			best_bone = bname
	return best_bone


func _collect_geometry_instances(node: Node) -> void:
	if node is GeometryInstance3D:
		_meshes.append(node as GeometryInstance3D)
	for c in node.get_children():
		_collect_geometry_instances(c)


func _clear_flash_overlays() -> void:
	for g in _meshes:
		if is_instance_valid(g):
			g.material_overlay = null


func _finish_cleanup() -> void:
	if _cleaned_up:
		return
	_cleaned_up = true
	if _on_cleanup.is_valid():
		_on_cleanup.call()
	queue_free()


static func _basis_from_y(y_dir: Vector3, hint_z: Vector3) -> Basis:
	var y: Vector3 = y_dir.normalized()
	var z: Vector3 = hint_z - y * hint_z.dot(y)
	if z.length_squared() < 0.001:
		var alt: Vector3 = Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
		z = alt - y * alt.dot(y)
	z = z.normalized()
	var x: Vector3 = y.cross(z).normalized()
	z = x.cross(y).normalized()
	return Basis(x, y, z).orthonormalized()


static func _orthonormal_world(xf: Transform3D) -> Transform3D:
	return Transform3D(xf.basis.orthonormalized(), xf.origin)


static func _find_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	for c in root.get_children():
		var found := _find_skeleton(c)
		if found != null:
			return found
	return null


static func _find_model_instance(character_root: Node3D, skeleton: Skeleton3D) -> Node3D:
	# Walk upward from skeleton to stop at the direct child of ModelPivot (or character_root).
	var cur: Node = skeleton
	var last_node3d: Node3D = null
	while cur != null and cur != character_root:
		if cur is Node3D:
			last_node3d = cur as Node3D
		var p: Node = cur.get_parent()
		if p == null or p == character_root or p.name == "ModelPivot":
			return last_node3d
		cur = p
	return last_node3d


static func _disable_model_drivers(node: Node) -> void:
	if node is AnimationPlayer:
		var ap := node as AnimationPlayer
		ap.stop()
		ap.active = false
	elif node is AnimationTree:
		(node as AnimationTree).active = false
	elif node is SkeletonModifier3D:
		(node as SkeletonModifier3D).active = false
	elif node is CollisionObject3D:
		var co := node as CollisionObject3D
		co.collision_layer = 0
		co.collision_mask = 0
	for c in node.get_children():
		_disable_model_drivers(c)


static func _strip_non_visual_nodes(node: Node) -> void:
	node.set_script(null)
	var to_remove: Array[Node] = []
	for c in node.get_children():
		if c is AnimationPlayer or c is AnimationTree or c is SkeletonModifier3D or c is CollisionObject3D or c is Camera3D or c is AudioStreamPlayer3D:
			to_remove.append(c)
		else:
			_strip_non_visual_nodes(c)
	for rem in to_remove:
		rem.get_parent().remove_child(rem)
		rem.free()


static func _sync_visibility_recursive(src: Node, dst: Node) -> void:
	if src is Node3D and dst is Node3D:
		(dst as Node3D).visible = (src as Node3D).visible
	var count: int = mini(src.get_child_count(), dst.get_child_count())
	# Match children by name since _strip_non_visual_nodes may remove drivers from dst.
	for i in range(src.get_child_count()):
		var sc: Node = src.get_child(i)
		var dc: Node = dst.get_node_or_null(NodePath(sc.name))
		if dc != null:
			_sync_visibility_recursive(sc, dc)
	var _unused := count


static func _apply_pose_snapshot(skel: Skeleton3D, pose_locals: Dictionary) -> void:
	for bi in range(skel.get_bone_count()):
		var bname: String = skel.get_bone_name(bi)
		if pose_locals.has(bname):
			var xf: Transform3D = pose_locals[bname]
			skel.set_bone_pose_position(bi, xf.origin)
			skel.set_bone_pose_rotation(bi, xf.basis.orthonormalized().get_rotation_quaternion().normalized())
			skel.set_bone_pose_scale(bi, Vector3.ONE)
