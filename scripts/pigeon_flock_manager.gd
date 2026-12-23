extends Node3D
## Coordinates the living pigeon flock: real tree canopy perches, shifting ground clusters, and contagious alerts.

const PIGEON_SCENE: PackedScene = preload("res://scenes/ambient/pigeon.tscn")

@export var flock_size: int = 10
@export var cluster_rotation_min_sec: float = 18.0
@export var cluster_rotation_max_sec: float = 32.0

var tree_perches: Array[Vector3] = []
var ground_spots: Array[Vector3] = []
var active_clusters: Array[Vector3] = []

var _perch_occupants: Dictionary = {}
var _pigeons: Array[Node] = []
var _rng := RandomNumberGenerator.new()
var _cluster_timers: Array[float] = [24.0, 29.0]
var _last_coo_time_ms: int = -10000
var _nav_grid: Node = null
var _cached_threats_frame: int = -1
var _cached_threats: Array = []


func _ready() -> void:
	_rng.randomize()
	call_deferred("_initialize_flock")


func _initialize_flock() -> void:
	# Wait 2 physics frames so WorldNavGrid finishes _deferred_build()
	await get_tree().physics_frame
	await get_tree().physics_frame
	_nav_grid = get_tree().get_first_node_in_group("nav_grid")

	_discover_tree_perches()
	_discover_ground_spots()

	if ground_spots.size() >= 2:
		var idx_a := _rng.randi_range(0, ground_spots.size() - 1)
		var idx_b := (idx_a + _rng.randi_range(1, ground_spots.size() - 1)) % ground_spots.size()
		active_clusters = [ground_spots[idx_a], ground_spots[idx_b]]
	elif ground_spots.size() == 1:
		active_clusters = [ground_spots[0], ground_spots[0]]
	else:
		active_clusters = [Vector3(-4.0, 0.0, 4.5), Vector3(4.5, 0.0, -3.5)]

	_cluster_timers = [
		_rng.randf_range(cluster_rotation_min_sec, cluster_rotation_max_sec),
		_rng.randf_range(cluster_rotation_min_sec, cluster_rotation_max_sec),
	]

	for i in range(flock_size):
		var cid: int = 0 if i < (flock_size + 1) / 2 else 1
		var center: Vector3 = active_clusters[cid]
		var spawn_pos: Vector3 = _pick_clear_offset_around(center, 1.8)
		var p := PIGEON_SCENE.instantiate()
		add_child(p)
		if p.has_method("setup"):
			p.setup(self, cid, center, spawn_pos)
		_pigeons.append(p)


func _process(delta: float) -> void:
	if active_clusters.is_empty():
		return
	for cid in range(active_clusters.size()):
		_cluster_timers[cid] -= delta
		if _cluster_timers[cid] <= 0.0:
			_cluster_timers[cid] = _rng.randf_range(cluster_rotation_min_sec, cluster_rotation_max_sec)
			_rotate_cluster(cid)


func _rotate_cluster(cid: int) -> void:
	if ground_spots.size() <= 1:
		return
	var other_cid: int = 1 - cid if active_clusters.size() > 1 else cid
	var candidates: Array[Vector3] = []
	for spot in ground_spots:
		if spot.distance_to(active_clusters[cid]) < 3.0:
			continue
		if active_clusters.size() > 1 and spot.distance_to(active_clusters[other_cid]) < 4.0:
			continue
		if is_point_safe_from_threats(spot, 5.5):
			candidates.append(spot)
	if candidates.is_empty():
		for spot in ground_spots:
			if spot.distance_to(active_clusters[cid]) >= 2.5:
				candidates.append(spot)
	if not candidates.is_empty():
		active_clusters[cid] = candidates[_rng.randi_range(0, candidates.size() - 1)]


func _discover_tree_perches() -> void:
	tree_perches.clear()
	var env := get_parent().get_node_or_null("Environment")
	if env == null:
		return
	for child in env.get_children():
		if not ("TreeOak" in child.name or "TreePine" in child.name):
			continue
		_extract_canopy_perches_from_tree(child)


func _extract_canopy_perches_from_tree(tree_node: Node) -> void:
	var min_sep_sq: float = 0.55 * 0.55
	var found_for_tree: Array[Vector3] = []
	var stack: Array[Node] = [tree_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		if not (cur is MeshInstance3D):
			continue
		var mi := cur as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf: Transform3D = mi.global_transform
		for s_idx in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(s_idx)
			# Skip trunk bark surfaces when named; rely primarily on height + upward normal
			if mat != null and "Bark" in mat.resource_name:
				continue
			var arrays: Array = mi.mesh.surface_get_arrays(s_idx)
			if arrays.is_empty():
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays.size() > Mesh.ARRAY_NORMAL and arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			if verts.is_empty():
				continue
			var stride: int = maxi(1, verts.size() / 90)
			for vi in range(0, verts.size(), stride):
				var lv: Vector3 = verts[vi]
				if lv.y < 2.35 or lv.y > 4.95:
					continue
				if not normals.is_empty() and normals[vi].y < 0.40:
					continue
				var wv: Vector3 = xf * lv
				if wv.y < 2.85:
					continue
				if absf(wv.x) > 19.2 or absf(wv.z) > 19.2:
					continue
				var too_close := false
				for existing in found_for_tree:
					if existing.distance_squared_to(wv) < min_sep_sq:
						too_close = true
						break
				if not too_close:
					found_for_tree.append(wv)
					if found_for_tree.size() >= 6:
						break
		if found_for_tree.size() >= 6:
			break

	if found_for_tree.is_empty() and tree_node is Node3D:
		var tp := (tree_node as Node3D).global_position
		found_for_tree.append(tp + Vector3(0.4, 3.8, 0.3))
		found_for_tree.append(tp + Vector3(-0.4, 4.1, -0.3))

	for p in found_for_tree:
		tree_perches.append(p)


func _discover_ground_spots() -> void:
	ground_spots.clear()
	var candidate_spots: Array[Vector3] = [
		Vector3(-4.2, 0.0, 4.8),
		Vector3(4.2, 0.0, 4.8),
		Vector3(-5.0, 0.0, -1.8),
		Vector3(5.2, 0.0, -1.6),
		Vector3(-3.2, 0.0, -6.2),
		Vector3(6.8, 0.0, -5.8),
		Vector3(-6.2, 0.0, 10.6),
		Vector3(6.0, 0.0, 10.6),
		Vector3(-1.8, 0.0, 12.6),
		Vector3(3.6, 0.0, 12.6),
		Vector3(-11.8, 0.0, 0.8),
		Vector3(12.2, 0.0, 0.6),
		Vector3(-11.2, 0.0, -12.6),
		Vector3(11.4, 0.0, -12.2),
		Vector3(0.4, 0.0, -1.0),
		Vector3(1.1, 0.0, -4.6),
	]
	for pt in candidate_spots:
		if is_ground_pos_clear(pt):
			ground_spots.append(pt)


func is_ground_pos_clear(pos: Vector3) -> bool:
	if absf(pos.x) > 17.5 or absf(pos.z) > 17.5:
		return false
	# Keep clear of FlameFountain center (0, 0, 3.2) radius 2.2
	if Vector2(pos.x, pos.z - 3.2).length() < 2.25:
		return false
	# Keep clear of MedievalCabin interior/walls roughly x in [-3.4, 3.4], z in [-13.2, -7.2]
	if absf(pos.x) < 3.6 and pos.z > -13.4 and pos.z < -7.0:
		return false
	if _nav_grid != null and _nav_grid.has_method("is_world_solid"):
		if _nav_grid.is_world_solid(pos):
			return false
	return true


func _pick_clear_offset_around(center: Vector3, radius: float) -> Vector3:
	for _attempt in range(12):
		var ang: float = _rng.randf_range(0.0, TAU)
		var r: float = _rng.randf_range(0.25, radius)
		var cand := Vector3(center.x + cos(ang) * r, 0.0, center.z + sin(ang) * r)
		if is_ground_pos_clear(cand):
			return cand
	return center


func get_threats() -> Array:
	var frame := Engine.get_physics_frames()
	if frame == _cached_threats_frame:
		return _cached_threats
	_cached_threats_frame = frame
	var out: Array = []
	for grp in ["player", "enemies", "npcs"]:
		for node in get_tree().get_nodes_in_group(grp):
			if not is_instance_valid(node) or not (node is Node3D):
				continue
			if "is_dead" in node and node.is_dead:
				continue
			var spd: float = 0.0
			if node is CharacterBody3D:
				var vel: Vector3 = (node as CharacterBody3D).velocity
				spd = Vector2(vel.x, vel.z).length()
			out.append({"node": node, "pos": (node as Node3D).global_position, "speed": spd})
	_cached_threats = out
	return _cached_threats


func is_point_safe_from_threats(pos: Vector3, min_dist: float = 5.4) -> bool:
	for t in get_threats():
		var tp: Vector3 = t["pos"]
		if Vector2(pos.x - tp.x, pos.z - tp.z).length() < min_dist:
			return false
	return true


func alert_nearby_pigeons(origin: Vector3, threat_pos: Vector3, source: Node) -> void:
	for p in _pigeons:
		if not is_instance_valid(p) or p == source:
			continue
		if not p.has_method("is_grounded") or not p.is_grounded():
			continue
		var d: float = (p as Node3D).global_position.distance_to(origin)
		if d <= 4.5:
			var delay: float = clampf(0.05 + d * 0.045 + _rng.randf_range(0.0, 0.08), 0.05, 0.28)
			p.schedule_contagious_startle(threat_pos, delay)


func reserve_tree_perch(from_pos: Vector3, threat_pos: Vector3, current_idx: int) -> Dictionary:
	if tree_perches.is_empty():
		return {"ok": false}

	var best_idx: int = -1
	var best_score: float = -1e9
	for i in range(tree_perches.size()):
		if i == current_idx:
			continue
		if _perch_occupants.has(i):
			continue
		var p: Vector3 = tree_perches[i]
		var dist_threat: float = Vector2(p.x - threat_pos.x, p.z - threat_pos.z).length()
		var dist_flight: float = p.distance_to(from_pos)
		# Prefer safe trees away from threat (>7m) without flying unnecessarily across the entire map
		var score: float = minf(dist_threat, 14.0) * 1.4 - dist_flight * 0.28 + _rng.randf_range(0.0, 2.5)
		if dist_threat < 6.5:
			score -= 12.0
		if score > best_score:
			best_score = score
			best_idx = i

	if best_idx < 0:
		best_idx = _rng.randi_range(0, tree_perches.size() - 1)

	if current_idx >= 0:
		_perch_occupants.erase(current_idx)
	_perch_occupants[best_idx] = true
	return {"ok": true, "idx": best_idx, "pos": tree_perches[best_idx]}


func release_tree_perch(idx: int) -> void:
	if idx >= 0:
		_perch_occupants.erase(idx)


func get_cluster_center(cid: int) -> Vector3:
	if active_clusters.is_empty():
		return Vector3.ZERO
	return active_clusters[clampi(cid, 0, active_clusters.size() - 1)]


func request_gathering_spot(pigeon: Node) -> Dictionary:
	if active_clusters.is_empty():
		return {"ok": false}

	# Prefer joining an active safe cluster, or pick a fresh safe spot if clusters are busy
	var cid: int = pigeon.cluster_id if "cluster_id" in pigeon else 0
	cid = clampi(cid, 0, active_clusters.size() - 1)
	var chosen_cid: int = -1
	for try_cid in [cid, 1 - cid if active_clusters.size() > 1 else cid]:
		if is_point_safe_from_threats(active_clusters[try_cid], 5.6):
			chosen_cid = try_cid
			break

	if chosen_cid < 0:
		# Rotate one cluster to a safe open spot
		_rotate_cluster(cid)
		if is_point_safe_from_threats(active_clusters[cid], 5.6):
			chosen_cid = cid
		else:
			return {"ok": false}

	var center: Vector3 = active_clusters[chosen_cid]
	var landing: Vector3 = _pick_clear_offset_around(center, 1.9)
	if not is_point_safe_from_threats(landing, 5.2):
		return {"ok": false}

	# Encourage 1..3 perched flockmates to swoop down and regroup at this spot too
	var summoned: int = 0
	for other in _pigeons:
		if not is_instance_valid(other) or other == pigeon:
			continue
		if other.has_method("is_perched") and other.is_perched():
			if other.has_method("summon_to_ground"):
				other.summon_to_ground(center, chosen_cid, _rng.randf_range(0.35, 1.75))
				summoned += 1
				if summoned >= 3:
					break

	return {"ok": true, "cluster_id": chosen_cid, "center": center, "pos": landing}


func can_coo_now() -> bool:
	var now: int = Time.get_ticks_msec()
	if now - _last_coo_time_ms < 5500:
		return false
	_last_coo_time_ms = now
	return true
