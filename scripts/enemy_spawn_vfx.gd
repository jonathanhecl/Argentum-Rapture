class_name EnemySpawnVfx
extends Node3D
## Pooled, billowing green smoke explosion VFX spawned whenever wave enemies materialize.

const SFX_SPAWN_PUFF: AudioStream = preload("res://assets/audio/magic_cast.wav")
const POOL_SIZE: int = 6
const FLASH_DURATION_SEC: float = 0.45
const TOTAL_LIFETIME_SEC: float = 1.55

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
static var _pool: Array[EnemySpawnVfx] = []
static var _warmed_hosts: Dictionary = {}

var _burst: CPUParticles3D = null
var _ground_ring: CPUParticles3D = null
var _embers: CPUParticles3D = null
var _ring_mesh_node: MeshInstance3D = null
var _ring_mat: StandardMaterial3D = null
var _light: OmniLight3D = null
var _audio: AudioStreamPlayer3D = null

var _is_pooled: bool = false
var _is_active: bool = false
var _flash_active: bool = false
var _elapsed: float = 0.0
var _prewarm_frames_left: int = 0
var _nodes_built: bool = false


static func prewarm_pool(host: Node) -> void:
	if host == null or not is_instance_valid(host):
		return
	_ensure_assets()
	_prune_pool()

	var existing_count: int = 0
	var idle_candidate: EnemySpawnVfx = null
	for fx in _pool:
		if fx.get_parent() == host:
			existing_count += 1
			if idle_candidate == null and not fx.is_busy():
				idle_candidate = fx

	while existing_count < POOL_SIZE:
		var inst := EnemySpawnVfx.new()
		inst.name = "EnemySpawnSmokeVfx_%d" % existing_count
		inst._is_pooled = true
		inst.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		host.add_child(inst)
		_pool.append(inst)
		existing_count += 1
		if idle_candidate == null and not inst.is_busy():
			idle_candidate = inst

	var host_id: int = host.get_instance_id()
	if not _warmed_hosts.has(host_id) and idle_candidate != null:
		_warmed_hosts[host_id] = true
		idle_candidate._begin_prewarm()


static func spawn_at(host: Node, world_pos: Vector3) -> Node3D:
	if host == null or not is_instance_valid(host):
		return null

	_ensure_assets()
	_prune_pool()

	for fx in _pool:
		if fx.get_parent() == host and not fx.is_busy():
			fx.play_at(world_pos)
			return fx

	var fallback := EnemySpawnVfx.new()
	fallback.name = "EnemySpawnSmokeVfx"
	fallback.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	host.add_child(fallback)
	fallback.play_at(world_pos)
	return fallback


static func _prune_pool() -> void:
	var alive: Array[EnemySpawnVfx] = []
	for fx in _pool:
		if fx != null and is_instance_valid(fx) and fx.is_inside_tree():
			alive.append(fx)
	_pool = alive

	var stale_hosts: Array = []
	for key in _warmed_hosts.keys():
		if not is_instance_id_valid(int(key)):
			stale_hosts.append(key)
	for key in stale_hosts:
		_warmed_hosts.erase(key)


func _ready() -> void:
	_ensure_assets()
	_build_nodes()
	if _is_pooled and not _is_active and _prewarm_frames_left == 0:
		_deactivate_to_pool()


func is_busy() -> bool:
	return _is_active or _prewarm_frames_left > 0


func _build_nodes() -> void:
	if _nodes_built:
		return
	_nodes_built = true

	# 1. Main billowing green smoke cloud explosion (reduced count/size for 1080p overdraw)
	_burst = CPUParticles3D.new()
	_burst.name = "SmokeBurst"
	_burst.position = Vector3(0.0, 0.90, 0.0)
	_burst.one_shot = true
	_burst.explosiveness = 0.92
	_burst.randomness = 0.38
	_burst.amount = 16
	_burst.lifetime = 1.25
	_burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_burst.emission_sphere_radius = 0.35
	_burst.direction = Vector3.UP
	_burst.spread = 180.0
	_burst.initial_velocity_min = 1.5
	_burst.initial_velocity_max = 4.2
	_burst.damping_min = 2.6
	_burst.damping_max = 3.8
	_burst.gravity = Vector3(0.0, 0.85, 0.0)
	_burst.angle_min = -180.0
	_burst.angle_max = 180.0
	_burst.angular_velocity_min = -65.0
	_burst.angular_velocity_max = 65.0
	_burst.mesh = _smoke_mesh
	_burst.color_ramp = _smoke_grad
	_burst.scale_amount_curve = _smoke_scale_curve
	_burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_burst.emitting = false
	add_child(_burst)

	# 2. Ground-hugging expanding emerald smoke ring
	_ground_ring = CPUParticles3D.new()
	_ground_ring.name = "GroundSmokeRing"
	_ground_ring.position = Vector3(0.0, 0.22, 0.0)
	_ground_ring.one_shot = true
	_ground_ring.explosiveness = 0.95
	_ground_ring.randomness = 0.32
	_ground_ring.amount = 10
	_ground_ring.lifetime = 0.90
	_ground_ring.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_ground_ring.emission_ring_axis = Vector3.UP
	_ground_ring.emission_ring_radius = 0.35
	_ground_ring.emission_ring_inner_radius = 0.10
	_ground_ring.emission_ring_height = 0.15
	_ground_ring.direction = Vector3.UP
	_ground_ring.spread = 85.0
	_ground_ring.initial_velocity_min = 0.6
	_ground_ring.initial_velocity_max = 1.4
	_ground_ring.radial_accel_min = 4.8
	_ground_ring.radial_accel_max = 7.2
	_ground_ring.damping_min = 4.5
	_ground_ring.damping_max = 6.0
	_ground_ring.gravity = Vector3(0.0, 0.25, 0.0)
	_ground_ring.angle_min = -180.0
	_ground_ring.angle_max = 180.0
	_ground_ring.angular_velocity_min = -50.0
	_ground_ring.angular_velocity_max = 50.0
	_ground_ring.mesh = _smoke_mesh
	_ground_ring.color_ramp = _ring_smoke_grad
	_ground_ring.scale_amount_curve = _ring_smoke_scale_curve
	_ground_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ground_ring.emitting = false
	add_child(_ground_ring)

	# 3. Bright lime-green arcane embers flying upward
	_embers = CPUParticles3D.new()
	_embers.name = "GreenEmbers"
	_embers.position = Vector3(0.0, 0.85, 0.0)
	_embers.one_shot = true
	_embers.explosiveness = 0.90
	_embers.randomness = 0.45
	_embers.amount = 10
	_embers.lifetime = 0.75
	_embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_embers.emission_sphere_radius = 0.28
	_embers.direction = Vector3.UP
	_embers.spread = 70.0
	_embers.initial_velocity_min = 2.2
	_embers.initial_velocity_max = 5.4
	_embers.gravity = Vector3(0.0, -2.5, 0.0)
	_embers.mesh = _spark_mesh
	_embers.color_ramp = _spark_grad
	_embers.scale_amount_curve = _spark_scale_curve
	_embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_embers.emitting = false
	add_child(_embers)

	# 4. Expanding additive ground shockwave ring (reusable per instance)
	_ring_mesh_node = MeshInstance3D.new()
	_ring_mesh_node.name = "ShockwaveRing"
	_ring_mesh_node.position = Vector3(0.0, 0.08, 0.0)
	_ring_mesh_node.mesh = _ring_mesh
	_ring_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mesh_node.scale = Vector3.ONE * 0.35
	_ring_mesh_node.visible = false
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring_mat.disable_receive_shadows = true
	_ring_mat.albedo_texture = _ring_tex
	_ring_mat.albedo_color = Color(0.36, 1.0, 0.38, 0.95)
	_ring_mesh_node.material_override = _ring_mat
	add_child(_ring_mesh_node)

	# 5. Brief non-shadow emerald flash light (hidden after FLASH_DURATION_SEC)
	_light = OmniLight3D.new()
	_light.name = "SpawnFlashLight"
	_light.position = Vector3(0.0, 1.10, 0.0)
	_light.light_color = Color(0.28, 1.0, 0.34)
	_light.light_energy = 0.0
	_light.omni_range = 5.5
	_light.shadow_enabled = false
	_light.visible = false
	add_child(_light)

	# 6. Spatial puff audio
	if SFX_SPAWN_PUFF != null:
		_audio = AudioStreamPlayer3D.new()
		_audio.name = "SpawnAudio"
		_audio.position = Vector3(0.0, 1.0, 0.0)
		_audio.stream = SFX_SPAWN_PUFF
		_audio.volume_db = -4.5
		_audio.unit_size = 8.0
		_audio.max_distance = 26.0
		add_child(_audio)


func _begin_prewarm() -> void:
	_build_nodes()
	_prewarm_frames_left = 2
	_is_active = false
	_flash_active = false
	_elapsed = 0.0
	position = Vector3(0.0, -40.0, 0.0)
	scale = Vector3(0.001, 0.001, 0.001)
	visible = true

	if _ring_mesh_node != null:
		_ring_mesh_node.visible = true
		_ring_mesh_node.scale = Vector3.ONE * 0.35
	if _ring_mat != null:
		_ring_mat.albedo_color.a = 0.01
	if _light != null:
		_light.visible = true
		_light.light_energy = 0.0
	if _burst != null:
		_burst.restart()
		_burst.emitting = true
	if _ground_ring != null:
		_ground_ring.restart()
		_ground_ring.emitting = true
	if _embers != null:
		_embers.restart()
		_embers.emitting = true
	set_process(true)


func play_at(world_pos: Vector3) -> void:
	_ensure_assets()
	_build_nodes()
	if is_inside_tree():
		global_position = world_pos
	else:
		position = world_pos
	scale = Vector3.ONE
	visible = true
	_prewarm_frames_left = 0
	_elapsed = 0.0
	_is_active = true
	_flash_active = true

	if _burst != null:
		_burst.restart()
		_burst.emitting = true
	if _ground_ring != null:
		_ground_ring.restart()
		_ground_ring.emitting = true
	if _embers != null:
		_embers.restart()
		_embers.emitting = true
	if _ring_mesh_node != null:
		_ring_mesh_node.visible = true
		_ring_mesh_node.scale = Vector3.ONE * 0.35
	if _ring_mat != null:
		_ring_mat.albedo_color.a = 0.95
	if _light != null:
		_light.visible = true
		_light.light_energy = 4.2
	if _audio != null:
		_audio.pitch_scale = randf_range(0.60, 0.76)
		_audio.play()

	set_process(true)


func _deactivate_to_pool() -> void:
	_is_active = false
	_flash_active = false
	_prewarm_frames_left = 0
	_elapsed = 0.0
	if _burst != null:
		_burst.emitting = false
	if _ground_ring != null:
		_ground_ring.emitting = false
	if _embers != null:
		_embers.emitting = false
	if _ring_mesh_node != null:
		_ring_mesh_node.visible = false
	if _light != null:
		_light.visible = false
		_light.light_energy = 0.0
	visible = false
	set_process(false)


func _process(delta: float) -> void:
	if _prewarm_frames_left > 0:
		_prewarm_frames_left -= 1
		if _prewarm_frames_left <= 0:
			_deactivate_to_pool()
		return

	if not _is_active:
		set_process(false)
		return

	_elapsed += delta
	if _elapsed < FLASH_DURATION_SEC:
		var u: float = clampf(_elapsed / FLASH_DURATION_SEC, 0.0, 1.0)
		var inv_u: float = 1.0 - u
		if _ring_mesh_node != null:
			var ring_s: float = lerpf(0.35, 2.9, 1.0 - inv_u * inv_u * inv_u)
			_ring_mesh_node.scale = Vector3.ONE * ring_s
		if _ring_mat != null:
			_ring_mat.albedo_color.a = 0.95 * (1.0 - u * u)
		if _light != null:
			_light.light_energy = 4.2 * inv_u * inv_u
	elif _flash_active:
		_flash_active = false
		if _ring_mesh_node != null:
			_ring_mesh_node.visible = false
		if _light != null:
			_light.visible = false
			_light.light_energy = 0.0

	if _elapsed >= TOTAL_LIFETIME_SEC:
		if _is_pooled:
			_deactivate_to_pool()
		else:
			set_process(false)
			queue_free()


static func _ensure_assets() -> void:
	if _smoke_tex == null:
		_smoke_tex = _build_smoke_texture(48)
	if _ring_tex == null:
		_ring_tex = _build_ring_texture(48)

	if _smoke_mesh == null:
		_smoke_mesh = QuadMesh.new()
		_smoke_mesh.size = Vector2(0.78, 0.78)
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		smat.vertex_color_use_as_albedo = true
		smat.disable_receive_shadows = true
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
		pmat.disable_receive_shadows = true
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
		_smoke_scale_curve.add_point(Vector2(0.40, 1.35))
		_smoke_scale_curve.add_point(Vector2(1.0, 1.80))
	if _ring_smoke_scale_curve == null:
		_ring_smoke_scale_curve = Curve.new()
		_ring_smoke_scale_curve.add_point(Vector2(0.0, 0.35))
		_ring_smoke_scale_curve.add_point(Vector2(0.45, 1.05))
		_ring_smoke_scale_curve.add_point(Vector2(1.0, 1.45))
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
