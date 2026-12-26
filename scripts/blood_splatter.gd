extends Node3D

const MAX_POOLS: int = 16
const POOL_HOLD_SEC: float = 10.0
const POOL_FADE_SEC: float = 2.5

static var _shared_pool_mesh: CylinderMesh = null

@onready var _particles: CPUParticles3D = $BurstParticles


func _ready() -> void:
	add_to_group("blood_fx")
	if _particles != null:
		_particles.emitting = true
	var tree: SceneTree = get_tree()
	if tree != null:
		var timer: SceneTreeTimer = tree.create_timer(1.25)
		timer.timeout.connect(queue_free)


func emit_burst(hit_dir: Vector3, heavy: bool = false, spawn_pool: bool = false) -> void:
	var dir_xz: Vector3 = Vector3(hit_dir.x, 0.0, hit_dir.z)
	if dir_xz.length_squared() < 0.001:
		dir_xz = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
	dir_xz = dir_xz.normalized()

	var y_bias: float = clampf(0.55 + hit_dir.y * 0.45, -0.35, 0.90)
	var launch: Vector3 = (dir_xz * 0.85 + Vector3.UP * y_bias).normalized()
	_particles.direction = launch
	_particles.amount = 34 if heavy else 20
	_particles.initial_velocity_min = 2.2 if heavy else 1.7
	_particles.initial_velocity_max = 5.4 if heavy else 4.0
	_particles.spread = 46.0 if heavy else 34.0
	_particles.restart()
	_particles.emitting = true

	if spawn_pool:
		_spawn_ground_pool()


func _spawn_ground_pool() -> void:
	var host: Node = get_parent()
	var tree: SceneTree = get_tree()
	var world: World3D = get_world_3d()
	if host == null or tree == null:
		return

	# Evict oldest pools beyond cap so long sessions stay clean
	var existing: Array[Node] = tree.get_nodes_in_group("blood_pools")
	var overflow: int = existing.size() - (MAX_POOLS - 1)
	for i in range(max(0, overflow)):
		if is_instance_valid(existing[i]):
			existing[i].queue_free()

	var floor_pos: Vector3 = Vector3(global_position.x, 0.014, global_position.z)
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state if world != null else null
	if space_state != null:
		var ray_from: Vector3 = Vector3(global_position.x, global_position.y + 1.2, global_position.z)
		var ray_to: Vector3 = Vector3(global_position.x, -1.0, global_position.z)
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
		query.collide_with_bodies = true
		query.collide_with_areas = false
		var hit: Dictionary = space_state.intersect_ray(query)
		if not hit.is_empty():
			var hit_p: Vector3 = hit["position"]
			floor_pos = hit_p + Vector3(0.0, 0.014, 0.0)

	var pool: MeshInstance3D = MeshInstance3D.new()
	pool.name = "BloodPool"
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pool.add_to_group("blood_pools")
	if _shared_pool_mesh == null:
		_shared_pool_mesh = CylinderMesh.new()
		_shared_pool_mesh.top_radius = 0.52
		_shared_pool_mesh.bottom_radius = 0.55
		_shared_pool_mesh.height = 0.010
		_shared_pool_mesh.radial_segments = 16
	pool.mesh = _shared_pool_mesh

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.28, 0.015, 0.02, 0.88)
	mat.roughness = 0.16
	mat.metallic = 0.05
	pool.material_override = mat

	host.add_child(pool)
	pool.global_position = floor_pos
	pool.rotation.y = randf() * TAU
	pool.scale = Vector3(randf_range(0.75, 1.22), 1.0, randf_range(0.78, 1.25))

	var tw: Tween = pool.create_tween()
	tw.tween_property(pool, "scale", pool.scale * 1.16, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(POOL_HOLD_SEC)
	tw.tween_property(mat, "albedo_color:a", 0.0, POOL_FADE_SEC)
	tw.tween_callback(pool.queue_free)
