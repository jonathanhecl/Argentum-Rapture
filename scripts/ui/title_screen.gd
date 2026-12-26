extends Node3D
## Welcome/Title screen for Argentum Rapture featuring a seamless cyclical 3D flythrough
## (entering through the woodland trail -> orbiting CascadeFountain 360° -> returning into the forest)
## with our botanical trees, sculpted mineral rocks, interactive ground flora, and ornate RPG UI.

const CYCLE_DURATION: float = 38.0
const CLEARANCE_SAMPLES: int = 96
const MIN_TREE_CLEARANCE: float = 4.6
const MIN_ROCK_CLEARANCE: float = 2.6
const MIN_FOUNTAIN_TREE_DIST: float = 6.8

const TREE_SCENES: Array[PackedScene] = [
	preload("res://scenes/assets/trees/tree_oak_ivy.tscn"),
	preload("res://scenes/assets/trees/tree_broadleaf_dense.tscn"),
	preload("res://scenes/assets/trees/tree_autumn_gold.tscn"),
	preload("res://scenes/assets/trees/tree_willow_green.tscn"),
	preload("res://scenes/assets/trees/tree_willow_autumn.tscn"),
	preload("res://scenes/assets/trees/tree_maple_green.tscn"),
	preload("res://scenes/assets/trees/tree_poplar_green.tscn"),
	preload("res://scenes/assets/trees/tree_sapling_green.tscn"),
]

const ROCK_SCENES: Array[PackedScene] = [
	preload("res://scenes/assets/rocks/rock_boulder_granite.tscn"),
	preload("res://scenes/assets/rocks/rock_boulder_sandstone.tscn"),
	preload("res://scenes/assets/rocks/rock_boulder_amethyst.tscn"),
	preload("res://scenes/assets/rocks/rock_medium_brown.tscn"),
	preload("res://scenes/assets/rocks/rock_ridge_dark_moss.tscn"),
	preload("res://scenes/assets/rocks/rock_slate_ochre.tscn"),
	preload("res://scenes/assets/rocks/rock_cobble_moss.tscn"),
	preload("res://scenes/assets/rocks/rock_cobble_slate.tscn"),
]

const FLORA_SCENES: Array[PackedScene] = [
	preload("res://scenes/assets/foliage/foliage_bush_round.tscn"),
	preload("res://scenes/assets/foliage/foliage_daisy_clump.tscn"),
	preload("res://scenes/assets/foliage/foliage_mushroom_red_cluster.tscn"),
	preload("res://scenes/assets/foliage/foliage_mushroom_brown_cluster.tscn"),
	preload("res://scenes/assets/foliage/foliage_cattails.tscn"),
]

const OPAQUE_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind.gdshader")
const CUTOUT_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind_cutout.gdshader")

const BATCH_TREE_GLBS: Array[PackedScene] = [
	preload("res://assets/models/environment/tree_broadleaf_dense.glb"),
	preload("res://assets/models/environment/tree_oak_ivy.glb"),
	preload("res://assets/models/environment/tree_maple_green.glb"),
	preload("res://assets/models/environment/tree_poplar_green.glb"),
	preload("res://assets/models/environment/tree_autumn_gold.glb"),
	preload("res://assets/models/environment/tree_willow_autumn.glb"),
]

const BATCH_BUSH_GLB: PackedScene = preload("res://assets/models/environment/foliage_bush_round.glb")

@onready var _camera_pivot: Node3D = $CameraPivot
@onready var _camera: Camera3D = $CameraPivot/Camera3D
@onready var _backdrop: Node3D = $Backdrop
@onready var _ambient_wind: AudioStreamPlayer = $AmbientWind
@onready var _hover_audio: AudioStreamPlayer = $UIHoverAudio
@onready var _click_audio: AudioStreamPlayer = $UIClickAudio
@onready var _play_btn: Button = $TitleUI/Root/CenterWrap/VBox/MenuPanel/Margin/Buttons/PlayButton
@onready var _open_world_btn: Button = $TitleUI/Root/CenterWrap/VBox/MenuPanel/Margin/Buttons/OpenWorldButton
@onready var _quit_btn: Button = $TitleUI/Root/CenterWrap/VBox/MenuPanel/Margin/Buttons/QuitButton
@onready var _fade_overlay: ColorRect = $TitleUI/FadeOverlay

var _pos_curve: Curve3D = null
var _look_curve: Curve3D = null
var _curve_total_len: float = 1.0
var _sampled_path_xz: Array[Vector2] = []
var _time: float = 0.0
var _transitioning: bool = false
var _suppress_initial_focus_sfx: bool = true
var _spawned_trees: Array[Node3D] = []
var _shared_wind_materials: Dictionary = {}


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	_apply_atmosphere_globals()
	_build_camera_loop()
	_populate_woodland_sanctuary()
	_update_camera_pose(0.0)
	_configure_menu_buttons()

	if _fade_overlay != null:
		_fade_overlay.color = Color(0.02, 0.02, 0.04, 1.0)
		var tw := create_tween()
		tw.tween_property(_fade_overlay, "color:a", 0.0, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


func _apply_atmosphere_globals() -> void:
	RenderingServer.global_shader_parameter_set(&"wind_direction", Vector2(0.78, 0.62).normalized())
	RenderingServer.global_shader_parameter_set(&"wind_strength", 0.42)
	RenderingServer.global_shader_parameter_set(&"wind_speed", 1.25)
	RenderingServer.global_shader_parameter_set(&"cloud_coverage", 0.46)
	RenderingServer.global_shader_parameter_set(&"cloud_darkness", 0.14)
	RenderingServer.global_shader_parameter_set(&"rain_intensity", 0.0)
	RenderingServer.global_shader_parameter_set(&"rain_wetness", 0.0)
	RenderingServer.global_shader_parameter_set(&"snow_intensity", 0.0)
	RenderingServer.global_shader_parameter_set(&"snow_accumulation", 0.0)
	RenderingServer.global_shader_parameter_set(&"lightning_flash", 0.0)


func _build_camera_loop() -> void:
	# Closed periodic loop: Forest entry -> Fountain 360° orbit -> Return into forest
	var pos_pts: Array[Vector3] = [
		Vector3(-6.2, 2.75, 24.8),  # 0: Entering the sunlit forest corridor
		Vector3(-2.1, 2.48, 17.8),  # 1: Gliding beneath overhanging branches
		Vector3(1.1, 2.35, 11.4),   # 2: Emerging onto the fountain clearing
		Vector3(6.0, 2.55, 5.4),    # 3: Orbit start (SE)
		Vector3(8.0, 3.05, -0.8),   # 4: Orbit (E)
		Vector3(4.6, 3.35, -7.0),   # 5: Orbit (NE, high overview)
		Vector3(-4.8, 3.05, -6.6),  # 6: Orbit (NW)
		Vector3(-8.0, 2.60, -0.2),  # 7: Orbit (W)
		Vector3(-5.6, 2.52, 6.2),   # 8: Orbit exit (SW)
		Vector3(-8.8, 2.72, 13.4),  # 9: Peeling smoothly back into woodland
		Vector3(-10.2, 2.92, 20.6), # 10: Deep forest bend looping back to entry
	]
	var look_pts: Array[Vector3] = [
		Vector3(-1.4, 2.05, 13.5),
		Vector3(-0.3, 1.85, 5.5),
		Vector3(0.0, 1.75, 0.25),
		Vector3(0.22, 1.82, 0.14),
		Vector3(0.26, 1.92, -0.08),
		Vector3(0.06, 1.80, -0.22),
		Vector3(-0.22, 1.88, -0.12),
		Vector3(-0.26, 1.78, 0.08),
		Vector3(-0.10, 1.74, 0.24),
		Vector3(-4.5, 2.05, 16.5),
		Vector3(-6.2, 2.25, 23.0),
	]

	_pos_curve = _build_closed_catmull_curve(pos_pts, 0.28)
	_look_curve = _build_closed_catmull_curve(look_pts, 0.28)
	_curve_total_len = maxf(_pos_curve.get_baked_length(), 0.001)

	_sampled_path_xz.clear()
	for i in range(CLEARANCE_SAMPLES):
		var u: float = float(i) / float(CLEARANCE_SAMPLES)
		var p: Vector3 = _pos_curve.sample_baked(u * _curve_total_len, false)
		_sampled_path_xz.append(Vector2(p.x, p.z))


func _build_closed_catmull_curve(pts: Array[Vector3], tension: float) -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 0.25
	var n: int = pts.size()
	for i in range(n):
		var prev_p: Vector3 = pts[(i - 1 + n) % n]
		var next_p: Vector3 = pts[(i + 1) % n]
		var tangent: Vector3 = (next_p - prev_p) * tension
		curve.add_point(pts[i], -tangent, tangent)
	# Close seamlessly with matching end tangents
	var wrap_tangent: Vector3 = (pts[1] - pts[n - 1]) * tension
	curve.add_point(pts[0], -wrap_tangent, wrap_tangent)
	return curve


func get_loop_position(u: float) -> Vector3:
	if _pos_curve == null:
		return Vector3.ZERO
	var wrapped: float = fposmod(u, 1.0)
	return _pos_curve.sample_baked(wrapped * _curve_total_len, false)


func get_min_tree_clearance() -> float:
	var best: float = INF
	for t in _spawned_trees:
		if is_instance_valid(t):
			var d: float = _min_dist_to_camera_path(Vector2(t.position.x, t.position.z))
			if d < best:
				best = d
	return best


func _min_dist_to_camera_path(xz: Vector2) -> float:
	var best_sq: float = INF
	for sp in _sampled_path_xz:
		var d2: float = xz.distance_squared_to(sp)
		if d2 < best_sq:
			best_sq = d2
	return sqrt(best_sq)


func _populate_woodland_sanctuary() -> void:
	if _backdrop == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261223

	var woodland_root := Node3D.new()
	woodland_root.name = "WoodlandSanctuary"
	_backdrop.add_child(woodland_root)

	# 1. Curated hero trees framing the forest entry corridor & fountain glade
	var hero_trees: Array[Dictionary] = [
		{"idx": 0, "pos": Vector3(-11.2, 0.0, 26.0), "scale": 1.15},
		{"idx": 1, "pos": Vector3(0.4, 0.0, 24.5), "scale": 1.12},
		{"idx": 2, "pos": Vector3(3.8, 0.0, 17.5), "scale": 1.05},
		{"idx": 3, "pos": Vector3(-13.8, 0.0, 14.5), "scale": 1.18},
		{"idx": 4, "pos": Vector3(11.8, 0.0, 9.8), "scale": 1.10},
		{"idx": 5, "pos": Vector3(13.6, 0.0, -3.5), "scale": 1.12},
		{"idx": 6, "pos": Vector3(10.2, 0.0, -12.6), "scale": 1.08},
		{"idx": 0, "pos": Vector3(-9.6, 0.0, -13.2), "scale": 1.22},
		{"idx": 2, "pos": Vector3(-13.6, 0.0, -2.8), "scale": 1.06},
		{"idx": 7, "pos": Vector3(6.6, 0.0, 12.8), "scale": 1.02},
		{"idx": 1, "pos": Vector3(-16.2, 0.0, 22.8), "scale": 1.18},
		{"idx": 6, "pos": Vector3(-1.8, 0.0, -14.8), "scale": 1.12},
	]
	for spec in hero_trees:
		var pos: Vector3 = spec["pos"]
		if _min_dist_to_camera_path(Vector2(pos.x, pos.z)) >= MIN_TREE_CLEARANCE - 0.15:
			_spawn_tree(woodland_root, int(spec["idx"]), pos, float(spec["scale"]), rng.randf_range(0.0, TAU))

	# 2. Outer dense woodland ring (360° lush horizon backdrop)
	var ring_target: int = 38
	var placed: int = 0
	var attempts: int = 0
	while placed < ring_target and attempts < 260:
		attempts += 1
		var ang: float = rng.randf_range(0.0, TAU)
		var rad: float = rng.randf_range(16.5, 38.0)
		var pos := Vector3(cos(ang) * rad, 0.0, sin(ang) * rad + 4.0)
		if pos.length() < MIN_FOUNTAIN_TREE_DIST:
			continue
		if _min_dist_to_camera_path(Vector2(pos.x, pos.z)) < MIN_TREE_CLEARANCE:
			continue
		var too_close: bool = false
		for existing in _spawned_trees:
			if existing.position.distance_squared_to(pos) < 5.2 * 5.2:
				too_close = true
				break
		if too_close:
			continue
		var s_idx: int = rng.randi_range(0, TREE_SCENES.size() - 1)
		_spawn_tree(woodland_root, s_idx, pos, rng.randf_range(0.92, 1.38), rng.randf_range(0.0, TAU))
		placed += 1

	# 3. Sculpted mineral rocks framing the glade & forest path
	var hero_rocks: Array[Dictionary] = [
		{"idx": 0, "pos": Vector3(-5.8, -0.20, -4.6), "scale": 0.95},
		{"idx": 1, "pos": Vector3(6.2, -0.20, -4.8), "scale": 0.92},
		{"idx": 2, "pos": Vector3(9.4, -0.20, 2.8), "scale": 0.88},
		{"idx": 3, "pos": Vector3(-10.2, -0.20, 4.6), "scale": 1.0},
		{"idx": 4, "pos": Vector3(2.8, -0.14, 8.2), "scale": 0.85},
		{"idx": 5, "pos": Vector3(-5.4, -0.16, 14.8), "scale": 0.92},
		{"idx": 6, "pos": Vector3(2.4, -0.14, 15.2), "scale": 1.05},
		{"idx": 7, "pos": Vector3(-13.2, -0.14, 18.8), "scale": 1.15},
		{"idx": 4, "pos": Vector3(-1.4, -0.14, -9.8), "scale": 1.05},
		{"idx": 2, "pos": Vector3(-8.4, -0.20, -8.8), "scale": 0.78},
		{"idx": 0, "pos": Vector3(11.8, -0.20, -9.6), "scale": 1.08},
		{"idx": 1, "pos": Vector3(-15.4, -0.18, 9.2), "scale": 1.12},
		{"idx": 3, "pos": Vector3(8.6, -0.18, 16.4), "scale": 0.96},
		{"idx": 6, "pos": Vector3(-3.8, -0.14, 20.4), "scale": 0.90},
		{"idx": 7, "pos": Vector3(14.2, -0.16, 3.6), "scale": 1.18},
	]
	for spec in hero_rocks:
		var pos: Vector3 = spec["pos"]
		if _min_dist_to_camera_path(Vector2(pos.x, pos.z)) >= MIN_ROCK_CLEARANCE:
			_spawn_prop(woodland_root, ROCK_SCENES[int(spec["idx"])], pos, float(spec["scale"]), rng.randf_range(0.0, TAU))

	# 4. Lush ground flora (bushes, daisies, red/brown mushrooms, cattails) around fountain & trail
	for i in range(96):
		var ang: float = rng.randf_range(0.0, TAU)
		var rad: float = rng.randf_range(4.0, 26.0)
		var pos := Vector3(cos(ang) * rad, 0.0, sin(ang) * rad + 2.5)
		if pos.distance_to(Vector3.ZERO) < 3.6:
			continue
		# Keep foreground stepping stones unobstructed
		if pos.z > 2.0 and pos.z < 16.2 and absf(pos.x + (pos.z - 2.8) * 0.16) < 1.35:
			continue
		if _min_dist_to_camera_path(Vector2(pos.x, pos.z)) < 1.85:
			continue
		var fi: int = rng.randi_range(0, FLORA_SCENES.size() - 1)
		var sc: float = rng.randf_range(0.85, 1.32) if fi == 0 else rng.randf_range(0.9, 1.25)
		_spawn_prop(woodland_root, FLORA_SCENES[fi], pos, sc, rng.randf_range(0.0, TAU))

	# 5. Rolling wooded hills and 3-tier GPU-instanced forest canopy extending to the horizon
	_build_horizon_hills(woodland_root)
	_build_deep_forest_horizon(woodland_root, rng)


func _spawn_tree(parent: Node3D, scene_idx: int, pos: Vector3, uniform_scale: float, yaw: float) -> void:
	var inst := TREE_SCENES[scene_idx].instantiate() as Node3D
	if inst == null:
		return
	inst.position = pos
	inst.rotation.y = yaw
	inst.scale = Vector3.ONE * uniform_scale
	parent.add_child(inst)
	_spawned_trees.append(inst)


func _spawn_prop(parent: Node3D, scene: PackedScene, pos: Vector3, uniform_scale: float, yaw: float) -> void:
	var inst := scene.instantiate() as Node3D
	if inst == null:
		return
	inst.position = pos
	inst.rotation.y = yaw
	inst.scale = Vector3.ONE * uniform_scale
	parent.add_child(inst)


func _get_hill_height(x: float, z: float) -> float:
	var r: float = sqrt(x * x + z * z)
	if r <= 44.0:
		return 0.0
	var t: float = clampf((r - 44.0) / 92.0, 0.0, 1.0)
	var rise: float = t * t * (3.0 - 2.0 * t)
	var ang: float = atan2(z, x)
	var undulation: float = (
		sin(ang * 3.0 + 0.55) * 0.24
		+ cos(ang * 5.0 - 0.9) * 0.16
		+ sin(x * 0.042 + z * 0.031) * 0.22
		+ cos(z * 0.047 - x * 0.029) * 0.18
	)
	var h: float = rise * (11.5 + undulation * 7.5)
	# Keep a gentle valley saddle toward -Z so MajoraSun stays majestically framed above the ridge
	if z < 0.0 and absf(x) < 40.0:
		var sx: float = absf(x) / 40.0
		var saddle_x: float = sx * sx * (3.0 - 2.0 * sx)
		var saddle_z: float = clampf(-z / 30.0, 0.0, 1.0)
		var saddle_factor: float = lerpf(1.0, lerpf(0.32, 1.0, saddle_x), saddle_z)
		h *= saddle_factor
	return maxf(0.0, h)


func _get_hill_normal(x: float, z: float) -> Vector3:
	const EPS: float = 0.75
	var hx_l: float = _get_hill_height(x - EPS, z)
	var hx_r: float = _get_hill_height(x + EPS, z)
	var hz_d: float = _get_hill_height(x, z - EPS)
	var hz_u: float = _get_hill_height(x, z + EPS)
	return Vector3(hx_l - hx_r, 2.0 * EPS, hz_d - hz_u).normalized()


func _build_horizon_hills(parent: Node3D) -> void:
	const ANG_SEGS: int = 96
	const RAD_RINGS: int = 16
	const R_MIN: float = 44.0
	const R_MAX: float = 170.0

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for ri in range(RAD_RINGS):
		var t0: float = float(ri) / float(RAD_RINGS)
		var t1: float = float(ri + 1) / float(RAD_RINGS)
		var r0: float = lerpf(R_MIN, R_MAX, t0 * t0 * 0.35 + t0 * 0.65)
		var r1: float = lerpf(R_MIN, R_MAX, t1 * t1 * 0.35 + t1 * 0.65)

		for ai in range(ANG_SEGS):
			var a0: float = (float(ai) / float(ANG_SEGS)) * TAU
			var a1: float = (float(ai + 1) / float(ANG_SEGS)) * TAU

			var p00 := Vector3(cos(a0) * r0, _get_hill_height(cos(a0) * r0, sin(a0) * r0), sin(a0) * r0)
			var p10 := Vector3(cos(a1) * r0, _get_hill_height(cos(a1) * r0, sin(a1) * r0), sin(a1) * r0)
			var p01 := Vector3(cos(a0) * r1, _get_hill_height(cos(a0) * r1, sin(a0) * r1), sin(a0) * r1)
			var p11 := Vector3(cos(a1) * r1, _get_hill_height(cos(a1) * r1, sin(a1) * r1), sin(a1) * r1)

			var n00: Vector3 = _get_hill_normal(p00.x, p00.z)
			var n10: Vector3 = _get_hill_normal(p10.x, p10.z)
			var n01: Vector3 = _get_hill_normal(p01.x, p01.z)
			var n11: Vector3 = _get_hill_normal(p11.x, p11.z)

			var uv00 := Vector2(p00.x * 0.08, p00.z * 0.08)
			var uv10 := Vector2(p10.x * 0.08, p10.z * 0.08)
			var uv01 := Vector2(p01.x * 0.08, p01.z * 0.08)
			var uv11 := Vector2(p11.x * 0.08, p11.z * 0.08)

			# Upward-facing winding (+Y normal)
			st.set_normal(n00); st.set_uv(uv00); st.add_vertex(p00)
			st.set_normal(n10); st.set_uv(uv10); st.add_vertex(p10)
			st.set_normal(n11); st.set_uv(uv11); st.add_vertex(p11)

			st.set_normal(n00); st.set_uv(uv00); st.add_vertex(p00)
			st.set_normal(n11); st.set_uv(uv11); st.add_vertex(p11)
			st.set_normal(n01); st.set_uv(uv01); st.add_vertex(p01)

	var hill_mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.name = "HorizonHills"
	mi.mesh = hill_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ground_node := _backdrop.get_node_or_null("MeadowGround") as MeshInstance3D
	if ground_node != null:
		mi.material_override = ground_node.get_surface_override_material(0)
	parent.add_child(mi)


func _build_deep_forest_horizon(parent: Node3D, rng: RandomNumberGenerator) -> void:
	var forest_root := Node3D.new()
	forest_root.name = "DeepForestHorizon"
	parent.add_child(forest_root)

	var tree_parts: Array = []
	for glb in BATCH_TREE_GLBS:
		tree_parts.append(_extract_batched_parts(glb, 0.24, 0.05, 4.8))
	var bush_parts: Array = _extract_batched_parts(BATCH_BUSH_GLB, 0.14, 0.045, 0.90)

	var tree_transforms: Array = []
	for _i in range(tree_parts.size()):
		tree_transforms.append([] as Array[Transform3D])
	var bush_transforms: Array[Transform3D] = []

	# Tier 1: Mid-ground wooded belt (r = 16.5..38m)
	var mid_trees: int = 0
	var attempts: int = 0
	while mid_trees < 80 and attempts < 420:
		attempts += 1
		var ang: float = rng.randf_range(0.0, TAU)
		var rad: float = rng.randf_range(16.5, 38.0)
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad + 2.0
		if Vector2(x, z).length() < MIN_FOUNTAIN_TREE_DIST:
			continue
		if _min_dist_to_camera_path(Vector2(x, z)) < MIN_TREE_CLEARANCE:
			continue
		var sp_idx: int = rng.randi() % tree_parts.size()
		var sc: float = rng.randf_range(0.88, 1.28)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * sc)
		(tree_transforms[sp_idx] as Array[Transform3D]).append(Transform3D(b, Vector3(x, _get_hill_height(x, z) - 0.10, z)))
		mid_trees += 1

	var mid_bushes: int = 0
	attempts = 0
	while mid_bushes < 85 and attempts < 360:
		attempts += 1
		var ang: float = rng.randf_range(0.0, TAU)
		var rad: float = rng.randf_range(16.5, 38.0)
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad + 2.0
		if _min_dist_to_camera_path(Vector2(x, z)) < 2.8:
			continue
		var sc: float = rng.randf_range(0.80, 1.25)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * sc)
		bush_transforms.append(Transform3D(b, Vector3(x, _get_hill_height(x, z) - 0.06, z)))
		mid_bushes += 1

	# Tier 2: Dense forest wall climbing the lower rolling hills (r = 38..78m)
	for _i in range(210):
		var ang: float = rng.randf_range(0.0, TAU)
		var rad: float = lerpf(38.0, 78.0, sqrt(rng.randf()))
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad
		var sp_idx: int = rng.randi() % tree_parts.size()
		var sc: float = rng.randf_range(1.25, 1.90)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * sc)
		(tree_transforms[sp_idx] as Array[Transform3D]).append(Transform3D(b, Vector3(x, _get_hill_height(x, z) - 0.25, z)))

	for _i in range(95):
		var ang: float = rng.randf_range(0.0, TAU)
		var rad: float = lerpf(38.0, 78.0, sqrt(rng.randf()))
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad
		var sc: float = rng.randf_range(1.25, 1.85)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * sc)
		bush_transforms.append(Transform3D(b, Vector3(x, _get_hill_height(x, z) - 0.14, z)))

	# Tier 3: Distant misty ridge canopy (r = 78..142m)
	for _i in range(190):
		var ang: float = rng.randf_range(0.0, TAU)
		var rad: float = lerpf(78.0, 142.0, sqrt(rng.randf()))
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad
		var sp_idx: int = rng.randi() % tree_parts.size()
		var sc: float = rng.randf_range(1.95, 3.05)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * sc)
		(tree_transforms[sp_idx] as Array[Transform3D]).append(Transform3D(b, Vector3(x, _get_hill_height(x, z) - 0.45, z)))

	for sp_idx in range(tree_parts.size()):
		var xfs: Array[Transform3D] = tree_transforms[sp_idx]
		if xfs.is_empty():
			continue
		var parts: Array = tree_parts[sp_idx]
		for p_idx in range(parts.size()):
			var part: Dictionary = parts[p_idx]
			_spawn_batched_mmi(forest_root, "HorizonTrees_%d_%d" % [sp_idx, p_idx], part["mesh"] as Mesh, part["local_xf"] as Transform3D, xfs)

	if not bush_transforms.is_empty():
		for p_idx in range(bush_parts.size()):
			var part: Dictionary = bush_parts[p_idx]
			_spawn_batched_mmi(forest_root, "HorizonBushes_%d" % p_idx, part["mesh"] as Mesh, part["local_xf"] as Transform3D, bush_transforms)


func _spawn_batched_mmi(parent: Node3D, node_name: String, mesh: Mesh, local_xf: Transform3D, world_xfs: Array[Transform3D]) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = world_xfs.size()
	for i in range(world_xfs.size()):
		mm.set_instance_transform(i, world_xfs[i] * local_xf)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)


func _extract_batched_parts(scene: PackedScene, sway: float, flutter: float, height_scale: float) -> Array:
	var out: Array = []
	var temp := scene.instantiate() as Node3D
	if temp == null:
		return out
	var meshes: Array[MeshInstance3D] = []
	_collect_mesh_instances(temp, meshes)
	for mi in meshes:
		if mi.mesh == null:
			continue
		var local_xf := _compute_relative_transform(mi, temp)
		var batched_mesh := mi.mesh.duplicate() as Mesh
		var mesh_height: float = maxf(batched_mesh.get_aabb().size.y, 1.0)
		for surf_idx in range(batched_mesh.get_surface_count()):
			var surf_mat := mi.mesh.surface_get_material(surf_idx)
			if surf_mat is StandardMaterial3D:
				var std_mat := surf_mat as StandardMaterial3D
				var is_cutout := std_mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				if std_mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and not is_cutout:
					continue
				var arrays := batched_mesh.surface_get_arrays(surf_idx)
				var has_uv2 := arrays.size() > Mesh.ARRAY_TEX_UV2 and arrays[Mesh.ARRAY_TEX_UV2] is PackedVector2Array and not (arrays[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).is_empty()
				var has_col := arrays.size() > Mesh.ARRAY_COLOR and arrays[Mesh.ARRAY_COLOR] is PackedColorArray and not (arrays[Mesh.ARRAY_COLOR] as PackedColorArray).is_empty()
				var smat := _get_or_create_wind_material(std_mat, sway, flutter, maxf(height_scale, mesh_height), is_cutout, has_uv2, has_col)
				batched_mesh.surface_set_material(surf_idx, smat)
		out.append({"mesh": batched_mesh, "local_xf": local_xf})
	temp.free()
	return out


func _compute_relative_transform(node: Node3D, ancestor: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _collect_mesh_instances(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_mesh_instances(child, out)


func _get_or_create_wind_material(
	sm: StandardMaterial3D,
	sway: float,
	flutter: float,
	height_scale: float,
	is_cutout: bool = false,
	has_uv2: bool = false,
	has_col: bool = false
) -> ShaderMaterial:
	var key := "%d_%s_%s_%d_%d_%d" % [sm.get_instance_id(), str(sway), str(height_scale), int(is_cutout), int(has_uv2), int(has_col)]
	if _shared_wind_materials.has(key):
		return _shared_wind_materials[key] as ShaderMaterial

	var mat := ShaderMaterial.new()
	mat.shader = CUTOUT_WIND_SHADER if is_cutout else OPAQUE_WIND_SHADER
	mat.set_shader_parameter("albedo_color", sm.albedo_color)
	if sm.albedo_texture != null:
		mat.set_shader_parameter("albedo_texture", sm.albedo_texture)
	if is_cutout:
		mat.set_shader_parameter("alpha_scissor_threshold", sm.alpha_scissor_threshold)
	mat.set_shader_parameter("metallic", sm.metallic)
	mat.set_shader_parameter("specular", sm.metallic_specular)
	if sm.metallic_texture != null:
		mat.set_shader_parameter("metallic_texture", sm.metallic_texture)
	mat.set_shader_parameter("roughness", sm.roughness)
	if sm.roughness_texture != null:
		mat.set_shader_parameter("roughness_texture", sm.roughness_texture)
	var has_normal := sm.normal_enabled and sm.normal_texture != null
	mat.set_shader_parameter("use_normal_map", has_normal)
	if sm.normal_texture != null:
		mat.set_shader_parameter("normal_texture", sm.normal_texture)
	mat.set_shader_parameter("normal_scale", sm.normal_scale)
	mat.set_shader_parameter("uv1_scale", sm.uv1_scale)
	mat.set_shader_parameter("uv1_offset", sm.uv1_offset)

	var is_bark := sm.resource_name.to_lower().contains("bark")
	var is_foliage := (not is_bark) and (is_cutout or sm.resource_name.to_lower().contains("foliage"))
	mat.set_shader_parameter("wind_sway_amount", sway)
	mat.set_shader_parameter("wind_leaf_flutter", (0.025 if has_uv2 else 0.0) if is_bark else flutter)
	mat.set_shader_parameter("wind_height_scale", height_scale)
	mat.set_shader_parameter("use_vertex_wind_weights", has_uv2)
	mat.set_shader_parameter("use_vertex_ao", has_col)
	mat.set_shader_parameter("is_foliage_surface", is_foliage)
	mat.set_shader_parameter("interaction_scale", 0.85)
	mat.set_shader_parameter("snow_receptivity", 1.0)
	mat.set_shader_parameter("backlight_strength", 0.30 if is_foliage else 0.0)
	_shared_wind_materials[key] = mat
	return mat


func _process(delta: float) -> void:
	_time += delta
	var u: float = fposmod(_time / CYCLE_DURATION, 1.0)
	_update_camera_pose(u)


func _update_camera_pose(u: float) -> void:
	if _camera_pivot == null or _camera == null or _pos_curve == null or _look_curve == null:
		return
	var wrapped_u: float = fposmod(u, 1.0)
	var pos: Vector3 = _pos_curve.sample_baked(wrapped_u * _curve_total_len, false)
	var look_len: float = maxf(_look_curve.get_baked_length(), 0.001)
	var target: Vector3 = _look_curve.sample_baked(wrapped_u * look_len, false)

	# Gentle organic floating glide breath
	pos.y += sin(_time * 0.55) * 0.08
	_camera_pivot.position = pos
	var forward: Vector3 = target - pos
	if forward.length_squared() > 0.01:
		_camera_pivot.basis = Basis.looking_at(forward.normalized(), Vector3.UP)
	_camera.rotation = Vector3.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if _transitioning:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_on_quit_pressed()
			get_viewport().set_input_as_handled()


func _configure_menu_buttons() -> void:
	var btns: Array[Button] = [_play_btn, _open_world_btn, _quit_btn]
	for b in btns:
		if b != null:
			b.pivot_offset = b.size * 0.5
			b.resized.connect(func() -> void:
				b.pivot_offset = b.size * 0.5
			)
			b.mouse_entered.connect(func() -> void: _on_btn_hover(b, true))
			b.mouse_exited.connect(func() -> void: _on_btn_hover(b, false))
			b.focus_entered.connect(func() -> void: _on_btn_hover(b, true))
			b.focus_exited.connect(func() -> void: _on_btn_hover(b, false))

	if _open_world_btn != null:
		var fw_enabled: bool = false
		var loader: Node = get_node_or_null("/root/SceneLoader")
		if loader != null and loader.has_method("get_world_info"):
			var fw_info: Dictionary = loader.call("get_world_info", "free_world")
			fw_enabled = bool(fw_info.get("enabled", false))
		_open_world_btn.disabled = not fw_enabled
		_open_world_btn.text = "◆  MUNDO LIBRE  —  Tierras de Argentum  ◆" if fw_enabled else "◇  MUNDO LIBRE  (Próximamente)  ◇"
		_open_world_btn.pressed.connect(_on_open_world_pressed)

	if _play_btn != null:
		_play_btn.pressed.connect(_on_play_pressed)
		_play_btn.grab_focus()

	if _quit_btn != null:
		_quit_btn.pressed.connect(_on_quit_pressed)

	_suppress_initial_focus_sfx = false


func _on_btn_hover(btn: Button, active: bool) -> void:
	if btn == null or btn.disabled or _transitioning:
		return
	var tw := create_tween().set_parallel(true)
	tw.tween_property(btn, "scale", Vector2.ONE * (1.028 if active else 1.0), 0.14).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(btn, "modulate", Color(1.06, 1.04, 1.0, 1.0) if active else Color.WHITE, 0.14)
	if active and not _suppress_initial_focus_sfx and _hover_audio != null:
		_hover_audio.pitch_scale = randf_range(0.96, 1.05)
		_hover_audio.play()


func _play_click_sfx() -> void:
	if _click_audio != null:
		_click_audio.pitch_scale = randf_range(0.97, 1.03)
		_click_audio.play()


func _on_play_pressed() -> void:
	_play_click_sfx()
	_start_world_transition("wave_mode")


func _on_open_world_pressed() -> void:
	_play_click_sfx()
	_start_world_transition("free_world")


func _on_quit_pressed() -> void:
	if _transitioning:
		return
	_play_click_sfx()
	get_tree().quit()


func _start_world_transition(world_id: String) -> void:
	if _transitioning:
		return
	_transitioning = true

	if _play_btn != null:
		_play_btn.disabled = true
	if _open_world_btn != null:
		_open_world_btn.disabled = true
	if _quit_btn != null:
		_quit_btn.disabled = true

	if _ambient_wind != null:
		_ambient_wind.stop()

	_trigger_scene_load(world_id)


func _trigger_scene_load(world_id: String) -> void:
	var loader: Node = get_node_or_null("/root/SceneLoader")
	if loader != null and loader.has_method("load_world"):
		var ok: bool = bool(loader.call("load_world", world_id))
		if not ok:
			_transitioning = false
			if _play_btn != null:
				_play_btn.disabled = false
			if _quit_btn != null:
				_quit_btn.disabled = false
			if _fade_overlay != null:
				_fade_overlay.color.a = 0.0
	else:
		push_error("SceneLoader autoload not found.")
		_transitioning = false
