extends Node3D
## Remastered 3D Argentum Online "Rahma Nañarak O'al" (Apocalipsis) 6-stage spell VFX.

const FIRE_SHADER: Shader = preload("res://assets/shaders/apocalipsis_fire.gdshader")
const SCORCH_SHADER: Shader = preload("res://assets/shaders/apocalipsis_scorch.gdshader")
const SFX_BLAST: AudioStream = preload("res://assets/audio/apocalipsis_blast.wav")
const VFX_MODEL_SCENE: PackedScene = preload("res://assets/models/effects/apocalipsis_vfx.glb")
const TOTAL_LIFETIME_SEC: float = 2.65
const ANIM_DURATION_SEC: float = 1.60

@onready var _model_root: Node3D = $ModelRoot
@onready var _fire_light: OmniLight3D = $FireLight
@onready var _embers: CPUParticles3D = $EmberParticles
@onready var _ground_scorch: MeshInstance3D = $GroundScorch
@onready var _audio: AudioStreamPlayer3D = $BlastAudio

var _anim_player: AnimationPlayer = null
var _anim_name: StringName = &""
var _fire_mats: Array[ShaderMaterial] = []
var _scorch_mat: ShaderMaterial = null
var _elapsed: float = 0.0
var _preview_paused: bool = false


func _ready() -> void:
	align_to_spawn()
	_setup_model()
	_setup_scorch_material()

	if _audio != null and SFX_BLAST != null:
		_audio.stream = SFX_BLAST
		_audio.pitch_scale = randf_range(0.97, 1.03)
		_audio.play()

	if _anim_player != null and _anim_name != &"":
		_anim_player.play(_anim_name)

	FoliageInteraction.add_impulse(global_position + Vector3(0.0, 1.8, 0.0), Vector3.ZERO, 8.5, 2.25, 1.55, 11.0)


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

	var void_mat := StandardMaterial3D.new()
	void_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	void_mat.albedo_color = Color(0.04, 0.004, 0.002, 1.0)

	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(inst, meshes)
	for m in meshes:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.extra_cull_margin = 4.0
		if m.name.containsn("Void"):
			m.material_override = void_mat
		else:
			var smat := ShaderMaterial.new()
			smat.shader = FIRE_SHADER
			m.material_override = smat
			_fire_mats.append(smat)

	_anim_player = _find_animation_player(inst)
	if _anim_player != null:
		for anim_key in _anim_player.get_animation_list():
			if anim_key != "RESET":
				var anim := _anim_player.get_animation(anim_key)
				if anim != null:
					anim.loop_mode = Animation.LOOP_NONE
				if _anim_name == &"" or anim_key == "Apocalipsis":
					_anim_name = StringName(anim_key)


func _setup_scorch_material() -> void:
	if _ground_scorch == null:
		return
	var mat := ShaderMaterial.new()
	mat.shader = SCORCH_SHADER
	mat.set_shader_parameter("cool_mix", 0.0)
	mat.set_shader_parameter("opacity", 0.0)
	_ground_scorch.material_override = mat
	_scorch_mat = mat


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
	if _preview_paused:
		return
	_elapsed += delta
	_update_visual_stages(_elapsed)
	if _elapsed >= TOTAL_LIFETIME_SEC:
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
		_fire_light.light_energy = energy
		_fire_light.position.y = ly

	# Rising glowing ember burst across climax & falling streaks
	if _embers != null:
		_embers.emitting = (t >= 0.40 and t <= 1.32)

	# Smooth final flame erosion during Stage 6
	var dissolve_val := 0.0
	if t > 1.34:
		dissolve_val = clampf((t - 1.34) / 0.28, 0.0, 1.0)
	for smat in _fire_mats:
		smat.set_shader_parameter("dissolve", dissolve_val)

	# Feathered molten ground scorch pulse -> dark char -> fade out
	if _ground_scorch != null and _scorch_mat != null:
		if t < 0.22:
			_scorch_mat.set_shader_parameter("cool_mix", 0.0)
			_scorch_mat.set_shader_parameter("opacity", clampf(t / 0.22, 0.0, 1.0) * 0.45)
			_ground_scorch.scale = Vector3(0.45, 1.0, 0.45)
		elif t < 1.05:
			var grow := clampf((t - 0.22) / 0.45, 0.0, 1.0)
			var s := lerpf(0.55, 1.25, grow)
			_ground_scorch.scale = Vector3(s, 1.0, s)
			_scorch_mat.set_shader_parameter("cool_mix", 0.0)
			_scorch_mat.set_shader_parameter("opacity", 0.85)
		elif t < TOTAL_LIFETIME_SEC:
			var cool := clampf((t - 1.05) / 0.55, 0.0, 1.0)
			var fade := 1.0 - clampf((t - 1.45) / (TOTAL_LIFETIME_SEC - 1.45), 0.0, 1.0)
			_scorch_mat.set_shader_parameter("cool_mix", cool)
			_scorch_mat.set_shader_parameter("opacity", 0.80 * fade)


func seek_preview(time_sec: float) -> void:
	"""Freeze playback and jump to a specific stage timestamp for inspection."""
	_preview_paused = true
	_elapsed = clampf(time_sec, 0.0, TOTAL_LIFETIME_SEC)
	if _anim_player != null and _anim_name != &"":
		_anim_player.play(_anim_name)
		_anim_player.seek(minf(time_sec, ANIM_DURATION_SEC), true)
		_anim_player.pause()
	_update_visual_stages(_elapsed)
