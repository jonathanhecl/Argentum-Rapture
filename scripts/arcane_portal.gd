@tool
class_name ArcanePortal
extends Node3D
## Volumetric 3D warped wormhole portal with directional light suction on entry,
## gravitational stretching toward its linked twin portal, sparkles, and spatial audio.

const SFX_PORTAL_LOOP: AudioStream = preload("res://assets/audio/portal_loop.wav")
const SFX_PORTAL_TELEPORT: AudioStream = preload("res://assets/audio/portal_teleport.wav")

const BASE_PORTAL_LIGHT_ENERGY: float = 2.5
const BASE_TIP_LIGHT_ENERGY: float = 1.25
const BASE_GROUND_LIGHT_ENERGY: float = 1.45
const BASE_HUM_DB: float = -10.5

const WORMHOLE_ANGULAR_SEGS: int = 48
const WORMHOLE_AXIAL_SEGS: int = 32
const CORE_RADIAL_SEGS: int = 18
const RIBBON_COUNT: int = 6
const RIBBON_SEGS: int = 44

@export var target_portal_path: NodePath:
	set(value):
		target_portal_path = value
		if is_inside_tree():
			_update_link_orientation()

@export var exit_distance: float = 1.75
@export var time_offset: float = 0.0
@export var cutout_inner_radius: float = 1.10
@export var cutout_outer_radius: float = 1.45
@export var cutout_fade_in_speed: float = 10.0
@export var cutout_fade_out_speed: float = 6.0

@onready var _visual_root: Node3D = $VisualRoot
@onready var _wormhole_axis: Node3D = $VisualRoot/WormholeAxis
@onready var _wormhole_body: MeshInstance3D = $VisualRoot/WormholeAxis/WormholeBody
@onready var _inner_singularity: MeshInstance3D = $VisualRoot/WormholeAxis/InnerSingularity
@onready var _energy_ribbons: MeshInstance3D = $VisualRoot/WormholeAxis/EnergyRibbons
@onready var _rim_volume: MeshInstance3D = $VisualRoot/WormholeAxis/RimVolume
@onready var _suction_particles: GPUParticles3D = $VisualRoot/WormholeAxis/SuctionLightParticles
@onready var _link_pull_particles: GPUParticles3D = $VisualRoot/WormholeAxis/LinkPullParticles
@onready var _link_pull_sparkles: GPUParticles3D = $VisualRoot/WormholeAxis/LinkPullSparkles
@onready var _ambient_sparkles: GPUParticles3D = $VisualRoot/WormholeAxis/AmbientSparkles
@onready var _essence_wisps: GPUParticles3D = $VisualRoot/WormholeAxis/EssenceWisps
@onready var _teleport_burst: GPUParticles3D = $VisualRoot/WormholeAxis/TeleportBurst
@onready var _portal_light: OmniLight3D = $VisualRoot/WormholeAxis/PortalLight
@onready var _pull_tip_light: OmniLight3D = $VisualRoot/WormholeAxis/PullTipLight
@onready var _ground_essence: MeshInstance3D = $GroundEssence
@onready var _ground_light: OmniLight3D = $GroundLight
@onready var _trigger_area: Area3D = $TriggerArea
@onready var _proximity_area: Area3D = $ProximityArea
@onready var _ambient_hum: AudioStreamPlayer3D = $AmbientHum
@onready var _teleport_audio: AudioStreamPlayer3D = $TeleportAudio

var _shader_mats: Array[ShaderMaterial] = []
var _cutout_mats: Array[ShaderMaterial] = []
var _base_visual_y: float = 1.42
var _surge: float = 0.0
var _proximity: float = 0.0
var _cutout_strength: float = 0.0
var _cutout_was_active: bool = false
var _last_surge: float = -1.0
var _last_proximity: float = -1.0
var _player: Node3D = null
var _player_nearby: bool = false
var _elapsed: float = 0.0
var _surge_tween: Tween = null


func _ready() -> void:
	if _visual_root != null:
		_base_visual_y = _visual_root.position.y
		_visual_root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	_build_procedural_meshes()
	_duplicate_shader_materials()
	_update_link_orientation()
	_apply_shader_uniforms()


	for p in [
		_suction_particles,
		_link_pull_particles,
		_link_pull_sparkles,
		_ambient_sparkles,
		_essence_wisps,
	]:
		if p != null:
			p.emitting = true

	if Engine.is_editor_hint():
		return

	if _trigger_area != null:
		_trigger_area.body_entered.connect(_on_trigger_body_entered)
	if _proximity_area != null:
		_proximity_area.body_entered.connect(_on_proximity_body_entered)
		_proximity_area.body_exited.connect(_on_proximity_body_exited)

	if _ambient_hum != null and SFX_PORTAL_LOOP != null:
		var wav := SFX_PORTAL_LOOP.duplicate() as AudioStreamWAV
		if wav != null:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(wav.get_length() * float(wav.mix_rate))
			_ambient_hum.stream = wav
		else:
			_ambient_hum.stream = SFX_PORTAL_LOOP
		_ambient_hum.volume_db = BASE_HUM_DB
		_ambient_hum.play()


func _build_procedural_meshes() -> void:
	if _wormhole_body != null:
		_wormhole_body.mesh = _create_wormhole_body_mesh()
	if _inner_singularity != null:
		_inner_singularity.mesh = _create_inner_singularity_mesh()
	if _energy_ribbons != null:
		_energy_ribbons.mesh = _create_energy_ribbons_mesh()


func _wormhole_profile(v: float) -> Vector3:
	# Returns Vector3(r_scale, z_pos, y_offset) along axial progress v in [0, 1].
	# v = 0.0: wide suction intake (-Z), v = 0.42: throat (z = 0), v = 1.0: pulled tip (+Z).
	if v <= 0.42:
		var u_s: float = (0.42 - v) / 0.42
		var z_s: float = -1.05 * pow(u_s, 1.08)
		var r_s: float = 1.0 + 0.54 * pow(u_s, 1.65)
		return Vector3(r_s, z_s, 0.0)
	var u_p: float = (v - 0.42) / 0.58
	var z_p: float = 0.92 * pow(u_p, 1.08)
	var r_p: float = lerpf(1.0, 0.12, pow(u_p, 0.88))
	var y_off: float = 0.03 * pow(u_p, 1.4)
	return Vector3(r_p, z_p, y_off)


func _create_wormhole_body_mesh() -> ArrayMesh:
	var rx_base: float = 0.74
	var ry_base: float = 1.14
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var stride: int = WORMHOLE_ANGULAR_SEGS + 1
	var eps_v: float = 0.004
	var eps_a: float = 0.01

	for j in range(WORMHOLE_AXIAL_SEGS + 1):
		var v: float = float(j) / float(WORMHOLE_AXIAL_SEGS)
		var prof: Vector3 = _wormhole_profile(v)
		var prof_prev: Vector3 = _wormhole_profile(maxf(0.0, v - eps_v))
		var prof_next: Vector3 = _wormhole_profile(minf(1.0, v + eps_v))

		for i in range(WORMHOLE_ANGULAR_SEGS + 1):
			var u: float = float(i) / float(WORMHOLE_ANGULAR_SEGS)
			var ang: float = u * TAU
			var pos := Vector3(
				cos(ang) * rx_base * prof.x,
				sin(ang) * ry_base * prof.x + prof.z,
				prof.y
			)
			var pos_ang := Vector3(
				cos(ang + eps_a) * rx_base * prof.x,
				sin(ang + eps_a) * ry_base * prof.x + prof.z,
				prof.y
			)
			var pos_v0 := Vector3(
				cos(ang) * rx_base * prof_prev.x,
				sin(ang) * ry_base * prof_prev.x + prof_prev.z,
				prof_prev.y
			)
			var pos_v1 := Vector3(
				cos(ang) * rx_base * prof_next.x,
				sin(ang) * ry_base * prof_next.x + prof_next.z,
				prof_next.y
			)
			var tangent_a: Vector3 = pos_ang - pos
			var tangent_v: Vector3 = pos_v1 - pos_v0
			var normal: Vector3 = tangent_v.cross(tangent_a)
			if normal.length_squared() < 1e-8:
				normal = Vector3(cos(ang), sin(ang), 0.0)
			normal = normal.normalized()
			if normal.x * cos(ang) + normal.y * sin(ang) < 0.0:
				normal = -normal

			st.set_normal(normal)
			st.set_uv(Vector2(u, v))
			st.add_vertex(pos)

	for j in range(WORMHOLE_AXIAL_SEGS):
		for i in range(WORMHOLE_ANGULAR_SEGS):
			var a: int = j * stride + i
			var b: int = a + 1
			var c: int = (j + 1) * stride + i
			var d: int = c + 1
			st.add_index(a)
			st.add_index(c)
			st.add_index(b)
			st.add_index(b)
			st.add_index(c)
			st.add_index(d)

	return st.commit()


func _create_inner_singularity_mesh() -> ArrayMesh:
	var rx_base: float = 0.72
	var ry_base: float = 1.10
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var stride: int = WORMHOLE_ANGULAR_SEGS + 1
	for j in range(CORE_RADIAL_SEGS + 1):
		var r: float = float(j) / float(CORE_RADIAL_SEGS)
		var z: float = 0.38 * pow(1.0 - r, 1.55)
		var r_prev: float = maxf(0.0, r - 0.01)
		var r_next: float = minf(1.0, r + 0.01)
		var z_prev: float = 0.38 * pow(1.0 - r_prev, 1.55)
		var z_next: float = 0.38 * pow(1.0 - r_next, 1.55)

		for i in range(WORMHOLE_ANGULAR_SEGS + 1):
			var u: float = float(i) / float(WORMHOLE_ANGULAR_SEGS)
			var ang: float = u * TAU
			var pos := Vector3(cos(ang) * rx_base * r, sin(ang) * ry_base * r, z)
			var radial_dir := Vector3(
				cos(ang) * rx_base * (r_next - r_prev),
				sin(ang) * ry_base * (r_next - r_prev),
				z_next - z_prev
			)
			var tangent_a := Vector3(-sin(ang) * rx_base, cos(ang) * ry_base, 0.0)
			var normal: Vector3 = tangent_a.cross(radial_dir)
			if normal.length_squared() < 1e-8 or r < 0.02:
				normal = Vector3(0.0, 0.0, 1.0)
			else:
				normal = normal.normalized()
				if normal.z < 0.0:
					normal = -normal

			st.set_normal(normal)
			st.set_uv(Vector2(u, r))
			st.add_vertex(pos)

	for j in range(CORE_RADIAL_SEGS):
		for i in range(WORMHOLE_ANGULAR_SEGS):
			var a: int = j * stride + i
			var b: int = a + 1
			var c: int = (j + 1) * stride + i
			var d: int = c + 1
			st.add_index(a)
			st.add_index(b)
			st.add_index(c)
			st.add_index(b)
			st.add_index(d)
			st.add_index(c)

	return st.commit()


func _ribbon_center(v: float, base_ang: float) -> Vector3:
	var ang: float = base_ang + v * TAU * 1.25
	var z: float
	var r_scale: float
	if v <= 0.40:
		var u_s: float = (0.40 - v) / 0.40
		z = -1.25 * pow(u_s, 1.1)
		r_scale = 1.05 + 0.68 * pow(u_s, 1.5)
	else:
		var u_p: float = (v - 0.40) / 0.60
		z = 1.15 * pow(u_p, 1.12)
		r_scale = lerpf(1.05, 0.10, pow(u_p, 0.85))
	var y_off: float = 0.035 * pow(maxf(0.0, (v - 0.40) / 0.60), 1.5)
	return Vector3(cos(ang) * 0.82 * r_scale, sin(ang) * 1.22 * r_scale + y_off, z)


func _create_energy_ribbons_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var v_base_index: int = 0
	for k in range(RIBBON_COUNT):
		var base_ang: float = float(k) * TAU / float(RIBBON_COUNT)
		for j in range(RIBBON_SEGS + 1):
			var v: float = float(j) / float(RIBBON_SEGS)
			var center: Vector3 = _ribbon_center(v, base_ang)
			var c_prev: Vector3 = _ribbon_center(maxf(0.0, v - 0.01), base_ang)
			var c_next: Vector3 = _ribbon_center(minf(1.0, v + 0.01), base_ang)
			var tan_v: Vector3 = (c_next - c_prev).normalized()

			var ang: float = base_ang + v * TAU * 1.25
			var rad := Vector3(cos(ang), sin(ang), 0.0).normalized()
			var side: Vector3 = tan_v.cross(rad)
			if side.length_squared() < 1e-6:
				side = Vector3(1.0, 0.0, 0.0)
			else:
				side = side.normalized()

			var half_w: float = sin(v * PI) * lerpf(0.11, 0.045, v)
			st.set_normal(rad)
			st.set_uv(Vector2(0.0, v))
			st.add_vertex(center - side * half_w)

			st.set_normal(rad)
			st.set_uv(Vector2(1.0, v))
			st.add_vertex(center + side * half_w)

		for j in range(RIBBON_SEGS):
			var idx: int = v_base_index + j * 2
			st.add_index(idx)
			st.add_index(idx + 2)
			st.add_index(idx + 1)
			st.add_index(idx + 1)
			st.add_index(idx + 2)
			st.add_index(idx + 3)

		v_base_index += (RIBBON_SEGS + 1) * 2

	return st.commit()


func _update_link_orientation() -> void:
	if _wormhole_axis == null or target_portal_path.is_empty():
		return
	var dest := get_node_or_null(target_portal_path) as Node3D
	if dest == null:
		return
	var to_target_world: Vector3 = dest.global_position - global_position
	to_target_world.y = 0.0
	if to_target_world.length_squared() < 0.001:
		return
	var local_dir: Vector3 = global_transform.basis.inverse() * to_target_world.normalized()
	local_dir.y = 0.0
	if local_dir.length_squared() > 0.0001:
		var yaw: float = atan2(local_dir.x, local_dir.z)
		_wormhole_axis.rotation.y = yaw
		if _ground_essence != null:
			_ground_essence.rotation.y = yaw


func _duplicate_shader_materials() -> void:
	_shader_mats.clear()
	_cutout_mats.clear()
	var mesh_nodes: Array[MeshInstance3D] = [
		_wormhole_body,
		_inner_singularity,
		_energy_ribbons,
		_rim_volume,
		_ground_essence,
	]
	for mesh_inst in mesh_nodes:
		if mesh_inst == null:
			continue
		var source_mat := mesh_inst.material_override as ShaderMaterial
		if source_mat == null:
			continue
		var unique_mat := source_mat.duplicate() as ShaderMaterial
		unique_mat.set_shader_parameter("time_offset", time_offset)
		mesh_inst.material_override = unique_mat
		_shader_mats.append(unique_mat)
		if mesh_inst != _ground_essence:
			_cutout_mats.append(unique_mat)

	var particle_nodes: Array[GPUParticles3D] = [
		_suction_particles,
		_link_pull_particles,
		_link_pull_sparkles,
		_ambient_sparkles,
		_essence_wisps,
	]
	for p_node in particle_nodes:
		if p_node == null:
			continue
		var p_source := p_node.material_override as ShaderMaterial
		if p_source == null:
			continue
		var p_unique := p_source.duplicate() as ShaderMaterial
		p_node.material_override = p_unique
		_cutout_mats.append(p_unique)


func _process(delta: float) -> void:
	_elapsed += delta
	if Engine.is_editor_hint():
		_update_link_orientation()
		if _visual_root != null:
			_visual_root.position.y = _base_visual_y + sin((_elapsed + time_offset) * 1.65) * 0.032
		return

	var target_prox := 1.0 if _player_nearby else 0.0
	_proximity = move_toward(_proximity, target_prox, delta * 2.4)

	var breath := 0.5 + 0.5 * sin((_elapsed + time_offset) * 1.85)
	var shimmer := 0.5 + 0.5 * cos((_elapsed + time_offset) * 4.3)
	if _visual_root != null:
		_visual_root.position.y = _base_visual_y + sin((_elapsed + time_offset) * 1.65) * 0.036

	if _portal_light != null:
		_portal_light.light_energy = (
			BASE_PORTAL_LIGHT_ENERGY
			+ breath * 0.25
			+ shimmer * 0.14
			+ _proximity * 0.55
			+ _surge * 3.2
		)
	if _pull_tip_light != null:
		_pull_tip_light.light_energy = (
			BASE_TIP_LIGHT_ENERGY
			+ breath * 0.22
			+ _proximity * 0.45
			+ _surge * 2.1
		)
	if _ground_light != null:
		_ground_light.light_energy = (
			BASE_GROUND_LIGHT_ENERGY
			+ breath * 0.18
			+ _proximity * 0.35
			+ _surge * 1.9
		)
	if _ambient_hum != null:
		_ambient_hum.volume_db = BASE_HUM_DB + _proximity * 3.8 + _surge * 2.5

	if absf(_surge - _last_surge) > 0.0005 or absf(_proximity - _last_proximity) > 0.0005:
		_apply_shader_uniforms()
	_update_occlusion_cutout(delta)


func _update_occlusion_cutout(delta: float) -> void:
	if _cutout_mats.is_empty():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	if _player == null or not is_instance_valid(_player):
		var tree := get_tree()
		if tree == null:
			return
		_player = tree.get_first_node_in_group("player") as Node3D
	var active_cam := viewport.get_camera_3d()
	if _player == null or active_cam == null:
		return

	var cam_pos := active_cam.global_position
	var blocked := _is_blocking_player(cam_pos, _player)
	var target_strength := 1.0 if blocked else 0.0
	var rate := cutout_fade_in_speed if target_strength > _cutout_strength else cutout_fade_out_speed
	_cutout_strength = move_toward(_cutout_strength, target_strength, rate * delta)

	var is_active := _cutout_strength > 0.001
	if not is_active and not _cutout_was_active:
		return
	_cutout_was_active = is_active
	if not is_active:
		_cutout_strength = 0.0

	var target_pos := _player.global_position + Vector3(0.0, 1.02, 0.0)
	for smat in _cutout_mats:
		smat.set_shader_parameter("cutout_target_pos", target_pos)
		smat.set_shader_parameter("cutout_camera_pos", cam_pos)
		smat.set_shader_parameter("cutout_active", _cutout_strength)
		smat.set_shader_parameter("cutout_inner_radius", cutout_inner_radius)
		smat.set_shader_parameter("cutout_outer_radius", cutout_outer_radius)


func _is_blocking_player(cam_pos: Vector3, player: Node3D) -> bool:
	if player.get("is_teleporting") == true:
		return false
	if player.global_position.distance_squared_to(global_position) > 100.0:
		return false

	var center := get_vortex_center()
	var portal_aabb := AABB(center - Vector3(1.55, 1.55, 1.55), Vector3(3.1, 3.1, 3.1))
	var sample_points: Array[Vector3] = [
		player.global_position + Vector3(0.0, 1.45, 0.0),
		player.global_position + Vector3(0.0, 1.02, 0.0),
		player.global_position + Vector3(0.0, 0.55, 0.0),
	]
	for pt in sample_points:
		var dir := pt - cam_pos
		if dir.length_squared() <= 0.04:
			continue
		var seg_end := pt - dir.normalized() * 0.15
		if portal_aabb.intersects_segment(cam_pos, seg_end):
			return true
	return false


func _apply_shader_uniforms() -> void:
	_last_surge = _surge
	_last_proximity = _proximity
	for smat in _shader_mats:
		smat.set_shader_parameter("surge", _surge)
		smat.set_shader_parameter("proximity", _proximity)


func get_exit_direction() -> Vector3:
	var dir := global_transform.basis.z
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return Vector3(0.0, 0.0, 1.0)
	return dir.normalized()


func get_arrival_position() -> Vector3:
	return global_position + get_exit_direction() * exit_distance + Vector3(0.0, 0.05, 0.0)


func get_vortex_center() -> Vector3:
	return global_position + Vector3(0.0, _base_visual_y, 0.0)


func play_departure_surge() -> void:
	_trigger_surge(0.96, 1.25)


func play_arrival_surge() -> void:
	_trigger_surge(1.12, 1.30)


func _trigger_surge(audio_pitch: float, peak_surge: float) -> void:
	if _surge_tween != null and _surge_tween.is_valid():
		_surge_tween.kill()

	_surge_tween = create_tween()
	_surge_tween.tween_method(_set_surge_value, _surge, peak_surge, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_surge_tween.tween_method(_set_surge_value, peak_surge, 0.0, 0.62).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	if _teleport_burst != null:
		_teleport_burst.emitting = false
		_teleport_burst.restart()
		_teleport_burst.emitting = true

	if _teleport_audio != null and SFX_PORTAL_TELEPORT != null:
		_teleport_audio.stream = SFX_PORTAL_TELEPORT
		_teleport_audio.pitch_scale = audio_pitch
		_teleport_audio.play()


func _set_surge_value(val: float) -> void:
	_surge = val
	_apply_shader_uniforms()


func _on_proximity_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		_player_nearby = true


func _on_proximity_body_exited(body: Node3D) -> void:
	if body.is_in_group("player"):
		_player_nearby = false


func _on_trigger_body_entered(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	if not body.has_method("can_use_portal") or not body.has_method("begin_portal_teleport"):
		return
	if not body.can_use_portal():
		return
	var dest := get_node_or_null(target_portal_path) as ArcanePortal
	if dest == null:
		return
	body.begin_portal_teleport(self, dest)
