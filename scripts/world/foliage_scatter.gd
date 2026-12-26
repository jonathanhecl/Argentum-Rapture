@tool
class_name FoliageScatter
extends Node3D
## Procedural GPU-instanced 3D ground vegetation for the clearing and lagoon shore:
## meadow grass tufts, woodland ferns, wildflowers, and lakeside reeds/cattails.

const GRASS_SHADER: Shader = preload("res://assets/shaders/foliage_grass.gdshader")
const LAGOON_SCRIPT: Script = preload("res://scripts/world/lagoon_shore.gd")

@export var seed_value: int = 4207
@export var grass_count: int = 3200
@export var fern_count: int = 240
@export var flower_count: int = 380
@export var reed_count: int = 200
@export var pebble_count: int = 260
@export var leaf_litter_count: int = 220
@export var use_lagoon_exclusion: bool = true
@export var use_arena_clear_zones: bool = true
@export var custom_clear_zones: Array[Vector3] = []
@export var grass_visibility_range: float = 36.0
@export var scatter_bounds_min: Vector2 = Vector2(-19.4, -19.4)
@export var scatter_bounds_max: Vector2 = Vector2(19.4, 19.4)

# Obstacles kept clear of grass/flowers (center XZ, exclusion radius)
const CLEAR_ZONES: Array = [
	[Vector2(0.0, -10.2), 4.6],    # Medieval cabin footprint
	[Vector2(-7.2, 3.2), 2.1],     # Flame fountain
	[Vector2(0.0, 3.2), 2.25],     # Cascade fountain
	[Vector2(7.2, 3.2), 2.1],      # Water fountain
	[Vector2(-7.8, 16.0), 1.85],   # Portal SW
	[Vector2(13.2, -16.0), 1.85],  # Portal NE
	[Vector2(-8.4, -1.6), 1.45],   # RockCluster_01
	[Vector2(20.2, -6.0), 1.6],    # RockCluster_02 (north headland)
	[Vector2(-8.6, 8.2), 1.45],    # RockCluster_03
	[Vector2(8.2, 9.0), 1.45],     # RockCluster_04
]

# Anchor points for woodland ferns (trees, bushes, rocks)
const FERN_ANCHORS: Array[Vector2] = [
	Vector2(-11.2, -7.8), Vector2(11.5, -7.0), Vector2(-15.5, 3.2), Vector2(14.8, -7.8),
	Vector2(-11.4, 12.8), Vector2(11.8, 12.4), Vector2(-17.2, -4.5), Vector2(17.2, -3.5),
	Vector2(-7.2, -16.2), Vector2(7.4, -16.0), Vector2(-15.8, -13.2), Vector2(15.8, -12.6),
	Vector2(-16.2, 11.4), Vector2(16.0, 11.0), Vector2(-5.2, 17.5), Vector2(5.4, 17.4),
	Vector2(-17.8, 7.2), Vector2(17.2, 15.6), Vector2(-10.8, 17.6), Vector2(10.8, 17.6),
	Vector2(-8.4, -1.6), Vector2(20.2, -6.0), Vector2(-8.6, 8.2), Vector2(8.2, 9.0),
	Vector2(-8.0, -8.8), Vector2(7.6, -5.2), Vector2(-10.2, -3.4), Vector2(10.0, -2.6),
	Vector2(-12.2, 5.2), Vector2(13.2, 11.4), Vector2(-7.6, 11.4), Vector2(8.2, 11.6),
]


func _ready() -> void:
	for child in get_children():
		child.queue_free()

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	_build_meadow_grass(rng)
	_build_forest_ferns(rng)
	_build_wildflowers(rng)
	if use_lagoon_exclusion:
		_build_shore_reeds(rng)
	_build_ground_pebbles(rng)
	_build_fallen_leaves(rng)


func _is_blocked(pos: Vector2) -> bool:
	if use_arena_clear_zones:
		# Keep stone path corridor clear
		if pos.y >= -7.2 and pos.y <= -0.3 and absf(pos.x - 1.0) < 1.15:
			return true
		for entry in CLEAR_ZONES:
			var c: Vector2 = entry[0]
			var r: float = float(entry[1])
			if pos.distance_squared_to(c) < r * r:
				return true
	for cz in custom_clear_zones:
		var cc := Vector2(cz.x, cz.y)
		if pos.distance_squared_to(cc) < cz.z * cz.z:
			return true
	return false


func _make_grass_material(_wind_str: float, wind_spd: float, backlight: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = GRASS_SHADER
	mat.set_shader_parameter("wind_bend_scale", clampf(_wind_str * 1.85, 0.08, 0.65))
	mat.set_shader_parameter("wind_speed_scale", clampf(wind_spd / 1.35, 0.1, 3.0))
	mat.set_shader_parameter("backlight_color", backlight)
	return mat


func _build_grass_tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	const BLADES: int = 5
	const SEGS: int = 2
	var root_col := Color(0.11, 0.20, 0.08)
	var mid_col := Color(0.24, 0.39, 0.12)
	var tip_col := Color(0.42, 0.56, 0.18)

	for b in range(BLADES):
		var angle: float = (float(b) / float(BLADES)) * TAU + float(b % 2) * 0.22
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-sin(angle), 0.0, cos(angle))
		var base_off := dir * (0.04 + float(b % 3) * 0.025)
		var h: float = 0.26 + float((b * 37) % 10) * 0.018
		var half_w: float = 0.026 + float(b % 2) * 0.008
		var lean: float = 0.08 + float((b * 19) % 7) * 0.018

		var left_pts: Array[Vector3] = []
		var right_pts: Array[Vector3] = []
		var v_ts: Array[float] = []
		var cols: Array[Color] = []

		for s in range(SEGS + 1):
			var t: float = float(s) / float(SEGS)
			var w: float = half_w * (1.0 - t * 0.92)
			var center := base_off + dir * (lean * t * t) + Vector3(0.0, h * t, 0.0)
			left_pts.append(center - side * w)
			right_pts.append(center + side * w)
			v_ts.append(t)
			var c: Color = root_col.lerp(mid_col, t * 2.0) if t < 0.5 else mid_col.lerp(tip_col, (t - 0.5) * 2.0)
			cols.append(c)

		for s in range(SEGS):
			var p0: Vector3 = left_pts[s]
			var p1: Vector3 = right_pts[s]
			var p2: Vector3 = left_pts[s + 1]
			var p3: Vector3 = right_pts[s + 1]
			var t0: float = v_ts[s]
			var t1: float = v_ts[s + 1]
			var c0: Color = cols[s]
			var c1: Color = cols[s + 1]
			var nrm := Vector3(dir.x * 0.25, 0.97, dir.z * 0.25).normalized()

			st.set_color(c0); st.set_uv(Vector2(0.0, t0)); st.set_normal(nrm); st.add_vertex(p0)
			st.set_color(c0); st.set_uv(Vector2(1.0, t0)); st.set_normal(nrm); st.add_vertex(p1)
			st.set_color(c1); st.set_uv(Vector2(1.0, t1)); st.set_normal(nrm); st.add_vertex(p3)

			st.set_color(c0); st.set_uv(Vector2(0.0, t0)); st.set_normal(nrm); st.add_vertex(p0)
			st.set_color(c1); st.set_uv(Vector2(1.0, t1)); st.set_normal(nrm); st.add_vertex(p3)
			st.set_color(c1); st.set_uv(Vector2(0.0, t1)); st.set_normal(nrm); st.add_vertex(p2)

	return st.commit()


func _build_fern_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	const FRONDS: int = 7
	const SEGS: int = 4
	var root_col := Color(0.07, 0.16, 0.05)
	var mid_col := Color(0.16, 0.34, 0.10)
	var tip_col := Color(0.28, 0.45, 0.14)

	for f in range(FRONDS):
		var angle: float = (float(f) / float(FRONDS)) * TAU + float(f % 2) * 0.18
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-sin(angle), 0.0, cos(angle))
		var length: float = 0.58 + float((f * 23) % 5) * 0.07
		var arch_h: float = 0.34 + float(f % 3) * 0.05
		var max_w: float = 0.14

		for s in range(SEGS):
			var t0: float = float(s) / float(SEGS)
			var t1: float = float(s + 1) / float(SEGS)
			var w0: float = max_w * sin(t0 * PI * 0.92 + 0.12)
			var w1: float = max_w * sin(t1 * PI * 0.92 + 0.12)
			var c0_pos := dir * (length * t0) + Vector3(0.0, arch_h * sin(t0 * PI * 0.72), 0.0)
			var c1_pos := dir * (length * t1) + Vector3(0.0, arch_h * sin(t1 * PI * 0.72), 0.0)
			var col0: Color = root_col.lerp(mid_col, t0 * 2.0) if t0 < 0.5 else mid_col.lerp(tip_col, (t0 - 0.5) * 2.0)
			var col1: Color = root_col.lerp(mid_col, t1 * 2.0) if t1 < 0.5 else mid_col.lerp(tip_col, (t1 - 0.5) * 2.0)
			var nrm := Vector3(0.0, 1.0, 0.0)

			st.set_color(col0); st.set_uv(Vector2(0.0, t0)); st.set_normal(nrm); st.add_vertex(c0_pos - side * w0)
			st.set_color(col0); st.set_uv(Vector2(1.0, t0)); st.set_normal(nrm); st.add_vertex(c0_pos + side * w0)
			st.set_color(col1); st.set_uv(Vector2(1.0, t1)); st.set_normal(nrm); st.add_vertex(c1_pos + side * w1)

			st.set_color(col0); st.set_uv(Vector2(0.0, t0)); st.set_normal(nrm); st.add_vertex(c0_pos - side * w0)
			st.set_color(col1); st.set_uv(Vector2(1.0, t1)); st.set_normal(nrm); st.add_vertex(c1_pos + side * w1)
			st.set_color(col1); st.set_uv(Vector2(0.0, t1)); st.set_normal(nrm); st.add_vertex(c1_pos - side * w1)

	return st.commit()


func _build_flower_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var stem_root := Color(0.14, 0.28, 0.09)
	var stem_tip := Color(0.28, 0.44, 0.14)
	var petal_white := Color(0.95, 0.94, 0.88)

	for i in range(3):
		var a: float = float(i) * (TAU / 3.0) + 0.35
		var off := Vector3(cos(a) * 0.07, 0.0, sin(a) * 0.07)
		var h: float = 0.24 + float(i) * 0.05
		var side := Vector3(-sin(a), 0.0, cos(a)) * 0.011
		var top := off + Vector3(cos(a) * 0.03, h, sin(a) * 0.03)
		var nrm := Vector3.UP

		# Slender stem
		st.set_color(stem_root); st.set_uv(Vector2(0.0, 0.0)); st.set_normal(nrm); st.add_vertex(off - side)
		st.set_color(stem_root); st.set_uv(Vector2(1.0, 0.0)); st.set_normal(nrm); st.add_vertex(off + side)
		st.set_color(stem_tip); st.set_uv(Vector2(1.0, 0.85)); st.set_normal(nrm); st.add_vertex(top + side * 0.6)

		st.set_color(stem_root); st.set_uv(Vector2(0.0, 0.0)); st.set_normal(nrm); st.add_vertex(off - side)
		st.set_color(stem_tip); st.set_uv(Vector2(1.0, 0.85)); st.set_normal(nrm); st.add_vertex(top + side * 0.6)
		st.set_color(stem_tip); st.set_uv(Vector2(0.0, 0.85)); st.set_normal(nrm); st.add_vertex(top - side * 0.6)

		# Small crossed floret diamond at tip (neutral bright base tinted by MultiMesh instance color)
		var r: float = 0.038
		var p_a := top + Vector3(-r, 0.008, 0.0)
		var p_b := top + Vector3(r, 0.008, 0.0)
		var p_c := top + Vector3(0.0, 0.016, r)
		var p_d := top + Vector3(0.0, 0.016, -r)
		st.set_color(petal_white); st.set_uv(Vector2(0.5, 1.0)); st.set_normal(nrm); st.add_vertex(p_a)
		st.set_color(petal_white); st.set_uv(Vector2(0.5, 1.0)); st.set_normal(nrm); st.add_vertex(p_b)
		st.set_color(petal_white); st.set_uv(Vector2(0.5, 1.0)); st.set_normal(nrm); st.add_vertex(p_c)
		st.set_color(petal_white); st.set_uv(Vector2(0.5, 1.0)); st.set_normal(nrm); st.add_vertex(p_a)
		st.set_color(petal_white); st.set_uv(Vector2(0.5, 1.0)); st.set_normal(nrm); st.add_vertex(p_c)
		st.set_color(petal_white); st.set_uv(Vector2(0.5, 1.0)); st.set_normal(nrm); st.add_vertex(p_d)

	return st.commit()


func _build_reed_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	const STALKS: int = 5
	const SEGS: int = 4
	var root_col := Color(0.14, 0.21, 0.09)
	var mid_col := Color(0.28, 0.36, 0.14)
	var tip_col := Color(0.46, 0.44, 0.20)
	var cattail_col := Color(0.24, 0.14, 0.08)

	for i in range(STALKS):
		var a: float = (float(i) / float(STALKS)) * TAU + 0.15
		var dir := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-sin(a), 0.0, cos(a))
		var base := dir * 0.05
		var h: float = 0.85 + float(i % 3) * 0.24
		var lean: float = 0.12 + float(i % 2) * 0.08
		var hw: float = 0.022

		for s in range(SEGS):
			var t0: float = float(s) / float(SEGS)
			var t1: float = float(s + 1) / float(SEGS)
			var p0 := base + dir * (lean * t0 * t0) + Vector3(0.0, h * t0, 0.0)
			var p1 := base + dir * (lean * t1 * t1) + Vector3(0.0, h * t1, 0.0)
			var w0: float = hw * (1.0 - t0 * 0.72)
			var w1: float = hw * (1.0 - t1 * 0.72)
			var c0: Color = root_col.lerp(mid_col, t0 * 2.0) if t0 < 0.5 else mid_col.lerp(tip_col, (t0 - 0.5) * 2.0)
			var c1: Color = root_col.lerp(mid_col, t1 * 2.0) if t1 < 0.5 else mid_col.lerp(tip_col, (t1 - 0.5) * 2.0)
			var nrm := Vector3(dir.x * 0.2, 0.98, dir.z * 0.2).normalized()

			st.set_color(c0); st.set_uv(Vector2(0.0, t0)); st.set_normal(nrm); st.add_vertex(p0 - side * w0)
			st.set_color(c0); st.set_uv(Vector2(1.0, t0)); st.set_normal(nrm); st.add_vertex(p0 + side * w0)
			st.set_color(c1); st.set_uv(Vector2(1.0, t1)); st.set_normal(nrm); st.add_vertex(p1 + side * w1)
			st.set_color(c0); st.set_uv(Vector2(0.0, t0)); st.set_normal(nrm); st.add_vertex(p0 - side * w0)
			st.set_color(c1); st.set_uv(Vector2(1.0, t1)); st.set_normal(nrm); st.add_vertex(p1 + side * w1)
			st.set_color(c1); st.set_uv(Vector2(0.0, t1)); st.set_normal(nrm); st.add_vertex(p1 - side * w1)

		# Cattail seed head on two of the stalks
		if i == 0 or i == 2:
			var t_b: float = 0.72
			var t_t: float = 0.90
			var pb := base + dir * (lean * t_b * t_b) + Vector3(0.0, h * t_b, 0.0)
			var pt := base + dir * (lean * t_t * t_t) + Vector3(0.0, h * t_t, 0.0)
			var cw: float = 0.032
			var nrm := Vector3(0.0, 0.5, 0.86).normalized()
			st.set_color(cattail_col); st.set_uv(Vector2(0.0, t_b)); st.set_normal(nrm); st.add_vertex(pb - side * cw)
			st.set_color(cattail_col); st.set_uv(Vector2(1.0, t_b)); st.set_normal(nrm); st.add_vertex(pb + side * cw)
			st.set_color(cattail_col); st.set_uv(Vector2(1.0, t_t)); st.set_normal(nrm); st.add_vertex(pt + side * cw)
			st.set_color(cattail_col); st.set_uv(Vector2(0.0, t_b)); st.set_normal(nrm); st.add_vertex(pb - side * cw)
			st.set_color(cattail_col); st.set_uv(Vector2(1.0, t_t)); st.set_normal(nrm); st.add_vertex(pt + side * cw)
			st.set_color(cattail_col); st.set_uv(Vector2(0.0, t_t)); st.set_normal(nrm); st.add_vertex(pt - side * cw)

	return st.commit()


func _build_meadow_grass(rng: RandomNumberGenerator) -> void:
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var attempts: int = 0

	while transforms.size() < grass_count and attempts < grass_count * 6:
		attempts += 1
		var px: float = rng.randf_range(scatter_bounds_min.x, scatter_bounds_max.x)
		var pz: float = rng.randf_range(scatter_bounds_min.y, scatter_bounds_max.y)
		var p2 := Vector2(px, pz)
		if _is_blocked(p2):
			continue
		var wd: float = LAGOON_SCRIPT.get_water_distance(Vector3(px, 0.0, pz)) if use_lagoon_exclusion else 10.0
		if wd < 4.1:
			continue
		# Organic meadow clump density modulation
		var clump: float = 0.5 + 0.5 * (sin(px * 0.48 + pz * 0.27) * cos(pz * 0.52 - px * 0.21))
		if rng.randf() > (0.35 + clump * 0.65):
			continue
		# Taper grass height naturally at the grass-to-sand transition (4.1..5.4m)
		var shore_taper: float = clampf((wd - 4.1) / 1.3, 0.35, 1.0) if use_lagoon_exclusion else 1.0
		var sy: float = rng.randf_range(0.75, 1.48) * shore_taper
		var sxz: float = rng.randf_range(0.85, 1.35)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sxz, sy, sxz))
		transforms.append(Transform3D(basis, Vector3(px, -0.015, pz)))

		var shade: float = rng.randf_range(0.82, 1.18)
		var warm: float = rng.randf_range(0.92, 1.12)
		colors.append(Color(shade * warm, shade, shade * 0.9, 1.0))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_grass_tuft_mesh()
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "MeadowGrass"
	mmi.multimesh = mm
	mmi.material_override = _make_grass_material(0.14, 1.55, Color(0.26, 0.38, 0.11))
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = grass_visibility_range
	add_child(mmi)


func _build_forest_ferns(rng: RandomNumberGenerator) -> void:
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var attempts: int = 0

	while transforms.size() < fern_count and attempts < fern_count * 8:
		attempts += 1
		var p2: Vector2
		if use_arena_clear_zones:
			var anchor: Vector2 = FERN_ANCHORS[rng.randi() % FERN_ANCHORS.size()]
			var ang: float = rng.randf_range(0.0, TAU)
			var dist: float = rng.randf_range(0.95, 2.95)
			p2 = anchor + Vector2(cos(ang), sin(ang)) * dist
		else:
			p2 = Vector2(
				rng.randf_range(scatter_bounds_min.x, scatter_bounds_max.x),
				rng.randf_range(scatter_bounds_min.y, scatter_bounds_max.y)
			)
			var clump: float = 0.5 + 0.5 * (sin(p2.x * 0.34 - p2.y * 0.23) * cos(p2.y * 0.31 + p2.x * 0.19))
			if rng.randf() > (0.28 + clump * 0.72):
				continue
		if p2.x < scatter_bounds_min.x or p2.x > scatter_bounds_max.x or p2.y < scatter_bounds_min.y or p2.y > scatter_bounds_max.y:
			continue
		if _is_blocked(p2):
			continue
		if use_lagoon_exclusion and LAGOON_SCRIPT.get_water_distance(Vector3(p2.x, 0.0, p2.y)) < 4.2:
			continue

		var s: float = rng.randf_range(0.75, 1.45)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * rng.randf_range(0.85, 1.15), s))
		transforms.append(Transform3D(basis, Vector3(p2.x, 0.0, p2.y)))
		var g: float = rng.randf_range(0.84, 1.16)
		colors.append(Color(g * 0.94, g, g * 0.92, 1.0))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_fern_mesh()
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ForestFerns"
	mmi.multimesh = mm
	mmi.material_override = _make_grass_material(0.09, 1.15, Color(0.18, 0.30, 0.08))
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = maxf(36.0, grass_visibility_range)
	add_child(mmi)


func _build_wildflowers(rng: RandomNumberGenerator) -> void:
	var palette: Array[Color] = [
		Color(1.0, 0.97, 0.88, 1.0),   # Soft meadow daisy white
		Color(1.0, 0.86, 0.34, 1.0),   # Buttercup gold
		Color(0.82, 0.76, 0.98, 1.0),  # Pale wild lavender
	]
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var attempts: int = 0

	while transforms.size() < flower_count and attempts < flower_count * 8:
		attempts += 1
		var px: float = rng.randf_range(scatter_bounds_min.x + 0.9, scatter_bounds_max.x - 0.9)
		var pz: float = rng.randf_range(scatter_bounds_min.y + 0.9, scatter_bounds_max.y - 0.9)
		var p2 := Vector2(px, pz)
		if _is_blocked(p2):
			continue
		if use_lagoon_exclusion and LAGOON_SCRIPT.get_water_distance(Vector3(px, 0.0, pz)) < 4.5:
			continue
		var cluster: float = 0.5 + 0.5 * sin(px * 0.65 - pz * 0.45)
		if rng.randf() > (0.25 + cluster * 0.75):
			continue

		var s: float = rng.randf_range(0.82, 1.32)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * s)
		transforms.append(Transform3D(basis, Vector3(px, 0.0, pz)))
		colors.append(palette[rng.randi() % palette.size()])

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_flower_mesh()
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Wildflowers"
	mmi.multimesh = mm
	mmi.material_override = _make_grass_material(0.16, 1.65, Color(0.32, 0.36, 0.16))
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = maxf(36.0, grass_visibility_range)
	add_child(mmi)


func _build_shore_reeds(rng: RandomNumberGenerator) -> void:
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var attempts: int = 0

	while transforms.size() < reed_count and attempts < reed_count * 12:
		attempts += 1
		# Cluster along north (-7.8..0.5) and south (6.5..14.8) edges, leaving center beach open
		var is_north: bool = rng.randf() < 0.5
		var pz: float = rng.randf_range(-7.8, 0.5) if is_north else rng.randf_range(6.5, 14.8)
		var wd_target: float = rng.randf_range(-0.55, 1.40)
		var px: float = LAGOON_SCRIPT.get_shore_x_for_z(pz, wd_target) + rng.randf_range(-0.35, 0.35)
		if absf(px) > 19.6:
			continue

		var s: float = rng.randf_range(0.75, 1.38)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * rng.randf_range(0.9, 1.25), s))
		transforms.append(Transform3D(basis, Vector3(px, 0.0, pz)))
		var tone: float = rng.randf_range(0.84, 1.14)
		colors.append(Color(tone * 1.02, tone, tone * 0.88, 1.0))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_reed_mesh()
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ShoreReeds"
	mmi.multimesh = mm
	mmi.material_override = _make_grass_material(0.18, 1.25, Color(0.28, 0.34, 0.12))
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mmi)


func _build_pebble_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Low-poly flattened faceted stone (8 tris)
	var top := Vector3(0.0, 0.042, 0.0)
	var ring: Array[Vector3] = [
		Vector3(0.068, 0.0, 0.015),
		Vector3(0.018, 0.0, 0.062),
		Vector3(-0.065, 0.0, 0.025),
		Vector3(-0.022, 0.0, -0.058),
	]
	var top_col := Color(0.68, 0.67, 0.63)
	var side_col := Color(0.46, 0.45, 0.42)
	for i in range(ring.size()):
		var p0: Vector3 = ring[i]
		var p1: Vector3 = ring[(i + 1) % ring.size()]
		var nrm := (p1 - p0).cross(top - p0).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		st.set_color(top_col); st.set_normal(nrm); st.add_vertex(top)
		st.set_color(side_col); st.set_normal(nrm); st.add_vertex(p1)
		st.set_color(side_col); st.set_normal(nrm); st.add_vertex(p0)

	return st.commit()


func _build_leaf_cluster_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Cluster of 3 flat resting autumn/olive leaves (6 tris) lying on Y=0.012
	var leaf_cols: Array[Color] = [
		Color(0.56, 0.44, 0.18),
		Color(0.46, 0.34, 0.14),
		Color(0.36, 0.42, 0.16),
	]
	for i in range(3):
		var a: float = float(i) * 2.1 + 0.3
		var c := Vector3(cos(a) * 0.075, 0.012 + float(i) * 0.002, sin(a) * 0.075)
		var dir := Vector3(cos(a + 0.5), 0.0, sin(a + 0.5))
		var side := Vector3(-dir.z, 0.0, dir.x) * 0.028
		var col: Color = leaf_cols[i]
		var p0 := c - dir * 0.055
		var p1 := c + side
		var p2 := c + dir * 0.055
		var p3 := c - side
		st.set_color(col); st.set_normal(Vector3.UP); st.add_vertex(p0)
		st.set_color(col); st.set_normal(Vector3.UP); st.add_vertex(p1)
		st.set_color(col); st.set_normal(Vector3.UP); st.add_vertex(p2)
		st.set_color(col); st.set_normal(Vector3.UP); st.add_vertex(p0)
		st.set_color(col); st.set_normal(Vector3.UP); st.add_vertex(p2)
		st.set_color(col); st.set_normal(Vector3.UP); st.add_vertex(p3)

	return st.commit()


func _build_ground_pebbles(rng: RandomNumberGenerator) -> void:
	if pebble_count <= 0:
		return
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var attempts: int = 0

	while transforms.size() < pebble_count and attempts < pebble_count * 8:
		attempts += 1
		var p2: Vector2
		if use_arena_clear_zones and rng.randf() < 0.45:
			# Bias stones near the stone path corridor and rock/tree anchors
			var anchor: Vector2 = FERN_ANCHORS[rng.randi() % FERN_ANCHORS.size()]
			var ang: float = rng.randf_range(0.0, TAU)
			p2 = anchor + Vector2(cos(ang), sin(ang)) * rng.randf_range(0.85, 2.8)
		else:
			p2 = Vector2(
				rng.randf_range(scatter_bounds_min.x, scatter_bounds_max.x),
				rng.randf_range(scatter_bounds_min.y, scatter_bounds_max.y)
			)
		if p2.x < scatter_bounds_min.x or p2.x > scatter_bounds_max.x or p2.y < scatter_bounds_min.y or p2.y > scatter_bounds_max.y:
			continue
		if _is_blocked(p2):
			continue
		if use_lagoon_exclusion and LAGOON_SCRIPT.get_water_distance(Vector3(p2.x, 0.0, p2.y)) < 1.8:
			continue

		var sx: float = rng.randf_range(0.7, 1.9)
		var sy: float = rng.randf_range(0.55, 1.25)
		var sz: float = rng.randf_range(0.7, 1.8)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sx, sy, sz))
		transforms.append(Transform3D(basis, Vector3(p2.x, 0.0, p2.y)))
		var shade: float = rng.randf_range(0.72, 1.15)
		var warm: float = rng.randf_range(0.92, 1.08)
		colors.append(Color(shade * warm, shade, shade * 0.94, 1.0))

	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_pebble_mesh()
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.88
	mat.metallic_specular = 0.35

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "GroundPebbles"
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 28.0
	add_child(mmi)


func _build_fallen_leaves(rng: RandomNumberGenerator) -> void:
	if leaf_litter_count <= 0:
		return
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var attempts: int = 0

	while transforms.size() < leaf_litter_count and attempts < leaf_litter_count * 8:
		attempts += 1
		var p2: Vector2
		if use_arena_clear_zones:
			var anchor: Vector2 = FERN_ANCHORS[rng.randi() % FERN_ANCHORS.size()]
			var ang: float = rng.randf_range(0.0, TAU)
			var dist: float = rng.randf_range(0.65, 3.6)
			p2 = anchor + Vector2(cos(ang), sin(ang)) * dist
		else:
			p2 = Vector2(
				rng.randf_range(scatter_bounds_min.x, scatter_bounds_max.x),
				rng.randf_range(scatter_bounds_min.y, scatter_bounds_max.y)
			)
		if p2.x < scatter_bounds_min.x or p2.x > scatter_bounds_max.x or p2.y < scatter_bounds_min.y or p2.y > scatter_bounds_max.y:
			continue
		if _is_blocked(p2):
			continue
		if use_lagoon_exclusion and LAGOON_SCRIPT.get_water_distance(Vector3(p2.x, 0.0, p2.y)) < 4.2:
			continue

		var s: float = rng.randf_range(0.85, 1.85)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, 1.0, s))
		transforms.append(Transform3D(basis, Vector3(p2.x, 0.002, p2.y)))
		var tone: float = rng.randf_range(0.78, 1.18)
		var hue: float = rng.randf_range(0.88, 1.15)
		colors.append(Color(tone * hue, tone, tone * 0.85, 1.0))

	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_leaf_cluster_mesh()
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.78

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "FallenLeavesTwigs"
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 28.0
	add_child(mmi)
