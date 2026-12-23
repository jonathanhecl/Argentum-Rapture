@tool
class_name LagoonFish
extends Node3D
## Procedural GPU-instanced 3D fish schools swimming beneath the transparent lagoon water.
## Opaque geometry renders into screen_texture and depth_texture for real refraction and shadows.

const FISH_SHADER: Shader = preload("res://assets/shaders/lagoon_fish.gdshader")
const LAGOON_SCRIPT: Script = preload("res://scripts/world/lagoon_shore.gd")

@export var fish_count: int = 22
@export var seed_value: int = 8842

var _mmi: MultiMeshInstance3D = null
var _mm: MultiMesh = null
var _player: Node3D = null
var _rng := RandomNumberGenerator.new()
var _sim_accum: float = 0.0

# Per-fish simulation state
var _positions: Array[Vector3] = []
var _velocities: Array[Vector3] = []
var _targets: Array[Vector3] = []
var _target_timers: Array[float] = []
var _scales: Array[float] = []
var _phases: Array[float] = []
var _base_speeds: Array[float] = []
var _school_ids: Array[int] = []
var _startle_timers: Array[float] = []
var _school_centers: Array[Vector2] = [
	Vector2(26.6, 3.2),   # Shallow western shore right in front of wading player
	Vector2(32.5, 1.4),   # Mid-lagoon north
	Vector2(34.2, 7.6),   # Deeper lagoon south
]
var _fish_colors: Array[Color] = [
	Color(0.68, 0.74, 0.66),  # Silver-olive trout
	Color(0.92, 0.56, 0.24),  # Warm golden-orange koi/carp
	Color(0.76, 0.64, 0.42),  # Bronze perch
	Color(0.62, 0.76, 0.84),  # Iridescent blue-silver dace
]


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for child in get_children():
		child.queue_free()

	_rng.seed = seed_value
	_build_multimesh()
	_spawn_schools()
	_upload_transforms(0.016)


func _build_fish_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Streamlined fusiform body oriented with head at +Z (0.16) and forked tail at -Z (-0.18)
	var rings: Array = [
		[0.16, 0.008, 0.010],   # Snout tip
		[0.10, 0.036, 0.048],   # Head / gill plate
		[0.02, 0.048, 0.068],   # Mid torso (widest)
		[-0.06, 0.034, 0.052],  # Rear torso
		[-0.13, 0.014, 0.024],  # Tail peduncle
		[-0.17, 0.004, 0.009],  # Tail base
	]
	const SEGS: int = 8

	var dorsal_col := Color(0.42, 0.48, 0.40)
	var flank_col := Color(0.86, 0.88, 0.84)
	var belly_col := Color(0.96, 0.96, 0.94)
	var fin_col := Color(0.78, 0.76, 0.70)
	var eye_col := Color(0.08, 0.08, 0.10)

	var ring_pts: Array = []
	var ring_cols: Array = []
	var ring_nrms: Array = []

	for r in rings:
		var z: float = r[0]
		var rx: float = r[1]
		var ry: float = r[2]
		var pts: Array[Vector3] = []
		var cols: Array[Color] = []
		var nrms: Array[Vector3] = []
		for s in range(SEGS):
			var a: float = (float(s) / float(SEGS)) * TAU
			var sx: float = sin(a)
			var cy: float = cos(a)
			pts.append(Vector3(sx * rx, cy * ry, z))
			var nrm := Vector3(sx / maxf(rx, 0.005), cy / maxf(ry, 0.005), 0.15).normalized()
			nrms.append(nrm)
			var c: Color = dorsal_col.lerp(flank_col, clampf(1.0 - cy, 0.0, 1.0)) if cy >= 0.0 else flank_col.lerp(belly_col, clampf(-cy, 0.0, 1.0))
			cols.append(c)
		ring_pts.append(pts)
		ring_cols.append(cols)
		ring_nrms.append(nrms)

	# Body loft triangles
	for ri in range(rings.size() - 1):
		for s in range(SEGS):
			var sn: int = (s + 1) % SEGS
			var p0: Vector3 = ring_pts[ri][s]
			var p1: Vector3 = ring_pts[ri][sn]
			var p2: Vector3 = ring_pts[ri + 1][s]
			var p3: Vector3 = ring_pts[ri + 1][sn]
			var c0: Color = ring_cols[ri][s]
			var c1: Color = ring_cols[ri][sn]
			var c2: Color = ring_cols[ri + 1][s]
			var c3: Color = ring_cols[ri + 1][sn]
			var n0: Vector3 = ring_nrms[ri][s]
			var n1: Vector3 = ring_nrms[ri][sn]
			var n2: Vector3 = ring_nrms[ri + 1][s]
			var n3: Vector3 = ring_nrms[ri + 1][sn]

			st.set_color(c0); st.set_normal(n0); st.add_vertex(p0)
			st.set_color(c1); st.set_normal(n1); st.add_vertex(p1)
			st.set_color(c3); st.set_normal(n3); st.add_vertex(p3)

			st.set_color(c0); st.set_normal(n0); st.add_vertex(p0)
			st.set_color(c3); st.set_normal(n3); st.add_vertex(p3)
			st.set_color(c2); st.set_normal(n2); st.add_vertex(p2)

	# Forked caudal (tail) fin
	var tail_base := Vector3(0.0, 0.0, -0.165)
	var tail_top := Vector3(0.0, 0.072, -0.265)
	var tail_mid := Vector3(0.0, 0.0, -0.220)
	var tail_bot := Vector3(0.0, -0.072, -0.265)
	var side_n := Vector3(1.0, 0.0, 0.0)
	st.set_color(fin_col); st.set_normal(side_n); st.add_vertex(tail_base)
	st.set_color(fin_col); st.set_normal(side_n); st.add_vertex(tail_top)
	st.set_color(fin_col); st.set_normal(side_n); st.add_vertex(tail_mid)
	st.set_color(fin_col); st.set_normal(side_n); st.add_vertex(tail_base)
	st.set_color(fin_col); st.set_normal(side_n); st.add_vertex(tail_mid)
	st.set_color(fin_col); st.set_normal(side_n); st.add_vertex(tail_bot)

	# Dorsal fin
	st.set_color(fin_col); st.set_normal(side_n); st.add_vertex(Vector3(0.0, 0.058, 0.04))
	st.set_color(fin_col); st.set_normal(side_n); st.add_vertex(Vector3(0.0, 0.112, -0.03))
	st.set_color(fin_col); st.set_normal(side_n); st.add_vertex(Vector3(0.0, 0.045, -0.08))

	# Paired pectoral fins
	for side in [-1.0, 1.0]:
		var f_root := Vector3(side * 0.036, -0.012, 0.065)
		var f_tip := Vector3(side * 0.105, -0.032, 0.005)
		var f_back := Vector3(side * 0.040, -0.020, -0.010)
		st.set_color(fin_col); st.set_normal(Vector3.UP); st.add_vertex(f_root)
		st.set_color(fin_col); st.set_normal(Vector3.UP); st.add_vertex(f_tip)
		st.set_color(fin_col); st.set_normal(Vector3.UP); st.add_vertex(f_back)

		# Small dark eye patch
		var e0 := Vector3(side * 0.032, 0.024, 0.112)
		var e1 := Vector3(side * 0.034, 0.024, 0.094)
		var e2 := Vector3(side * 0.033, 0.008, 0.103)
		st.set_color(eye_col); st.set_normal(Vector3(side, 0.2, 0.3).normalized()); st.add_vertex(e0)
		st.set_color(eye_col); st.set_normal(Vector3(side, 0.2, 0.3).normalized()); st.add_vertex(e1)
		st.set_color(eye_col); st.set_normal(Vector3(side, 0.2, 0.3).normalized()); st.add_vertex(e2)

	return st.commit()


func _build_multimesh() -> void:
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.use_custom_data = true
	_mm.mesh = _build_fish_mesh()
	_mm.instance_count = fish_count

	var mat := ShaderMaterial.new()
	mat.shader = FISH_SHADER

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "LagoonFishInstances"
	_mmi.multimesh = _mm
	_mmi.material_override = mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_mmi)


func _pick_target_for_school(school_id: int) -> Vector3:
	var c: Vector2 = _school_centers[school_id % _school_centers.size()]
	for _i in range(12):
		var px: float = c.x + _rng.randf_range(-3.6, 3.6)
		var pz: float = c.y + _rng.randf_range(-4.2, 4.2)
		if school_id == 0:
			px = clampf(px, 19.3, 23.6)
			pz = clampf(pz, -1.5, 8.2)
		var wp := Vector3(px, 0.0, pz)
		if LAGOON_SCRIPT.get_water_distance(wp) <= -1.75:
			var bed_y: float = LAGOON_SCRIPT.sample_sand_height_static(wp)
			var min_y: float = bed_y + 0.12
			var max_y: float = maxf(min_y + 0.04, LAGOON_SCRIPT.WATER_LEVEL - 0.10)
			return Vector3(px, _rng.randf_range(min_y, max_y), pz)
	var fallback := Vector3(26.5, -0.35, 3.5)
	return fallback


func _spawn_schools() -> void:
	_positions.clear()
	_velocities.clear()
	_targets.clear()
	_target_timers.clear()
	_scales.clear()
	_phases.clear()
	_base_speeds.clear()
	_school_ids.clear()
	_startle_timers.clear()

	for i in range(fish_count):
		var sid: int = 0 if i < 8 else (1 if i < 15 else 2)
		var pos: Vector3 = _pick_target_for_school(sid)
		var heading: float = _rng.randf_range(0.0, TAU)
		var spd: float = _rng.randf_range(0.55, 1.05)
		var vel := Vector3(cos(heading) * spd, 0.0, sin(heading) * spd)
		var scl: float = _rng.randf_range(0.68, 1.35)
		if sid == 0:
			scl = _rng.randf_range(0.85, 1.32)

		_positions.append(pos)
		_velocities.append(vel)
		_targets.append(_pick_target_for_school(sid))
		_target_timers.append(_rng.randf_range(2.5, 6.5))
		_scales.append(scl)
		_phases.append(_rng.randf_range(0.0, TAU))
		_base_speeds.append(spd)
		_school_ids.append(sid)
		_startle_timers.append(0.0)

		var col: Color = _fish_colors[i % _fish_colors.size()]
		var jitter: float = _rng.randf_range(0.90, 1.12)
		_mm.set_instance_color(i, Color(col.r * jitter, col.g * jitter, col.b * jitter, 1.0))


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _mm == null:
		return
	_sim_accum += delta
	if _sim_accum < 0.033:
		return
	var dt: float = minf(_sim_accum, 0.06)
	_sim_accum = 0.0
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D

	var player_pos: Vector3 = _player.global_position if _player != null else Vector3(999.0, 0.0, 999.0)
	var basin_dx: float = player_pos.x - LAGOON_SCRIPT.BASIN_CENTER.x
	var basin_dz: float = player_pos.z - LAGOON_SCRIPT.BASIN_CENTER.y
	if _player != null and (basin_dx * basin_dx + basin_dz * basin_dz) > 784.0:
		return

	for i in range(fish_count):
		var pos: Vector3 = _positions[i]
		var vel: Vector3 = _velocities[i]
		var sid: int = _school_ids[i]

		_target_timers[i] -= dt
		if _target_timers[i] <= 0.0 or pos.distance_to(_targets[i]) < 0.75:
			_targets[i] = _pick_target_for_school(sid)
			_target_timers[i] = _rng.randf_range(3.2, 7.5)

		var desired: Vector3 = (_targets[i] - pos)
		if desired.length_squared() > 0.001:
			desired = desired.normalized() * _base_speeds[i]

		# Gentle school cohesion and separation
		var sep := Vector3.ZERO
		var coh := Vector3.ZERO
		var neighbors: int = 0
		for j in range(fish_count):
			if i == j or _school_ids[j] != sid:
				continue
			var diff: Vector3 = pos - _positions[j]
			var d2: float = diff.length_squared()
			if d2 > 0.0001 and d2 < 9.0:
				coh += _positions[j]
				neighbors += 1
				if d2 < 0.64:
					sep += diff.normalized() * (0.8 - sqrt(d2))

		if neighbors > 0:
			var center: Vector3 = coh / float(neighbors)
			desired += (center - pos) * 0.16
		desired += sep * 1.1

		# Player startle reaction when wading close to the water's edge
		if _startle_timers[i] > 0.0:
			_startle_timers[i] -= dt
		var to_fish := Vector2(pos.x - player_pos.x, pos.z - player_pos.z)
		var p_dist: float = to_fish.length()
		if p_dist < 2.8 and p_dist > 0.05:
			var away := (to_fish / p_dist)
			desired = Vector3(away.x * 0.85 + 0.35, -0.08, away.y * 0.85).normalized() * (_base_speeds[i] * 1.9)
			_startle_timers[i] = 1.6

		# Keep fish safely inside the lagoon water basin (wd <= -1.75)
		var wd: float = LAGOON_SCRIPT.get_water_distance(pos)
		if wd > -1.85:
			var to_center := Vector2(LAGOON_SCRIPT.BASIN_CENTER.x - pos.x, LAGOON_SCRIPT.BASIN_CENTER.y - pos.z).normalized()
			var push: float = clampf((wd + 1.85) * 1.8, 0.2, 2.2)
			desired += Vector3(to_center.x, 0.0, to_center.y) * push

		var old_dir := Vector2(vel.x, vel.z)
		var turn_rate: float = 0.0
		var steer_rate: float = 3.2 if _startle_timers[i] > 0.0 else 1.7
		vel = vel.lerp(desired, clampf(steer_rate * dt, 0.0, 1.0))

		var max_spd: float = _base_speeds[i] * (1.9 if _startle_timers[i] > 0.0 else 1.15)
		if vel.length() > max_spd:
			vel = vel.normalized() * max_spd
		elif vel.length() < 0.28:
			vel = vel.normalized() * 0.28 if vel.length_squared() > 0.001 else Vector3(0.4, 0.0, 0.0)

		var new_dir := Vector2(vel.x, vel.z)
		if old_dir.length_squared() > 0.01 and new_dir.length_squared() > 0.01:
			turn_rate = clampf(old_dir.normalized().angle_to(new_dir.normalized()) * 4.0, -1.0, 1.0)

		pos += vel * dt

		# Vertical bounds strictly between sand bed (+12cm) and water surface (-10cm)
		var bed_y: float = LAGOON_SCRIPT.sample_sand_height_static(pos)
		var min_y: float = bed_y + 0.12
		var max_y: float = maxf(min_y + 0.03, LAGOON_SCRIPT.WATER_LEVEL - 0.10)
		pos.y = clampf(pos.y, min_y, max_y)

		_positions[i] = pos
		_velocities[i] = vel
		_set_instance_state(i, pos, vel, turn_rate)


func _upload_transforms(dt: float) -> void:
	for i in range(fish_count):
		_set_instance_state(i, _positions[i], _velocities[i], 0.0)


func _set_instance_state(idx: int, pos: Vector3, vel: Vector3, turn_rate: float) -> void:
	var fwd := vel.normalized() if vel.length_squared() > 0.0001 else Vector3(0.0, 0.0, 1.0)
	var up := Vector3.UP
	var right := up.cross(fwd).normalized()
	if right.length_squared() < 0.001:
		right = Vector3.RIGHT
	up = fwd.cross(right).normalized()
	var s: float = _scales[idx]
	var xform_basis := Basis(right * s, up * s, fwd * s)
	_mm.set_instance_transform(idx, Transform3D(xform_basis, pos))

	var speed_ratio: float = clampf(vel.length() / maxf(_base_speeds[idx], 0.1), 0.7, 2.2)
	var tail_freq: float = 5.4 * speed_ratio
	_mm.set_instance_custom_data(idx, Color(_phases[idx], tail_freq, turn_rate, 0.0))
