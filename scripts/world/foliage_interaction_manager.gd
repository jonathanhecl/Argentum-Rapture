extends Node
## Global open-world foliage interaction registry.
## Packs up to MAX_INTERACTORS nearest dynamic actors (player, enemies, horses, projectiles)
## and damped-spring impulse waves (arrow impacts, magic orbs, Apocalipsis blasts) into a
## single 32x2 RGBA32F ImageTexture uploaded once per frame for all trees, bushes, and grass.

const MAX_INTERACTORS: int = 32
const MAX_TRACK_DIST: float = 40.0
const MAX_TRACK_DIST_SQ: float = MAX_TRACK_DIST * MAX_TRACK_DIST

var _img: Image = null
var _tex: ImageTexture = null
var _prev_positions: Dictionary = {}
var _frame_entries: Array[Dictionary] = []
var _impulses: Array[Dictionary] = []
var _last_uploaded_count: int = -1
var _prune_timer: float = 0.0


func _ready() -> void:
	_img = Image.create(MAX_INTERACTORS, 2, false, Image.FORMAT_RGBAF)
	_img.fill(Color(0.0, 0.0, 0.0, 0.0))
	_tex = ImageTexture.create_from_image(_img)
	RenderingServer.global_shader_parameter_set(&"foliage_interactor_tex", _tex)
	RenderingServer.global_shader_parameter_set(&"foliage_interactor_count", 0)


## Register a transient per-frame interactor (e.g., flying player arrow or magic orb).
func push_frame_interactor(world_pos: Vector3, dir: Vector3, radius: float, strength: float) -> void:
	if radius <= 0.001 or absf(strength) <= 0.001:
		return
	var d := dir
	if d.length_squared() > 0.0001:
		d = d.normalized()
	_frame_entries.append({
		"pos": world_pos,
		"dir": d,
		"radius": radius,
		"strength": strength,
	})


## Register a damped harmonic spring impulse so leaves/branches recoil, oscillate, and settle.
func add_impulse(
	world_pos: Vector3,
	direction: Vector3,
	radius: float,
	strength: float,
	duration: float = 0.75,
	osc_freq: float = 16.0
) -> void:
	if radius <= 0.001 or absf(strength) <= 0.001:
		return
	var d := direction
	if d.length_squared() > 0.0001:
		d = d.normalized()
	_impulses.append({
		"pos": world_pos,
		"dir": d,
		"radius": radius,
		"strength": strength,
		"age": 0.0,
		"duration": maxf(0.12, duration),
		"freq": osc_freq,
	})
	if _impulses.size() > 24:
		_impulses.pop_front()


func get_active_count() -> int:
	return maxi(0, _last_uploaded_count)


func _process(delta: float) -> void:
	if _img == null or _tex == null:
		return

	var tree := get_tree()
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp != null else null
	var ref_pos := cam.global_position if cam != null else Vector3.ZERO
	if cam == null and tree != null:
		var pl := tree.get_first_node_in_group("player") as Node3D
		if pl != null:
			ref_pos = pl.global_position
	var has_ref := (cam != null) or (tree != null and tree.get_first_node_in_group("player") != null)

	var candidates: Array[Dictionary] = []

	# 1. Active damped harmonic spring impulses (impacts, explosions, Apocalipsis)
	var alive_impulses: Array[Dictionary] = []
	for imp in _impulses:
		var age: float = float(imp["age"]) + delta
		var dur: float = float(imp["duration"])
		if age >= dur:
			continue
		imp["age"] = age
		alive_impulses.append(imp)
		var pos: Vector3 = imp["pos"]
		var d2: float = pos.distance_squared_to(ref_pos) if has_ref else 0.0
		if has_ref and d2 > MAX_TRACK_DIST_SQ:
			continue
		var env: float = exp(-age * 4.2) * (1.0 - age / dur)
		var wave: float = cos(age * float(imp["freq"]))
		var live_s: float = float(imp["strength"]) * env * wave
		if absf(live_s) > 0.015:
			candidates.append({
				"pos": pos,
				"dir": imp["dir"],
				"radius": float(imp["radius"]),
				"strength": live_s,
				"dist_sq": d2 - 500.0, # Prioritize impact waves over distant walkers
			})
	_impulses = alive_impulses

	# 2. Explicit per-frame entries (flying arrows, magic orbs)
	for fe in _frame_entries:
		var pos: Vector3 = fe["pos"]
		var d2: float = pos.distance_squared_to(ref_pos) if has_ref else 0.0
		if has_ref and d2 > MAX_TRACK_DIST_SQ:
			continue
		candidates.append({
			"pos": pos,
			"dir": fe["dir"],
			"radius": float(fe["radius"]),
			"strength": float(fe["strength"]),
			"dist_sq": d2 - 200.0,
		})
	_frame_entries.clear()

	# 3. Tracked dynamic entities in the world
	if tree != null:
		_gather_group_actors(tree, "player", Vector3(0.0, 1.05, 0.0), 1.60, 0.58, 0.90, delta, has_ref, ref_pos, candidates, -100.0)
		_gather_group_actors(tree, "horses", Vector3(0.0, 1.25, 0.0), 2.20, 0.85, 1.20, delta, has_ref, ref_pos, candidates, -80.0)
		_gather_group_actors(tree, "enemies", Vector3(0.0, 1.05, 0.0), 1.50, 0.52, 0.82, delta, has_ref, ref_pos, candidates, 0.0)
		_gather_group_actors(tree, "foliage_interactors", Vector3.ZERO, 1.50, 0.65, 0.95, delta, has_ref, ref_pos, candidates, -40.0)

	# Sort closest/highest-priority first so open worlds only pack nearest 32 into GPU texture
	if candidates.size() > MAX_INTERACTORS:
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["dist_sq"]) < float(b["dist_sq"])
		)

	var count: int = mini(candidates.size(), MAX_INTERACTORS)
	if count > 0 or _last_uploaded_count > 0:
		for i in range(count):
			var c: Dictionary = candidates[i]
			var p: Vector3 = c["pos"]
			var d: Vector3 = c["dir"]
			_img.set_pixel(i, 0, Color(p.x, p.y, p.z, float(c["radius"])))
			_img.set_pixel(i, 1, Color(d.x, d.y, d.z, float(c["strength"])))
		if count < _last_uploaded_count:
			for i in range(count, _last_uploaded_count):
				_img.set_pixel(i, 0, Color(0.0, 0.0, 0.0, 0.0))
				_img.set_pixel(i, 1, Color(0.0, 0.0, 0.0, 0.0))
		_tex.update(_img)
		RenderingServer.global_shader_parameter_set(&"foliage_interactor_count", count)
		_last_uploaded_count = count

	# Periodic cleanup of freed entity velocity cache
	_prune_timer += delta
	if _prune_timer >= 3.0:
		_prune_timer = 0.0
		var stale: Array = []
		for key in _prev_positions.keys():
			if not is_instance_id_valid(int(key)):
				stale.append(key)
		for key in stale:
			_prev_positions.erase(key)


func _gather_group_actors(
	tree: SceneTree,
	group_name: String,
	offset: Vector3,
	radius: float,
	idle_strength: float,
	move_strength: float,
	delta: float,
	has_ref: bool,
	ref_pos: Vector3,
	out_candidates: Array[Dictionary],
	priority_bias: float
) -> void:
	for node in tree.get_nodes_in_group(group_name):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var n3 := node as Node3D
		if n3.get("is_dead") == true:
			continue
		var pos := n3.global_position + offset
		var d2: float = pos.distance_squared_to(ref_pos) if has_ref else 0.0
		if has_ref and d2 > MAX_TRACK_DIST_SQ:
			continue
		var iid: int = n3.get_instance_id()
		var vel_dir := Vector3.ZERO
		var speed: float = 0.0
		if _prev_positions.has(iid) and delta > 0.0001:
			var prev: Vector3 = _prev_positions[iid]
			var diff: Vector3 = pos - prev
			speed = diff.length() / delta
			if speed > 0.25 and speed < 35.0:
				vel_dir = diff.normalized()
		_prev_positions[iid] = pos
		var speed_t := clampf(speed / 6.0, 0.0, 1.0)
		out_candidates.append({
			"pos": pos,
			"dir": vel_dir,
			"radius": radius,
			"strength": lerpf(idle_strength, move_strength, speed_t),
			"dist_sq": d2 + priority_bias,
		})
