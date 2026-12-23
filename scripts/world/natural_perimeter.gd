class_name NaturalPerimeter
extends Node3D
## Generates a continuous, organic woodland clearing boundary composed of sculpted
## mossy boulders/ridges, interwoven round bushes, dense forest-edge trees, and
## matching solid collision segments that lock cleanly into the eastern lagoon.

const ROCK_WEATHER_SHADER: Shader = preload("res://assets/shaders/rock_weather.gdshader")
const OPAQUE_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind.gdshader")
const CUTOUT_WIND_SHADER: Shader = preload("res://assets/shaders/foliage_wind_cutout.gdshader")
const LAGOON_SCRIPT: Script = preload("res://scripts/world/lagoon_shore.gd")

const ROCK_SCENES: Array[PackedScene] = [
	preload("res://assets/models/environment/rock_boulder_granite.glb"),
	preload("res://assets/models/environment/rock_boulder_sandstone.glb"),
	preload("res://assets/models/environment/rock_ridge_dark_moss.glb"),
	preload("res://assets/models/environment/rock_slab_moss.glb"),
	preload("res://assets/models/environment/rock_medium_brown.glb"),
]
const BUSH_SCENE: PackedScene = preload("res://assets/models/environment/foliage_bush_round.glb")
const TREE_SCENES: Array[PackedScene] = [
	preload("res://assets/models/environment/tree_broadleaf_dense.glb"),
	preload("res://assets/models/environment/tree_oak_ivy.glb"),
	preload("res://assets/models/environment/tree_maple_green.glb"),
	preload("res://assets/models/environment/tree_poplar_green.glb"),
	preload("res://assets/models/environment/tree_autumn_gold.glb"),
]
const TREE_SCALE_MIN: Array[float] = [0.95, 0.92, 0.98, 0.86, 0.86]
const TREE_SCALE_MAX: Array[float] = [1.15, 1.10, 1.16, 1.04, 1.02]

@export var seed_value: int = 9137

var _shared_materials: Dictionary = {}


func _ready() -> void:
	for child in get_children():
		child.queue_free()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var chain: Array[Dictionary] = _build_perimeter_chain()
	if chain.size() < 2:
		return

	_build_rock_collision(chain)
	_build_rock_multimeshes(chain, rng)
	_build_bush_multimesh(chain, rng)
	_build_tree_multimeshes(chain, rng)


func _build_perimeter_chain() -> Array[Dictionary]:
	# Control polyline starts and ends inside the eastern lagoon water (wd = -1.75)
	# so both headlands lock tightly into LagoonShore's WaterBarrier with zero gap.
	var start_x: float = float(LAGOON_SCRIPT.call("get_shore_x_for_z", -4.2, -1.75))
	var end_x: float = float(LAGOON_SCRIPT.call("get_shore_x_for_z", 11.5, -1.75))

	var raw_pts: Array[Vector2] = [
		Vector2(start_x, -4.2),
		Vector2(25.8, -7.8),
		Vector2(26.6, -15.0),
		Vector2(26.8, -22.8),
	]
	raw_pts.append_array(_arc_points(Vector2(22.6, -22.8), 4.2, 0.0, -PI * 0.5, 5))
	raw_pts.append(Vector2(-22.6, -27.0))
	raw_pts.append_array(_arc_points(Vector2(-22.6, -22.8), 4.2, -PI * 0.5, -PI, 5))
	raw_pts.append(Vector2(-26.8, 22.8))
	raw_pts.append_array(_arc_points(Vector2(-22.6, 22.8), 4.2, PI, PI * 0.5, 5))
	raw_pts.append(Vector2(22.6, 27.0))
	raw_pts.append_array(_arc_points(Vector2(22.6, 22.8), 4.2, PI * 0.5, 0.0, 5))
	raw_pts.append(Vector2(26.6, 17.5))
	raw_pts.append(Vector2(26.2, 13.8))
	raw_pts.append(Vector2(end_x, 11.5))

	# Resample evenly (~2.1m spacing)
	var total_len: float = 0.0
	var cum_len: Array[float] = [0.0]
	for i in range(1, raw_pts.size()):
		total_len += raw_pts[i - 1].distance_to(raw_pts[i])
		cum_len.append(total_len)

	const SPACING: float = 2.1
	var steps: int = maxi(8, int(round(total_len / SPACING)))
	var sampled: Array[Vector2] = []
	var seg_idx: int = 0
	for s in range(steps + 1):
		var target_d: float = (float(s) / float(steps)) * total_len
		while seg_idx < cum_len.size() - 2 and cum_len[seg_idx + 1] < target_d:
			seg_idx += 1
		var d0: float = cum_len[seg_idx]
		var d1: float = cum_len[seg_idx + 1]
		var t: float = clampf((target_d - d0) / maxf(d1 - d0, 0.0001), 0.0, 1.0)
		sampled.append(raw_pts[seg_idx].lerp(raw_pts[seg_idx + 1], t))

	# Compute outward normals and smooth organic undulation (faded to 0 at lagoon ends)
	var chain: Array[Dictionary] = []
	var n: int = sampled.size()
	var center := Vector2(0.0, 0.0)
	for i in range(n):
		var p_prev: Vector2 = sampled[maxi(0, i - 1)]
		var p_next: Vector2 = sampled[mini(n - 1, i + 1)]
		var tangent: Vector2 = (p_next - p_prev).normalized()
		var out_n: Vector2 = Vector2(tangent.y, -tangent.x).normalized()
		if out_n.dot((sampled[i] - center).normalized()) < 0.0:
			out_n = -out_n

		var dist_from_end: float = minf(float(i), float(n - 1 - i))
		var end_fade: float = clampf(dist_from_end / 4.0, 0.0, 1.0)
		var arc_frac: float = float(i) / float(maxi(1, n - 1))
		var wave: float = (0.62 * sin(arc_frac * TAU * 4.5 + 0.4) + 0.33 * cos(arc_frac * TAU * 9.0 - 0.7)) * end_fade
		var final_pos: Vector2 = sampled[i] + out_n * wave
		chain.append({
			"pos": final_pos,
			"outward": out_n,
			"tangent": tangent,
		})
	return chain


func _arc_points(center: Vector2, radius: float, start_ang: float, end_ang: float, segs: int) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	for i in range(segs + 1):
		var t: float = float(i) / float(maxi(1, segs))
		var a: float = lerpf(start_ang, end_ang, t)
		pts.append(center + Vector2(cos(a) * radius, sin(a) * radius))
	return pts


func _build_rock_collision(chain: Array[Dictionary]) -> void:
	var body := StaticBody3D.new()
	body.name = "PerimeterRockBody"
	body.add_to_group("surface_stone")
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)

	for i in range(chain.size() - 1):
		var p0: Vector2 = chain[i]["pos"]
		var p1: Vector2 = chain[i + 1]["pos"]
		var seg: Vector2 = p1 - p0
		var seg_len: float = seg.length()
		if seg_len < 0.1:
			continue
		var mid: Vector2 = (p0 + p1) * 0.5
		var angle_y: float = atan2(seg.x, seg.y)

		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.55, 2.8, seg_len + 0.55)
		col.shape = box
		col.position = Vector3(mid.x, 1.35, mid.y)
		col.rotation = Vector3(0.0, angle_y, 0.0)
		body.add_child(col)


func _build_rock_multimeshes(chain: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var mesh_count: int = ROCK_SCENES.size()
	var groups: Array[Array] = []
	for _i in range(mesh_count):
		groups.append([] as Array[Transform3D])

	for i in range(chain.size()):
		var entry: Dictionary = chain[i]
		var p: Vector2 = entry["pos"]
		var out_n: Vector2 = entry["outward"]
		var tang: Vector2 = entry["tangent"]
		var is_south: bool = p.y > 23.0
		var tang_yaw: float = atan2(tang.x, tang.y)

		# Primary continuous boulder/ridge along the contour
		var primary_idx: int = rng.randi_range(0, mesh_count - 1)
		var sc: float = rng.randf_range(0.88, 1.18) if is_south else rng.randf_range(1.05, 1.55)
		var sy: float = sc * rng.randf_range(0.82, 1.14)
		var yaw: float = tang_yaw + rng.randf_range(-0.42, 0.42)
		var tilt_x: float = rng.randf_range(-0.08, 0.08)
		var tilt_z: float = rng.randf_range(-0.08, 0.08)
		var basis := Basis.from_euler(Vector3(tilt_x, yaw, tilt_z)).scaled(Vector3(sc, sy, sc))
		var y_sink: float = rng.randf_range(-0.18, -0.08)
		(groups[primary_idx] as Array[Transform3D]).append(Transform3D(basis, Vector3(p.x, y_sink, p.y)))

		# Secondary staggered flank boulder/slab (~50% of points) for geological layering
		if rng.randf() < 0.52:
			var sec_idx: int = rng.randi_range(0, mesh_count - 1)
			var side_sign: float = 1.0 if rng.randf() >= 0.45 else -1.0
			var off: Vector2 = out_n * (side_sign * rng.randf_range(0.60, 1.10)) + tang * rng.randf_range(-0.65, 0.65)
			var sec_pos: Vector2 = p + off
			var s_sc: float = rng.randf_range(0.62, 0.92) if is_south else rng.randf_range(0.65, 1.05)
			var s_sy: float = s_sc * rng.randf_range(0.76, 1.18)
			var s_basis := Basis.from_euler(Vector3(rng.randf_range(-0.10, 0.10), rng.randf_range(0.0, TAU), rng.randf_range(-0.10, 0.10))).scaled(Vector3(s_sc, s_sy, s_sc))
			(groups[sec_idx] as Array[Transform3D]).append(Transform3D(s_basis, Vector3(sec_pos.x, rng.randf_range(-0.16, -0.06), sec_pos.y)))

	for i in range(mesh_count):
		var xforms: Array[Transform3D] = groups[i] as Array[Transform3D]
		if xforms.is_empty():
			continue
		var mesh := _extract_mesh(ROCK_SCENES[i])
		if mesh == null:
			continue
		for surf_idx in range(mesh.get_surface_count()):
			var surf_mat := mesh.surface_get_material(surf_idx)
			if surf_mat is StandardMaterial3D:
				var arrays := mesh.surface_get_arrays(surf_idx)
				var has_col: bool = arrays.size() > Mesh.ARRAY_COLOR and arrays[Mesh.ARRAY_COLOR] is PackedColorArray and not (arrays[Mesh.ARRAY_COLOR] as PackedColorArray).is_empty()
				mesh.surface_set_material(surf_idx, _get_rock_material(surf_mat as StandardMaterial3D, has_col))
		_spawn_multimesh("PerimeterRocks_%d" % i, mesh, xforms, true)


func _build_bush_multimesh(chain: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var xforms: Array[Transform3D] = []
	for i in range(chain.size()):
		if rng.randf() > 0.66:
			continue
		var entry: Dictionary = chain[i]
		var p: Vector2 = entry["pos"]
		var out_n: Vector2 = entry["outward"]
		var tang: Vector2 = entry["tangent"]
		var side_sign: float = -1.0 if rng.randf() < 0.42 else 1.0
		var bp: Vector2 = p + out_n * (side_sign * rng.randf_range(0.55, 1.35)) + tang * rng.randf_range(-0.75, 0.75)
		var wd: float = float(LAGOON_SCRIPT.call("get_water_distance", Vector3(bp.x, 0.0, bp.y)))
		if wd < 0.8:
			continue
		var sc: float = rng.randf_range(0.72, 1.05)
		var basis := Basis.from_euler(Vector3(0.0, rng.randf_range(0.0, TAU), 0.0)).scaled(Vector3(sc, sc * rng.randf_range(0.88, 1.12), sc))
		xforms.append(Transform3D(basis, Vector3(bp.x, -0.02, bp.y)))

	if xforms.is_empty():
		return
	var mesh := _extract_mesh(BUSH_SCENE)
	if mesh == null:
		return
	_apply_wind_materials(mesh, 0.22, 0.08, 1.05, 0.34)
	_spawn_multimesh("PerimeterBushes", mesh, xforms, false)


func _build_tree_multimeshes(chain: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	var species_count: int = TREE_SCENES.size()
	var groups: Array[Array] = []
	for _i in range(species_count):
		groups.append([] as Array[Transform3D])

	for i in range(chain.size()):
		if i % 2 != 0 and rng.randf() > 0.42:
			continue
		var entry: Dictionary = chain[i]
		var p: Vector2 = entry["pos"]
		var out_n: Vector2 = entry["outward"]
		var tang: Vector2 = entry["tangent"]
		var is_south: bool = p.y > 22.0
		var dist_out: float = rng.randf_range(3.6, 4.8) if is_south else rng.randf_range(2.4, 4.2)
		var tp: Vector2 = p + out_n * dist_out + tang * rng.randf_range(-0.9, 0.9)
		var wd: float = float(LAGOON_SCRIPT.call("get_water_distance", Vector3(tp.x, 0.0, tp.y)))
		if wd < 1.8:
			continue
		var sp_idx: int = rng.randi_range(0, species_count - 1)
		var sc: float = rng.randf_range(TREE_SCALE_MIN[sp_idx], TREE_SCALE_MAX[sp_idx])
		var basis := Basis.from_euler(Vector3(0.0, rng.randf_range(0.0, TAU), 0.0)).scaled(Vector3(sc, sc * rng.randf_range(0.94, 1.06), sc))
		(groups[sp_idx] as Array[Transform3D]).append(Transform3D(basis, Vector3(tp.x, -0.04, tp.y)))

	for i in range(species_count):
		var xforms: Array[Transform3D] = groups[i] as Array[Transform3D]
		if xforms.is_empty():
			continue
		var mesh := _extract_mesh(TREE_SCENES[i])
		if mesh == null:
			continue
		_apply_wind_materials(mesh, 0.25, 0.05, 4.8, 0.30)
		_spawn_multimesh("PerimeterTrees_%d" % i, mesh, xforms, false)


func _spawn_multimesh(node_name: String, mesh: Mesh, xforms: Array[Transform3D], cast_shadows: bool) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for idx in range(xforms.size()):
		mm.set_instance_transform(idx, xforms[idx])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _extract_mesh(scene: PackedScene) -> Mesh:
	if scene == null:
		return null
	var inst: Node = scene.instantiate()
	var found: Mesh = null
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				found = mi.mesh.duplicate() as Mesh
				break
		for c in cur.get_children():
			stack.append(c)
	inst.free()
	return found


func _apply_wind_materials(mesh: Mesh, sway: float, flutter: float, height_scale: float, backlight: float) -> void:
	var mesh_height: float = maxf(mesh.get_aabb().size.y, 1.0)
	var eff_height: float = maxf(height_scale, mesh_height)
	for surf_idx in range(mesh.get_surface_count()):
		var surf_mat := mesh.surface_get_material(surf_idx)
		if not (surf_mat is StandardMaterial3D):
			continue
		var std_mat := surf_mat as StandardMaterial3D
		var is_cutout: bool = std_mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		if std_mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and not is_cutout:
			continue
		var arrays := mesh.surface_get_arrays(surf_idx)
		var has_uv2: bool = arrays.size() > Mesh.ARRAY_TEX_UV2 and arrays[Mesh.ARRAY_TEX_UV2] is PackedVector2Array and not (arrays[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).is_empty()
		var has_col: bool = arrays.size() > Mesh.ARRAY_COLOR and arrays[Mesh.ARRAY_COLOR] is PackedColorArray and not (arrays[Mesh.ARRAY_COLOR] as PackedColorArray).is_empty()
		mesh.surface_set_material(surf_idx, _get_wind_material(std_mat, sway, flutter, eff_height, is_cutout, has_uv2, has_col, backlight))


func _get_rock_material(sm: StandardMaterial3D, has_col: bool) -> ShaderMaterial:
	var key: String = "rock_%d_%d" % [sm.get_instance_id(), int(has_col)]
	if _shared_materials.has(key):
		return _shared_materials[key] as ShaderMaterial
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
	var has_normal: bool = sm.normal_enabled and sm.normal_texture != null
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


func _get_wind_material(
	sm: StandardMaterial3D,
	sway: float,
	flutter: float,
	height_scale: float,
	is_cutout: bool,
	has_uv2: bool,
	has_col: bool,
	backlight: float
) -> ShaderMaterial:
	var key: String = "wind_%d_%s_%s_%d_%d_%d" % [sm.get_instance_id(), str(sway), str(height_scale), int(is_cutout), int(has_uv2), int(has_col)]
	if _shared_materials.has(key):
		return _shared_materials[key] as ShaderMaterial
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
	var has_normal: bool = sm.normal_enabled and sm.normal_texture != null
	mat.set_shader_parameter("use_normal_map", has_normal)
	if sm.normal_texture != null:
		mat.set_shader_parameter("normal_texture", sm.normal_texture)
	mat.set_shader_parameter("normal_scale", sm.normal_scale)
	mat.set_shader_parameter("uv1_scale", sm.uv1_scale)
	mat.set_shader_parameter("uv1_offset", sm.uv1_offset)

	var is_bark: bool = sm.resource_name.to_lower().contains("bark")
	var is_foliage: bool = (not is_bark) and (is_cutout or sm.resource_name.to_lower().contains("foliage"))
	mat.set_shader_parameter("wind_sway_amount", sway)
	mat.set_shader_parameter("wind_leaf_flutter", (0.025 if has_uv2 else 0.0) if is_bark else flutter)
	mat.set_shader_parameter("wind_height_scale", height_scale)
	mat.set_shader_parameter("use_vertex_wind_weights", has_uv2)
	mat.set_shader_parameter("use_vertex_ao", has_col)
	mat.set_shader_parameter("is_foliage_surface", is_foliage)
	mat.set_shader_parameter("interaction_scale", 1.05)
	mat.set_shader_parameter("snow_receptivity", 1.0)
	mat.set_shader_parameter("backlight_strength", backlight if is_foliage else 0.0)
	_shared_materials[key] = mat
	return mat
