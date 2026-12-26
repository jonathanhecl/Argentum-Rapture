class_name HitRig
extends AnimatableBody3D
## Exact per-bone hurtbox rig fitted tightly to a character's Base_Body mesh.
## Keeps CollisionShape3D scales strictly at Vector3.ONE for Jolt Physics stability
## by baking uniform skeleton scale directly into shape dimensions and local offsets.

const LAYER_WORLD: int = 1
const LAYER_PLAYER: int = 2
const LAYER_LOOT: int = 4
const LAYER_GROUND_SENSOR: int = 8
const LAYER_ENEMY: int = 16
const LAYER_HITBOX: int = 32
const LAYER_PROJECTILE_MASK: int = 33 # LAYER_WORLD | LAYER_HITBOX

const ZONE_HEAD: String = "head"
const ZONE_TORSO: String = "torso"
const ZONE_LIMB: String = "limb"

const HEADSHOT_MULTIPLIER: float = 2.0
const TORSO_MULTIPLIER: float = 1.0
const LIMB_MULTIPLIER: float = 0.85

const DEFAULT_HEAD_PADDING: float = 0.005
const DEFAULT_BODY_PADDING: float = 0.008

# Bone-to-child segment pairs used for limb capsules (aligned along bone local +Y).
const LIMB_SEGMENTS: Array[Array] = [
	["UpperArm.L", "Forearm.L", 0.055, 0.115],
	["Forearm.L", "Hand.L", 0.042, 0.088],
	["UpperArm.R", "Forearm.R", 0.055, 0.115],
	["Forearm.R", "Hand.R", 0.042, 0.088],
	["Thigh.L", "Shin.L", 0.072, 0.148],
	["Shin.L", "Foot.L", 0.050, 0.106],
	["Thigh.R", "Shin.R", 0.072, 0.148],
	["Shin.R", "Foot.R", 0.050, 0.106],
]

# Torso Y bands in unscaled Skeleton3D rest space: [bone_name, y_min, y_max, x_limit, exclude_arms]
const TORSO_BANDS: Array[Array] = [
	["Pelvis", 0.86, 1.04, 0.27, false],
	["Spine_01", 1.04, 1.20, 0.25, true],
	["Spine_02", 1.20, 1.35, 0.24, true],
	["Chest", 1.35, 1.54, 0.22, false],
]

# Fallback unscaled specs if a skeleton lacks a readable Base_Body mesh.
const FALLBACK_HEAD_CENTER := Vector3(0.0, 0.13, -0.001)
const FALLBACK_HEAD_EXTENTS := Vector3(0.107, 0.120, 0.131)

const FALLBACK_TORSO := {
	"Pelvis": {"center": Vector3(0.0, 0.020, -0.012), "rx": 0.235, "rz": 0.135, "hy": 0.090},
	"Spine_01": {"center": Vector3(0.0, 0.070, -0.006), "rx": 0.175, "rz": 0.122, "hy": 0.080},
	"Spine_02": {"center": Vector3(0.0, 0.065, -0.008), "rx": 0.215, "rz": 0.140, "hy": 0.075},
	"Chest": {"center": Vector3(0.0, 0.082, 0.005), "rx": 0.218, "rz": 0.155, "hy": 0.090},
}

const FALLBACK_LIMB_RADII := {
	"UpperArm.L": 0.092,
	"UpperArm.R": 0.092,
	"Forearm.L": 0.068,
	"Forearm.R": 0.068,
	"Hand.L": 0.044,
	"Hand.R": 0.044,
	"Thigh.L": 0.115,
	"Thigh.R": 0.115,
	"Shin.L": 0.082,
	"Shin.R": 0.082,
	"Foot.L": 0.054,
	"Foot.R": 0.054,
}

var owner_entity: Node3D = null
var skeleton: Skeleton3D = null
var headshot_multiplier: float = HEADSHOT_MULTIPLIER
var torso_multiplier: float = TORSO_MULTIPLIER
var limb_multiplier: float = LIMB_MULTIPLIER
var padding_head: float = DEFAULT_HEAD_PADDING
var padding_body: float = DEFAULT_BODY_PADDING
var mesh_prefix: String = "Base_Body"

var _active: bool = true
var _built_scale: float = -1.0
var _entries: Array[Dictionary] = [] # {bone_idx, bone_name, zone, multiplier, local_offset, node, half_extents}
var _shape_node_meta: Dictionary = {} # node instance_id -> Dictionary metadata
var _bone_entry_map: Dictionary = {} # bone_name -> Dictionary entry
var _cached_body_data: Dictionary = {}
var _body_data_extracted: bool = false


func _init() -> void:
	name = "HitRig"
	collision_layer = LAYER_HITBOX
	collision_mask = 0
	sync_to_physics = false
	top_level = true


func _ready() -> void:
	add_to_group("hit_rigs")
	set_physics_process(true)
	if skeleton != null and is_instance_valid(skeleton):
		if _entries.is_empty():
			rebuild()
		else:
			sync_now()


func _physics_process(_delta: float) -> void:
	if not _active:
		return
	if owner_entity == null or not is_instance_valid(owner_entity):
		return
	if skeleton == null or not is_instance_valid(skeleton):
		return
	sync_now()


## Attaches or replaces a HitRig child under p_owner, tracking p_skeleton bones.
## Options keys: headshot_multiplier, torso_multiplier, limb_multiplier,
## padding_head, padding_body, mesh_prefix, active.
static func attach(p_owner: Node3D, p_skeleton: Skeleton3D, options: Dictionary = {}) -> AnimatableBody3D:
	if p_owner == null or p_skeleton == null:
		return null

	var existing := p_owner.get_node_or_null("HitRig")
	if existing != null and existing.is_in_group("hit_rigs"):
		p_owner.remove_child(existing)
		existing.queue_free()

	var self_script := load("res://scripts/hit_rig.gd") as GDScript
	var rig := self_script.new() as AnimatableBody3D
	rig.owner_entity = p_owner
	rig.skeleton = p_skeleton
	rig.headshot_multiplier = float(options.get("headshot_multiplier", HEADSHOT_MULTIPLIER))
	rig.torso_multiplier = float(options.get("torso_multiplier", TORSO_MULTIPLIER))
	rig.limb_multiplier = float(options.get("limb_multiplier", LIMB_MULTIPLIER))
	rig.padding_head = float(options.get("padding_head", DEFAULT_HEAD_PADDING))
	rig.padding_body = float(options.get("padding_body", DEFAULT_BODY_PADDING))
	rig.mesh_prefix = str(options.get("mesh_prefix", "Base_Body"))

	p_owner.add_child(rig)
	rig.set_active(bool(options.get("active", true)))
	rig.rebuild()
	return rig


## Casts a ray against world geometry and exact HitRig shapes.
## Returns {} on miss, or a dictionary containing hit metadata on hit.
static func resolve_hit(
	space_state: PhysicsDirectSpaceState3D,
	from: Vector3,
	to: Vector3,
	exclude: Array[RID] = [],
	mask: int = LAYER_PROJECTILE_MASK,
	collide_with_areas: bool = false
) -> Dictionary:
	if space_state == null:
		return {}
	if from.distance_squared_to(to) < 1e-10:
		return {}

	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = mask
	query.exclude = exclude
	query.collide_with_bodies = true
	query.collide_with_areas = collide_with_areas
	query.hit_from_inside = true
	var hit: Dictionary = space_state.intersect_ray(query)
	if hit.is_empty():
		return {}

	var collider: Object = hit.get("collider", null)
	var shape_idx: int = int(hit.get("shape", -1))
	var hit_pos: Vector3 = hit.get("position", to)
	var hit_normal: Vector3 = hit.get("normal", Vector3.UP)
	var rid: RID = hit.get("rid", RID())

	var info := classify_hit(collider, shape_idx, hit_pos)
	info["hit"] = true
	info["collider"] = collider
	info["rid"] = rid
	info["shape_index"] = shape_idx
	info["position"] = hit_pos
	info["hit_pos"] = hit_pos
	info["normal"] = hit_normal
	return info


## Sweeps a sphere segment against world geometry and exact HitRig shapes.
## Returns the same hit metadata schema as resolve_hit(), or {} on miss.
static func sweep_sphere(
	space_state: PhysicsDirectSpaceState3D,
	from: Vector3,
	to: Vector3,
	radius: float,
	exclude: Array[RID] = [],
	mask: int = LAYER_PROJECTILE_MASK,
	collide_with_areas: bool = false
) -> Dictionary:
	if space_state == null or radius <= 0.0:
		return {}

	var sphere := SphereShape3D.new()
	sphere.radius = radius

	var motion := to - from
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, from)
	query.motion = motion
	query.collision_mask = mask
	query.exclude = exclude
	query.collide_with_bodies = true
	query.collide_with_areas = collide_with_areas

	var hit_t: float = 0.0
	var hit_detected: bool = false
	var rest: Dictionary = {}

	# Check immediate overlap at `from` (t = 0) so point-blank sweeps never miss an already-overlapping HitRig.
	query.motion = Vector3.ZERO
	var init_rest: Dictionary = space_state.get_rest_info(query)
	if not init_rest.is_empty():
		hit_detected = true
		hit_t = 0.0
		rest = init_rest
	elif motion.length_squared() < 1e-10:
		return {}
	else:
		query.motion = motion
		var fractions: PackedFloat32Array = space_state.cast_motion(query)
		if fractions.size() < 2:
			return {}
		var safe_t: float = fractions[0]
		var unsafe_t: float = fractions[1]
		if safe_t >= 1.0 and unsafe_t >= 1.0:
			return {}
		hit_detected = true
		hit_t = clampf(unsafe_t, 0.0, 1.0)
		# Query contact details at the first unsafe position along the sweep.
		query.motion = Vector3.ZERO
		query.transform = Transform3D(Basis.IDENTITY, from + motion * hit_t)
		rest = space_state.get_rest_info(query)
		if rest.is_empty():
			# Fallback slightly past unsafe_t or exact ray along the sweep segment.
			var ray_hit := resolve_hit(space_state, from, to, exclude, mask, collide_with_areas)
			if not ray_hit.is_empty():
				return ray_hit
			return {}

	if not hit_detected:
		return {}

	var collider_id: int = int(rest.get("collider_id", 0))
	var collider: Object = instance_from_id(collider_id) if collider_id != 0 else null
	var shape_idx: int = int(rest.get("shape", -1))
	var hit_pos: Vector3 = rest.get("point", from + motion * hit_t)
	var hit_normal: Vector3 = rest.get("normal", Vector3.UP)
	var rid: RID = rest.get("rid", RID())

	var info := classify_hit(collider, shape_idx, hit_pos)
	info["hit"] = true
	info["collider"] = collider
	info["rid"] = rid
	info["shape_index"] = shape_idx
	info["position"] = hit_pos
	info["hit_pos"] = hit_pos
	info["normal"] = hit_normal
	return info


## Classifies a physics hit collider and shape index into HitRig zone metadata.
static func classify_hit(collider: Object, shape_index: int, hit_pos: Vector3 = Vector3.ZERO) -> Dictionary:
	var result := {
		"is_hitbox": false,
		"hit_rig": null,
		"owner_entity": collider if collider is Node3D else null,
		"bone_name": "",
		"hit_zone": "",
		"is_headshot": false,
		"damage_multiplier": 1.0,
		"position": hit_pos,
		"hit_pos": hit_pos,
	}
	if collider is Node and (collider as Node).is_in_group("hit_rigs") and collider.has_method("get_shape_metadata"):
		var meta: Dictionary = collider.get_shape_metadata(shape_index)
		result["is_hitbox"] = true
		result["hit_rig"] = collider
		result["owner_entity"] = collider.get("owner_entity")
		result["bone_name"] = meta.get("bone_name", "")
		result["hit_zone"] = meta.get("hit_zone", ZONE_TORSO)
		result["is_headshot"] = bool(meta.get("is_headshot", false))
		result["damage_multiplier"] = float(meta.get("damage_multiplier", collider.get("torso_multiplier")))
	return result


## Returns metadata for a given physics shape index on this HitRig.
func get_shape_metadata(shape_index: int) -> Dictionary:
	if shape_index < 0:
		return {}
	var owner_id: int = shape_find_owner(shape_index)
	if owner_id < 0:
		return {}
	var shape_node: Object = shape_owner_get_owner(owner_id)
	if shape_node == null:
		return {}
	var key: int = shape_node.get_instance_id()
	if _shape_node_meta.has(key):
		return (_shape_node_meta[key] as Dictionary).duplicate()
	return {}


## Returns true if the specified shape index belongs to the head/face zone.
func is_headshot_shape(shape_index: int) -> bool:
	var meta := get_shape_metadata(shape_index)
	return bool(meta.get("is_headshot", false))


## Enables or disables projectile hits on this HitRig immediately.
func set_active(enabled: bool) -> void:
	_active = enabled
	collision_layer = LAYER_HITBOX if enabled else 0
	for entry in _entries:
		var node: CollisionShape3D = entry["node"]
		if is_instance_valid(node):
			node.disabled = not enabled
	if enabled:
		sync_now()


func is_active() -> bool:
	return _active


func get_hitbox_rid() -> RID:
	return get_rid()


## Returns RIDs to exclude when this entity fires projectiles (owner body + own HitRig).
func get_exclude_rids() -> Array[RID]:
	var rids: Array[RID] = []
	if owner_entity is CollisionObject3D:
		var owner_rid := (owner_entity as CollisionObject3D).get_rid()
		if owner_rid.is_valid():
			rids.append(owner_rid)
	var self_rid := get_rid()
	if self_rid.is_valid():
		rids.append(self_rid)
	return rids


func get_all_bone_names() -> Array[String]:
	var names: Array[String] = []
	for entry in _entries:
		names.append(str(entry["bone_name"]))
	return names


func get_bone_shape_info(bone_name: String) -> Dictionary:
	if not _bone_entry_map.has(bone_name):
		return {}
	var entry: Dictionary = _bone_entry_map[bone_name]
	var node: CollisionShape3D = entry["node"]
	return {
		"bone_name": entry["bone_name"],
		"hit_zone": entry["zone"],
		"is_headshot": entry["zone"] == ZONE_HEAD,
		"damage_multiplier": entry["multiplier"],
		"half_extents": entry["half_extents"],
		"local_offset": entry["local_offset"],
		"world_center": node.global_position if is_instance_valid(node) else Vector3.ZERO,
		"shape": node.shape if is_instance_valid(node) else null,
	}


func get_bone_center_world(bone_name: String) -> Vector3:
	if not _bone_entry_map.has(bone_name):
		return owner_entity.global_position if is_instance_valid(owner_entity) else Vector3.ZERO
	var entry: Dictionary = _bone_entry_map[bone_name]
	var node: CollisionShape3D = entry["node"]
	return node.global_position if is_instance_valid(node) else Vector3.ZERO


func get_head_bounds_world() -> Dictionary:
	var info := get_bone_shape_info("Head")
	if info.is_empty():
		return {}
	return {
		"center": info["world_center"],
		"half_extents": info["half_extents"],
		"bone_name": "Head",
	}


## Rebuilds all bone hit shapes from the character's Base_Body vertices at the current skeleton scale.
func rebuild() -> void:
	_clear_shapes()
	if skeleton == null or not is_instance_valid(skeleton):
		return
	if not _body_data_extracted:
		_cached_body_data = _extract_base_body_data()
		_body_data_extracted = true

	var s: float = _compute_skeleton_scale()
	_built_scale = s

	_build_head_shape(s)
	_build_neck_shape(s)
	_build_torso_shapes(s)
	_build_limb_shapes(s)
	_build_hand_foot_shapes(s)

	set_active(_active)
	sync_now()


## Updates all shape transforms to match the live animated Skeleton3D pose.
func sync_now() -> void:
	if owner_entity == null or not is_instance_valid(owner_entity):
		return
	if skeleton == null or not is_instance_valid(skeleton):
		return

	var current_scale := _compute_skeleton_scale()
	if _built_scale > 0.0 and absf(current_scale - _built_scale) > 0.005:
		rebuild()
		return

	var origin_world: Vector3 = owner_entity.global_position
	global_transform = Transform3D(Basis.IDENTITY, origin_world)

	var skel_tf: Transform3D = _get_node_world_transform(skeleton)
	for entry in _entries:
		var bone_idx: int = int(entry["bone_idx"])
		if bone_idx < 0 or bone_idx >= skeleton.get_bone_count():
			continue
		var node: CollisionShape3D = entry["node"]
		if not is_instance_valid(node):
			continue
		var bone_world: Transform3D = skel_tf * skeleton.get_bone_global_pose(bone_idx)
		var local_offset: Vector3 = entry["local_offset"]
		var shape_world_pos: Vector3 = bone_world * local_offset
		var ortho_basis: Basis = bone_world.basis.orthonormalized()
		node.transform = Transform3D(ortho_basis, shape_world_pos - origin_world)


func _clear_shapes() -> void:
	for entry in _entries:
		var node: CollisionShape3D = entry.get("node", null)
		if node != null and is_instance_valid(node):
			remove_child(node)
			node.queue_free()
	_entries.clear()
	_shape_node_meta.clear()
	_bone_entry_map.clear()


func _add_bone_shape(
	bone_name: String,
	zone: String,
	shape: Shape3D,
	local_offset_unscaled: Vector3,
	half_extents_scaled: Vector3
) -> void:
	var bone_idx := skeleton.find_bone(bone_name)
	if bone_idx < 0 or shape == null:
		return

	var multiplier := torso_multiplier
	if zone == ZONE_HEAD:
		multiplier = headshot_multiplier
	elif zone == ZONE_LIMB:
		multiplier = limb_multiplier

	var cs := CollisionShape3D.new()
	cs.name = "Hit_%s" % bone_name.replace(".", "_")
	cs.shape = shape
	cs.scale = Vector3.ONE
	cs.disabled = not _active
	add_child(cs)

	var entry := {
		"bone_idx": bone_idx,
		"bone_name": bone_name,
		"zone": zone,
		"multiplier": multiplier,
		"local_offset": local_offset_unscaled,
		"node": cs,
		"half_extents": half_extents_scaled,
	}
	_entries.append(entry)
	_bone_entry_map[bone_name] = entry
	_shape_node_meta[cs.get_instance_id()] = {
		"bone_name": bone_name,
		"hit_zone": zone,
		"is_headshot": zone == ZONE_HEAD,
		"damage_multiplier": multiplier,
	}


func _build_head_shape(s: float) -> void:
	var head_idx := skeleton.find_bone("Head")
	if head_idx < 0:
		return

	var head_center_local := FALLBACK_HEAD_CENTER
	var head_extents := FALLBACK_HEAD_EXTENTS
	if not _cached_body_data.is_empty():
		var fitted: Dictionary = _fit_head_bounds(_cached_body_data["verts"], head_idx)
		if not fitted.is_empty():
			head_center_local = fitted["local_center"]
			head_extents = fitted["half_extents"]

	var rx := (head_extents.x + padding_head) * s
	var ry := (head_extents.y + padding_head) * s
	var rz := (head_extents.z + padding_head) * s
	var skull_hull := _create_skull_ellipsoid_shape(rx, ry, rz)
	_add_bone_shape("Head", ZONE_HEAD, skull_hull, head_center_local, Vector3(rx, ry, rz))


func _build_neck_shape(s: float) -> void:
	var neck_idx := skeleton.find_bone("Neck")
	var head_idx := skeleton.find_bone("Head")
	if neck_idx < 0 or head_idx < 0:
		return

	var chin_y: float = 1.62
	var neck_z: float = -0.005
	if not _cached_body_data.is_empty():
		var fitted: Dictionary = _fit_head_bounds(_cached_body_data["verts"], head_idx)
		if not fitted.is_empty():
			chin_y = float(fitted["chin_y"])
			neck_z = float(fitted["neck_z"])

	var neck_rest := skeleton.get_bone_global_rest(neck_idx)
	var bottom_y: float = clampf(chin_y - 0.11, 1.47, 1.60)
	var top_y: float = maxf(bottom_y + 0.06, chin_y + 0.01)
	var seg_h: float = (top_y - bottom_y) * s
	var radius: float = 0.068 * s
	var cap := CapsuleShape3D.new()
	cap.radius = radius
	cap.height = maxf(seg_h, radius * 2.02)

	var mid_skel := Vector3(0.0, (bottom_y + top_y) * 0.5, neck_z)
	var local_offset := neck_rest.affine_inverse() * mid_skel
	_add_bone_shape("Neck", ZONE_TORSO, cap, local_offset, Vector3(radius, cap.height * 0.5, radius))


func _build_torso_shapes(s: float) -> void:
	var has_body := not _cached_body_data.is_empty()
	var head_idx := skeleton.find_bone("Head")
	var chest_y_cap := 1.54
	if has_body and head_idx >= 0:
		var head_fit: Dictionary = _fit_head_bounds(_cached_body_data["verts"], head_idx)
		if not head_fit.is_empty():
			chest_y_cap = minf(chest_y_cap, float(head_fit["chin_y"]) - 0.045)
	for band in TORSO_BANDS:
		var bone_name: String = band[0]
		var y_min: float = band[1]
		var y_max: float = band[2]
		if bone_name == "Chest":
			y_max = minf(y_max, chest_y_cap)
		var x_lim: float = band[3]
		var exclude_arms: bool = band[4]
		var bone_idx := skeleton.find_bone(bone_name)
		if bone_idx < 0:
			continue

		var fb: Dictionary = FALLBACK_TORSO[bone_name]
		var local_center: Vector3 = fb["center"]
		var rx: float = float(fb["rx"])
		var rz: float = float(fb["rz"])
		var hy: float = float(fb["hy"])

		if has_body:
			var fitted := _fit_torso_band(
				_cached_body_data["verts"],
				_cached_body_data["bone_ids"],
				bone_idx,
				y_min,
				y_max,
				x_lim,
				exclude_arms
			)
			if not fitted.is_empty():
				local_center = fitted["local_center"]
				rx = float(fitted["rx"])
				rz = float(fitted["rz"])
				hy = float(fitted["hy"])

		var sr_x := (rx + padding_body) * s
		var sr_z := (rz + padding_body) * s
		var sh_y := hy * s
		var hull := _create_elliptical_prism_shape(sr_x, sh_y, sr_z, 10)
		_add_bone_shape(bone_name, ZONE_TORSO, hull, local_center, Vector3(sr_x, sh_y, sr_z))


func _build_limb_shapes(s: float) -> void:
	var has_body := not _cached_body_data.is_empty()
	for seg in LIMB_SEGMENTS:
		var bone_name: String = seg[0]
		var child_name: String = seg[1]
		var min_r: float = seg[2]
		var max_r: float = seg[3]
		var b_idx := skeleton.find_bone(bone_name)
		var c_idx := skeleton.find_bone(child_name)
		if b_idx < 0 or c_idx < 0:
			continue

		var b_rest := skeleton.get_bone_global_rest(b_idx)
		var c_rest := skeleton.get_bone_global_rest(c_idx)
		var seg_vec: Vector3 = c_rest.origin - b_rest.origin
		var seg_len: float = seg_vec.length()
		if seg_len < 0.05:
			continue

		var r: float = float(FALLBACK_LIMB_RADII.get(bone_name, (min_r + max_r) * 0.5))
		if has_body:
			var measured := _fit_limb_radius(
				_cached_body_data["verts"],
				_cached_body_data["bone_ids"],
				b_idx,
				b_rest.origin,
				c_rest.origin
			)
			if measured > 0.0:
				r = measured
		r = clampf(r, min_r, max_r) + padding_body * 0.5

		var radius := r * s
		var cap := CapsuleShape3D.new()
		cap.radius = radius
		cap.height = maxf(seg_len * s, radius * 2.02)

		var child_local: Vector3 = b_rest.affine_inverse() * c_rest.origin
		var local_offset := child_local * 0.5
		_add_bone_shape(bone_name, ZONE_LIMB, cap, local_offset, Vector3(radius, cap.height * 0.5, radius))


func _build_hand_foot_shapes(s: float) -> void:
	for hand_name in ["Hand.L", "Hand.R"]:
		var h_idx := skeleton.find_bone(hand_name)
		if h_idx < 0:
			continue
		var r: float = float(FALLBACK_LIMB_RADII[hand_name]) + padding_body * 0.35
		var seg_len: float = 0.145
		var radius := r * s
		var cap := CapsuleShape3D.new()
		cap.radius = radius
		cap.height = maxf(seg_len * s, radius * 2.02)
		_add_bone_shape(hand_name, ZONE_LIMB, cap, Vector3(0.0, seg_len * 0.5, 0.0), Vector3(radius, cap.height * 0.5, radius))

	for foot_name in ["Foot.L", "Foot.R"]:
		var f_idx := skeleton.find_bone(foot_name)
		if f_idx < 0:
			continue
		var r: float = float(FALLBACK_LIMB_RADII[foot_name]) + padding_body * 0.4
		var seg_len: float = 0.215
		var radius := r * s
		var cap := CapsuleShape3D.new()
		cap.radius = radius
		cap.height = maxf(seg_len * s, radius * 2.02)
		_add_bone_shape(foot_name, ZONE_LIMB, cap, Vector3(0.0, 0.070, 0.010), Vector3(radius, cap.height * 0.5, radius))


func _fit_head_bounds(verts: PackedVector3Array, head_idx: int) -> Dictionary:
	# Find the narrow neck-to-chin pinch in unscaled Skeleton3D space so both short
	# (blackguard) and tall (raider/archer) bodies snap tightly to their actual skull.
	# Require the skull above the candidate pinch to flare wider and rise >= 0.14m so
	# the narrowing crown of a shorter body is never mistaken for the neck pinch.
	var slice_widths: Array[Dictionary] = []
	var global_top_y := -INF
	for v in verts:
		if absf(v.x) <= 0.125 and v.y >= 1.50 and v.y <= 2.08:
			global_top_y = maxf(global_top_y, v.y)

	for yi in range(0, 13):
		var y0 := 1.50 + float(yi) * 0.02
		var y1 := y0 + 0.02
		var mn_x := INF
		var mx_x := -INF
		var cnt := 0
		for v in verts:
			if v.y >= y0 and v.y < y1 and absf(v.x) <= 0.14:
				mn_x = minf(mn_x, v.x)
				mx_x = maxf(mx_x, v.x)
				cnt += 1
		if cnt >= 10:
			slice_widths.append({"y": (y0 + y1) * 0.5, "w": mx_x - mn_x})

	var min_w := INF
	var pinch_y := 1.62
	var found_pinch := false
	for sw in slice_widths:
		var cand_y: float = sw["y"]
		var cand_w: float = sw["w"]
		if global_top_y - cand_y < 0.14:
			continue
		var wider_above := false
		for sw2 in slice_widths:
			if float(sw2["y"]) >= cand_y + 0.03 and float(sw2["y"]) <= cand_y + 0.12 and float(sw2["w"]) >= cand_w + 0.015:
				wider_above = true
				break
		if not wider_above:
			continue
		if cand_w < min_w:
			min_w = cand_w
			pinch_y = cand_y
			found_pinch = true

	if not found_pinch or min_w > 0.23:
		return {}

	var chin_y := pinch_y - 0.030
	var top_y := -INF
	var mn_x := INF
	var mx_x := -INF
	var mn_z := INF
	var mx_z := -INF
	var neck_z_sum := 0.0
	var neck_z_cnt := 0
	var head_cnt := 0

	for v in verts:
		if absf(v.x) <= 0.085 and v.y >= chin_y - 0.11 and v.y <= chin_y + 0.01:
			neck_z_sum += v.z
			neck_z_cnt += 1
		if absf(v.x) <= 0.125 and v.y >= chin_y and v.y <= 2.08:
			top_y = maxf(top_y, v.y)
			if v.y >= pinch_y - 0.015:
				mn_x = minf(mn_x, v.x)
				mx_x = maxf(mx_x, v.x)
				mn_z = minf(mn_z, v.z)
				mx_z = maxf(mx_z, v.z)
				head_cnt += 1

	if head_cnt < 40 or top_y <= chin_y + 0.12:
		return {}

	var rx := clampf((mx_x - mn_x) * 0.5, 0.090, 0.122)
	var ry := clampf((top_y - chin_y) * 0.5, 0.105, 0.140)
	var rz := clampf((mx_z - mn_z) * 0.5, 0.105, 0.145)
	var skel_center := Vector3((mn_x + mx_x) * 0.5, (chin_y + top_y) * 0.5, (mn_z + mx_z) * 0.5)
	var head_rest := skeleton.get_bone_global_rest(head_idx)
	var neck_z := (neck_z_sum / float(neck_z_cnt)) if neck_z_cnt > 0 else -0.005

	return {
		"local_center": head_rest.affine_inverse() * skel_center,
		"half_extents": Vector3(rx, ry, rz),
		"chin_y": chin_y,
		"top_y": top_y,
		"neck_z": neck_z,
	}


func _fit_torso_band(
	verts: PackedVector3Array,
	bone_ids: PackedInt32Array,
	bone_idx: int,
	y_min: float,
	y_max: float,
	x_lim: float,
	exclude_arms: bool
) -> Dictionary:
	var arm_ids := {}
	if exclude_arms:
		for aname in ["UpperArm.L", "UpperArm.R", "Forearm.L", "Forearm.R", "Hand.L", "Hand.R"]:
			var ai := skeleton.find_bone(aname)
			if ai >= 0:
				arm_ids[ai] = true

	var xs: Array[float] = []
	var zs: Array[float] = []
	var mn_y := INF
	var mx_y := -INF
	var mn_z := INF
	var mx_z := -INF

	for i in range(verts.size()):
		var v := verts[i]
		if v.y < y_min or v.y > y_max or absf(v.x) > x_lim:
			continue
		if exclude_arms and arm_ids.has(bone_ids[i]):
			continue
		xs.append(v.x)
		zs.append(v.z)
		mn_y = minf(mn_y, v.y)
		mx_y = maxf(mx_y, v.y)
		mn_z = minf(mn_z, v.z)
		mx_z = maxf(mx_z, v.z)

	if xs.size() < 24:
		return {}

	xs.sort()
	zs.sort()
	var n := xs.size()
	var lo := int(n * 0.03)
	var hi := mini(n - 1, int(n * 0.97))
	var x0: float = xs[lo]
	var x1: float = xs[hi]
	var z0: float = zs[lo]
	var z1: float = zs[hi]

	var rx := clampf((x1 - x0) * 0.5, 0.130, 0.255)
	var rz := clampf((z1 - z0) * 0.5, 0.095, 0.205)
	var hy := clampf((mx_y - mn_y) * 0.5, 0.060, 0.110)
	var skel_center := Vector3((x0 + x1) * 0.5, (mn_y + mx_y) * 0.5, (z0 + z1) * 0.5)
	var bone_rest := skeleton.get_bone_global_rest(bone_idx)

	return {
		"local_center": bone_rest.affine_inverse() * skel_center,
		"rx": rx,
		"rz": rz,
		"hy": hy,
	}


func _fit_limb_radius(
	verts: PackedVector3Array,
	bone_ids: PackedInt32Array,
	bone_idx: int,
	p1: Vector3,
	p2: Vector3
) -> float:
	var seg := p2 - p1
	var seg_len := seg.length()
	if seg_len < 0.05:
		return 0.0
	var dir := seg / seg_len
	var radii: Array[float] = []
	for i in range(verts.size()):
		if bone_ids[i] != bone_idx:
			continue
		var rel := verts[i] - p1
		var proj := rel.dot(dir)
		if proj >= seg_len * 0.20 and proj <= seg_len * 0.85:
			var perp := rel - dir * proj
			radii.append(perp.length())

	if radii.size() < 12:
		return 0.0
	radii.sort()
	return float(radii[int(radii.size() * 0.85)])


func _create_skull_ellipsoid_shape(rx: float, ry: float, rz: float) -> ConvexPolygonShape3D:
	var pts := PackedVector3Array()
	pts.append(Vector3(0.0, ry, 0.0))
	pts.append(Vector3(0.0, -ry, 0.0))

	# Five anatomical latitude rings: tapered chin, jaw, cheekbones, brow, crown.
	var rings := [
		[-0.72, 0.62, 0.68],
		[-0.36, 0.88, 0.90],
		[0.02, 1.00, 1.00],
		[0.42, 0.94, 0.96],
		[0.76, 0.64, 0.68],
	]
	var segs := 8
	for ring in rings:
		var y_fac: float = ring[0]
		var x_fac: float = ring[1]
		var z_fac: float = ring[2]
		var y_val := y_fac * ry
		for si in range(segs):
			var ang := float(si) * (TAU / float(segs))
			pts.append(Vector3(cos(ang) * rx * x_fac, y_val, sin(ang) * rz * z_fac))

	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	return shape


func _create_elliptical_prism_shape(rx: float, hy: float, rz: float, segs: int) -> ConvexPolygonShape3D:
	var pts := PackedVector3Array()
	for si in range(segs):
		var ang := float(si) * (TAU / float(segs))
		var x := cos(ang) * rx
		var z := sin(ang) * rz
		pts.append(Vector3(x, -hy, z))
		pts.append(Vector3(x, hy, z))
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	return shape


func _extract_base_body_data() -> Dictionary:
	var mi := _find_body_mesh(skeleton)
	if mi == null and owner_entity != null:
		mi = _find_body_mesh(owner_entity)
	if mi == null or mi.mesh == null:
		return {}

	var mi_to_skel := _relative_transform(mi, skeleton)
	var verts := PackedVector3Array()
	var bone_ids := PackedInt32Array()
	var inv_bind_count: int = mi.skin.get_bind_count() if mi.skin != null else 0

	for s in range(mi.mesh.get_surface_count()):
		var arr := mi.mesh.surface_get_arrays(s)
		if arr.is_empty():
			continue
		var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var sb = arr[Mesh.ARRAY_BONES]
		var sw = arr[Mesh.ARRAY_WEIGHTS]
		for vi in range(sv.size()):
			verts.append(mi_to_skel * sv[vi])
			var skel_b: int = -1
			if sb != null and sw != null:
				var base := vi * 4
				var best_b := -1
				var best_w := -1.0
				for k in range(4):
					if base + k >= sb.size() or base + k >= sw.size():
						break
					var w := float(sw[base + k])
					if w > best_w:
						best_w = w
						best_b = int(sb[base + k])
				if best_b >= 0:
					skel_b = best_b
					if mi.skin != null and best_b < inv_bind_count:
						var bn := mi.skin.get_bind_name(best_b)
						if bn != &"":
							var found := skeleton.find_bone(bn)
							if found >= 0:
								skel_b = found
						else:
							var sb_idx := mi.skin.get_bind_bone(best_b)
							if sb_idx >= 0:
								skel_b = sb_idx
			bone_ids.append(skel_b)

	if verts.is_empty():
		return {}
	return {"verts": verts, "bone_ids": bone_ids}


func _find_body_mesh(root: Node) -> MeshInstance3D:
	if root == null:
		return null
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mi.mesh != null and (mi.name == mesh_prefix or str(mi.name).begins_with(mesh_prefix)):
			return mi
	for child in root.get_children():
		var found := _find_body_mesh(child)
		if found != null:
			return found
	return null


func _relative_transform(node: Node3D, ancestor: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	if cur != ancestor and node.is_inside_tree() and ancestor is Node3D and (ancestor as Node3D).is_inside_tree():
		return (ancestor as Node3D).global_transform.affine_inverse() * node.global_transform
	return xf


func _get_node_world_transform(node: Node3D) -> Transform3D:
	if node.is_inside_tree():
		return node.global_transform
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _compute_skeleton_scale() -> float:
	var skel_tf := _get_node_world_transform(skeleton)
	var sx := skel_tf.basis.x.length()
	if not is_finite(sx) or sx < 0.05:
		return 1.0
	return sx
