class_name WeatherSystem
extends Node3D
## Dynamic weather & unified wind controller for the clearing, trees, bushes, foliage, and lagoon.
## Cycles smoothly between Sunny Breeze, Windy Overcast, Light Rain, and Thunderstorm.
## Press [V] during gameplay to cycle weather immediately.

signal weather_changed(state_name: String, state_index: int)

enum WeatherState {
	CLEAR_BREEZE = 0,
	WINDY_OVERCAST = 1,
	LIGHT_RAIN = 2,
	STORM = 3,
	SNOWFALL = 4,
}

const OPAQUE_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind.gdshader")
const CUTOUT_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind_cutout.gdshader")
const RAIN_AUDIO_STREAM: AudioStream = preload("res://assets/audio/ambient_rain.wav")
const THUNDER_AUDIO_STREAM: AudioStream = preload("res://assets/audio/ambient_thunder.wav")

const PRESETS: Array[Dictionary] = [
	{
		"name": "Sunny Breeze",
		"duration_min": 65.0,
		"duration_max": 95.0,
		"sun_energy": 1.12,
		"sun_color": Color(1.0, 0.88, 0.72),
		"sky_top": Color(0.14, 0.30, 0.58),
		"sky_horizon": Color(0.72, 0.68, 0.60),
		"fog_begin": 22.0,
		"fog_end": 70.0,
		"fog_density": 0.86,
		"fog_color": Color(0.48, 0.56, 0.60),
		"wind_strength": 0.38,
		"wind_speed": 1.30,
		"cloud_coverage": 0.34,
		"cloud_darkness": 0.0,
		"rain": 0.0,
		"snow": 0.0,
		"rain_db": -60.0,
		"wind_db": -10.0,
		"bird_db": -10.0,
		"leaf_ratio": 0.25,
	},
	{
		"name": "Windy Overcast",
		"duration_min": 50.0,
		"duration_max": 75.0,
		"sun_energy": 0.72,
		"sun_color": Color(0.84, 0.88, 0.94),
		"sky_top": Color(0.21, 0.27, 0.35),
		"sky_horizon": Color(0.56, 0.60, 0.63),
		"fog_begin": 19.0,
		"fog_end": 60.0,
		"fog_density": 0.90,
		"fog_color": Color(0.44, 0.49, 0.53),
		"wind_strength": 0.88,
		"wind_speed": 2.05,
		"cloud_coverage": 0.74,
		"cloud_darkness": 0.42,
		"rain": 0.0,
		"snow": 0.0,
		"rain_db": -60.0,
		"wind_db": -5.5,
		"bird_db": -16.0,
		"leaf_ratio": 0.95,
	},
	{
		"name": "Light Rain",
		"duration_min": 50.0,
		"duration_max": 75.0,
		"sun_energy": 0.52,
		"sun_color": Color(0.74, 0.80, 0.88),
		"sky_top": Color(0.16, 0.21, 0.28),
		"sky_horizon": Color(0.44, 0.48, 0.52),
		"fog_begin": 16.0,
		"fog_end": 54.0,
		"fog_density": 0.93,
		"fog_color": Color(0.36, 0.41, 0.46),
		"wind_strength": 0.68,
		"wind_speed": 1.75,
		"cloud_coverage": 0.86,
		"cloud_darkness": 0.66,
		"rain": 0.62,
		"snow": 0.0,
		"rain_db": -11.0,
		"wind_db": -7.0,
		"bird_db": -28.0,
		"leaf_ratio": 0.55,
	},
	{
		"name": "Thunderstorm",
		"duration_min": 40.0,
		"duration_max": 60.0,
		"sun_energy": 0.34,
		"sun_color": Color(0.62, 0.70, 0.84),
		"sky_top": Color(0.09, 0.13, 0.19),
		"sky_horizon": Color(0.28, 0.32, 0.38),
		"fog_begin": 13.0,
		"fog_end": 46.0,
		"fog_density": 0.96,
		"fog_color": Color(0.24, 0.28, 0.34),
		"wind_strength": 1.28,
		"wind_speed": 2.65,
		"cloud_coverage": 0.95,
		"cloud_darkness": 0.92,
		"rain": 1.0,
		"snow": 0.0,
		"rain_db": -5.0,
		"wind_db": -3.0,
		"bird_db": -42.0,
		"leaf_ratio": 1.0,
	},
	{
		"name": "Snowfall",
		"duration_min": 55.0,
		"duration_max": 85.0,
		"sun_energy": 0.68,
		"sun_color": Color(0.84, 0.90, 0.98),
		"sky_top": Color(0.32, 0.39, 0.48),
		"sky_horizon": Color(0.72, 0.77, 0.84),
		"fog_begin": 15.0,
		"fog_end": 50.0,
		"fog_density": 0.92,
		"fog_color": Color(0.68, 0.74, 0.82),
		"wind_strength": 0.52,
		"wind_speed": 1.45,
		"cloud_coverage": 0.88,
		"cloud_darkness": 0.24,
		"rain": 0.0,
		"snow": 1.0,
		"rain_db": -60.0,
		"wind_db": -8.0,
		"bird_db": -32.0,
		"leaf_ratio": 0.14,
	},
]

@export var auto_cycle: bool = true
@export var start_state: WeatherState = WeatherState.CLEAR_BREEZE
@export var transition_speed: float = 0.14

var current_state: int = WeatherState.CLEAR_BREEZE
var current_wind_dir: Vector2 = Vector2(0.82, 0.57).normalized()
var current_wind_strength: float = 0.38
var current_wind_speed: float = 1.30
var current_cloud_coverage: float = 0.34
var current_cloud_darkness: float = 0.0
var current_rain: float = 0.0
var current_wetness: float = 0.0
var current_snow: float = 0.0
var current_snow_accumulation: float = 0.0

var _target_speed: float = 0.14
var _state_timer: float = 75.0
var _time_acc: float = 0.0
var _lightning_timer: float = 9.0
var _lightning_flash: float = 0.0
var _thunder_delay: float = -1.0

var _cur_sun_energy: float = 1.12
var _cur_sun_color: Color = Color(1.0, 0.88, 0.72)
var _cur_sky_top: Color = Color(0.14, 0.30, 0.58)
var _cur_sky_horizon: Color = Color(0.72, 0.68, 0.60)
var _cur_fog_begin: float = 16.0
var _cur_fog_end: float = 54.0
var _cur_fog_density: float = 0.86
var _cur_fog_color: Color = Color(0.48, 0.56, 0.60)
var _cur_rain_db: float = -60.0
var _cur_wind_db: float = -10.0
var _cur_bird_db: float = -10.0
var _cur_leaf_ratio: float = 0.25

var _rng := RandomNumberGenerator.new()
var _sun: DirectionalLight3D = null
var _env: Environment = null
var _sky_mat: ProceduralSkyMaterial = null
var _sky_shader_mat: ShaderMaterial = null
var _wind_audio: AudioStreamPlayer = null
var _birds_audio: AudioStreamPlayer = null
var _rain_audio: AudioStreamPlayer = null
var _thunder_audio: AudioStreamPlayer = null
var _weather_label: Label = null
var _player: Node3D = null
var _class_selector: Control = null

var _wind_materials: Array[ShaderMaterial] = []
var _shared_convert_cache: Dictionary = {}
var _rain_particles: GPUParticles3D = null
var _rain_process: ParticleProcessMaterial = null
var _snow_particles: GPUParticles3D = null
var _snow_process: ParticleProcessMaterial = null
var _leaf_particles: GPUParticles3D = null
var _leaf_process: ParticleProcessMaterial = null
var _indoor_muffle: float = 0.0
var _ominous_sky_factor: float = 0.0
var _last_applied_cloud_cov: float = -1.0
var _last_applied_cloud_dark: float = -1.0
var _last_applied_rain: float = -1.0
var _last_applied_wetness: float = -1.0
var _last_applied_snow: float = -1.0
var _last_applied_snow_acc: float = -1.0
var _last_applied_flash: float = -1.0
var _sky_update_accum: float = 0.25
var _last_sky_top: Color = Color(-1.0, -1.0, -1.0)
var _last_sky_horizon: Color = Color(-1.0, -1.0, -1.0)
var _last_fog_color: Color = Color(-1.0, -1.0, -1.0)
var _last_fog_begin: float = -1.0
var _last_fog_end: float = -1.0
var _last_fog_density: float = -1.0
var _sky_dirty: bool = true


func _ready() -> void:
	_rng.randomize()
	current_state = int(start_state)
	_build_audio()
	_build_particles()
	call_deferred("_bind_scene_references")


func _bind_scene_references() -> void:
	var root := get_parent()
	if root == null:
		return

	_sun = root.get_node_or_null("Sun") as DirectionalLight3D
	var world_env := root.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env != null and world_env.environment != null:
		_env = world_env.environment
		if _env.sky != null:
			if _env.sky.sky_material is ShaderMaterial:
				_sky_shader_mat = _env.sky.sky_material as ShaderMaterial
			elif _env.sky.sky_material is ProceduralSkyMaterial:
				_sky_mat = _env.sky.sky_material as ProceduralSkyMaterial

	_wind_audio = root.get_node_or_null("AmbientWind") as AudioStreamPlayer
	_birds_audio = root.get_node_or_null("AmbientBirds") as AudioStreamPlayer
	_weather_label = root.get_node_or_null("ControlsHUD/CombatPanel/VBoxContainer/WeatherLabel") as Label
	_class_selector = root.get_node_or_null("ControlsHUD/ClassSelectorOverlay") as Control
	_player = get_tree().get_first_node_in_group("player") as Node3D

	_collect_wind_materials(root)
	set_weather(current_state, true)


func _collect_wind_materials(root: Node) -> void:
	_wind_materials.clear()
	_shared_convert_cache.clear()
	var seen: Dictionary = {}

	var env_node := root.get_node_or_null("Environment")
	if env_node != null:
		for child in env_node.get_children():
			if child.name.begins_with("Bush_"):
				_convert_subtree_to_wind(child, 0.14, 0.045, 0.85, seen)


func _convert_subtree_to_wind(node: Node, sway: float, flutter: float, height_scale: float, seen: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.material_override == null:
			for surf_idx in mi.mesh.get_surface_count():
				var active_mat := mi.get_active_material(surf_idx)
				if not (active_mat is StandardMaterial3D):
					continue
				var std_mat := active_mat as StandardMaterial3D
				var is_cutout := std_mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				if std_mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and not is_cutout:
					continue

				var arrays := mi.mesh.surface_get_arrays(surf_idx)
				var has_uv2 := arrays.size() > Mesh.ARRAY_TEX_UV2 and arrays[Mesh.ARRAY_TEX_UV2] is PackedVector2Array and not (arrays[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).is_empty()
				var has_col := arrays.size() > Mesh.ARRAY_COLOR and arrays[Mesh.ARRAY_COLOR] is PackedColorArray and not (arrays[Mesh.ARRAY_COLOR] as PackedColorArray).is_empty()
				var key := "%d_%s_%s_%d_%d_%d" % [std_mat.get_instance_id(), str(sway), str(height_scale), int(is_cutout), int(has_uv2), int(has_col)]
				var smat: ShaderMaterial
				if _shared_convert_cache.has(key):
					smat = _shared_convert_cache[key] as ShaderMaterial
				else:
					smat = _build_wind_material_from_std(std_mat, sway, flutter, height_scale, is_cutout, has_uv2, has_col)
					_shared_convert_cache[key] = smat
				mi.set_surface_override_material(surf_idx, smat)
				if not seen.has(smat):
					seen[smat] = true
					_wind_materials.append(smat)

	for child in node.get_children():
		_convert_subtree_to_wind(child, sway, flutter, height_scale, seen)


func _build_wind_material_from_std(
	sm: StandardMaterial3D,
	sway: float,
	flutter: float,
	height_scale: float,
	is_cutout: bool = false,
	has_uv2: bool = false,
	has_col: bool = false
) -> ShaderMaterial:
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
	mat.set_shader_parameter("wind_leaf_flutter", 0.0 if is_bark else flutter)
	mat.set_shader_parameter("wind_height_scale", height_scale)
	mat.set_shader_parameter("use_vertex_wind_weights", has_uv2)
	mat.set_shader_parameter("use_vertex_ao", has_col)
	mat.set_shader_parameter("is_foliage_surface", is_foliage)
	mat.set_shader_parameter("interaction_scale", 1.0)
	mat.set_shader_parameter("snow_receptivity", 1.0)
	mat.set_shader_parameter("backlight_strength", 0.34 if is_foliage else 0.0)
	return mat


func _build_audio() -> void:
	_rain_audio = AudioStreamPlayer.new()
	_rain_audio.name = "RainAudio"
	var rain_stream: AudioStream = RAIN_AUDIO_STREAM
	if rain_stream is AudioStreamWAV:
		var wav := rain_stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
	_rain_audio.stream = RAIN_AUDIO_STREAM
	_rain_audio.volume_db = -60.0
	add_child(_rain_audio)
	_rain_audio.finished.connect(func():
		if current_rain > 0.02 and _rain_audio != null:
			_rain_audio.play()
	)

	_thunder_audio = AudioStreamPlayer.new()
	_thunder_audio.name = "ThunderAudio"
	_thunder_audio.stream = THUNDER_AUDIO_STREAM
	_thunder_audio.volume_db = -2.0
	add_child(_thunder_audio)


func _build_particles() -> void:
	# Elongated translucent rain streak mesh
	var rain_quad := QuadMesh.new()
	rain_quad.size = Vector2(0.022, 0.52)
	var rain_mat := StandardMaterial3D.new()
	rain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rain_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	rain_mat.albedo_color = Color(0.76, 0.85, 0.96, 0.44)
	rain_quad.material = rain_mat

	_rain_process = ParticleProcessMaterial.new()
	_rain_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_process.emission_box_extents = Vector3(13.0, 0.5, 13.0)
	_rain_process.direction = Vector3(0.18, -1.0, 0.12)
	_rain_process.spread = 4.0
	_rain_process.initial_velocity_min = 14.0
	_rain_process.initial_velocity_max = 18.0
	_rain_process.gravity = Vector3(0.0, -9.8, 0.0)
	_rain_process.scale_min = 0.85
	_rain_process.scale_max = 1.25
	_rain_process.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT

	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "RainParticles"
	_rain_particles.amount = 1400
	_rain_particles.lifetime = 0.92
	_rain_particles.preprocess = 0.4
	_rain_particles.collision_base_size = 0.08
	_rain_particles.visibility_aabb = AABB(Vector3(-18.0, -14.0, -18.0), Vector3(36.0, 18.0, 36.0))
	_rain_particles.process_material = _rain_process
	_rain_particles.draw_pass_1 = rain_quad
	_rain_particles.emitting = false
	_rain_particles.position = Vector3(0.0, 12.0, 0.0)
	add_child(_rain_particles)

	# Soft drifting snowfall particles (active only during Snowfall preset)
	var snow_quad := QuadMesh.new()
	snow_quad.size = Vector2(0.095, 0.095)
	var snow_mat := StandardMaterial3D.new()
	snow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	snow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	snow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	snow_mat.albedo_color = Color(0.94, 0.97, 1.0, 0.85)
	var snow_grad := Gradient.new()
	snow_grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	snow_grad.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 1.0), Color(0.95, 0.98, 1.0, 0.85), Color(1.0, 1.0, 1.0, 0.0)])
	var snow_tex := GradientTexture2D.new()
	snow_tex.width = 32
	snow_tex.height = 32
	snow_tex.fill = GradientTexture2D.FILL_RADIAL
	snow_tex.fill_from = Vector2(0.5, 0.5)
	snow_tex.fill_to = Vector2(0.5, 0.0)
	snow_tex.gradient = snow_grad
	snow_mat.albedo_texture = snow_tex
	snow_quad.material = snow_mat

	_snow_process = ParticleProcessMaterial.new()
	_snow_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_snow_process.emission_box_extents = Vector3(16.0, 0.8, 16.0)
	_snow_process.direction = Vector3(0.22, -1.0, 0.14)
	_snow_process.spread = 22.0
	_snow_process.initial_velocity_min = 1.2
	_snow_process.initial_velocity_max = 2.4
	_snow_process.gravity = Vector3(0.0, -1.35, 0.0)
	_snow_process.scale_min = 0.65
	_snow_process.scale_max = 1.45
	_snow_process.turbulence_enabled = true
	_snow_process.turbulence_noise_strength = 1.25
	_snow_process.turbulence_noise_scale = 2.5
	_snow_process.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT

	_snow_particles = GPUParticles3D.new()
	_snow_particles.name = "SnowParticles"
	_snow_particles.amount = 720
	_snow_particles.lifetime = 5.2
	_snow_particles.preprocess = 1.2
	_snow_particles.collision_base_size = 0.06
	_snow_particles.visibility_aabb = AABB(Vector3(-22.0, -16.0, -22.0), Vector3(44.0, 20.0, 44.0))
	_snow_particles.process_material = _snow_process
	_snow_particles.draw_pass_1 = snow_quad
	_snow_particles.emitting = false
	_snow_particles.position = Vector3(0.0, 11.5, 0.0)
	add_child(_snow_particles)

	# Tumbling wind-blown woodland leaves
	var leaf_quad := QuadMesh.new()
	leaf_quad.size = Vector2(0.11, 0.07)
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	leaf_mat.vertex_color_use_as_albedo = true
	leaf_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	leaf_mat.roughness = 0.72
	leaf_quad.material = leaf_mat

	_leaf_process = ParticleProcessMaterial.new()
	_leaf_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_leaf_process.emission_box_extents = Vector3(17.0, 3.0, 17.0)
	_leaf_process.direction = Vector3(0.82, -0.25, 0.57)
	_leaf_process.spread = 28.0
	_leaf_process.initial_velocity_min = 1.2
	_leaf_process.initial_velocity_max = 2.8
	_leaf_process.gravity = Vector3(0.0, -0.85, 0.0)
	_leaf_process.angular_velocity_min = -180.0
	_leaf_process.angular_velocity_max = 180.0
	_leaf_process.turbulence_enabled = true
	_leaf_process.turbulence_noise_strength = 1.4
	_leaf_process.turbulence_noise_scale = 2.2
	_leaf_process.color = Color(0.46, 0.54, 0.20, 1.0)
	_leaf_process.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT

	_leaf_particles = GPUParticles3D.new()
	_leaf_particles.name = "WindLeavesParticles"
	_leaf_particles.amount = 90
	_leaf_particles.lifetime = 5.5
	_leaf_particles.amount_ratio = 0.25
	_leaf_particles.collision_base_size = 0.08
	_leaf_particles.visibility_aabb = AABB(Vector3(-24.0, -8.0, -24.0), Vector3(48.0, 16.0, 48.0))
	_leaf_particles.process_material = _leaf_process
	_leaf_particles.draw_pass_1 = leaf_quad
	_leaf_particles.position = Vector3(0.0, 4.5, 0.0)
	add_child(_leaf_particles)


func set_ominous_sky_factor(value: float) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	if absf(clamped - _ominous_sky_factor) >= 0.015:
		_ominous_sky_factor = clamped
		_sky_dirty = true


func get_wind_material_count() -> int:
	return _wind_materials.size()


func get_weather_name() -> String:
	return String(PRESETS[current_state]["name"])


func set_weather(state_index: int, immediate: bool = false) -> void:
	current_state = wrapi(state_index, 0, PRESETS.size())
	var p: Dictionary = PRESETS[current_state]
	_state_timer = _rng.randf_range(float(p["duration_min"]), float(p["duration_max"]))
	_target_speed = transition_speed if not immediate else 10.0

	_sky_dirty = true
	if immediate:
		_cur_sun_energy = float(p["sun_energy"])
		_cur_sun_color = p["sun_color"]
		_cur_sky_top = p["sky_top"]
		_cur_sky_horizon = p["sky_horizon"]
		_cur_fog_begin = float(p["fog_begin"])
		_cur_fog_end = float(p["fog_end"])
		_cur_fog_density = float(p["fog_density"])
		_cur_fog_color = p["fog_color"]
		current_wind_strength = float(p["wind_strength"])
		current_wind_speed = float(p["wind_speed"])
		current_cloud_coverage = float(p["cloud_coverage"])
		current_cloud_darkness = float(p["cloud_darkness"])
		current_rain = float(p["rain"])
		current_wetness = clampf(current_rain * 1.15, 0.0, 1.0)
		current_snow = float(p.get("snow", 0.0))
		current_snow_accumulation = clampf(current_snow * 0.92, 0.0, 1.0)
		_cur_rain_db = float(p["rain_db"])
		_cur_wind_db = float(p["wind_db"])
		_cur_bird_db = float(p["bird_db"])
		_cur_leaf_ratio = float(p["leaf_ratio"])
		_sky_update_accum = 0.25
		_apply_all(0.0)

	if _weather_label != null:
		_weather_label.text = "Weather: %s" % String(p["name"])
	if current_state == WeatherState.STORM:
		_lightning_timer = _rng.randf_range(4.5, 11.0)
	weather_changed.emit(String(p["name"]), current_state)


func cycle_weather() -> void:
	set_weather(current_state + 1, false)
	_target_speed = 0.45


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		if _class_selector != null and _class_selector.visible:
			return
		cycle_weather()


func _process(delta: float) -> void:
	_time_acc += delta
	if auto_cycle:
		_state_timer -= delta
		if _state_timer <= 0.0:
			var next_idx: int = (current_state + _rng.randi_range(1, PRESETS.size() - 1)) % PRESETS.size()
			set_weather(next_idx, false)

	var p: Dictionary = PRESETS[current_state]
	var k: float = clampf(_target_speed * delta, 0.0, 1.0)

	_cur_sun_energy = lerpf(_cur_sun_energy, float(p["sun_energy"]), k)
	_cur_sun_color = _cur_sun_color.lerp(p["sun_color"], k)
	_cur_sky_top = _cur_sky_top.lerp(p["sky_top"], k)
	_cur_sky_horizon = _cur_sky_horizon.lerp(p["sky_horizon"], k)
	_cur_fog_begin = lerpf(_cur_fog_begin, float(p["fog_begin"]), k)
	_cur_fog_end = lerpf(_cur_fog_end, float(p["fog_end"]), k)
	_cur_fog_density = lerpf(_cur_fog_density, float(p["fog_density"]), k)
	_cur_fog_color = _cur_fog_color.lerp(p["fog_color"], k)
	current_wind_strength = lerpf(current_wind_strength, float(p["wind_strength"]), k)
	current_wind_speed = lerpf(current_wind_speed, float(p["wind_speed"]), k)
	current_cloud_coverage = lerpf(current_cloud_coverage, float(p["cloud_coverage"]), k)
	current_cloud_darkness = lerpf(current_cloud_darkness, float(p["cloud_darkness"]), k)
	current_rain = lerpf(current_rain, float(p["rain"]), k)
	var manual_fast := 1.8 if _target_speed > 0.25 else 1.0
	if current_rain > 0.05:
		var target_wet := clampf(current_rain * 1.15, 0.0, 1.0)
		current_wetness = move_toward(current_wetness, target_wet, (0.055 + current_rain * 0.075) * manual_fast * delta)
	else:
		current_wetness = move_toward(current_wetness, 0.0, 0.03 * (2.5 if _target_speed > 0.25 else 1.0) * delta)
	current_snow = lerpf(current_snow, float(p.get("snow", 0.0)), k)
	if current_snow > 0.05:
		var target_snow := clampf(current_snow * 1.05, 0.0, 1.0)
		current_snow_accumulation = move_toward(current_snow_accumulation, target_snow, (0.042 + current_snow * 0.065) * manual_fast * delta)
	else:
		var melt_mult := 2.8 if current_rain > 0.2 else (2.4 if _target_speed > 0.25 else 1.0)
		current_snow_accumulation = move_toward(current_snow_accumulation, 0.0, 0.025 * melt_mult * delta)
	_cur_rain_db = lerpf(_cur_rain_db, float(p["rain_db"]), k)
	_cur_wind_db = lerpf(_cur_wind_db, float(p["wind_db"]), k)
	_cur_bird_db = lerpf(_cur_bird_db, float(p["bird_db"]), k)
	_cur_leaf_ratio = lerpf(_cur_leaf_ratio, float(p["leaf_ratio"]), k)

	# Lightning & delayed rolling thunder during Thunderstorm
	if current_state == WeatherState.STORM and current_rain > 0.55:
		_lightning_timer -= delta
		if _lightning_timer <= 0.0:
			_lightning_flash = 1.0
			_thunder_delay = _rng.randf_range(0.45, 1.25)
			_lightning_timer = _rng.randf_range(6.5, 15.0)
	if _lightning_flash > 0.0:
		_lightning_flash = maxf(0.0, _lightning_flash - delta * 3.8)
	if _thunder_delay >= 0.0:
		_thunder_delay -= delta
		if _thunder_delay < 0.0 and _thunder_audio != null:
			_thunder_audio.pitch_scale = _rng.randf_range(0.88, 1.12)
			_thunder_audio.play()

	_apply_all(delta)


func _apply_all(delta: float) -> void:
	# Organic drifting wind heading + gust modulation
	var heading: float = 0.60 + sin(_time_acc * 0.09) * 0.35 + cos(_time_acc * 0.04) * 0.18
	current_wind_dir = Vector2(cos(heading), sin(heading)).normalized()
	var gust_mod: float = 1.0 + sin(_time_acc * 0.55) * 0.16 + sin(_time_acc * 1.27) * 0.09
	var live_wind_strength: float = current_wind_strength * gust_mod

	if _sun != null:
		_sun.light_energy = _cur_sun_energy + _lightning_flash * 1.85
		_sun.light_color = _cur_sun_color.lerp(Color(0.86, 0.93, 1.0), _lightning_flash * 0.85)

	_sky_update_accum += delta
	var flash_active := _lightning_flash > 0.001
	var target_sky_top := _cur_sky_top.lerp(Color(0.24, 0.09, 0.07, 1.0), _ominous_sky_factor).lerp(Color(0.55, 0.64, 0.78), _lightning_flash * 0.55)
	var target_sky_horizon := _cur_sky_horizon.lerp(Color(0.82, 0.34, 0.14, 1.0), _ominous_sky_factor).lerp(Color(0.76, 0.84, 0.94), _lightning_flash * 0.55)
	var target_fog_color := _cur_fog_color.lerp(Color(0.62, 0.34, 0.22, 1.0), _ominous_sky_factor * 0.85)

	if (_sky_shader_mat != null or _sky_mat != null) and (flash_active or _sky_dirty or _sky_update_accum >= 0.25):
		if flash_active or _sky_dirty or _color_diff(target_sky_top, _last_sky_top) > 0.003 or _color_diff(target_sky_horizon, _last_sky_horizon) > 0.003:
			if _sky_shader_mat != null:
				_sky_shader_mat.set_shader_parameter("sky_top_color", target_sky_top)
				_sky_shader_mat.set_shader_parameter("sky_horizon_color", target_sky_horizon)
				if _sun != null:
					_sky_shader_mat.set_shader_parameter("sun_tint", _sun.light_color)
			elif _sky_mat != null:
				_sky_mat.sky_top_color = target_sky_top
				_sky_mat.sky_horizon_color = target_sky_horizon
			_last_sky_top = target_sky_top
			_last_sky_horizon = target_sky_horizon
		if _sky_update_accum >= 0.25:
			_sky_update_accum = 0.0
		_sky_dirty = false

	if _env != null:
		if absf(_cur_fog_begin - _last_fog_begin) > 0.02:
			_env.fog_depth_begin = _cur_fog_begin
			_last_fog_begin = _cur_fog_begin
		if absf(_cur_fog_end - _last_fog_end) > 0.02:
			_env.fog_depth_end = _cur_fog_end
			_last_fog_end = _cur_fog_end
		if absf(_cur_fog_density - _last_fog_density) > 0.002:
			_env.fog_density = _cur_fog_density
			_last_fog_density = _cur_fog_density
		if _color_diff(target_fog_color, _last_fog_color) > 0.003:
			_env.fog_light_color = target_fog_color
			_last_fog_color = target_fog_color

	RenderingServer.global_shader_parameter_set(&"wind_direction", current_wind_dir)
	RenderingServer.global_shader_parameter_set(&"wind_strength", live_wind_strength)
	RenderingServer.global_shader_parameter_set(&"wind_speed", current_wind_speed)

	if absf(current_cloud_coverage - _last_applied_cloud_cov) > 0.0005:
		RenderingServer.global_shader_parameter_set(&"cloud_coverage", current_cloud_coverage)
		_last_applied_cloud_cov = current_cloud_coverage
	if absf(current_cloud_darkness - _last_applied_cloud_dark) > 0.0005:
		RenderingServer.global_shader_parameter_set(&"cloud_darkness", current_cloud_darkness)
		_last_applied_cloud_dark = current_cloud_darkness
	if absf(current_rain - _last_applied_rain) > 0.0005:
		RenderingServer.global_shader_parameter_set(&"rain_intensity", current_rain)
		_last_applied_rain = current_rain
	if absf(current_wetness - _last_applied_wetness) > 0.0005:
		RenderingServer.global_shader_parameter_set(&"rain_wetness", current_wetness)
		_last_applied_wetness = current_wetness
	if absf(current_snow - _last_applied_snow) > 0.0005:
		RenderingServer.global_shader_parameter_set(&"snow_intensity", current_snow)
		_last_applied_snow = current_snow
	if absf(current_snow_accumulation - _last_applied_snow_acc) > 0.0005:
		RenderingServer.global_shader_parameter_set(&"snow_accumulation", current_snow_accumulation)
		_last_applied_snow_acc = current_snow_accumulation
	if absf(_lightning_flash - _last_applied_flash) > 0.0005:
		RenderingServer.global_shader_parameter_set(&"lightning_flash", _lightning_flash)
		_last_applied_flash = _lightning_flash

	if _rain_particles != null and _rain_process != null:
		if _player != null and is_instance_valid(_player):
			_rain_particles.global_position = Vector3(_player.global_position.x, 12.0, _player.global_position.z)
		var is_raining := current_rain > 0.03
		_rain_particles.emitting = is_raining
		if is_raining:
			_rain_particles.amount_ratio = clampf(current_rain, 0.12, 1.0)
			var slant := current_wind_dir * live_wind_strength * 0.32
			_rain_process.direction = Vector3(slant.x, -1.0, slant.y).normalized()

	if _snow_particles != null and _snow_process != null:
		if _player != null and is_instance_valid(_player):
			_snow_particles.global_position = Vector3(_player.global_position.x, 11.5, _player.global_position.z)
		var is_snowing := current_snow > 0.03
		_snow_particles.emitting = is_snowing
		if is_snowing:
			_snow_particles.amount_ratio = clampf(current_snow, 0.12, 1.0)
			var drift := current_wind_dir * live_wind_strength * 0.55
			_snow_process.direction = Vector3(drift.x, -1.0, drift.y).normalized()

	if _leaf_particles != null and _leaf_process != null:
		_leaf_particles.amount_ratio = clampf(_cur_leaf_ratio, 0.12, 1.0)
		_leaf_process.direction = Vector3(current_wind_dir.x, -0.22, current_wind_dir.y).normalized()
		_leaf_process.initial_velocity_min = 0.8 + live_wind_strength * 1.4
		_leaf_process.initial_velocity_max = 1.8 + live_wind_strength * 2.8

	var player_inside := false
	for building in get_tree().get_nodes_in_group("building_interiors"):
		if building != null and building.get("is_player_inside") == true:
			player_inside = true
			break
	_indoor_muffle = move_toward(_indoor_muffle, 1.0 if player_inside else 0.0, delta * 3.5)

	if _wind_audio != null:
		_wind_audio.volume_db = _cur_wind_db - 5.0 * _indoor_muffle
	if _birds_audio != null and _birds_audio.get("base_volume_db") != null:
		_birds_audio.set("base_volume_db", _cur_bird_db)
	if _rain_audio != null:
		if current_rain > 0.02:
			_rain_audio.volume_db = _cur_rain_db - 7.0 * _indoor_muffle
			if not _rain_audio.playing:
				_rain_audio.play()
		else:
			if _rain_audio.playing:
				_rain_audio.stop()


func _color_diff(a: Color, b: Color) -> float:
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))
