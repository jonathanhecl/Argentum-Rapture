extends Node3D
## Switches to a fixed corner camera inside the cabin and smoothly fades the entire
## blocking cabin roof/overhang to semi-transparency while leaving a 100% clear
## circular window around the player outdoors.

const OPAQUE_SHADER: Shader = preload("res://assets/shaders/foliage_wind.gdshader")
const FADE_DEPTH_SHADER: Shader = preload("res://assets/shaders/occlusion_fade_depth.gdshader")
const FADE_COLOR_SHADER: Shader = preload("res://assets/shaders/occlusion_fade.gdshader")

@export var corner_camera_look_height: float = 1.15
@export var corner_camera_track_speed: float = 10.0
@export var roof_cutout_inner_radius: float = 1.25
@export var roof_cutout_outer_radius: float = 1.65
@export var roof_fade_alpha: float = 0.22
@export var roof_fade_in_speed: float = 9.0
@export var roof_fade_out_speed: float = 5.5

@onready var interior_trigger: Area3D = $InteriorTrigger
@onready var interior_camera: Camera3D = get_node_or_null("InteriorCamera") as Camera3D

var is_player_inside: bool = false
var _roof_node: Node3D = null
var _tracked_player: Node3D = null
var _cached_player: Node3D = null
var _surface_entries: Array[Dictionary] = []
var _fade_depth_materials: Array[ShaderMaterial] = []
var _fade_color_materials: Array[ShaderMaterial] = []
var _visual_meshes: Array[MeshInstance3D] = []
var _shadow_proxies: Array[MeshInstance3D] = []
var _roof_occluders: Array[Dictionary] = []
var _converted_opaque: Dictionary = {}
var _converted_fade: Dictionary = {}
var _cutout_strength: float = 0.0
var _fade_mode_active: bool = false


func _ready() -> void:
	add_to_group("building_interiors")
	_roof_node = _find_roof_node($Model)
	if _roof_node != null:
		_roof_node.visible = true
	if interior_camera != null:
		interior_camera.current = false
	_setup_roof_cutout_materials($Model)
	if interior_trigger != null:
		interior_trigger.body_entered.connect(_on_interior_body_entered)
		interior_trigger.body_exited.connect(_on_interior_body_exited)


func _find_roof_node(root: Node) -> Node3D:
	if root == null:
		return null
	if root is Node3D and root.name.begins_with("Env_Cabin_Roof"):
		return root
	for child in root.get_children():
		var found := _find_roof_node(child)
		if found != null:
			return found
	return null


func _setup_roof_cutout_materials(root: Node) -> void:
	if root == null:
		return
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		var is_roof_node := mi.name.begins_with("Env_Cabin_Roof")
		var is_cabin_body := mi.name.begins_with("Env_Medieval_Cabin")
		if (is_roof_node or is_cabin_body) and mi.mesh != null:
			var converted_any := false
			var proxy_surfaces: Array[Dictionary] = []
			for surf_idx in mi.mesh.get_surface_count():
				var active_mat := mi.get_active_material(surf_idx)
				if not (active_mat is StandardMaterial3D):
					continue
				var std_mat := active_mat as StandardMaterial3D
				if std_mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					continue
				if not is_roof_node and not ("Roof" in std_mat.resource_name):
					continue

				converted_any = true
				var opaque_mat: ShaderMaterial
				if _converted_opaque.has(std_mat):
					opaque_mat = _converted_opaque[std_mat] as ShaderMaterial
				else:
					opaque_mat = ShaderMaterial.new()
					opaque_mat.shader = OPAQUE_SHADER
					_populate_pbr_params(opaque_mat, std_mat)
					opaque_mat.set_shader_parameter("wind_sway_amount", 0.0)
					_converted_opaque[std_mat] = opaque_mat

				var depth_mat: ShaderMaterial
				if _converted_fade.has(std_mat):
					depth_mat = _converted_fade[std_mat] as ShaderMaterial
				else:
					var color_mat := ShaderMaterial.new()
					color_mat.shader = FADE_COLOR_SHADER
					color_mat.render_priority = 11
					_populate_pbr_params(color_mat, std_mat)
					color_mat.set_shader_parameter("wind_sway_amount", 0.0)
					color_mat.set_shader_parameter("object_fade_alpha", roof_fade_alpha)
					color_mat.set_shader_parameter("use_feet_mask", true)

					depth_mat = ShaderMaterial.new()
					depth_mat.shader = FADE_DEPTH_SHADER
					depth_mat.render_priority = 10
					depth_mat.next_pass = color_mat
					depth_mat.set_shader_parameter("wind_sway_amount", 0.0)
					depth_mat.set_shader_parameter("object_fade_alpha", roof_fade_alpha)
					depth_mat.set_shader_parameter("use_feet_mask", true)

					_converted_fade[std_mat] = depth_mat
					_fade_depth_materials.append(depth_mat)
					_fade_color_materials.append(color_mat)

				mi.set_surface_override_material(surf_idx, opaque_mat)
				_surface_entries.append({
					"mesh": mi,
					"surf_idx": surf_idx,
					"opaque": opaque_mat,
					"fade": depth_mat,
				})
				proxy_surfaces.append({
					"surf_idx": surf_idx,
					"opaque": opaque_mat,
				})

				var arrays := mi.mesh.surface_get_arrays(surf_idx)
				if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
					var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					if not verts.is_empty():
						var surf_aabb := AABB(verts[0], Vector3.ZERO)
						for i in range(1, verts.size()):
							surf_aabb = surf_aabb.expand(verts[i])
						_roof_occluders.append({
							"mesh": mi,
							"local_aabb": surf_aabb,
							"cached_xf": Transform3D(),
							"inv_xf": Transform3D(),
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
		_setup_roof_cutout_materials(child)


func _populate_pbr_params(mat: ShaderMaterial, sm: StandardMaterial3D) -> void:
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


func _on_interior_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		is_player_inside = true
		_tracked_player = body
		_cached_player = body
		if interior_camera != null:
			var look_target := body.global_position + Vector3(0.0, corner_camera_look_height, 0.0)
			if interior_camera.global_position.distance_squared_to(look_target) > 0.001:
				interior_camera.look_at(look_target, Vector3.UP)
		if body.has_method("set_interior_camera"):
			body.set_interior_camera(interior_camera)


func _on_interior_body_exited(body: Node3D) -> void:
	if body.is_in_group("player"):
		is_player_inside = false
		_tracked_player = null
		if body.has_method("set_interior_camera"):
			body.set_interior_camera(null)


func _process(delta: float) -> void:
	if is_player_inside and _tracked_player != null and is_instance_valid(_tracked_player) and interior_camera != null:
		var look_target := _tracked_player.global_position + Vector3(0.0, corner_camera_look_height, 0.0)
		if interior_camera.global_position.distance_squared_to(look_target) > 0.001:
			var desired_xf := interior_camera.global_transform.looking_at(look_target, Vector3.UP)
			var weight := 1.0 - exp(-corner_camera_track_speed * delta)
			interior_camera.global_transform.basis = (
				interior_camera.global_transform.basis.orthonormalized().slerp(
					desired_xf.basis.orthonormalized(),
					weight
				)
			)

	if _surface_entries.is_empty():
		return

	var player := _resolve_player()
	var viewport := get_viewport()
	var active_cam := viewport.get_camera_3d() if viewport != null else null
	if player == null or active_cam == null:
		return

	var cam_pos := active_cam.global_position
	var occluded := false
	if not is_player_inside and active_cam != interior_camera and player.global_position.distance_squared_to(global_position) <= 196.0:
		occluded = _is_blocked_by_roof(cam_pos, player)

	var target_strength := 1.0 if occluded else 0.0
	var rate := roof_fade_in_speed if target_strength > _cutout_strength else roof_fade_out_speed
	_cutout_strength = move_toward(_cutout_strength, target_strength, rate * delta)

	if _cutout_strength > 0.001:
		if not _fade_mode_active:
			_set_fade_mode(true)
		var target_pos := player.global_position + Vector3(0.0, 1.02, 0.0)
		var feet_y := player.global_position.y
		for mat in _fade_depth_materials:
			mat.set_shader_parameter("cutout_target_pos", target_pos)
			mat.set_shader_parameter("cutout_camera_pos", cam_pos)
			mat.set_shader_parameter("cutout_feet_y", feet_y)
			mat.set_shader_parameter("cutout_active", _cutout_strength)
			mat.set_shader_parameter("cutout_inner_radius", roof_cutout_inner_radius)
			mat.set_shader_parameter("cutout_outer_radius", roof_cutout_outer_radius)
			mat.set_shader_parameter("object_fade_alpha", roof_fade_alpha)
		for mat in _fade_color_materials:
			mat.set_shader_parameter("cutout_target_pos", target_pos)
			mat.set_shader_parameter("cutout_camera_pos", cam_pos)
			mat.set_shader_parameter("cutout_feet_y", feet_y)
			mat.set_shader_parameter("cutout_active", _cutout_strength)
			mat.set_shader_parameter("cutout_inner_radius", roof_cutout_inner_radius)
			mat.set_shader_parameter("cutout_outer_radius", roof_cutout_outer_radius)
			mat.set_shader_parameter("object_fade_alpha", roof_fade_alpha)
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


func _resolve_player() -> Node3D:
	if _tracked_player != null and is_instance_valid(_tracked_player):
		return _tracked_player
	if _cached_player != null and is_instance_valid(_cached_player):
		return _cached_player
	var tree := get_tree()
	if tree != null:
		_cached_player = tree.get_first_node_in_group("player") as Node3D
		return _cached_player
	return null


func _is_blocked_by_roof(cam_pos: Vector3, player: Node3D) -> bool:
	var sample_points: Array[Vector3] = [
		player.global_position + Vector3(0.0, 1.45, 0.0),
		player.global_position + Vector3(0.0, 1.02, 0.0),
	]
	for entry in _roof_occluders:
		var mi := entry["mesh"] as MeshInstance3D
		if mi == null or not is_instance_valid(mi) or not mi.is_visible_in_tree():
			continue
		var cur_xf := mi.global_transform
		if not bool(entry["cache_valid"]) or cur_xf != (entry["cached_xf"] as Transform3D):
			entry["cached_xf"] = cur_xf
			entry["inv_xf"] = cur_xf.affine_inverse()
			entry["cache_valid"] = true
		var inv_xf: Transform3D = entry["inv_xf"]
		var local_cam := inv_xf * cam_pos
		var aabb: AABB = entry["local_aabb"]
		for pt in sample_points:
			var dir := pt - cam_pos
			if dir.length_squared() <= 0.04:
				continue
			var seg_end := pt - dir.normalized() * 0.12
			var local_end := inv_xf * seg_end
			if aabb.intersects_segment(local_cam, local_end):
				return true
	return false
