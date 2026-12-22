class_name TreeOcclusionCutout
extends StaticBody3D
## Applies a circular dithered cutout shader to tree surfaces when they block
## the active camera's line of sight to the player.

const CUTOUT_SHADER: Shader = preload("res://assets/shaders/cabin_roof_cutout.gdshader")

@export var cutout_inner_radius: float = 1.05
@export var cutout_outer_radius: float = 1.90
@export var fade_in_speed: float = 9.0
@export var fade_out_speed: float = 5.5
@export var active_distance: float = 10.0

var _cutout_materials: Array[ShaderMaterial] = []
var _surface_occluders: Array[Dictionary] = []
var _converted_materials: Dictionary = {}
var _cutout_strength: float = 0.0


func _ready() -> void:
	add_to_group("wind_responsive")
	var model := get_node_or_null("Model")
	if model != null:
		_setup_cutout_materials(model)


func get_wind_materials() -> Array[ShaderMaterial]:
	return _cutout_materials


func _setup_cutout_materials(root: Node) -> void:
	if root == null:
		return
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mi.mesh != null and mi.material_override == null:
			for surf_idx in mi.mesh.get_surface_count():
				var active_mat := mi.get_active_material(surf_idx)
				if not (active_mat is StandardMaterial3D):
					continue
				var std_mat := active_mat as StandardMaterial3D
				if std_mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					continue

				var shader_mat: ShaderMaterial
				if _converted_materials.has(std_mat):
					shader_mat = _converted_materials[std_mat] as ShaderMaterial
				else:
					shader_mat = _convert_standard_material(std_mat)
					_converted_materials[std_mat] = shader_mat
					_cutout_materials.append(shader_mat)

				mi.set_surface_override_material(surf_idx, shader_mat)

				var arrays := mi.mesh.surface_get_arrays(surf_idx)
				if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
					var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					if not verts.is_empty():
						var surf_aabb := AABB(verts[0], Vector3.ZERO)
						for i in range(1, verts.size()):
							surf_aabb = surf_aabb.expand(verts[i])
						_surface_occluders.append({
							"mesh": mi,
							"aabb": surf_aabb,
						})

	for child in root.get_children():
		_setup_cutout_materials(child)


func _convert_standard_material(sm: StandardMaterial3D) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = CUTOUT_SHADER

	mat.set_shader_parameter("albedo_color", sm.albedo_color)
	if sm.albedo_texture != null:
		mat.set_shader_parameter("albedo_texture", sm.albedo_texture)

	mat.set_shader_parameter("metallic", sm.metallic)
	mat.set_shader_parameter("specular", sm.metallic_specular)
	if sm.metallic_texture != null:
		mat.set_shader_parameter("metallic_texture", sm.metallic_texture)
	mat.set_shader_parameter("metallic_texture_channel", _channel_to_vec4(sm.metallic_texture_channel))

	mat.set_shader_parameter("roughness", sm.roughness)
	if sm.roughness_texture != null:
		mat.set_shader_parameter("roughness_texture", sm.roughness_texture)
	mat.set_shader_parameter("roughness_texture_channel", _channel_to_vec4(sm.roughness_texture_channel))

	var has_normal := sm.normal_enabled and sm.normal_texture != null
	mat.set_shader_parameter("use_normal_map", has_normal)
	if sm.normal_texture != null:
		mat.set_shader_parameter("normal_texture", sm.normal_texture)
	mat.set_shader_parameter("normal_scale", sm.normal_scale)

	mat.set_shader_parameter("use_emission", sm.emission_enabled)
	mat.set_shader_parameter("has_emission_texture", sm.emission_texture != null)
	mat.set_shader_parameter(
		"emission_operator",
		1 if sm.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY else 0
	)
	mat.set_shader_parameter("emission_color", sm.emission)
	mat.set_shader_parameter("emission_energy", sm.emission_energy_multiplier)
	if sm.emission_texture != null:
		mat.set_shader_parameter("emission_texture", sm.emission_texture)

	var has_ao := sm.ao_enabled and sm.ao_texture != null
	mat.set_shader_parameter("use_ao", has_ao)
	if sm.ao_texture != null:
		mat.set_shader_parameter("ao_texture", sm.ao_texture)
	mat.set_shader_parameter("ao_texture_channel", _channel_to_vec4(sm.ao_texture_channel))
	mat.set_shader_parameter("ao_light_affect", sm.ao_light_affect)

	mat.set_shader_parameter("uv1_scale", sm.uv1_scale)
	mat.set_shader_parameter("uv1_offset", sm.uv1_offset)

	var is_foliage := sm.resource_name.to_lower().contains("foliage")
	mat.set_shader_parameter("wind_sway_amount", 0.24)
	mat.set_shader_parameter("wind_height_scale", 4.6)
	mat.set_shader_parameter("wind_leaf_flutter", 0.055 if is_foliage else 0.0)

	return mat


func _channel_to_vec4(channel: BaseMaterial3D.TextureChannel) -> Vector4:
	match channel:
		BaseMaterial3D.TEXTURE_CHANNEL_RED:
			return Vector4(1.0, 0.0, 0.0, 0.0)
		BaseMaterial3D.TEXTURE_CHANNEL_GREEN:
			return Vector4(0.0, 1.0, 0.0, 0.0)
		BaseMaterial3D.TEXTURE_CHANNEL_BLUE:
			return Vector4(0.0, 0.0, 1.0, 0.0)
		BaseMaterial3D.TEXTURE_CHANNEL_ALPHA:
			return Vector4(0.0, 0.0, 0.0, 1.0)
		BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE:
			return Vector4(0.333333, 0.333333, 0.333333, 0.0)
		_:
			return Vector4(1.0, 0.0, 0.0, 0.0)


func _process(delta: float) -> void:
	if _cutout_materials.is_empty():
		return
	var tree := get_tree()
	var viewport := get_viewport()
	if tree == null or viewport == null:
		return
	var player := tree.get_first_node_in_group("player") as Node3D
	var active_cam := viewport.get_camera_3d()
	if player == null or active_cam == null:
		return

	if player.global_position.distance_squared_to(global_position) > active_distance * active_distance:
		if _cutout_strength <= 0.001:
			return
		_cutout_strength = move_toward(_cutout_strength, 0.0, fade_out_speed * delta)
		_apply_cutout_params(active_cam.global_position, player)
		return

	var cam_pos := active_cam.global_position
	var blocked := _is_blocking_player(cam_pos, player)
	var target_strength := 1.0 if blocked else 0.0
	var rate := fade_in_speed if target_strength > _cutout_strength else fade_out_speed
	_cutout_strength = move_toward(_cutout_strength, target_strength, rate * delta)
	_apply_cutout_params(cam_pos, player)


func _apply_cutout_params(cam_pos: Vector3, player: Node3D) -> void:
	var target_pos := player.global_position + Vector3(0.0, 1.02, 0.0)
	var feet_y := player.global_position.y
	for mat in _cutout_materials:
		mat.set_shader_parameter("cutout_target_pos", target_pos)
		mat.set_shader_parameter("cutout_camera_pos", cam_pos)
		mat.set_shader_parameter("cutout_feet_y", feet_y)
		mat.set_shader_parameter("cutout_active", _cutout_strength)
		mat.set_shader_parameter("cutout_inner_radius", cutout_inner_radius)
		mat.set_shader_parameter("cutout_outer_radius", cutout_outer_radius)


func _is_blocking_player(cam_pos: Vector3, player: Node3D) -> bool:
	var sample_points: Array[Vector3] = [
		player.global_position + Vector3(0.0, 1.45, 0.0),
		player.global_position + Vector3(0.0, 1.02, 0.0),
		player.global_position + Vector3(0.0, 0.55, 0.0),
	]
	for entry in _surface_occluders:
		var mi := entry["mesh"] as MeshInstance3D
		if mi == null or not is_instance_valid(mi) or not mi.is_visible_in_tree():
			continue
		var inv_xf := mi.global_transform.affine_inverse()
		var local_cam := inv_xf * cam_pos
		var aabb: AABB = entry["aabb"]
		for pt in sample_points:
			var dir := pt - cam_pos
			if dir.length_squared() <= 0.04:
				continue
			var seg_end := pt - dir.normalized() * 0.15
			var local_end := inv_xf * seg_end
			if aabb.intersects_segment(local_cam, local_end):
				return true
	return false
