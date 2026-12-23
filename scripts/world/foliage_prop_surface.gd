class_name FoliagePropSurface
extends Node3D
## Applies shared wind/interaction/snow shaders to ground foliage & brick-planter props.
## Routes brick/stone materials to rock_weather.gdshader (rigid + wet/snow),
## ALPHA_SCISSOR foliage to foliage_wind_cutout.gdshader, and opaque plants to foliage_wind.gdshader.
## Zero _process() overhead.

const OPAQUE_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind.gdshader")
const CUTOUT_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind_cutout.gdshader")
const ROCK_WEATHER_SHADER: Shader = preload("res://assets/shaders/rock_weather.gdshader")

@export var wind_sway_amount: float = 0.22
@export var wind_leaf_flutter: float = 0.08
@export var interaction_scale: float = 1.0
@export var snow_receptivity: float = 1.0
@export var backlight_strength: float = 0.28

static var _shared_cache: Dictionary = {}


func _ready() -> void:
	var model := get_node_or_null("Model")
	if model != null:
		_apply_recursive(model)


func _apply_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.material_override == null:
			var mesh_h: float = maxf(mi.mesh.get_aabb().size.y, 0.35)
			for surf_idx in range(mi.mesh.get_surface_count()):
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
				var smat := _get_or_create_material(std_mat, is_cutout, has_uv2, has_col, mesh_h)
				mi.set_surface_override_material(surf_idx, smat)
	for child in node.get_children():
		_apply_recursive(child)


func _get_or_create_material(
	sm: StandardMaterial3D,
	is_cutout: bool,
	has_uv2: bool,
	has_col: bool,
	mesh_h: float
) -> ShaderMaterial:
	var lname := sm.resource_name.to_lower()
	var is_masonry := lname.contains("brick") or lname.contains("stone")
	var key := "%d_%d_%d_%d_%d_%.2f_%.2f_%.2f_%.2f" % [
		sm.get_instance_id(), int(is_masonry), int(is_cutout), int(has_uv2), int(has_col),
		wind_sway_amount, wind_leaf_flutter, interaction_scale, backlight_strength,
	]
	if _shared_cache.has(key):
		var cached := _shared_cache[key] as ShaderMaterial
		if cached != null and is_instance_valid(cached):
			return cached

	var mat := ShaderMaterial.new()
	if is_masonry:
		mat.shader = ROCK_WEATHER_SHADER
		mat.set_shader_parameter("albedo_color", sm.albedo_color)
		if sm.albedo_texture != null:
			mat.set_shader_parameter("albedo_texture", sm.albedo_texture)
		mat.set_shader_parameter("metallic", sm.metallic)
		mat.set_shader_parameter("specular", sm.metallic_specular)
		mat.set_shader_parameter("roughness", sm.roughness)
		if sm.roughness_texture != null:
			mat.set_shader_parameter("roughness_texture", sm.roughness_texture)
		mat.set_shader_parameter("use_normal_map", sm.normal_enabled and sm.normal_texture != null)
		if sm.normal_texture != null:
			mat.set_shader_parameter("normal_texture", sm.normal_texture)
		mat.set_shader_parameter("normal_scale", sm.normal_scale)
		mat.set_shader_parameter("use_vertex_ao", has_col)
		mat.set_shader_parameter("snow_receptivity", snow_receptivity)
	else:
		mat.shader = CUTOUT_WIND_SHADER if is_cutout else OPAQUE_WIND_SHADER
		mat.set_shader_parameter("albedo_color", sm.albedo_color)
		if sm.albedo_texture != null:
			mat.set_shader_parameter("albedo_texture", sm.albedo_texture)
		if is_cutout:
			mat.set_shader_parameter("alpha_scissor_threshold", sm.alpha_scissor_threshold)
		mat.set_shader_parameter("metallic", sm.metallic)
		mat.set_shader_parameter("specular", sm.metallic_specular)
		mat.set_shader_parameter("roughness", sm.roughness)
		if sm.roughness_texture != null:
			mat.set_shader_parameter("roughness_texture", sm.roughness_texture)
		mat.set_shader_parameter("use_normal_map", sm.normal_enabled and sm.normal_texture != null)
		if sm.normal_texture != null:
			mat.set_shader_parameter("normal_texture", sm.normal_texture)
		mat.set_shader_parameter("normal_scale", sm.normal_scale)
		mat.set_shader_parameter("uv1_scale", sm.uv1_scale)
		mat.set_shader_parameter("uv1_offset", sm.uv1_offset)
		mat.set_shader_parameter("wind_sway_amount", wind_sway_amount)
		mat.set_shader_parameter("wind_leaf_flutter", wind_leaf_flutter)
		mat.set_shader_parameter("wind_height_scale", mesh_h)
		mat.set_shader_parameter("use_vertex_wind_weights", has_uv2)
		mat.set_shader_parameter("use_vertex_ao", has_col)
		mat.set_shader_parameter("is_foliage_surface", is_cutout or lname.contains("foliage"))
		mat.set_shader_parameter("interaction_scale", interaction_scale)
		mat.set_shader_parameter("snow_receptivity", snow_receptivity)
		mat.set_shader_parameter("backlight_strength", backlight_strength)

	_shared_cache[key] = mat
	return mat
