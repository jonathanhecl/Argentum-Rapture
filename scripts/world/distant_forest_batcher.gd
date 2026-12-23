class_name DistantForestBatcher
extends Node3D
## Batches all Ring* trees and EdgeBush* instances under DistantForest into a handful
## of MultiMeshInstance3D nodes using the opaque global-wind shader (no discard, cull_back).
## Keeps the editor scene fully editable by only batching at runtime.

const OPAQUE_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind.gdshader")

var _shared_materials: Dictionary = {}


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_batch_children()


func _batch_children() -> void:
	var groups: Dictionary = {}
	var to_remove: Array[Node] = []
	var root_inv_xf: Transform3D = global_transform.affine_inverse()

	for child in get_children():
		if child.name == "ForestFloor":
			continue
		if child is MultiMeshInstance3D:
			continue
		var is_bush := child.name.begins_with("EdgeBush")
		var sway: float = 0.14 if is_bush else 0.25
		var flutter: float = 0.045 if is_bush else 0.05
		var height_scale: float = 0.90 if is_bush else 4.8
		var meshes: Array[MeshInstance3D] = []
		_collect_meshes(child, meshes)
		if meshes.is_empty():
			continue
		for mi in meshes:
			if mi.mesh == null:
				continue
			var key := "%d_%s" % [mi.mesh.get_instance_id(), "bush" if is_bush else "tree"]
			if not groups.has(key):
				groups[key] = {
					"name": "Batched_%s_%d" % ["Bushes" if is_bush else "Trees", groups.size()],
					"mesh": mi.mesh,
					"sway": sway,
					"flutter": flutter,
					"height_scale": height_scale,
					"transforms": [] as Array[Transform3D],
				}
			var rel_xf: Transform3D = root_inv_xf * mi.global_transform
			(groups[key]["transforms"] as Array[Transform3D]).append(rel_xf)
		to_remove.append(child)

	for group_data in groups.values():
		var mesh: Mesh = group_data["mesh"] as Mesh
		var transforms: Array[Transform3D] = group_data["transforms"]
		if mesh == null or transforms.is_empty():
			continue

		var sway: float = float(group_data["sway"])
		var flutter: float = float(group_data["flutter"])
		var height_scale: float = float(group_data["height_scale"])
		var batched_mesh := mesh.duplicate() as Mesh
		for surf_idx in range(batched_mesh.get_surface_count()):
			var surf_mat := mesh.surface_get_material(surf_idx)
			if surf_mat is StandardMaterial3D:
				var smat := _get_or_create_wind_material(surf_mat as StandardMaterial3D, sway, flutter, height_scale)
				batched_mesh.surface_set_material(surf_idx, smat)

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = batched_mesh
		mm.instance_count = transforms.size()
		for i in range(transforms.size()):
			mm.set_instance_transform(i, transforms[i])

		var mmi := MultiMeshInstance3D.new()
		mmi.name = String(group_data["name"])
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		add_child(mmi)

	for node in to_remove:
		remove_child(node)
		node.queue_free()


func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_meshes(child, out)


func _get_or_create_wind_material(sm: StandardMaterial3D, sway: float, flutter: float, height_scale: float) -> ShaderMaterial:
	var key := "%d_%s_%s" % [sm.get_instance_id(), str(sway), str(height_scale)]
	if _shared_materials.has(key):
		return _shared_materials[key] as ShaderMaterial

	var mat := ShaderMaterial.new()
	mat.shader = OPAQUE_WIND_SHADER
	mat.set_shader_parameter("albedo_color", sm.albedo_color)
	if sm.albedo_texture != null:
		mat.set_shader_parameter("albedo_texture", sm.albedo_texture)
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
	mat.set_shader_parameter("wind_sway_amount", sway)
	mat.set_shader_parameter("wind_leaf_flutter", 0.0 if is_bark else flutter)
	mat.set_shader_parameter("wind_height_scale", height_scale)
	_shared_materials[key] = mat
	return mat
