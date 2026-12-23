class_name EnemySpawnVfx
extends Node3D
## Billowing green smoke explosion VFX spawned whenever wave enemies materialize.

const SFX_SPAWN_PUFF: AudioStream = preload("res://assets/audio/magic_cast.wav")

static var _smoke_tex: ImageTexture = null
static var _ring_tex: ImageTexture = null
static var _smoke_mesh: QuadMesh = null
static var _spark_mesh: QuadMesh = null
static var _ring_mesh: QuadMesh = null
static var _smoke_grad: Gradient = null
static var _ring_smoke_grad: Gradient = null
static var _spark_grad: Gradient = null
static var _smoke_scale_curve: Curve = null
static var _ring_smoke_scale_curve: Curve = null
static var _spark_scale_curve: Curve = null


static func spawn_at(host: Node, world_pos: Vector3) -> Node3D:
	if host == null or not is_instance_valid(host):
		return null

	_ensure_assets()

	var root := Node3D.new()
	root.name = "EnemySpawnSmokeVfx"
	root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	host.add_child(root)
	if root.is_inside_tree():
		root.global_position = world_pos
	else:
		root.position = world_pos

	# 1. Main billowing green smoke cloud explosion
	var burst := CPUParticles3D.new()
	burst.name = "SmokeBurst"
	burst.position = Vector3(0.0, 0.90, 0.0)
	burst.one_shot = true
	burst.explosiveness = 0.92
	burst.randomness = 0.38
	burst.amount = 32
	burst.lifetime = 1.45
	burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	burst.emission_sphere_radius = 0.35
	burst.direction = Vector3.UP
	burst.spread = 180.0
	burst.initial_velocity_min = 1.5
	burst.initial_velocity_max = 4.2
	burst.damping_min = 2.6
	burst.damping_max = 3.8
	burst.gravity = Vector3(0.0, 0.85, 0.0)
	burst.angle_min = -180.0
	burst.angle_max = 180.0
	burst.angular_velocity_min = -65.0
	burst.angular_velocity_max = 65.0
	burst.mesh = _smoke_mesh
	burst.color_ramp = _smoke_grad
	burst.scale_amount_curve = _smoke_scale_curve
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.emitting = true
	root.add_child(burst)

	# 2. Ground-hugging expanding emerald smoke ring
	var ground_ring := CPUParticles3D.new()
	ground_ring.name = "GroundSmokeRing"
	ground_ring.position = Vector3(0.0, 0.22, 0.0)
	ground_ring.one_shot = true
	ground_ring.explosiveness = 0.95
	ground_ring.randomness = 0.32
	ground_ring.amount = 18
	ground_ring.lifetime = 1.05
	ground_ring.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	ground_ring.emission_ring_axis = Vector3.UP
	ground_ring.emission_ring_radius = 0.35
	ground_ring.emission_ring_inner_radius = 0.10
	ground_ring.emission_ring_height = 0.15
	ground_ring.direction = Vector3.UP
	ground_ring.spread = 85.0
	ground_ring.initial_velocity_min = 0.6
	ground_ring.initial_velocity_max = 1.4
	ground_ring.radial_accel_min = 4.8
	ground_ring.radial_accel_max = 7.2
	ground_ring.damping_min = 4.5
	ground_ring.damping_max = 6.0
	ground_ring.gravity = Vector3(0.0, 0.25, 0.0)
	ground_ring.angle_min = -180.0
	ground_ring.angle_max = 180.0
	ground_ring.angular_velocity_min = -50.0
	ground_ring.angular_velocity_max = 50.0
	ground_ring.mesh = _smoke_mesh
	ground_ring.color_ramp = _ring_smoke_grad
	ground_ring.scale_amount_curve = _ring_smoke_scale_curve
	ground_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground_ring.emitting = true
	root.add_child(ground_ring)

	# 3. Bright lime-green arcane embers flying upward
	var embers := CPUParticles3D.new()
	embers.name = "GreenEmbers"
	embers.position = Vector3(0.0, 0.85, 0.0)
	embers.one_shot = true
	embers.explosiveness = 0.90
	embers.randomness = 0.45
	embers.amount = 16
	embers.lifetime = 0.85
	embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	embers.emission_sphere_radius = 0.28
	embers.direction = Vector3.UP
	embers.spread = 70.0
	embers.initial_velocity_min = 2.2
	embers.initial_velocity_max = 5.4
	embers.gravity = Vector3(0.0, -2.5, 0.0)
	embers.mesh = _spark_mesh
	embers.color_ramp = _spark_grad
	embers.scale_amount_curve = _spark_scale_curve
	embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	embers.emitting = true
	root.add_child(embers)

	# 4. Expanding additive ground shockwave ring
	var ring_mesh := MeshInstance3D.new()
	ring_mesh.name = "ShockwaveRing"
	ring_mesh.position = Vector3(0.0, 0.08, 0.0)
	ring_mesh.mesh = _ring_mesh
	ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring_mesh.scale = Vector3.ONE * 0.35
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring_mat.albedo_texture = _ring_tex
	ring_mat.albedo_color = Color(0.36, 1.0, 0.38, 0.95)
	ring_mesh.material_override = ring_mat
	root.add_child(ring_mesh)

	# 5. Brief non-shadow emerald flash light
	var light := OmniLight3D.new()
	light.name = "SpawnFlashLight"
	light.position = Vector3(0.0, 1.10, 0.0)
	light.light_color = Color(0.28, 1.0, 0.34)
	light.light_energy = 4.2
	light.omni_range = 5.5
	light.shadow_enabled = false
	root.add_child(light)

	# 6. Spatial puff audio
	if SFX_SPAWN_PUFF != null:
		var audio := AudioStreamPlayer3D.new()
		audio.name = "SpawnAudio"
		audio.position = Vector3(0.0, 1.0, 0.0)
		audio.stream = SFX_SPAWN_PUFF
		audio.pitch_scale = randf_range(0.60, 0.76)
		audio.volume_db = -4.5
		audio.unit_size = 8.0
		audio.max_distance = 26.0
		root.add_child(audio)
		audio.play()

	var tw := root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring_mesh, "scale", Vector3.ONE * 2.9, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring_mat, "albedo_color:a", 0.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(light, "light_energy", 0.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	var tree := root.get_tree()
	if tree != null:
		var root_ref: WeakRef = weakref(root)
		tree.create_timer(1.85).timeout.connect(func() -> void:
			var n: Node = root_ref.get_ref() as Node
			if n != null and is_instance_valid(n):
				n.queue_free()
		)
	else:
		tw.set_parallel(false)
		tw.tween_interval(1.85)
		tw.tween_callback(root.queue_free)

	return root


static func _ensure_assets() -> void:
	if _smoke_tex == null:
		_smoke_tex = _build_smoke_texture(96)
	if _ring_tex == null:
		_ring_tex = _build_ring_texture(96)

	if _smoke_mesh == null:
		_smoke_mesh = QuadMesh.new()
		_smoke_mesh.size = Vector2(0.95, 0.95)
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		smat.vertex_color_use_as_albedo = true
		smat.albedo_texture = _smoke_tex
		smat.albedo_color = Color.WHITE
		_smoke_mesh.material = smat

	if _spark_mesh == null:
		_spark_mesh = QuadMesh.new()
		_spark_mesh.size = Vector2(0.14, 0.14)
		var pmat := StandardMaterial3D.new()
		pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		pmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		pmat.vertex_color_use_as_albedo = true
		pmat.albedo_texture = _smoke_tex
		pmat.albedo_color = Color.WHITE
		_spark_mesh.material = pmat

	if _ring_mesh == null:
		_ring_mesh = QuadMesh.new()
		_ring_mesh.size = Vector2(1.0, 1.0)
		_ring_mesh.orientation = PlaneMesh.FACE_Y

	if _smoke_grad == null:
		_smoke_grad = _make_gradient([
			[0.0, Color(0.55, 1.0, 0.35, 0.92)],
			[0.28, Color(0.14, 0.64, 0.22, 0.85)],
			[0.68, Color(0.05, 0.22, 0.08, 0.45)],
			[1.0, Color(0.03, 0.14, 0.05, 0.0)],
		])
	if _ring_smoke_grad == null:
		_ring_smoke_grad = _make_gradient([
			[0.0, Color(0.42, 0.96, 0.32, 0.82)],
			[0.35, Color(0.12, 0.56, 0.20, 0.72)],
			[1.0, Color(0.04, 0.18, 0.06, 0.0)],
		])
	if _spark_grad == null:
		_spark_grad = _make_gradient([
			[0.0, Color(0.78, 1.0, 0.48, 1.0)],
			[0.45, Color(0.18, 0.88, 0.26, 0.85)],
			[1.0, Color(0.05, 0.40, 0.10, 0.0)],
		])

	if _smoke_scale_curve == null:
		_smoke_scale_curve = Curve.new()
		_smoke_scale_curve.add_point(Vector2(0.0, 0.45))
		_smoke_scale_curve.add_point(Vector2(0.40, 1.65))
		_smoke_scale_curve.add_point(Vector2(1.0, 2.35))
	if _ring_smoke_scale_curve == null:
		_ring_smoke_scale_curve = Curve.new()
		_ring_smoke_scale_curve.add_point(Vector2(0.0, 0.35))
		_ring_smoke_scale_curve.add_point(Vector2(0.45, 1.25))
		_ring_smoke_scale_curve.add_point(Vector2(1.0, 1.85))
	if _spark_scale_curve == null:
		_spark_scale_curve = Curve.new()
		_spark_scale_curve.add_point(Vector2(0.0, 1.0))
		_spark_scale_curve.add_point(Vector2(0.55, 0.65))
		_spark_scale_curve.add_point(Vector2(1.0, 0.05))


static func _make_gradient(stops: Array) -> Gradient:
	var grad := Gradient.new()
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	for stop in stops:
		offsets.append(float(stop[0]))
		colors.append(stop[1] as Color)
	grad.offsets = offsets
	grad.colors = colors
	return grad


static func _build_smoke_texture(size: int) -> ImageTexture:
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		var dy := (float(y) + 0.5 - half) / half
		for x in range(size):
			var dx := (float(x) + 0.5 - half) / half
			var r := sqrt(dx * dx + dy * dy)
			if r >= 1.0:
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, 0.0))
				continue
			var ang := atan2(dy, dx)
			var wisp := 0.14 * sin(ang * 3.0 + r * 4.5) + 0.09 * cos(ang * 5.0 - r * 3.2)
			var eff_r := maxf(0.0, r + wisp * r)
			var alpha := pow(clampf(1.0 - eff_r, 0.0, 1.0), 1.65)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


static func _build_ring_texture(size: int) -> ImageTexture:
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		var dy := (float(y) + 0.5 - half) / half
		for x in range(size):
			var dx := (float(x) + 0.5 - half) / half
			var r := sqrt(dx * dx + dy * dy)
			if r >= 1.0:
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, 0.0))
				continue
			var d := absf(r - 0.78)
			var band := exp(-(d * d) / (0.085 * 0.085))
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(band, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)
