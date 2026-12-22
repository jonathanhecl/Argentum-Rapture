@tool
class_name LagoonShore
extends Node3D
## Forest-edge sandy lagoon shoreline on the east flank of the clearing.
## Generates opaque seabed, feathered beach apron, clipped animated water surface,
## ground cutout overrides, sand surface sensors, wading floor collider,
## an impassable waterline barrier (no swimming), and ambient wave audio.

const WATER_SHADER: Shader = preload("res://assets/shaders/lagoon_water.gdshader")
const SEABED_SHADER: Shader = preload("res://assets/shaders/shore_seabed.gdshader")
const SAND_SHADER: Shader = preload("res://assets/shaders/shore_sand.gdshader")
const GROUND_CUTOUT_SHADER: Shader = preload("res://assets/shaders/lagoon_ground_cutout.gdshader")
const WATER_NORM_A: Texture2D = preload("res://assets/textures/water_normal_a.png")
const WATER_NORM_B: Texture2D = preload("res://assets/textures/water_normal_b.png")
const SAND_ALBEDO: Texture2D = preload("res://assets/textures/shore_sand_albedo.png")
const SAND_NORMAL: Texture2D = preload("res://assets/textures/shore_sand_normal.png")
const SAND_ROUGHNESS: Texture2D = preload("res://assets/textures/shore_sand_roughness.png")
const WAVE_AUDIO_STREAM: AudioStream = preload("res://assets/audio/ambient_lagoon_waves.wav")
const AMBIENT_3D_SCRIPT: Script = preload("res://scripts/ambient_audio_3d.gd")
const LAGOON_FISH_SCRIPT: Script = preload("res://scripts/world/lagoon_fish.gd")

var _water_material: ShaderMaterial = null

# Shared cove basin geometry (also queried by FoliageScatter)
const BASIN_CENTER: Vector2 = Vector2(28.0, 3.5)
const BASIN_RX: float = 10.6
const BASIN_RZ: float = 11.2
const WATER_LEVEL: float = 0.09
const BEACH_BLEND_OUTER: float = 4.2
const BEACH_BLEND_INNER: float = 2.6
const WATER_BARRIER_DIST: float = -1.35


static func get_water_distance(world_pos: Vector3) -> float:
	## Approximate signed distance in meters to the curved lagoon waterline.
	## < 0 inside water, 0 at waterline, 0..4.2 walkable sandy beach, > 4.2 meadow grass.
	var dx: float = (world_pos.x - BASIN_CENTER.x) / BASIN_RX
	var dz: float = (world_pos.z - BASIN_CENTER.y) / BASIN_RZ
	var base_dist: float = (sqrt(dx * dx + dz * dz) - 1.0) * minf(BASIN_RX, BASIN_RZ)
	var undulation: float = 0.65 * sin(world_pos.z * 0.42) + 0.35 * cos(world_pos.z * 0.85)
	return base_dist + undulation


static func get_shore_x_for_z(z: float, target_dist: float = 0.0) -> float:
	## Solve approximate western shoreline X for a given Z and signed water distance.
	var lo: float = 11.0
	var hi: float = BASIN_CENTER.x
	for _i in range(18):
		var mid: float = (lo + hi) * 0.5
		if get_water_distance(Vector3(mid, 0.0, z)) > target_dist:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * 0.5


func _ready() -> void:
	add_to_group("wind_responsive")
	_clear_generated()
	_build_beach_and_seabed()
	_build_water_surface()
	_build_lagoon_fish()
	call_deferred("_apply_ground_cutouts")
	if not Engine.is_editor_hint():
		_build_sand_collision_and_sensors()
		_build_water_barrier()
		_build_lagoon_audio()


func get_wind_materials() -> Array[ShaderMaterial]:
	if _water_material != null:
		return [_water_material]
	return []


func _clear_generated() -> void:
	for child in get_children():
		child.queue_free()


static func sample_sand_height_static(world_pos: Vector3) -> float:
	var wd: float = get_water_distance(world_pos)
	if wd >= 0.0:
		# Beach berm gently crowns above water, then feathers cleanly down to GroundMeadow (Y=0.0)
		var outer_t: float = clampf((wd - 2.2) / (BEACH_BLEND_OUTER - 2.2), 0.0, 1.0)
		var crown: float = lerpf(WATER_LEVEL, 0.115, smoothstep(0.0, 1.5, wd))
		return lerpf(crown, 0.004, outer_t * outer_t)
	# Smooth ankle-deep walkable wading shelf right inside the waterline
	if wd >= -1.0:
		var t: float = clampf(-wd / 1.0, 0.0, 1.0)
		return lerpf(WATER_LEVEL, 0.0, smoothstep(0.0, 1.0, t))
	# Deeper lagoon basin drops smoothly around the full 360-degree cove
	var deep_t: float = clampf((-wd - 1.0) / 6.5, 0.0, 1.0)
	return lerpf(0.0, -1.85, smoothstep(0.0, 1.0, deep_t))


func _sample_sand_height(world_pos: Vector3) -> float:
	return sample_sand_height_static(world_pos)


func _build_beach_and_seabed() -> void:
	const X_MIN: float = 11.5
	const X_MAX: float = 46.0
	const Z_MIN: float = -15.0
	const Z_MAX: float = 22.0
	const SEGS_X: int = 88
	const SEGS_Z: int = 76

	var verts: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	var wds: Array[float] = []
	var seabed_cols: Array[Color] = []
	var apron_cols: Array[Color] = []

	for iz in range(SEGS_Z + 1):
		var tz: float = float(iz) / float(SEGS_Z)
		var wz: float = lerpf(Z_MIN, Z_MAX, tz)
		for ix in range(SEGS_X + 1):
			var tx: float = float(ix) / float(SEGS_X)
			var wx: float = lerpf(X_MIN, X_MAX, tx)
			var wp := Vector3(wx, 0.0, wz)
			var wd: float = get_water_distance(wp)
			var wy: float = _sample_sand_height(wp)
			var sand_alpha: float = 1.0 - smoothstep(BEACH_BLEND_INNER, BEACH_BLEND_OUTER, wd)
			var wetness: float = 1.0 - smoothstep(0.45, 1.45, wd)
			var depth_silt: float = smoothstep(-0.25, -2.5, wd)
			verts.append(Vector3(wx, wy, wz))
			uvs.append(Vector2(wx * 0.25, wz * 0.25))
			wds.append(wd)
			seabed_cols.append(Color(1.0, wetness, depth_silt, 1.0))
			apron_cols.append(Color(sand_alpha, wetness, 0.0, 1.0))

	var st_seabed := SurfaceTool.new()
	st_seabed.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_apron := SurfaceTool.new()
	st_apron.begin(Mesh.PRIMITIVE_TRIANGLES)

	var stride: int = SEGS_X + 1
	var seabed_has_tris: bool = false
	var apron_has_tris: bool = false
	for iz in range(SEGS_Z):
		for ix in range(SEGS_X):
			var i0: int = iz * stride + ix
			var i1: int = i0 + 1
			var i2: int = i0 + stride
			var i3: int = i2 + 1
			var min_wd: float = minf(minf(wds[i0], wds[i1]), minf(wds[i2], wds[i3]))
			var max_wd: float = maxf(maxf(wds[i0], wds[i1]), maxf(wds[i2], wds[i3]))

			# Opaque seabed & wet beach (visible to screen_texture/depth_texture for real refraction)
			if min_wd <= BEACH_BLEND_INNER + 0.15:
				seabed_has_tris = true
				for idx in [i0, i1, i3, i0, i3, i2]:
					st_seabed.set_color(seabed_cols[idx])
					st_seabed.set_uv(uvs[idx])
					st_seabed.add_vertex(verts[idx])

			# Feathered dry outer beach apron blending smoothly onto meadow grass
			if max_wd >= BEACH_BLEND_INNER - 0.15 and min_wd <= BEACH_BLEND_OUTER + 0.25:
				apron_has_tris = true
				for idx in [i0, i1, i3, i0, i3, i2]:
					st_apron.set_color(apron_cols[idx])
					st_apron.set_uv(uvs[idx])
					st_apron.add_vertex(verts[idx])

	if seabed_has_tris:
		st_seabed.generate_normals()
		st_seabed.generate_tangents()
		var seabed_mat := ShaderMaterial.new()
		seabed_mat.shader = SEABED_SHADER
		seabed_mat.set_shader_parameter("albedo_tex", SAND_ALBEDO)
		seabed_mat.set_shader_parameter("normal_tex", SAND_NORMAL)
		seabed_mat.set_shader_parameter("roughness_tex", SAND_ROUGHNESS)

		var seabed_mi := MeshInstance3D.new()
		seabed_mi.name = "LagoonSeabed"
		seabed_mi.mesh = st_seabed.commit()
		seabed_mi.material_override = seabed_mat
		seabed_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(seabed_mi)

	if apron_has_tris:
		st_apron.generate_normals()
		st_apron.generate_tangents()
		var apron_mat := ShaderMaterial.new()
		apron_mat.shader = SAND_SHADER
		apron_mat.set_shader_parameter("albedo_tex", SAND_ALBEDO)
		apron_mat.set_shader_parameter("normal_tex", SAND_NORMAL)
		apron_mat.set_shader_parameter("roughness_tex", SAND_ROUGHNESS)

		var apron_mi := MeshInstance3D.new()
		apron_mi.name = "BeachApron"
		apron_mi.mesh = st_apron.commit()
		apron_mi.material_override = apron_mat
		apron_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(apron_mi)


func _build_water_surface() -> void:
	const X_MIN: float = 16.5
	const X_MAX: float = 41.0
	const Z_MIN: float = -10.0
	const Z_MAX: float = 17.0
	const SEGS_X: int = 96
	const SEGS_Z: int = 88

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	var cols: Array[Color] = []
	var wds: Array[float] = []

	for iz in range(SEGS_Z + 1):
		var tz: float = float(iz) / float(SEGS_Z)
		var wz: float = lerpf(Z_MIN, Z_MAX, tz)
		for ix in range(SEGS_X + 1):
			var tx: float = float(ix) / float(SEGS_X)
			var wx: float = lerpf(X_MIN, X_MAX, tx)
			var wd: float = get_water_distance(Vector3(wx, 0.0, wz))
			var shore_factor: float = clampf(-wd / 2.2, 0.0, 1.0)
			verts.append(Vector3(wx, WATER_LEVEL, wz))
			uvs.append(Vector2(tx, tz))
			cols.append(Color(shore_factor, 0.0, 0.0, 1.0))
			wds.append(wd)

	var stride: int = SEGS_X + 1
	for iz in range(SEGS_Z):
		for ix in range(SEGS_X):
			var i0: int = iz * stride + ix
			var i1: int = i0 + 1
			var i2: int = i0 + stride
			var i3: int = i2 + 1
			var min_wd: float = minf(minf(wds[i0], wds[i1]), minf(wds[i2], wds[i3]))
			# Clip water mesh tightly beneath the sand berm so it never pokes onto dry grass
			if min_wd >= 0.28:
				continue
			for idx in [i0, i1, i3, i0, i3, i2]:
				st.set_color(cols[idx])
				st.set_uv(uvs[idx])
				st.set_normal(Vector3.UP)
				st.add_vertex(verts[idx])

	st.generate_tangents()

	var mat := ShaderMaterial.new()
	mat.shader = WATER_SHADER
	mat.set_shader_parameter("normal_tex_a", WATER_NORM_A)
	mat.set_shader_parameter("normal_tex_b", WATER_NORM_B)
	_water_material = mat

	var mi := MeshInstance3D.new()
	mi.name = "WaterSurface"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_lagoon_fish() -> void:
	var fish := Node3D.new()
	fish.name = "LagoonFish"
	fish.set_script(LAGOON_FISH_SCRIPT)
	add_child(fish)


func _apply_ground_cutouts() -> void:
	var env_node := get_parent()
	if env_node == null:
		return
	var world_root := env_node.get_parent()
	if world_root == null:
		return

	for target_path in ["GroundMeadow", "DistantForest/ForestFloor"]:
		var target := world_root.get_node_or_null(target_path)
		if target != null:
			_apply_cutout_recursive(target)


func _apply_cutout_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var existing := mi.material_override
		if existing is ShaderMaterial and (existing as ShaderMaterial).shader == GROUND_CUTOUT_SHADER:
			return
		var src_mat := mi.get_active_material(0)
		if src_mat is StandardMaterial3D:
			var std := src_mat as StandardMaterial3D
			var mat := ShaderMaterial.new()
			mat.shader = GROUND_CUTOUT_SHADER
			if std.albedo_texture != null:
				mat.set_shader_parameter("albedo_tex", std.albedo_texture)
			if std.normal_texture != null:
				mat.set_shader_parameter("normal_tex", std.normal_texture)
			if std.roughness_texture != null:
				mat.set_shader_parameter("roughness_tex", std.roughness_texture)
				mat.set_shader_parameter("has_roughness_tex", true)
			else:
				mat.set_shader_parameter("has_roughness_tex", false)
			mat.set_shader_parameter("albedo_color", std.albedo_color)
			mat.set_shader_parameter("uv_scale", Vector2(std.uv1_scale.x, std.uv1_scale.y))
			mat.set_shader_parameter("normal_scale", std.normal_scale if std.normal_enabled else 0.0)
			mat.set_shader_parameter("roughness_val", std.roughness)
			mat.set_shader_parameter("specular_val", std.metallic_specular)
			mat.set_shader_parameter("basin_center", BASIN_CENTER)
			mat.set_shader_parameter("basin_radii", Vector2(BASIN_RX, BASIN_RZ))
			mat.set_shader_parameter("cutout_wd", 1.2)
			mi.material_override = mat

	for child in node.get_children():
		_apply_cutout_recursive(child)


func _build_sand_collision_and_sensors() -> void:
	# Non-blocking layer-8 Area3D sensor strips matching the curved beach and wading zone
	var zone := Area3D.new()
	zone.name = "SandSurfaceZone"
	zone.add_to_group("surface_sand")
	zone.collision_layer = 8
	zone.collision_mask = 0
	add_child(zone)

	const STRIP_Z_MIN: float = -10.5
	const STRIP_Z_MAX: float = 17.5
	const STRIP_STEP: float = 1.0

	var z: float = STRIP_Z_MIN
	while z < STRIP_Z_MAX:
		var z_mid: float = z + STRIP_STEP * 0.5
		var x_inner: float = get_shore_x_for_z(z_mid, WATER_BARRIER_DIST)
		var x_outer: float = get_shore_x_for_z(z_mid, 4.10)
		var width: float = maxf(x_inner - x_outer, 0.5)
		var x_mid: float = (x_inner + x_outer) * 0.5

		var z_shape := CollisionShape3D.new()
		var z_box := BoxShape3D.new()
		z_box.size = Vector3(width + 0.3, 0.50, STRIP_STEP + 0.35)
		z_shape.shape = z_box
		z_shape.position = Vector3(x_mid, 0.16, z_mid)
		zone.add_child(z_shape)

		z += STRIP_STEP

	# Smooth walkable trimesh floor collider matching _sample_sand_height (layer 1, below WorldNavGrid probe at Y>=0.35)
	var body := StaticBody3D.new()
	body.name = "SandWalkableBody"
	body.add_to_group("surface_sand")
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)

	const COL_X_MIN: float = 11.5
	const COL_X_MAX: float = 21.0
	const COL_Z_MIN: float = -12.0
	const COL_Z_MAX: float = 18.0
	const COL_SEGS_X: int = 24
	const COL_SEGS_Z: int = 36

	var col_verts: Array[Vector3] = []
	var col_wds: Array[float] = []
	for iz in range(COL_SEGS_Z + 1):
		var tz: float = float(iz) / float(COL_SEGS_Z)
		var wz: float = lerpf(COL_Z_MIN, COL_Z_MAX, tz)
		for ix in range(COL_SEGS_X + 1):
			var tx: float = float(ix) / float(COL_SEGS_X)
			var wx: float = lerpf(COL_X_MIN, COL_X_MAX, tx)
			var wp := Vector3(wx, 0.0, wz)
			col_wds.append(get_water_distance(wp))
			col_verts.append(Vector3(wx, _sample_sand_height(wp), wz))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stride: int = COL_SEGS_X + 1
	var has_tris: bool = false
	for iz in range(COL_SEGS_Z):
		for ix in range(COL_SEGS_X):
			var i0: int = iz * stride + ix
			var i1: int = i0 + 1
			var i2: int = i0 + stride
			var i3: int = i2 + 1
			var min_wd: float = minf(minf(col_wds[i0], col_wds[i1]), minf(col_wds[i2], col_wds[i3]))
			var max_wd: float = maxf(maxf(col_wds[i0], col_wds[i1]), maxf(col_wds[i2], col_wds[i3]))
			if max_wd < WATER_BARRIER_DIST - 0.15 or min_wd > BEACH_BLEND_OUTER + 0.15:
				continue
			has_tris = true
			for idx in [i0, i1, i3, i0, i3, i2]:
				st.add_vertex(col_verts[idx])

	if has_tris:
		var col_shape := CollisionShape3D.new()
		col_shape.shape = st.commit().create_trimesh_shape()
		body.add_child(col_shape)


func _build_water_barrier() -> void:
	var barrier := StaticBody3D.new()
	barrier.name = "WaterBarrier"
	barrier.collision_layer = 1
	barrier.collision_mask = 0
	add_child(barrier)

	const Z_START: float = -10.5
	const Z_END: float = 17.5
	const SEGMENTS: int = 34
	var dz: float = (Z_END - Z_START) / float(SEGMENTS)

	for i in range(SEGMENTS):
		var z0: float = Z_START + float(i) * dz
		var z1: float = z0 + dz
		var x0: float = get_shore_x_for_z(z0, WATER_BARRIER_DIST)
		var x1: float = get_shore_x_for_z(z1, WATER_BARRIER_DIST)
		var p0 := Vector3(x0, 0.0, z0)
		var p1 := Vector3(x1, 0.0, z1)
		var seg_vec: Vector3 = p1 - p0
		var seg_len: float = seg_vec.length()
		var mid: Vector3 = (p0 + p1) * 0.5
		var angle_y: float = atan2(seg_vec.x, seg_vec.z)

		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.26, 2.2, seg_len + 0.16)
		col.shape = box
		col.position = Vector3(mid.x, 1.1, mid.z)
		col.rotation = Vector3(0.0, angle_y, 0.0)
		barrier.add_child(col)


func _build_lagoon_audio() -> void:
	var audio := AudioStreamPlayer3D.new()
	audio.name = "LagoonAudio"
	audio.stream = WAVE_AUDIO_STREAM
	audio.position = Vector3(18.5, 0.6, 3.5)
	audio.volume_db = -7.0
	audio.unit_size = 7.0
	audio.max_distance = 24.0
	audio.autoplay = true
	audio.set_script(AMBIENT_3D_SCRIPT)
	add_child(audio)
