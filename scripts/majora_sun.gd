@tool
extends Node3D
## Looming Majora's Mask-style Sun controller: spins solar rays, glares at the player, and plunges downward with an atmospheric fire wake.

const CORE_SHADER: Shader = preload("res://assets/shaders/majora_sun_core.gdshader")
const RAY_SHADER: Shader = preload("res://assets/shaders/majora_sun_ray.gdshader")
const TEX_ALBEDO: Texture2D = preload("res://assets/textures/majora_sun_face_albedo.png")
const TEX_NORMAL: Texture2D = preload("res://assets/textures/majora_sun_face_normal.png")
const TEX_EMISSION: Texture2D = preload("res://assets/textures/majora_sun_face_emission.png")

@export var track_player: bool = true
@export var look_smoothness: float = 2.2
@export var inner_ray_speed: float = 0.14
@export var outer_ray_speed: float = -0.09
@export var enable_slow_descent: bool = true
@export var descent_offset: Vector3 = Vector3(0.0, -12.0, 34.0)
@export var descent_duration: float = 55.0
@export var tremor_amplitude: float = 0.24
@export var pulse_speed: float = 1.35
@export var pulse_amplitude: float = 0.015
@export var affect_world_sky: bool = true

@onready var sun_pivot: Node3D = $SunPivot
@onready var sun_model: Node3D = $SunPivot/SunModel
@onready var corona_halo: MeshInstance3D = $SunPivot/CoronaHalo
@onready var falling_wake: Node3D = get_node_or_null("FallingWake") as Node3D
@onready var wake_quad_a: MeshInstance3D = get_node_or_null("FallingWake/WakeQuadA") as MeshInstance3D
@onready var wake_quad_b: MeshInstance3D = get_node_or_null("FallingWake/WakeQuadB") as MeshInstance3D

var _sun_core: MeshInstance3D = null
var _rays_inner: MeshInstance3D = null
var _rays_outer: MeshInstance3D = null

var _core_mat: ShaderMaterial = null
var _rays_inner_mat: ShaderMaterial = null
var _rays_outer_mat: ShaderMaterial = null
var _corona_mat: ShaderMaterial = null
var _wake_mat: ShaderMaterial = null

var _base_position: Vector3 = Vector3.ZERO
var _elapsed: float = 0.0
var _descent_time: float = 0.0

var _world_env_res: Environment = null
var _sky_mat: ProceduralSkyMaterial = null
var _orig_sky_top: Color = Color.BLACK
var _orig_sky_horizon: Color = Color.BLACK
var _orig_fog_color: Color = Color.BLACK
var _sky_cached: bool = false
var _player: Node3D = null
var _weather_system: Node = null
var _last_sky_eased: float = -1.0
var _last_ominous_applied: float = -1.0


func _ready() -> void:
	_locate_meshes()
	_configure_meshes_and_materials()
	if not Engine.is_editor_hint():
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_base_position = global_position
		var root := get_tree().current_scene
		if root != null:
			_weather_system = root.get_node_or_null("WeatherSystem")
		if affect_world_sky and _weather_system == null:
			_cache_world_sky()


func _exit_tree() -> void:
	if not Engine.is_editor_hint() and _sky_cached:
		if _sky_mat != null:
			_sky_mat.sky_top_color = _orig_sky_top
			_sky_mat.sky_horizon_color = _orig_sky_horizon
		if _world_env_res != null:
			_world_env_res.fog_light_color = _orig_fog_color


func _locate_meshes() -> void:
	if sun_model == null:
		return
	_sun_core = sun_model.find_child("Sun_Core", true, false) as MeshInstance3D
	_rays_inner = sun_model.find_child("Sun_Rays_Inner", true, false) as MeshInstance3D
	_rays_outer = sun_model.find_child("Sun_Rays_Outer", true, false) as MeshInstance3D


func _configure_meshes_and_materials() -> void:
	var all_meshes: Array[MeshInstance3D] = []
	if sun_model != null:
		_collect_mesh_instances(sun_model, all_meshes)
	if corona_halo != null:
		all_meshes.append(corona_halo)

	for mesh in all_meshes:
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.extra_cull_margin = 16.0

	for wake_quad in [wake_quad_a, wake_quad_b]:
		if wake_quad != null:
			wake_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wake_quad.extra_cull_margin = 24.0

	if _sun_core != null:
		_core_mat = ShaderMaterial.new()
		_core_mat.shader = CORE_SHADER
		_core_mat.set_shader_parameter("albedo_tex", TEX_ALBEDO)
		_core_mat.set_shader_parameter("normal_tex", TEX_NORMAL)
		_core_mat.set_shader_parameter("emission_tex", TEX_EMISSION)
		_core_mat.set_shader_parameter("face_brightness", 0.95)
		_core_mat.set_shader_parameter("rim_color", Color(1.0, 0.52, 0.08))
		_core_mat.set_shader_parameter("rim_intensity", 1.75)
		_core_mat.set_shader_parameter("normal_strength", 1.65)
		_core_mat.set_shader_parameter("ominous_intensity", 0.0)
		_sun_core.material_override = _core_mat

	if _rays_inner != null:
		_rays_inner_mat = ShaderMaterial.new()
		_rays_inner_mat.shader = RAY_SHADER
		_rays_inner_mat.set_shader_parameter("root_color", Color(1.0, 0.9, 0.38))
		_rays_inner_mat.set_shader_parameter("tip_color", Color(1.0, 0.28, 0.04))
		_rays_inner_mat.set_shader_parameter("emission_energy", 1.45)
		_rays_inner_mat.set_shader_parameter("wave_speed", 2.2)
		_rays_inner_mat.set_shader_parameter("wave_amp", 0.035)
		_rays_inner_mat.set_shader_parameter("ominous_intensity", 0.0)
		_rays_inner.material_override = _rays_inner_mat

	if _rays_outer != null:
		_rays_outer_mat = ShaderMaterial.new()
		_rays_outer_mat.shader = RAY_SHADER
		_rays_outer_mat.set_shader_parameter("root_color", Color(1.0, 0.82, 0.28))
		_rays_outer_mat.set_shader_parameter("tip_color", Color(0.98, 0.22, 0.03))
		_rays_outer_mat.set_shader_parameter("emission_energy", 1.32)
		_rays_outer_mat.set_shader_parameter("wave_speed", 2.7)
		_rays_outer_mat.set_shader_parameter("wave_amp", 0.04)
		_rays_outer_mat.set_shader_parameter("ominous_intensity", 0.0)
		_rays_outer.material_override = _rays_outer_mat

	if corona_halo != null and corona_halo.material_override is ShaderMaterial:
		_corona_mat = corona_halo.material_override as ShaderMaterial

	if wake_quad_a != null and wake_quad_a.material_override is ShaderMaterial:
		_wake_mat = wake_quad_a.material_override.duplicate() as ShaderMaterial
		wake_quad_a.material_override = _wake_mat
		if wake_quad_b != null:
			wake_quad_b.material_override = _wake_mat


func _cache_world_sky() -> void:
	var root := get_tree().current_scene
	if root == null:
		return
	var world_env := root.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if world_env == null or world_env.environment == null:
		return
	_world_env_res = world_env.environment
	_orig_fog_color = _world_env_res.fog_light_color
	if _world_env_res.sky != null and _world_env_res.sky.sky_material is ProceduralSkyMaterial:
		_sky_mat = _world_env_res.sky.sky_material as ProceduralSkyMaterial
		_orig_sky_top = _sky_mat.sky_top_color
		_orig_sky_horizon = _sky_mat.sky_horizon_color
	_sky_cached = true


func _collect_mesh_instances(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_mesh_instances(child, out)


func _process(delta: float) -> void:
	if _rays_inner != null:
		_rays_inner.rotation.z += inner_ray_speed * delta
	if _rays_outer != null:
		_rays_outer.rotation.z += outer_ray_speed * delta

	if Engine.is_editor_hint():
		return

	_elapsed += delta
	if sun_model != null:
		var pulse: float = 1.0 + sin(_elapsed * pulse_speed) * pulse_amplitude
		sun_model.scale = Vector3.ONE * pulse

	var eased: float = 0.0
	if enable_slow_descent:
		_descent_time += delta
		var t: float = clampf(_descent_time / maxf(descent_duration, 1.0), 0.0, 1.0)
		eased = t * t * (3.0 - 2.0 * t)
		var tremor := Vector3(
			sin(_elapsed * 19.0) * 0.65 + sin(_elapsed * 31.7) * 0.35,
			cos(_elapsed * 23.0) * 0.65 + cos(_elapsed * 37.3) * 0.35,
			sin(_elapsed * 15.1) * 0.25
		) * (tremor_amplitude * (0.35 + 2.05 * eased))
		global_position = _base_position + descent_offset * eased + tremor
		if falling_wake != null:
			falling_wake.scale = Vector3(
				lerpf(1.0, 1.18, eased),
				lerpf(0.92, 1.35, eased),
				lerpf(1.0, 1.18, eased)
			)
		if absf(eased - _last_ominous_applied) >= 0.002:
			_set_ominous_intensity(eased)
			_last_ominous_applied = eased
		if affect_world_sky:
			if _weather_system != null and is_instance_valid(_weather_system) and _weather_system.has_method("set_ominous_sky_factor"):
				if absf(eased - _last_sky_eased) >= 0.015:
					_weather_system.call("set_ominous_sky_factor", eased)
					_last_sky_eased = eased
			elif absf(eased - _last_sky_eased) >= 0.015:
				_update_world_sky(eased)
				_last_sky_eased = eased

	if track_player and sun_pivot != null:
		if _player == null or not is_instance_valid(_player):
			_player = get_tree().get_first_node_in_group("player") as Node3D
		if _player != null:
			var target_pos: Vector3 = _player.global_position + Vector3(0.0, 1.2, 0.0)
			var dir: Vector3 = (target_pos - sun_pivot.global_position).normalized()
			if dir.length_squared() > 0.0001:
				var target_yaw: float = atan2(dir.x, dir.z)
				var target_pitch: float = -asin(clampf(dir.y, -0.75, 0.75)) + 0.07
				var t_rot: float = minf(1.0, look_smoothness * delta)
				sun_pivot.rotation.y = lerp_angle(sun_pivot.rotation.y, target_yaw, t_rot)
				sun_pivot.rotation.x = lerp_angle(sun_pivot.rotation.x, target_pitch, t_rot)
				sun_pivot.rotation.z = sin(_elapsed * 29.0) * 0.022 * (0.25 + 0.75 * eased)


func _update_world_sky(eased: float) -> void:
	if not _sky_cached:
		return
	if _sky_mat != null:
		_sky_mat.sky_top_color = _orig_sky_top.lerp(Color(0.24, 0.09, 0.07, 1.0), eased)
		_sky_mat.sky_horizon_color = _orig_sky_horizon.lerp(Color(0.82, 0.34, 0.14, 1.0), eased)
	if _world_env_res != null:
		_world_env_res.fog_light_color = _orig_fog_color.lerp(Color(0.62, 0.34, 0.22, 1.0), eased * 0.85)


func _set_ominous_intensity(value: float) -> void:
	if _core_mat != null:
		_core_mat.set_shader_parameter("ominous_intensity", value)
	if _rays_inner_mat != null:
		_rays_inner_mat.set_shader_parameter("ominous_intensity", value)
	if _rays_outer_mat != null:
		_rays_outer_mat.set_shader_parameter("ominous_intensity", value)
	if _corona_mat != null:
		_corona_mat.set_shader_parameter("ominous_intensity", value)
	if _wake_mat != null:
		_wake_mat.set_shader_parameter("ominous_intensity", value)
