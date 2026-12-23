class_name TreeOcclusionCutout
extends StaticBody3D
## Smoothly fades the entire blocking tree to semi-transparency while leaving
## a 100% clear circular window around the player. Uses an opaque Early-Z-friendly
## wind shader when unblocked and swaps to a two-pass fade shader + shadow proxy
## only while actively occluding the active camera.

const OPAQUE_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind.gdshader")
const CUTOUT_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind_cutout.gdshader")
const FADE_DEPTH_SHADER: Shader = preload("res://assets/shaders/occlusion_fade_depth.gdshader")
const FADE_COLOR_SHADER: Shader = preload("res://assets/shaders/occlusion_fade.gdshader")
const FADE_DEPTH_CUTOUT_SHADER: Shader = preload("res://assets/shaders/occlusion_fade_depth_cutout.gdshader")
const FADE_COLOR_CUTOUT_SHADER: Shader = preload("res://assets/shaders/occlusion_fade_cutout.gdshader")

@export var cutout_inner_radius: float = 1.15
@export var cutout_outer_radius: float = 1.48
@export var object_fade_alpha: float = 0.22
@export var fade_in_speed: float = 9.0
@export var fade_out_speed: float = 5.5
@export var active_distance: float = 14.0

static var _shared_opaque_materials: Dictionary = {}

var _surface_entries: Array[Dictionary] = []
var _fade_depth_materials: Array[ShaderMaterial] = []
var _fade_color_materials: Array[ShaderMaterial] = []
var _visual_meshes: Array[MeshInstance3D] = []
var _shadow_proxies: Array[MeshInstance3D] = []
var _surface_occluders: Array[Dictionary] = []
var _cutout_strength: float = 0.0
var _fade_mode_active: bool = false
var _player: Node3D = null


func _ready() -> void:
	var model := get_node_or_null("Model")
	if model != null:
		_setup_materials(model)


func _setup_materials(root: Node) -> void:
	if root == null:
		return
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mi.mesh != null and mi.material_override == null:
			var converted_any := false
			var fade_by_key: Dictionary = {}
			var proxy_surfaces: Array[Dictionary] = []
			var mesh_height: float = maxf(mi.mesh.get_aabb().size.y, 1.0)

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

				converted_any = true
				var wind_mat := _get_or_create_shared_wind_material(std_mat, is_cutout, has_uv2, has_col, mesh_height)
				var fade_key := "%d_%d_%d_%d_%.2f" % [std_mat.get_instance_id(), int(is_cutout), int(has_uv2), int(has_col), mesh_height]
				var depth_mat: ShaderMaterial
				if fade_by_key.has(fade_key):
					depth_mat = fade_by_key[fade_key] as ShaderMaterial
				else:
					var pair := _create_fade_material_pair(std_mat, is_cutout, has_uv2, has_col, mesh_height)
					depth_mat = pair["depth"] as ShaderMaterial
					var color_mat := pair["color"] as ShaderMaterial
					fade_by_key[fade_key] = depth_mat
					_fade_depth_materials.append(depth_mat)
					_fade_color_materials.append(color_mat)

				mi.set_surface_override_material(surf_idx, wind_mat)
				_surface_entries.append({
					"mesh": mi,
					"surf_idx": surf_idx,
					"opaque": wind_mat,
					"fade": depth_mat,
				})
				proxy_surfaces.append({
					"surf_idx": surf_idx,
					"opaque": wind_mat,
				})

				if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
					var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					if not verts.is_empty():
						var surf_aabb := AABB(verts[0], Vector3.ZERO)
						for i in range(1, verts.size()):
							surf_aabb = surf_aabb.expand(verts[i])
						_surface_occluders.append({
							"mesh": mi,
							"local_aabb": surf_aabb,
							"cached_xf": Transform3D(),
							"inv_xf": Transform3D(),
							"world_aabb": AABB(),
							"cache_valid": false,
						})

			if converted_any:
				_visual_meshes.append(mi)
				var proxy := MeshInstance3D.new()
				proxy.name = mi.name + "_ShadowProxy"
				proxy.mesh = mi.mesh
				proxy.transform = mi.transform
				proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				proxy.visible = false
				for ps in proxy_surfaces:
					proxy.set_surface_override_material(int(ps["surf_idx"]), ps["opaque"] as ShaderMaterial)
				mi.get_parent().add_child.call_deferred(proxy)
				_shadow_proxies.append(proxy)

	for child in root.get_children():
		_setup_materials(child)


func _get_or_create_shared_wind_material(
	sm: StandardMaterial3D,
	is_cutout: bool,
	has_uv2: bool,
	has_col: bool,
	mesh_height: float
) -> ShaderMaterial:
	var key := "%d_%d_%d_%d_%.2f" % [sm.get_instance_id(), int(is_cutout), int(has_uv2), int(has_col), mesh_height]
	if _shared_opaque_materials.has(key):
		var cached := _shared_opaque_materials[key] as ShaderMaterial
		if cached != null and is_instance_valid(cached):
			return cached
	var mat := ShaderMaterial.new()
	mat.shader = CUTOUT_WIND_SHADER if is_cutout else OPAQUE_WIND_SHADER
	_populate_pbr_params(mat, sm, is_cutout)
	var is_bark := sm.resource_name.to_lower().contains("bark")
	var is_foliage := (not is_bark) and (is_cutout or sm.resource_name.to_lower().contains("foliage"))
	var sway_val := 0.28 if has_uv2 else 0.24
	var flutter_val := (0.095 if has_uv2 else 0.055) if is_foliage else (0.025 if has_uv2 else 0.0)
	mat.set_shader_parameter("wind_sway_amount", sway_val)
	mat.set_shader_parameter("wind_height_scale", mesh_height)
	mat.set_shader_parameter("wind_leaf_flutter", flutter_val)
	mat.set_shader_parameter("use_vertex_wind_weights", has_uv2)
	mat.set_shader_parameter("use_vertex_ao", has_col)
	mat.set_shader_parameter("is_foliage_surface", is_foliage)
	mat.set_shader_parameter("interaction_scale", 1.0)
	mat.set_shader_parameter("snow_receptivity", 1.0)
	mat.set_shader_parameter("backlight_strength", 0.34 if is_foliage else 0.0)
	_shared_opaque_materials[key] = mat
	return mat


func _create_fade_material_pair(
	sm: StandardMaterial3D,
	is_cutout: bool,
	has_uv2: bool,
	has_col: bool,
	mesh_height: float
) -> Dictionary:
	var is_bark := sm.resource_name.to_lower().contains("bark")
	var is_foliage := (not is_bark) and (is_cutout or sm.resource_name.to_lower().contains("foliage"))
	var sway_val := 0.28 if has_uv2 else 0.24
	var flutter_val := (0.095 if has_uv2 else 0.055) if is_foliage else (0.025 if has_uv2 else 0.0)

	var color_mat := ShaderMaterial.new()
	color_mat.shader = FADE_COLOR_CUTOUT_SHADER if is_cutout else FADE_COLOR_SHADER
	color_mat.render_priority = 11
	_populate_pbr_params(color_mat, sm, is_cutout)
	color_mat.set_shader_parameter("wind_sway_amount", sway_val)
	color_mat.set_shader_parameter("wind_height_scale", mesh_height)
	color_mat.set_shader_parameter("wind_leaf_flutter", flutter_val)
	color_mat.set_shader_parameter("use_vertex_wind_weights", has_uv2)
	color_mat.set_shader_parameter("use_vertex_ao", has_col)
	color_mat.set_shader_parameter("is_foliage_surface", is_foliage)
	color_mat.set_shader_parameter("interaction_scale", 1.0)
	color_mat.set_shader_parameter("snow_receptivity", 1.0)
	color_mat.set_shader_parameter("backlight_strength", 0.34 if is_foliage else 0.0)
	color_mat.set_shader_parameter("object_fade_alpha", object_fade_alpha)
	color_mat.set_shader_parameter("use_feet_mask", false)

	var depth_mat := ShaderMaterial.new()
	depth_mat.shader = FADE_DEPTH_CUTOUT_SHADER if is_cutout else FADE_DEPTH_SHADER
	depth_mat.render_priority = 10
	depth_mat.next_pass = color_mat
	if is_cutout:
		depth_mat.set_shader_parameter("albedo_color", sm.albedo_color)
		if sm.albedo_texture != null:
			depth_mat.set_shader_parameter("albedo_texture", sm.albedo_texture)
		depth_mat.set_shader_parameter("alpha_scissor_threshold", sm.alpha_scissor_threshold)
		depth_mat.set_shader_parameter("uv1_scale", sm.uv1_scale)
		depth_mat.set_shader_parameter("uv1_offset", sm.uv1_offset)
	depth_mat.set_shader_parameter("wind_sway_amount", sway_val)
	depth_mat.set_shader_parameter("wind_height_scale", mesh_height)
	depth_mat.set_shader_parameter("wind_leaf_flutter", flutter_val)
	depth_mat.set_shader_parameter("use_vertex_wind_weights", has_uv2)
	depth_mat.set_shader_parameter("interaction_scale", 1.0)
	depth_mat.set_shader_parameter("object_fade_alpha", object_fade_alpha)
	depth_mat.set_shader_parameter("use_feet_mask", false)

	return {"depth": depth_mat, "color": color_mat}


func _populate_pbr_params(mat: ShaderMaterial, sm: StandardMaterial3D, is_cutout: bool = false) -> void:
	mat.set_shader_parameter("albedo_color", sm.albedo_color)
	if sm.albedo_texture != null:
		mat.set_shader_parameter("albedo_texture", sm.albedo_texture)
	if is_cutout:
		mat.set_shader_parameter("alpha_scissor_threshold", sm.alpha_scissor_threshold)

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
	if _surface_entries.is_empty():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	if _player == null or not is_instance_valid(_player):
		var tree := get_tree()
		if tree == null:
			return
		_player = tree.get_first_node_in_group("player") as Node3D
	var active_cam := viewport.get_camera_3d()
	if _player == null or active_cam == null:
		return

	if _player.global_position.distance_squared_to(global_position) > active_distance * active_distance:
		if not _fade_mode_active:
			return
		_cutout_strength = move_toward(_cutout_strength, 0.0, fade_out_speed * delta)
		if _cutout_strength <= 0.001:
			_cutout_strength = 0.0
			_set_fade_mode(false)
			return
		_apply_cutout_params(active_cam.global_position, _player)
		return

	var cam_pos := active_cam.global_position
	var blocked := _is_blocking_player(cam_pos, _player)
	var target_strength := 1.0 if blocked else 0.0
	var rate := fade_in_speed if target_strength > _cutout_strength else fade_out_speed
	_cutout_strength = move_toward(_cutout_strength, target_strength, rate * delta)

	if _cutout_strength > 0.001:
		if not _fade_mode_active:
			_set_fade_mode(true)
		_apply_cutout_params(cam_pos, _player)
	elif _fade_mode_active:
		_cutout_strength = 0.0
		_set_fade_mode(false)


func _set_fade_mode(active: bool) -> void:
	_fade_mode_active = active
	for entry in _surface_entries:
		var mi := entry["mesh"] as MeshInstance3D
		if mi != null and is_instance_valid(mi):
			mi.set_surface_override_material(
				int(entry["surf_idx"]),
				entry["fade" if active else "opaque"] as ShaderMaterial
			)
	var shadow_mode := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if active else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for mi in _visual_meshes:
		if mi != null and is_instance_valid(mi):
			mi.cast_shadow = shadow_mode
	for proxy in _shadow_proxies:
		if proxy != null and is_instance_valid(proxy):
			proxy.visible = active


func _apply_cutout_params(cam_pos: Vector3, player: Node3D) -> void:
	var target_pos := player.global_position + Vector3(0.0, 1.02, 0.0)
	var feet_y := player.global_position.y
	for mat in _fade_depth_materials:
		mat.set_shader_parameter("cutout_target_pos", target_pos)
		mat.set_shader_parameter("cutout_camera_pos", cam_pos)
		mat.set_shader_parameter("cutout_feet_y", feet_y)
		mat.set_shader_parameter("cutout_active", _cutout_strength)
		mat.set_shader_parameter("cutout_inner_radius", cutout_inner_radius)
		mat.set_shader_parameter("cutout_outer_radius", cutout_outer_radius)
		mat.set_shader_parameter("object_fade_alpha", object_fade_alpha)
	for mat in _fade_color_materials:
		mat.set_shader_parameter("cutout_target_pos", target_pos)
		mat.set_shader_parameter("cutout_camera_pos", cam_pos)
		mat.set_shader_parameter("cutout_feet_y", feet_y)
		mat.set_shader_parameter("cutout_active", _cutout_strength)
		mat.set_shader_parameter("cutout_inner_radius", cutout_inner_radius)
		mat.set_shader_parameter("cutout_outer_radius", cutout_outer_radius)
		mat.set_shader_parameter("object_fade_alpha", object_fade_alpha)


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
		var cur_xf := mi.global_transform
		if not bool(entry["cache_valid"]) or cur_xf != (entry["cached_xf"] as Transform3D):
			entry["cached_xf"] = cur_xf
			entry["inv_xf"] = cur_xf.affine_inverse()
			entry["world_aabb"] = cur_xf * (entry["local_aabb"] as AABB)
			entry["cache_valid"] = true
		var inv_xf: Transform3D = entry["inv_xf"]
		var local_cam := inv_xf * cam_pos
		var aabb: AABB = entry["local_aabb"]
		for pt in sample_points:
			var dir := pt - cam_pos
			if dir.length_squared() <= 0.04:
				continue
			var seg_end := pt - dir.normalized() * 0.15
			var local_end := inv_xf * seg_end
			if aabb.intersects_segment(local_cam, local_end):
				return true
	return false
