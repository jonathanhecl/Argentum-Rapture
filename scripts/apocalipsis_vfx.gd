class_name ApocalipsisVfx
extends Node3D
## Remastered 3D Argentum Online "Rahma Nañarak O'al" (Apocalipsis) 6-stage spell VFX.

const FIRE_SHADER: Shader = preload("res://assets/shaders/apocalipsis_fire.gdshader")
const FIRE_DISSOLVE_SHADER: Shader = preload("res://assets/shaders/apocalipsis_fire_dissolve.gdshader")
const SCORCH_SHADER: Shader = preload("res://assets/shaders/apocalipsis_scorch.gdshader")
const SFX_BLAST: AudioStream = preload("res://assets/audio/apocalipsis_blast.wav")
const VFX_MODEL_SCENE: PackedScene = preload("res://assets/models/effects/apocalipsis_vfx.glb")
const TOTAL_LIFETIME_SEC: float = 2.65
const ANIM_DURATION_SEC: float = 1.60
const POOL_SIZE: int = 3

static var _shared_void_mat: StandardMaterial3D = null
static var _pool: Array[ApocalipsisVfx] = []
static var _warmed_hosts: Dictionary = {}

@onready var _model_root: Node3D = $ModelRoot
@onready var _fire_light: OmniLight3D = $FireLight
@onready var _embers: CPUParticles3D = $EmberParticles
@onready var _ground_scorch: MeshInstance3D = $GroundScorch
@onready var _audio: AudioStreamPlayer3D = $BlastAudio

var _anim_player: AnimationPlayer = null
var _anim_name: StringName = &""
var _fire_mat_opaque: ShaderMaterial = null
var _fire_mat_dissolve: ShaderMaterial = null
var _fire_meshes: Array[MeshInstance3D] = []
var _all_model_meshes: Array[MeshInstance3D] = []
var _scorch_mat: ShaderMaterial = null
var _using_dissolve_mat: bool = false
var _last_dissolve: float = -1.0
var _last_scorch_cool: float = -1.0
var _last_scorch_opacity: float = -1.0
var _elapsed: float = 0.0
var _preview_paused: bool = false
var _is_pooled: bool = false
var _is_active: bool = false
var _prewarm_frames_left: int = 0


static func prewarm_pool(host: Node, packed_scene: PackedScene) -> void:
	if host == null or not is_instance_valid(host) or packed_scene == null:
		return
	_prune_pool()

	var existing_count: int = 0
	var idle_candidate: ApocalipsisVfx = null
	for fx in _pool:
		if fx.get_parent() == host:
			existing_count += 1
			if idle_candidate == null and not fx.is_busy():
				idle_candidate = fx

	while existing_count < POOL_SIZE:
		var inst := packed_scene.instantiate() as ApocalipsisVfx
		if inst == null:
			break
		inst._is_pooled = true
		host.add_child(inst)
		_pool.append(inst)
		existing_count += 1
		if idle_candidate == null and not inst.is_busy():
			idle_candidate = inst

	var host_id: int = host.get_instance_id()
	if not _warmed_hosts.has(host_id) and idle_candidate != null:
		_warmed_hosts[host_id] = true
		idle_candidate._begin_prewarm()


static func spawn_pooled(host: Node, world_pos: Vector3, packed_scene: PackedScene) -> ApocalipsisVfx:
	if host == null or not is_instance_valid(host) or packed_scene == null:
		return null
	_prune_pool()

	for fx in _pool:
		if fx.get_parent() == host and not fx.is_busy():
			fx.play_at(world_pos)
			return fx

	var fallback := packed_scene.instantiate() as ApocalipsisVfx
	if fallback == null:
		return null
	fallback.position = world_pos
	host.add_child(fallback)
	return fallback


static func _prune_pool() -> void:
	var alive: Array[ApocalipsisVfx] = []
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
	_setup_model()
	_setup_scorch_material()
	if _is_pooled:
		_deactivate_to_pool()
	else:
		_start_playback(true)


func is_busy() -> bool:
	return _is_active or _prewarm_frames_left > 0


func play_at(world_pos: Vector3) -> void:
	global_position = world_pos
	scale = Vector3.ONE
	visible = true
	_is_active = true
	_preview_paused = false
	_prewarm_frames_left = 0
	_elapsed = 0.0
	_last_dissolve = -1.0
	_last_scorch_cool = -1.0
	_last_scorch_opacity = -1.0
	_set_fire_dissolve_mode(false)
	_start_playback(true)


func _start_playback(run_align: bool) -> void:
	if run_align:
		align_to_spawn()

	if _audio != null and SFX_BLAST != null:
		_audio.stop()
		_audio.stream = SFX_BLAST
		_audio.pitch_scale = randf_range(0.97, 1.03)
		_audio.play()

	if _model_root != null:
		_model_root.visible = true
	if _anim_player != null and _anim_name != &"":
		_anim_player.stop()
		_anim_player.play(_anim_name)
		_anim_player.seek(0.0, true)

	if _embers != null:
		_embers.restart()
		_embers.emitting = false

	_update_visual_stages(0.0)
	set_process(true)

	FoliageInteraction.add_impulse(global_position + Vector3(0.0, 1.8, 0.0), Vector3.ZERO, 8.5, 2.25, 1.55, 11.0)


func _begin_prewarm() -> void:
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp != null else null
	if cam != null:
		global_position = cam.global_position - cam.global_basis.z * 2.5
	else:
		global_position = Vector3(0.0, 1.0, 0.0)
	scale = Vector3.ONE * 0.0001
	visible = true
	_is_active = false
	_preview_paused = false
	_prewarm_frames_left = 2

	if _model_root != null:
		_model_root.visible = true
	for m in _all_model_meshes:
		if m != null and is_instance_valid(m):
			m.visible = true
	_set_fire_dissolve_mode(false)

	if _ground_scorch != null and _scorch_mat != null:
		_ground_scorch.visible = true
		_scorch_mat.set_shader_parameter("cool_mix", 0.0)
		_scorch_mat.set_shader_parameter("opacity", 0.5)
	if _embers != null:
		_embers.emitting = true
	if _fire_light != null:
		_fire_light.visible = false
	set_process(true)


func _deactivate_to_pool() -> void:
	_is_active = false
	_prewarm_frames_left = 0
	_preview_paused = false
	_elapsed = 0.0
	_last_dissolve = -1.0
	_last_scorch_cool = -1.0
	_last_scorch_opacity = -1.0
	scale = Vector3.ONE
	visible = false

	if _anim_player != null:
		_anim_player.stop()
	if _model_root != null:
		_model_root.visible = false
	if _fire_light != null:
		_fire_light.visible = false
		_fire_light.light_energy = 0.0
	if _embers != null:
		_embers.emitting = false
	if _ground_scorch != null:
		_ground_scorch.visible = false
	if _audio != null and _audio.playing:
		_audio.stop()
	_set_fire_dissolve_mode(false)
	set_process(false)


func align_to_spawn() -> void:
	_snap_to_floor()
	_orient_toward_camera()


func _snap_to_floor() -> void:
	var world := get_world_3d()
	if world == null:
		return
	var space_state := world.direct_space_state
	if space_state == null:
		return
	var ray_from := global_position + Vector3(0.0, 1.2, 0.0)
	var ray_to := global_position + Vector3(0.0, -2.0, 0.0)
	var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var hit := space_state.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"]
		global_position.y = hit_pos.y + 0.01


func _orient_toward_camera() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null:
		return
	var to_cam := cam.global_position - global_position
	to_cam.y = 0.0
	if to_cam.length_squared() > 0.001:
		rotation.y = atan2(to_cam.x, to_cam.z)


func _setup_model() -> void:
	if _model_root == null or VFX_MODEL_SCENE == null:
		return
	var inst := VFX_MODEL_SCENE.instantiate() as Node3D
	if inst == null:
		return
	_model_root.add_child(inst)

	if _shared_void_mat == null:
		_shared_void_mat = StandardMaterial3D.new()
		_shared_void_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_void_mat.albedo_color = Color(0.04, 0.004, 0.002, 1.0)

	_fire_mat_opaque = ShaderMaterial.new()
	_fire_mat_opaque.shader = FIRE_SHADER

	_fire_mat_dissolve = ShaderMaterial.new()
	_fire_mat_dissolve.shader = FIRE_DISSOLVE_SHADER
	_fire_mat_dissolve.set_shader_parameter("dissolve", 0.0)
	_using_dissolve_mat = false

	_fire_meshes.clear()
	_all_model_meshes.clear()
	_collect_meshes(inst, _all_model_meshes)
	for m in _all_model_meshes:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.extra_cull_margin = 0.25
		if m.name.containsn("Void"):
			m.material_override = _shared_void_mat
		else:
			m.material_override = _fire_mat_opaque
			_fire_meshes.append(m)

	_anim_player = _find_animation_player(inst)
	if _anim_player != null:
		for anim_key in _anim_player.get_animation_list():
			if anim_key != "RESET":
				var anim := _anim_player.get_animation(anim_key)
				if anim != null:
					anim.loop_mode = Animation.LOOP_NONE
				if _anim_name == &"" or anim_key == "Apocalipsis":
					_anim_name = StringName(anim_key)


func _set_fire_dissolve_mode(enable: bool) -> void:
	if enable == _using_dissolve_mat:
		return
	_using_dissolve_mat = enable
	var target_mat: ShaderMaterial = _fire_mat_dissolve if enable else _fire_mat_opaque
	if target_mat == null:
		return
	for m in _fire_meshes:
		if m != null and is_instance_valid(m):
			m.material_override = target_mat


func _setup_scorch_material() -> void:
	if _ground_scorch == null:
		return
	var mat := ShaderMaterial.new()
	mat.shader = SCORCH_SHADER
	mat.set_shader_parameter("cool_mix", 0.0)
	mat.set_shader_parameter("opacity", 0.0)
	_ground_scorch.material_override = mat
	_scorch_mat = mat
	_last_scorch_cool = 0.0
	_last_scorch_opacity = 0.0


func _collect_meshes(root: Node, out: Array[MeshInstance3D]) -> void:
	if root == null:
		return
	if root is MeshInstance3D:
		out.append(root)
	for c in root.get_children():
		_collect_meshes(c, out)


func _find_animation_player(root: Node) -> AnimationPlayer:
	if root == null:
		return null
	if root is AnimationPlayer:
		return root
	for c in root.get_children():
		var found := _find_animation_player(c)
		if found != null:
			return found
	return null


func _process(delta: float) -> void:
	if _prewarm_frames_left > 0:
		if _prewarm_frames_left == 2:
			_set_fire_dissolve_mode(true)
			if _fire_mat_dissolve != null:
				_fire_mat_dissolve.set_shader_parameter("dissolve", 0.5)
			_prewarm_frames_left = 1
		else:
			_deactivate_to_pool()
		return

	if _preview_paused:
		return
	_elapsed += delta
	_update_visual_stages(_elapsed)
	if _elapsed >= TOTAL_LIFETIME_SEC:
		if _is_pooled:
			_deactivate_to_pool()
		else:
			queue_free()


func _update_visual_stages(t: float) -> void:
	# Dynamic fire light synced to the 6 stages
	if _fire_light != null:
		var flicker := 0.88 + 0.12 * sin(t * 42.0)
		var energy := 0.0
		var ly := 0.35
		if t < 0.22:
			energy = 0.8 * flicker
			ly = 0.25
		elif t < 0.42:
			energy = lerpf(1.4, 3.2, (t - 0.22) / 0.20) * flicker
			ly = 0.45
		elif t < 0.70:
			energy = lerpf(3.2, 4.2, (t - 0.42) / 0.28) * flicker
			ly = lerpf(0.55, 1.65, (t - 0.42) / 0.28)
		elif t < 1.05:
			energy = 5.8 * flicker
			ly = 1.90
		elif t < 1.45:
			energy = lerpf(3.0, 0.7, (t - 1.05) / 0.40) * flicker
			ly = 1.75
		else:
			energy = maxf(0.0, lerpf(0.7, 0.0, (t - 1.45) / 0.25))
			ly = 2.20
		var light_on: bool = energy > 0.01
		_fire_light.visible = light_on
		if light_on:
			_fire_light.light_energy = energy
			_fire_light.position.y = ly

	# Rising glowing ember burst across climax & falling streaks
	if _embers != null:
		_embers.emitting = (t >= 0.40 and t <= 1.32)

	# Hide finished model root after animation duration; cull scaled-to-zero meshes while active
	if _model_root != null:
		if t >= ANIM_DURATION_SEC:
			_model_root.visible = false
			if _anim_player != null and _anim_player.is_playing():
				_anim_player.pause()
		else:
			_model_root.visible = true
			for m in _all_model_meshes:
				if m != null and is_instance_valid(m):
					var s := m.scale
					m.visible = (s.x > 0.002 or s.y > 0.002 or s.z > 0.002)

			var dissolve_val := 0.0
			if t > 1.34:
				dissolve_val = clampf((t - 1.34) / 0.28, 0.0, 1.0)
			if dissolve_val > 0.001:
				_set_fire_dissolve_mode(true)
				if _fire_mat_dissolve != null and absf(dissolve_val - _last_dissolve) > 0.001:
					_fire_mat_dissolve.set_shader_parameter("dissolve", dissolve_val)
					_last_dissolve = dissolve_val
			else:
				_set_fire_dissolve_mode(false)
				_last_dissolve = 0.0

	# Feathered molten ground scorch pulse -> dark char -> fade out
	if _ground_scorch != null and _scorch_mat != null:
		var scorch_cool := 0.0
		var scorch_opacity := 0.0
		var scorch_scale := _ground_scorch.scale
		if t < 0.22:
			scorch_cool = 0.0
			scorch_opacity = clampf(t / 0.22, 0.0, 1.0) * 0.45
			scorch_scale = Vector3(0.45, 1.0, 0.45)
		elif t < 1.05:
			var grow := clampf((t - 0.22) / 0.45, 0.0, 1.0)
			var s := lerpf(0.55, 1.25, grow)
			scorch_scale = Vector3(s, 1.0, s)
			scorch_cool = 0.0
			scorch_opacity = 0.85
		elif t < TOTAL_LIFETIME_SEC:
			scorch_cool = clampf((t - 1.05) / 0.55, 0.0, 1.0)
			var fade := 1.0 - clampf((t - 1.45) / (TOTAL_LIFETIME_SEC - 1.45), 0.0, 1.0)
			scorch_opacity = 0.80 * fade
		var scorch_on: bool = scorch_opacity > 0.005
		_ground_scorch.visible = scorch_on
		if scorch_on:
			_ground_scorch.scale = scorch_scale
			if absf(scorch_cool - _last_scorch_cool) > 0.001:
				_scorch_mat.set_shader_parameter("cool_mix", scorch_cool)
				_last_scorch_cool = scorch_cool
			if absf(scorch_opacity - _last_scorch_opacity) > 0.001:
				_scorch_mat.set_shader_parameter("opacity", scorch_opacity)
				_last_scorch_opacity = scorch_opacity


func seek_preview(time_sec: float) -> void:
	"""Freeze playback and jump to a specific stage timestamp for inspection."""
	_preview_paused = true
	_elapsed = clampf(time_sec, 0.0, TOTAL_LIFETIME_SEC)
	if _model_root != null:
		_model_root.visible = (_elapsed < ANIM_DURATION_SEC)
	if _anim_player != null and _anim_name != &"":
		_anim_player.play(_anim_name)
		_anim_player.seek(minf(time_sec, ANIM_DURATION_SEC), true)
		_anim_player.pause()
	_update_visual_stages(_elapsed)
