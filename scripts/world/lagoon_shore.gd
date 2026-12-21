@tool
class_name LagoonShore
extends Node3D
## Forest-edge sandy lagoon shoreline on the east flank of the clearing.
## Generates beach/seabed mesh, animated water surface, sand surface sensors,
## an impassable waterline barrier (no swimming), and ambient wave audio.

const WATER_SHADER: Shader = preload("res://assets/shaders/lagoon_water.gdshader")
const SAND_SHADER: Shader = preload("res://assets/shaders/shore_sand.gdshader")
const WATER_NORM_A: Texture2D = preload("res://assets/textures/water_normal_a.png")
const WATER_NORM_B: Texture2D = preload("res://assets/textures/water_normal_b.png")
const SAND_ALBEDO: Texture2D = preload("res://assets/textures/shore_sand_albedo.png")
const SAND_NORMAL: Texture2D = preload("res://assets/textures/shore_sand_normal.png")
const SAND_ROUGHNESS: Texture2D = preload("res://assets/textures/shore_sand_roughness.png")
const WAVE_AUDIO_STREAM: AudioStream = preload("res://assets/audio/ambient_lagoon_waves.wav")
const AMBIENT_3D_SCRIPT: Script = preload("res://scripts/ambient_audio_3d.gd")

# Shared cove basin geometry (also queried by FoliageScatter)
const BASIN_CENTER: Vector2 = Vector2(28.0, 3.5)
const BASIN_RX: float = 10.6
const BASIN_RZ: float = 11.2
const WATER_LEVEL: float = 0.055
const BEACH_BLEND_OUTER: float = 4.2
const BEACH_BLEND_INNER: float = 2.6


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
	_clear_generated()
	_build_beach_and_seabed()
	_build_water_surface()
	if not Engine.is_editor_hint():
		_build_sand_collision_and_sensors()
		_build_water_barrier()
		_build_lagoon_audio()


func _clear_generated() -> void:
	for child in get_children():
		child.queue_free()


func _sample_sand_height(world_pos: Vector3) -> float:
	var wd: float = get_water_distance(world_pos)
	if wd >= 0.0:
		# Outer feathered edge drops gently to Y = 0.00 to meet GroundMeadow cleanly
		var outer_t: float = clampf((wd - 2.3) / (BEACH_BLEND_OUTER - 2.3), 0.0, 1.0)
		var crown: float = lerpf(WATER_LEVEL, 0.075, smoothstep(0.0, 1.4, wd))
		return lerpf(crown, 0.004, outer_t * outer_t)
	# Shallow submerged sandy shelf near western shore stays above GroundMeadow (Y = 0.0)
	if world_pos.x <= 21.0:
		var shelf_t: float = clampf(-wd / 2.6, 0.0, 1.0)
		return lerpf(WATER_LEVEL, 0.012, smoothstep(0.0, 1.0, shelf_t))
	# Deeper lagoon basin drops down smoothly for Beer-Lambert depth absorption
	var deep_t: float = clampf((world_pos.x - 21.0) / 8.0, 0.0, 1.0)
	var far_bank_t: float = clampf((world_pos.x - 39.5) / 8.5, 0.0, 1.0)
	var bed_y: float = lerpf(0.012, -1.40, smoothstep(0.0, 1.0, deep_t))
	if far_bank_t > 0.0:
		bed_y = lerpf(bed_y, 0.20, smoothstep(0.0, 1.0, far_bank_t))
	return bed_y


func _build_beach_and_seabed() -> void:
	const X_MIN: float = 11.5
	const X_MAX: float = 50.0
	const Z_MIN: float = -16.0
	const Z_MAX: float = 23.0
	const SEGS_X: int = 68
	const SEGS_Z: int = 58

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	var cols: Array[Color] = []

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
			var wetness: float = 1.0 - smoothstep(0.65, 1.65, wd)
			verts.append(Vector3(wx, wy, wz))
			uvs.append(Vector2(wx * 0.25, wz * 0.25))
			cols.append(Color(sand_alpha, wetness, 0.0, 1.0))

	var stride: int = SEGS_X + 1
	for iz in range(SEGS_Z):
		for ix in range(SEGS_X):
			var i0: int = iz * stride + ix
			var i1: int = i0 + 1
			var i2: int = i0 + stride
			var i3: int = i2 + 1
			# CCW upward-facing triangles
			for idx in [i0, i1, i3, i0, i3, i2]:
				st.set_color(cols[idx])
				st.set_uv(uvs[idx])
				st.add_vertex(verts[idx])

	st.generate_normals()
	st.generate_tangents()

	var mat := ShaderMaterial.new()
	mat.shader = SAND_SHADER
	mat.set_shader_parameter("albedo_tex", SAND_ALBEDO)
	mat.set_shader_parameter("normal_tex", SAND_NORMAL)
	mat.set_shader_parameter("roughness_tex", SAND_ROUGHNESS)

	var mi := MeshInstance3D.new()
	mi.name = "BeachAndSeabed"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_water_surface() -> void:
	const X_MIN: float = 15.5
	const X_MAX: float = 48.5
	const Z_MIN: float = -13.0
	const Z_MAX: float = 20.0
	const SEGS_X: int = 72
	const SEGS_Z: int = 64

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	var cols: Array[Color] = []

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

	var stride: int = SEGS_X + 1
	for iz in range(SEGS_Z):
		for ix in range(SEGS_X):
			var i0: int = iz * stride + ix
			var i1: int = i0 + 1
			var i2: int = i0 + stride
			var i3: int = i2 + 1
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

	var mi := MeshInstance3D.new()
	mi.name = "WaterSurface"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_sand_collision_and_sensors() -> void:
	# Non-blocking layer-8 Area3D sensor strips matching the curved beach profile
	var zone := Area3D.new()
	zone.name = "SandSurfaceZone"
	zone.add_to_group("surface_sand")
	zone.collision_layer = 8
	zone.collision_mask = 0
	add_child(zone)

	# Walkable low-profile sand collider (layer 1, stays well below WorldNavGrid probe at Y>=0.35)
	var body := StaticBody3D.new()
	body.name = "SandWalkableBody"
	body.add_to_group("surface_sand")
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)

	const STRIP_Z_MIN: float = -10.0
	const STRIP_Z_MAX: float = 17.0
	const STRIP_STEP: float = 1.0

	var z: float = STRIP_Z_MIN
	while z < STRIP_Z_MAX:
		var z_mid: float = z + STRIP_STEP * 0.5
		var x_inner: float = get_shore_x_for_z(z_mid, -0.30)
		var x_outer: float = get_shore_x_for_z(z_mid, 4.10)
		var width: float = maxf(x_inner - x_outer, 0.5)
		var x_mid: float = (x_inner + x_outer) * 0.5

		# Surface sensor box on layer 8
		var z_shape := CollisionShape3D.new()
		var z_box := BoxShape3D.new()
		z_box.size = Vector3(width + 0.3, 0.45, STRIP_STEP + 0.35)
		z_shape.shape = z_box
		z_shape.position = Vector3(x_mid, 0.14, z_mid)
		zone.add_child(z_shape)

		# Solid floor strip slightly crowning at Y=0.068 so raycasts hit surface_sand above GroundMeadow
		var b_shape := CollisionShape3D.new()
		var b_box := BoxShape3D.new()
		b_box.size = Vector3(width, 0.14, STRIP_STEP + 0.15)
		b_shape.shape = b_box
		b_shape.position = Vector3(x_mid, -0.002, z_mid)
		body.add_child(b_shape)

		z += STRIP_STEP


func _build_water_barrier() -> void:
	var barrier := StaticBody3D.new()
	barrier.name = "WaterBarrier"
	barrier.collision_layer = 1
	barrier.collision_mask = 0
	add_child(barrier)

	const Z_START: float = -8.0
	const Z_END: float = 15.0
	const SEGMENTS: int = 24
	var dz: float = (Z_END - Z_START) / float(SEGMENTS)

	for i in range(SEGMENTS):
		var z0: float = Z_START + float(i) * dz
		var z1: float = z0 + dz
		var x0: float = get_shore_x_for_z(z0, -0.25)
		var x1: float = get_shore_x_for_z(z1, -0.25)
		var p0 := Vector3(x0, 0.0, z0)
		var p1 := Vector3(x1, 0.0, z1)
		var seg_vec: Vector3 = p1 - p0
		var seg_len: float = seg_vec.length()
		var mid: Vector3 = (p0 + p1) * 0.5
		var angle_y: float = atan2(seg_vec.x, seg_vec.z)

		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.42, 3.0, seg_len + 0.18)
		col.shape = box
		col.position = Vector3(mid.x, 1.5, mid.z)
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
