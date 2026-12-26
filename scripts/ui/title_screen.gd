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
	]
	for spec in hero_rocks:
		var pos: Vector3 = spec["pos"]
		if _min_dist_to_camera_path(Vector2(pos.x, pos.z)) >= MIN_ROCK_CLEARANCE:
			_spawn_prop(woodland_root, ROCK_SCENES[int(spec["idx"])], pos, float(spec["scale"]), rng.randf_range(0.0, TAU))

	# 4. Lush ground flora (bushes, daisies, red/brown mushrooms, cattails) around fountain & trail
	for i in range(44):
		var ang: float = rng.randf_range(0.0, TAU)
		var rad: float = rng.randf_range(4.2, 22.0)
		var pos := Vector3(cos(ang) * rad, 0.0, sin(ang) * rad + 2.5)
		if pos.distance_to(Vector3.ZERO) < 4.0:
			continue
		if _min_dist_to_camera_path(Vector2(pos.x, pos.z)) < 1.85:
			continue
		var fi: int = rng.randi_range(0, FLORA_SCENES.size() - 1)
		var sc: float = rng.randf_range(0.85, 1.32) if fi == 0 else rng.randf_range(0.9, 1.25)
		_spawn_prop(woodland_root, FLORA_SCENES[fi], pos, sc, rng.randf_range(0.0, TAU))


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
