extends Node3D
## Standalone ranged projectile fired by enemy archers and mages.
## Arrows follow ballistic gravity arcs with a crimson air-tear wake and 3D flight audio;
## enemy magic bolts travel straight and dissolve gracefully after max_distance.

const AIR_TEAR_SHADER := preload("res://assets/shaders/arrow_air_tear.gdshader")
const SFX_ARROW_FLY := preload("res://assets/audio/arrow_fly_loop.wav")
const SFX_HIT_IMPACT := preload("res://assets/audio/hit_impact.wav")

var kind: String = "arrow"
var velocity: Vector3 = Vector3.ZERO
var gravity_accel: float = 15.5
var damage: int = 12
var shooter_rid: RID = RID()
var max_distance: float = 48.0
var distance_traveled: float = 0.0

var _alive: bool = true
var _dissolving: bool = false
var _dissolve_timer: float = 0.0
var _age: float = 0.0
var _spin_rings: Array[MeshInstance3D] = []
var _air_mat: ShaderMaterial = null
var _fly_audio: AudioStreamPlayer3D = null


func _ready() -> void:
	add_to_group("enemy_projectiles")


func setup(p_kind: String, origin: Vector3, launch_vel: Vector3, p_damage: int, p_shooter_rid: RID = RID()) -> void:
	kind = p_kind
	velocity = launch_vel
	damage = p_damage
	shooter_rid = p_shooter_rid
	global_position = origin
	if kind == "magic":
		gravity_accel = 0.0
		max_distance = 45.0
	else:
		gravity_accel = 15.5
		max_distance = 48.0
	_build_visuals()
	_orient_to_velocity()


func _build_visuals() -> void:
	if kind == "magic":
		_build_magic_visuals()
	else:
		_build_arrow_visuals()


func _build_arrow_visuals() -> void:
	var visual := Node3D.new()
	visual.name = "ArrowVisual"
	add_child(visual)

	var shaft := MeshInstance3D.new()
	var shaft_cyl := CylinderMesh.new()
	shaft_cyl.top_radius = 0.011
	shaft_cyl.bottom_radius = 0.012
	shaft_cyl.height = 0.72
	shaft_cyl.radial_segments = 8
	shaft.mesh = shaft_cyl
	shaft.rotation.x = deg_to_rad(90.0)
	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = Color(0.18, 0.11, 0.09)
	shaft_mat.roughness = 0.72
	shaft.material_override = shaft_mat
	visual.add_child(shaft)

	var tip := MeshInstance3D.new()
	var tip_cone := CylinderMesh.new()
	tip_cone.top_radius = 0.001
	tip_cone.bottom_radius = 0.028
	tip_cone.height = 0.13
	tip_cone.radial_segments = 4
	tip.mesh = tip_cone
	tip.rotation.x = deg_to_rad(-90.0)
	tip.position = Vector3(0.0, 0.0, -0.40)
	var tip_mat := StandardMaterial3D.new()
	tip_mat.albedo_color = Color(0.76, 0.78, 0.84)
	tip_mat.metallic = 0.92
	tip_mat.roughness = 0.25
	tip.material_override = tip_mat
	visual.add_child(tip)

	var fletch_mat := StandardMaterial3D.new()
	fletch_mat.albedo_color = Color(0.84, 0.16, 0.14)
	fletch_mat.roughness = 0.6
	fletch_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in range(3):
		var vane := MeshInstance3D.new()
		var vane_box := BoxMesh.new()
		vane_box.size = Vector3(0.004, 0.048, 0.12)
		vane.mesh = vane_box
		var angle := float(i) * (TAU / 3.0)
		vane.position = Vector3(sin(angle) * 0.014, cos(angle) * 0.014, 0.30)
		vane.rotation.z = -angle
		vane.material_override = fletch_mat
		visual.add_child(vane)

	var cone := MeshInstance3D.new()
	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.008
	cone_mesh.bottom_radius = 0.068
	cone_mesh.height = 0.92
	cone_mesh.radial_segments = 12
	cone_mesh.rings = 4
	cone.mesh = cone_mesh
	cone.rotation.x = deg_to_rad(-90.0)
	cone.position = Vector3(0.0, 0.0, 0.08)
	_air_mat = ShaderMaterial.new()
	_air_mat.shader = AIR_TEAR_SHADER
	_air_mat.set_shader_parameter("core_color", Color(1.0, 0.52, 0.26, 0.78))
	_air_mat.set_shader_parameter("wake_color", Color(0.92, 0.22, 0.16, 0.42))
	_air_mat.set_shader_parameter("flow_speed", 11.5)
	_air_mat.set_shader_parameter("cone_length", 0.92)
	_air_mat.set_shader_parameter("intensity", 1.15)
	_air_mat.set_shader_parameter("charge_power", 0.75)
	cone.material_override = _air_mat
	visual.add_child(cone)

	_fly_audio = AudioStreamPlayer3D.new()
	var stream := SFX_ARROW_FLY.duplicate()
	if stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_fly_audio.stream = stream
	_fly_audio.unit_size = 5.5
	_fly_audio.max_distance = 32.0
	_fly_audio.volume_db = -7.0
	_fly_audio.pitch_scale = 0.94
	add_child(_fly_audio)
	_fly_audio.play()


func _build_magic_visuals() -> void:
	var orb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.15
	sphere.height = 0.30
	orb.mesh = sphere
	var orb_mat := StandardMaterial3D.new()
	orb_mat.albedo_color = Color(0.92, 0.42, 1.0)
	orb_mat.emission_enabled = true
	orb_mat.emission = Color(0.78, 0.20, 1.0)
	orb_mat.emission_energy_multiplier = 3.2
	orb_mat.roughness = 0.15
	orb.material_override = orb_mat
	add_child(orb)

	for i in range(2):
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.17 + float(i) * 0.04
		torus.outer_radius = 0.21 + float(i) * 0.04
		ring.mesh = torus
		ring.rotation = Vector3(deg_to_rad(55.0 * float(i + 1)), deg_to_rad(40.0 * float(i)), 0.0)
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color(1.0, 0.55, 0.95, 0.85)
		rmat.emission_enabled = true
		rmat.emission = Color(0.88, 0.28, 1.0)
		rmat.emission_energy_multiplier = 2.4
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring.material_override = rmat
		add_child(ring)
		_spin_rings.append(ring)

	var wake := MeshInstance3D.new()
	var wake_mesh := CylinderMesh.new()
	wake_mesh.top_radius = 0.05
	wake_mesh.bottom_radius = 0.22
	wake_mesh.height = 1.05
	wake_mesh.radial_segments = 14
	wake_mesh.rings = 4
	wake.mesh = wake_mesh
	wake.rotation.x = deg_to_rad(-90.0)
	wake.position = Vector3(0.0, 0.0, 0.38)
	_air_mat = ShaderMaterial.new()
	_air_mat.shader = AIR_TEAR_SHADER
	_air_mat.set_shader_parameter("core_color", Color(0.96, 0.52, 1.0, 0.85))
	_air_mat.set_shader_parameter("wake_color", Color(0.58, 0.14, 0.96, 0.48))
	_air_mat.set_shader_parameter("flow_speed", 12.0)
	_air_mat.set_shader_parameter("cone_length", 1.05)
	_air_mat.set_shader_parameter("intensity", 1.35)
	_air_mat.set_shader_parameter("charge_power", 0.9)
	wake.material_override = _air_mat
	add_child(wake)

	var glow := OmniLight3D.new()
	glow.light_color = Color(0.82, 0.26, 1.0)
	glow.light_energy = 1.8
	glow.omni_range = 4.2
	add_child(glow)


func _physics_process(delta: float) -> void:
	if not _alive:
		return

	_age += delta
	for i in range(_spin_rings.size()):
		var ring: MeshInstance3D = _spin_rings[i]
		if is_instance_valid(ring):
			ring.rotate_y(delta * (7.5 if i == 0 else -9.0))
			ring.rotate_x(delta * 4.2)

	if _dissolving:
		_dissolve_timer -= delta
		var t: float = clampf(_dissolve_timer / 0.22, 0.0, 1.0)
		scale = Vector3.ONE * maxf(0.05, t)
		if _dissolve_timer <= 0.0:
			_alive = false
			queue_free()
		return

	if _age >= 5.5:
		_begin_dissolve()
		return

	if gravity_accel > 0.0:
		velocity.y -= gravity_accel * delta

	var prev_pos: Vector3 = global_position
	var next_pos: Vector3 = prev_pos + velocity * delta
	var step_dist: float = prev_pos.distance_to(next_pos)
	distance_traveled += step_dist

	# Check player hit along the swept segment first so player evasion / shield blocking works cleanly
	var hit_player_node: Node3D = _check_player_hit(prev_pos, next_pos)
	if hit_player_node != null:
		var impact_dir: Vector3 = (next_pos - prev_pos).normalized()
		if impact_dir.length_squared() < 0.001:
			impact_dir = -global_transform.basis.z
		if hit_player_node.has_method("take_damage"):
			hit_player_node.take_damage(damage, impact_dir)
		_spawn_impact_sound(global_position)
		_alive = false
		queue_free()
		return

	# Check world geometry obstacles (excluding shooter & WorldBounds invisible boundary walls)
	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(prev_pos, next_pos)
	query.collision_mask = 1
	query.exclude = _get_exclude_rids()
	var hit: Dictionary = space_state.intersect_ray(query)
	if not hit.is_empty():
		global_position = hit["position"]
		_spawn_impact_sound(global_position)
		_alive = false
		queue_free()
		return

	global_position = next_pos
	_orient_to_velocity()

	if distance_traveled >= max_distance:
		_begin_dissolve()


func _check_player_hit(seg_a: Vector3, seg_b: Vector3) -> Node3D:
	var players := get_tree().get_nodes_in_group("player")
	for p in players:
		if not (p is Node3D) or not is_instance_valid(p):
			continue
		var player_node := p as Node3D
		if player_node.get("is_dead") == true:
			continue
		var p_low: Vector3 = player_node.global_position + Vector3(0.0, 0.35, 0.0)
		var p_high: Vector3 = player_node.global_position + Vector3(0.0, 1.68, 0.0)
		var closest := Geometry3D.get_closest_points_between_segments(seg_a, seg_b, p_low, p_high)
		var dist: float = closest[0].distance_to(closest[1])
		var hit_radius: float = 0.44 if kind == "magic" else 0.36
		if dist <= hit_radius:
			global_position = closest[0]
			return player_node
	return null


func _get_exclude_rids() -> Array[RID]:
	var rids: Array[RID] = []
	if shooter_rid.is_valid():
		rids.append(shooter_rid)
	var root := get_tree().current_scene
	if root != null:
		var wb := root.find_child("WorldBounds", true, false)
		if wb is CollisionObject3D:
			rids.append((wb as CollisionObject3D).get_rid())
	return rids


func _orient_to_velocity() -> void:
	if velocity.length_squared() < 0.001:
		return
	var dir: Vector3 = velocity.normalized()
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.96 else Vector3.FORWARD
	look_at(global_position + dir, up_ref)


func _begin_dissolve() -> void:
	if _dissolving:
		return
	_dissolving = true
	_dissolve_timer = 0.22
	if _fly_audio != null and is_instance_valid(_fly_audio):
		_fly_audio.stop()


func _spawn_impact_sound(pos: Vector3) -> void:
	if get_tree() == null or get_tree().current_scene == null:
		return
	var sfx := AudioStreamPlayer3D.new()
	sfx.stream = SFX_HIT_IMPACT
	sfx.unit_size = 5.0
	sfx.max_distance = 24.0
	sfx.volume_db = -5.0
	sfx.pitch_scale = 1.15 if kind == "arrow" else 0.78
	get_tree().current_scene.add_child(sfx)
	sfx.global_position = pos
	sfx.finished.connect(sfx.queue_free)
	sfx.play()
