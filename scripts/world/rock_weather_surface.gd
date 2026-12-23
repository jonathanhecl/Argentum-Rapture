class_name RockWeatherSurface
extends StaticBody3D
## Applies the shared rain-wetness & snow-accumulation rock shader to child Model meshes.
## Zero _process() overhead; shares ShaderMaterials across identical mineral sets.

const ROCK_WEATHER_SHADER: Shader = preload("res://assets/shaders/rock_weather.gdshader")

static var _shared_materials: Dictionary = {}


func _ready() -> void:
	var model := get_node_or_null("Model")
	if model != null:
		_apply_recursive(model)


func _apply_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.material_override == null:
			for surf_idx in range(mi.mesh.get_surface_count()):
				var active_mat := mi.get_active_material(surf_idx)
				if not (active_mat is StandardMaterial3D):
					continue
				var std_mat := active_mat as StandardMaterial3D
				var arrays := mi.mesh.surface_get_arrays(surf_idx)
				var has_col := arrays.size() > Mesh.ARRAY_COLOR and arrays[Mesh.ARRAY_COLOR] is PackedColorArray and not (arrays[Mesh.ARRAY_COLOR] as PackedColorArray).is_empty()
				var smat := _get_or_create_material(std_mat, has_col)
				mi.set_surface_override_material(surf_idx, smat)

	for child in node.get_children():
		_apply_recursive(child)


func _get_or_create_material(sm: StandardMaterial3D, has_col: bool) -> ShaderMaterial:
	var key := "%d_%d" % [sm.get_instance_id(), int(has_col)]
	if _shared_materials.has(key):
		var cached := _shared_materials[key] as ShaderMaterial
		if cached != null and is_instance_valid(cached):
			return cached

	var mat := ShaderMaterial.new()
	mat.shader = ROCK_WEATHER_SHADER
	mat.set_shader_parameter("albedo_color", sm.albedo_color)
	if sm.albedo_texture != null:
		mat.set_shader_parameter("albedo_texture", sm.albedo_texture)
	mat.set_shader_parameter("metallic", sm.metallic)
	mat.set_shader_parameter("specular", sm.metallic_specular)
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
	mat.set_shader_parameter("use_vertex_ao", has_col)
	mat.set_shader_parameter("snow_receptivity", 1.0)
	_shared_materials[key] = mat
	return mat
