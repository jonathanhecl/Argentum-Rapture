class_name ImpactFeedback
extends RefCounted
## Tactile combat impact feedback: target hit-flash, directional impact bursts,
## safe non-stacking hitstop, and optional camera micro-shake/punch.
##
## Usage:
##   ImpactFeedback.register_camera(camera)
##   ImpactFeedback.play_hit(host, {
##       "hit_pos": pos,
##       "hit_normal": normal,
##       "hit_dir": dir,
##       "target": victim,
##       "is_headshot": true,
##       "is_kill": false,
##       "attack_type": "arrow",
##   })

const GROUP_FX: StringName = &"impact_fx"
const RUNNER_NAME: StringName = &"_ImpactFeedbackRunner"
const MAX_ACTIVE_FX: int = 32

const FLASH_COLOR_NORMAL: Color = Color(1.0, 0.96, 0.88, 0.68)
const FLASH_COLOR_ARMORED: Color = Color(0.84, 0.93, 1.0, 0.72)
const FLASH_COLOR_CRIT_A: Color = Color(1.0, 0.88, 0.28, 0.86)
const FLASH_COLOR_CRIT_B: Color = Color(1.0, 0.26, 0.08, 0.62)
const FLASH_COLOR_PLAYER: Color = Color(1.0, 0.16, 0.16, 0.60)
const FLASH_COLOR_BLOCKED: Color = Color(0.68, 0.86, 1.0, 0.68)

static var _camera_ref: WeakRef = null
static var _shake_callback: Callable = Callable()
static var _runner_ref: WeakRef = null

# Tracks original material_overlay per MeshInstance3D instance_id so rapid overlapping
# flashes always restore the true pre-flash overlay without leaking or clobbering shaders.
static var _original_overlays: Dictionary = {}
static var _flash_tokens: Dictionary = {}

static var _tex_flash: ImageTexture = null
static var _tex_ring: ImageTexture = null
static var _spark_mesh_gold: BoxMesh = null
static var _spark_mesh_iron: BoxMesh = null
static var _spark_mesh_crimson: BoxMesh = null
static var _spark_mesh_block: BoxMesh = null
static var _grad_crit: Gradient = null
static var _grad_iron: Gradient = null
static var _grad_flesh: Gradient = null
static var _grad_block: Gradient = null
static var _curve_spark: Curve = null


class _FeedbackRunner extends Node:
	var hitstop_active: bool = false
	var hitstop_end_usec: int = 0
	var base_time_scale: float = 1.0

	var shake_active: bool = false
	var shake_elapsed: float = 0.0
	var shake_last_usec: int = 0
	var shake_duration: float = 0.14
	var shake_intensity: float = 0.0
	var shake_dir: Vector2 = Vector2.ZERO
	var shake_seed: float = 0.0
	var applied_h_offset: float = 0.0
	var applied_v_offset: float = 0.0
	var shake_cam_ref: WeakRef = null

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS

	func trigger_hitstop(duration_sec: float, target_scale: float) -> void:
		var clamped_dur: float = clampf(duration_sec, 0.008, 0.12)
		var clamped_scale: float = clampf(target_scale, 0.02, 0.50)
		var now_usec: int = Time.get_ticks_usec()
		var new_end_usec: int = now_usec + int(round(clamped_dur * 1_000_000.0))

		if not hitstop_active:
			# Preserve normal time scale (guard against capturing an already-slowed value)
			base_time_scale = Engine.time_scale if Engine.time_scale > 0.55 else 1.0
			hitstop_active = true
			hitstop_end_usec = new_end_usec
			Engine.time_scale = clamped_scale
		else:
			# Non-stacking: extend deadline and take the punchier scale if lower
			hitstop_end_usec = maxi(hitstop_end_usec, new_end_usec)
			if clamped_scale < Engine.time_scale:
				Engine.time_scale = clamped_scale

	func restore_hitstop() -> void:
		if hitstop_active:
			hitstop_active = false
			hitstop_end_usec = 0
			Engine.time_scale = base_time_scale

	func trigger_shake(cam: Camera3D, intensity: float, duration_sec: float, dir_3d: Vector3) -> void:
		if cam == null or not is_instance_valid(cam):
			return
		var new_int: float = clampf(intensity, 0.0, 0.35)
		var new_dur: float = clampf(duration_sec, 0.04, 0.45)

		if shake_cam_ref != null:
			var prev_cam := shake_cam_ref.get_ref() as Camera3D
			if prev_cam != cam:
				_clear_camera_offset(prev_cam)

		shake_cam_ref = weakref(cam)
		if shake_active and new_int < shake_intensity * 0.75:
			# Keep stronger ongoing shake, gently extend tail
			shake_duration = maxf(shake_duration, shake_elapsed + new_dur * 0.5)
			return

		shake_active = true
		shake_elapsed = 0.0
		shake_last_usec = Time.get_ticks_usec()
		shake_duration = new_dur
		shake_intensity = new_int
		shake_seed = randf() * TAU

		if dir_3d.length_squared() > 0.001:
			var right_proj: float = cam.global_basis.x.dot(dir_3d)
			var up_proj: float = cam.global_basis.y.dot(dir_3d)
			var v := Vector2(right_proj, up_proj)
			shake_dir = v.normalized() if v.length_squared() > 0.001 else Vector2.ZERO
		else:
			shake_dir = Vector2.ZERO

	func clear_shake() -> void:
		if shake_cam_ref != null:
			_clear_camera_offset(shake_cam_ref.get_ref() as Camera3D)
		shake_active = false
		shake_elapsed = 0.0
		shake_intensity = 0.0
		applied_h_offset = 0.0
		applied_v_offset = 0.0

	func _clear_camera_offset(cam: Camera3D) -> void:
		if cam != null and is_instance_valid(cam):
			cam.h_offset -= applied_h_offset
			cam.v_offset -= applied_v_offset
		applied_h_offset = 0.0
		applied_v_offset = 0.0

	func _process(delta: float) -> void:
		if hitstop_active:
			if Time.get_ticks_usec() >= hitstop_end_usec:
				restore_hitstop()

		if shake_active:
			var cam: Camera3D = shake_cam_ref.get_ref() as Camera3D if shake_cam_ref != null else null
			if cam == null or not is_instance_valid(cam):
				shake_active = false
				applied_h_offset = 0.0
				applied_v_offset = 0.0
				return

			# Undo last applied offset before computing the new frame's offset so other
			# camera scripts modifying h_offset/v_offset never accumulate drift.
			cam.h_offset -= applied_h_offset
			cam.v_offset -= applied_v_offset
			applied_h_offset = 0.0
			applied_v_offset = 0.0

			var now_usec: int = Time.get_ticks_usec()
			var real_dt: float = clampf(float(now_usec - shake_last_usec) / 1_000_000.0, 0.0, 0.05)
			shake_last_usec = now_usec
			if real_dt <= 0.0:
				real_dt = minf(delta / maxf(0.05, Engine.time_scale), 0.05)
			shake_elapsed += real_dt
			if shake_elapsed >= shake_duration:
				shake_active = false
				return

			var p: float = shake_elapsed / maxf(0.001, shake_duration)
			var decay: float = (1.0 - p) * (1.0 - p)
			var osc_x: float = sin(shake_elapsed * 78.0 + shake_seed)
			var osc_y: float = cos(shake_elapsed * 94.0 + shake_seed * 1.3)
			var directional_kick: Vector2 = shake_dir * (1.0 - minf(1.0, p * 2.4)) * 0.65
			applied_h_offset = (osc_x * 0.65 + directional_kick.x) * shake_intensity * decay
			applied_v_offset = (osc_y * 0.65 + directional_kick.y) * shake_intensity * decay
			cam.h_offset += applied_h_offset
			cam.v_offset += applied_v_offset

	func _exit_tree() -> void:
		restore_hitstop()
		clear_shake()


static func register_camera(cam: Camera3D) -> void:
	if cam != null and is_instance_valid(cam):
		_camera_ref = weakref(cam)
	else:
		_camera_ref = null


static func unregister_camera(cam: Camera3D = null) -> void:
	if cam == null:
		_camera_ref = null
		return
	if _camera_ref != null and _camera_ref.get_ref() == cam:
		_camera_ref = null


static func register_shake_callback(cb: Callable) -> void:
	_shake_callback = cb


static func clear_shake_callback() -> void:
	_shake_callback = Callable()


static func play_hit(parent: Node, hit_info: Dictionary) -> void:
	if parent == null or not is_instance_valid(parent):
		return

	var host: Node = _resolve_host(parent)
	var hit_pos: Vector3 = _get_vec3(hit_info, "hit_pos")
	var hit_dir: Vector3 = _get_vec3(hit_info, "hit_dir")
	var is_headshot: bool = bool(hit_info.get("is_headshot", false))
	var is_crit: bool = bool(hit_info.get("is_crit", false)) or is_headshot
	var is_kill: bool = bool(hit_info.get("is_kill", false))
	var is_armored: bool = bool(hit_info.get("is_armored", false))
	var is_blocked: bool = bool(hit_info.get("is_blocked", false))
	var is_player_victim: bool = bool(hit_info.get("is_player_victim", hit_info.get("victim_is_player", false)))
	var attack_type: String = str(hit_info.get("attack_type", ""))
	var is_heavy_melee: bool = (attack_type == "sword_overhead" or attack_type == "melee_down" or attack_type == "bash")

	# 1. Target hit-flash (safe material_overlay restore)
	var do_flash: bool = bool(hit_info.get("flash", true))
	var target_node: Node = hit_info.get("target", null) as Node
	if do_flash and target_node != null and is_instance_valid(target_node):
		flash_target(target_node, hit_info)

	# 2. Directional impact burst particles / starburst
	var do_particles: bool = bool(hit_info.get("particles", true))
	if do_particles and host != null:
		spawn_impact_burst(host, hit_pos, hit_info)

	# 3. Optional safe non-stacking hitstop
	var default_hitstop: bool = (not is_blocked) and (is_headshot or is_crit or is_kill or (is_heavy_melee and not is_player_victim))
	var do_hitstop: bool = bool(hit_info.get("hitstop", default_hitstop))
	if do_hitstop:
		var hs_dur: float = float(hit_info.get("hitstop_sec", 0.0))
		var hs_scale: float = float(hit_info.get("hitstop_scale", 0.0))
		if hs_dur <= 0.0:
			if is_headshot and is_kill:
				hs_dur = 0.044
				hs_scale = 0.05
			elif is_headshot:
				hs_dur = 0.036
				hs_scale = 0.07
			elif is_kill:
				hs_dur = 0.038
				hs_scale = 0.06
			elif is_crit:
				hs_dur = 0.030
				hs_scale = 0.08
			else:
				hs_dur = 0.025
				hs_scale = 0.12
		elif hs_scale <= 0.0:
			hs_scale = 0.08
		trigger_hitstop(parent, hs_dur, hs_scale)

	# 4. Optional camera micro-shake / punch
	var shake_scale: float = float(hit_info.get("shake_scale", 1.0))
	if shake_scale > 0.0:
		var intensity: float = 0.0
		var shake_dur: float = 0.14
		if is_headshot:
			intensity = 0.11 if is_kill else 0.085
			shake_dur = 0.20 if is_kill else 0.16
		elif is_crit:
			intensity = 0.075
			shake_dur = 0.15
		elif is_kill:
			intensity = 0.065
			shake_dur = 0.14
		elif is_player_victim:
			intensity = 0.055 if not is_blocked else 0.028
			shake_dur = 0.12
		elif is_heavy_melee:
			intensity = 0.050
			shake_dur = 0.12
		elif attack_type == "magic" or attack_type == "explosion":
			intensity = 0.055
			shake_dur = 0.14

		if intensity > 0.0:
			var cam: Camera3D = hit_info.get("camera", null) as Camera3D
			shake_camera(intensity * shake_scale, shake_dur, hit_dir, cam, parent)


static func flash_target(target: Node, opts: Dictionary = {}) -> void:
	if target == null or not is_instance_valid(target):
		return

	var meshes: Array[MeshInstance3D] = []
	var custom_meshes: Variant = opts.get("meshes", null)
	if custom_meshes is Array:
		for item in custom_meshes:
			if item is MeshInstance3D and is_instance_valid(item):
				meshes.append(item)
	else:
		_collect_character_meshes(target, meshes)

	if meshes.is_empty():
		return

	var is_headshot: bool = bool(opts.get("is_headshot", false))
	var is_crit: bool = bool(opts.get("is_crit", false)) or is_headshot
	var is_armored: bool = bool(opts.get("is_armored", false))
	var is_blocked: bool = bool(opts.get("is_blocked", false))
	var is_player_victim: bool = bool(opts.get("is_player_victim", opts.get("victim_is_player", false)))

	var color_a: Color = FLASH_COLOR_NORMAL
	var color_b: Color = Color(FLASH_COLOR_NORMAL.r, FLASH_COLOR_NORMAL.g, FLASH_COLOR_NORMAL.b, 0.0)
	var duration_a: float = 0.055
	var duration_b: float = 0.065

	if is_blocked:
		color_a = FLASH_COLOR_BLOCKED
		color_b = Color(FLASH_COLOR_BLOCKED.r, FLASH_COLOR_BLOCKED.g, FLASH_COLOR_BLOCKED.b, 0.0)
		duration_a = 0.045
		duration_b = 0.055
	elif is_crit:
		color_a = FLASH_COLOR_CRIT_A
		color_b = FLASH_COLOR_CRIT_B
		duration_a = 0.065
		duration_b = 0.095 if is_headshot else 0.075
	elif is_player_victim:
		color_a = FLASH_COLOR_PLAYER
		color_b = Color(FLASH_COLOR_PLAYER.r, FLASH_COLOR_PLAYER.g, FLASH_COLOR_PLAYER.b, 0.0)
		duration_a = 0.055
		duration_b = 0.075
	elif is_armored:
		color_a = FLASH_COLOR_ARMORED
		color_b = Color(FLASH_COLOR_ARMORED.r, FLASH_COLOR_ARMORED.g, FLASH_COLOR_ARMORED.b, 0.0)
		duration_a = 0.045
		duration_b = 0.065

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color_a
	mat.no_depth_test = false

	var tokens: Dictionary = {}
	for m in meshes:
		var mid: int = m.get_instance_id()
		if not _original_overlays.has(mid):
			_original_overlays[mid] = m.material_overlay
		var next_token: int = int(_flash_tokens.get(mid, 0)) + 1
		_flash_tokens[mid] = next_token
		tokens[mid] = next_token
		m.material_overlay = mat

	var tween_owner: Node = _get_runner(target)
	if tween_owner == null:
		tween_owner = target

	var mesh_refs: Array[WeakRef] = []
	var mesh_ids: Array[int] = []
	for m in meshes:
		mesh_refs.append(weakref(m))
		mesh_ids.append(m.get_instance_id())

	var tw: Tween = tween_owner.create_tween()
	if is_crit:
		tw.tween_property(mat, "albedo_color", color_b, duration_a).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(mat, "albedo_color:a", 0.0, duration_b).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	else:
		tw.tween_interval(duration_a)
		tw.tween_property(mat, "albedo_color:a", 0.0, duration_b).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		_restore_meshes_if_token_matches(mesh_refs, mesh_ids, tokens)
	)


static func clear_flash(target: Node) -> void:
	if target == null or not is_instance_valid(target):
		return
	var meshes: Array[MeshInstance3D] = []
	_collect_character_meshes(target, meshes)
	for m in meshes:
		var mid: int = m.get_instance_id()
		if _original_overlays.has(mid):
			m.material_overlay = _original_overlays[mid]
			_original_overlays.erase(mid)
		_flash_tokens.erase(mid)


static func spawn_impact_burst(parent: Node, hit_pos: Vector3, hit_info: Dictionary = {}) -> Node3D:
	var host: Node = _resolve_host(parent)
	if host == null:
		return null

	_ensure_assets()
	_evict_overflow_fx(host)

	var is_headshot: bool = bool(hit_info.get("is_headshot", false))
	var is_crit: bool = bool(hit_info.get("is_crit", false)) or is_headshot
	var is_kill: bool = bool(hit_info.get("is_kill", false))
	var is_armored: bool = bool(hit_info.get("is_armored", false))
	var is_blocked: bool = bool(hit_info.get("is_blocked", false))
	var attack_type: String = str(hit_info.get("attack_type", ""))
	var is_heavy_melee: bool = (attack_type == "sword_overhead" or attack_type == "melee_down" or attack_type == "bash")
	var allow_light: bool = bool(hit_info.get("allow_light", is_crit or is_headshot or attack_type == "magic"))

	var hit_dir: Vector3 = _get_vec3(hit_info, "hit_dir")
	var hit_normal: Vector3 = _get_vec3(hit_info, "hit_normal")
	if hit_normal.length_squared() < 0.001:
		if hit_dir.length_squared() > 0.001:
			hit_normal = -hit_dir.normalized()
		else:
			hit_normal = Vector3.UP
	else:
		hit_normal = hit_normal.normalized()

	var root := Node3D.new()
	root.name = "ImpactBurst"
	root.add_to_group(GROUP_FX)
	host.add_child(root)
	if root.is_inside_tree():
		root.global_position = hit_pos
	else:
		root.position = hit_pos

	# Primary directional sparks
	var sparks := CPUParticles3D.new()
	sparks.name = "ImpactSparks"
	sparks.one_shot = true
	sparks.explosiveness = 0.96
	sparks.randomness = 0.35
	sparks.local_coords = false
	sparks.direction = hit_normal
	sparks.particle_flag_align_y = true

	if is_blocked:
		sparks.mesh = _spark_mesh_block
		sparks.color_ramp = _grad_block
		sparks.amount = 18
		sparks.lifetime = 0.30
		sparks.spread = 52.0
		sparks.initial_velocity_min = 3.2
		sparks.initial_velocity_max = 6.8
		sparks.gravity = Vector3(0.0, -9.8, 0.0)
	elif is_crit:
		sparks.mesh = _spark_mesh_gold
		sparks.color_ramp = _grad_crit
		sparks.amount = 34 if is_headshot else 26
		if is_kill:
			sparks.amount += 10
		sparks.lifetime = 0.44 if is_headshot else 0.36
		sparks.spread = 82.0 if is_headshot else 68.0
		sparks.initial_velocity_min = 3.4
		sparks.initial_velocity_max = 9.2 if is_headshot else 7.6
		sparks.gravity = Vector3(0.0, -10.5, 0.0)
	elif is_armored:
		sparks.mesh = _spark_mesh_iron
		sparks.color_ramp = _grad_iron
		sparks.amount = 20 if is_heavy_melee else 14
		sparks.lifetime = 0.32
		sparks.spread = 46.0
		sparks.initial_velocity_min = 2.8
		sparks.initial_velocity_max = 6.6
		sparks.gravity = Vector3(0.0, -12.0, 0.0)
	else:
		sparks.mesh = _spark_mesh_crimson
		sparks.color_ramp = _grad_flesh
		sparks.amount = 16 if is_heavy_melee else 10
		sparks.lifetime = 0.28
		sparks.spread = 42.0 if not is_heavy_melee else 64.0
		sparks.initial_velocity_min = 1.8
		sparks.initial_velocity_max = 4.6 if not is_heavy_melee else 6.2
		sparks.gravity = Vector3(0.0, -11.5, 0.0)

	sparks.scale_amount_curve = _curve_spark
	sparks.emitting = true
	root.add_child(sparks)

	# Additive world-space flash flare
	var flash_spr := _make_additive_sprite(_tex_flash, 0.0085 if is_crit else 0.0046)
	var flash_mat: StandardMaterial3D = flash_spr.material_override as StandardMaterial3D
	if is_blocked:
		flash_mat.albedo_color = Color(0.75, 0.90, 1.0, 0.92)
	elif is_crit:
		flash_mat.albedo_color = Color(1.0, 0.88, 0.32, 1.0)
	elif is_armored:
		flash_mat.albedo_color = Color(1.0, 0.90, 0.65, 0.90)
	else:
		flash_mat.albedo_color = Color(1.0, 0.42, 0.22, 0.68)
	flash_spr.rotation.z = randf() * TAU
	root.add_child(flash_spr)

	var tw: Tween = root.create_tween()
	tw.set_parallel(true)
	var flash_end_scale: float = (1.65 if is_headshot else 1.35) if is_crit else (1.15 if is_heavy_melee else 0.88)
	var flash_dur: float = 0.16 if is_crit else 0.10
	tw.tween_property(flash_spr, "scale", Vector3.ONE * flash_end_scale, flash_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(flash_mat, "albedo_color:a", 0.0, flash_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

	# Shockwave ring on crit / headshot / heavy slam / blocked parry
	if is_crit or is_heavy_melee or is_blocked:
		var ring_spr := _make_additive_sprite(_tex_ring, 0.0095 if is_headshot else 0.0068)
		var ring_mat: StandardMaterial3D = ring_spr.material_override as StandardMaterial3D
		if is_blocked:
			ring_mat.albedo_color = Color(0.72, 0.90, 1.0, 0.88)
		elif is_crit:
			ring_mat.albedo_color = Color(1.0, 0.72, 0.18, 0.96)
		else:
			ring_mat.albedo_color = Color(1.0, 0.84, 0.56, 0.70)
		root.add_child(ring_spr)
		var ring_dur: float = 0.26 if is_crit else 0.18
		var ring_scale: float = 1.95 if is_headshot else (1.55 if is_crit else 1.20)
		tw.tween_property(ring_spr, "scale", Vector3.ONE * ring_scale, ring_dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(ring_mat, "albedo_color:a", 0.0, ring_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

	# Brief fiery OmniLight3D pop on crit/headshot impacts
	if allow_light and is_crit:
		var light := OmniLight3D.new()
		light.name = "CritFlashLight"
		light.light_color = Color(1.0, 0.76, 0.28)
		light.light_energy = 4.2 if is_headshot else 2.8
		light.omni_range = 3.2 if is_headshot else 2.4
		light.shadow_enabled = false
		root.add_child(light)
		tw.tween_property(light, "light_energy", 0.0, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	var total_life: float = 0.85 if is_crit else 0.55
	var tree: SceneTree = root.get_tree()
	if tree != null:
		var root_ref: WeakRef = weakref(root)
		tree.create_timer(total_life).timeout.connect(func() -> void:
			var node := root_ref.get_ref() as Node
			if node != null and is_instance_valid(node):
				node.queue_free()
		)
	else:
		tw.set_parallel(false)
		tw.tween_interval(total_life)
		tw.tween_callback(root.queue_free)

	return root


static func trigger_hitstop(context_node: Node, duration_sec: float = 0.032, target_scale: float = 0.08) -> void:
	var runner: _FeedbackRunner = _get_runner(context_node)
	if runner != null:
		runner.trigger_hitstop(duration_sec, target_scale)


static func restore_time_scale() -> void:
	var runner: _FeedbackRunner = _runner_ref.get_ref() as _FeedbackRunner if _runner_ref != null else null
	if runner != null and is_instance_valid(runner):
		runner.restore_hitstop()
	else:
		Engine.time_scale = 1.0


static func shake_camera(
	intensity: float,
	duration_sec: float = 0.14,
	direction: Vector3 = Vector3.ZERO,
	cam: Camera3D = null,
	context_node: Node = null
) -> void:
	if _shake_callback.is_valid():
		_shake_callback.call(intensity, duration_sec, direction)
		return

	var target_cam: Camera3D = cam
	if target_cam == null and _camera_ref != null:
		target_cam = _camera_ref.get_ref() as Camera3D
	if target_cam == null and context_node != null and is_instance_valid(context_node):
		var vp: Viewport = context_node.get_viewport()
		if vp != null:
			target_cam = vp.get_camera_3d()
	if target_cam == null or not is_instance_valid(target_cam):
		return

	var runner: _FeedbackRunner = _get_runner(target_cam)
	if runner != null:
		runner.trigger_shake(target_cam, intensity, duration_sec, direction)


static func reset_all() -> void:
	restore_time_scale()
	var runner: _FeedbackRunner = _runner_ref.get_ref() as _FeedbackRunner if _runner_ref != null else null
	if runner != null and is_instance_valid(runner):
		runner.clear_shake()
	_original_overlays.clear()
	_flash_tokens.clear()


static func clear_all_fx(tree: SceneTree) -> void:
	if tree == null:
		return
	var nodes: Array[Node] = tree.get_nodes_in_group(GROUP_FX)
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()


static func _resolve_host(parent: Node) -> Node:
	if parent == null or not is_instance_valid(parent):
		return null
	if parent is CharacterBody3D and parent.get_parent() != null:
		return parent.get_parent()
	return parent


static func _get_runner(context_node: Node) -> _FeedbackRunner:
	if _runner_ref != null:
		var cached := _runner_ref.get_ref() as _FeedbackRunner
		if cached != null and is_instance_valid(cached) and cached.is_inside_tree():
			return cached

	if context_node == null or not is_instance_valid(context_node):
		return null
	var tree: SceneTree = context_node.get_tree()
	if tree == null or tree.root == null:
		return null

	var existing := tree.root.get_node_or_null(NodePath(RUNNER_NAME)) as _FeedbackRunner
	if existing != null:
		_runner_ref = weakref(existing)
		return existing

	var runner := _FeedbackRunner.new()
	runner.name = RUNNER_NAME
	tree.root.add_child(runner)
	_runner_ref = weakref(runner)
	return runner


static func _collect_character_meshes(root: Node, out: Array[MeshInstance3D]) -> void:
	if root == null or not is_instance_valid(root):
		return
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mi.visible and mi.mesh != null and not mi.name.containsn("Aura") and not mi.name.containsn("Shadow"):
			out.append(mi)
	for child in root.get_children():
		_collect_character_meshes(child, out)


static func _get_vec3(dict: Dictionary, key: String) -> Vector3:
	var raw: Variant = dict.get(key, Vector3.ZERO)
	return raw as Vector3 if raw is Vector3 else Vector3.ZERO


static func _restore_meshes_if_token_matches(mesh_refs: Array[WeakRef], mesh_ids: Array[int], tokens: Dictionary) -> void:
	for i in range(mesh_refs.size()):
		var mid: int = mesh_ids[i]
		if int(_flash_tokens.get(mid, -1)) != int(tokens.get(mid, -2)):
			continue
		var m := mesh_refs[i].get_ref() as MeshInstance3D
		if m != null and is_instance_valid(m) and _original_overlays.has(mid):
			m.material_overlay = _original_overlays[mid]
		_original_overlays.erase(mid)
		_flash_tokens.erase(mid)


static func _evict_overflow_fx(host: Node) -> void:
	var tree: SceneTree = host.get_tree()
	if tree == null:
		return
	var existing: Array[Node] = tree.get_nodes_in_group(GROUP_FX)
	var overflow: int = existing.size() - (MAX_ACTIVE_FX - 1)
	for i in range(maxi(0, overflow)):
		if is_instance_valid(existing[i]):
			existing[i].queue_free()


static func _make_additive_sprite(tex: Texture2D, px_size: float) -> Sprite3D:
	var spr := Sprite3D.new()
	spr.texture = tex
	spr.pixel_size = px_size
	spr.scale = Vector3.ONE * 0.25
	spr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.no_depth_test = true
	mat.albedo_texture = tex
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.render_priority = 12
	spr.material_override = mat
	return spr


static func _ensure_assets() -> void:
	if _tex_flash == null:
		_tex_flash = _build_flash_texture(96)
	if _tex_ring == null:
		_tex_ring = _build_ring_texture(96)

	if _curve_spark == null:
		_curve_spark = Curve.new()
		_curve_spark.add_point(Vector2(0.0, 1.0))
		_curve_spark.add_point(Vector2(0.65, 0.72))
		_curve_spark.add_point(Vector2(1.0, 0.08))

	if _spark_mesh_gold == null:
		_spark_mesh_gold = _make_spark_mesh(Vector3(0.022, 0.14, 0.022))
		_spark_mesh_iron = _make_spark_mesh(Vector3(0.016, 0.11, 0.016))
		_spark_mesh_crimson = _make_spark_mesh(Vector3(0.024, 0.075, 0.024))
		_spark_mesh_block = _make_spark_mesh(Vector3(0.018, 0.12, 0.018))

	if _grad_crit == null:
		_grad_crit = _make_gradient([
			[0.0, Color(1.0, 0.98, 0.78, 1.0)],
			[0.32, Color(1.0, 0.76, 0.18, 1.0)],
			[0.72, Color(1.0, 0.24, 0.06, 0.88)],
			[1.0, Color(0.55, 0.04, 0.02, 0.0)],
		])
		_grad_iron = _make_gradient([
			[0.0, Color(1.0, 0.98, 0.90, 1.0)],
			[0.45, Color(1.0, 0.78, 0.36, 0.95)],
			[1.0, Color(0.85, 0.30, 0.08, 0.0)],
		])
		_grad_flesh = _make_gradient([
			[0.0, Color(0.95, 0.72, 0.56, 0.95)],
			[0.25, Color(0.76, 0.10, 0.08, 0.92)],
			[1.0, Color(0.32, 0.02, 0.02, 0.0)],
		])
		_grad_block = _make_gradient([
			[0.0, Color(0.95, 0.98, 1.0, 1.0)],
			[0.45, Color(0.58, 0.84, 1.0, 0.92)],
			[1.0, Color(0.24, 0.52, 0.95, 0.0)],
		])


static func _make_spark_mesh(size: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	bm.material = mat
	return bm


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


static func _build_flash_texture(size: int) -> ImageTexture:
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half: float = float(size) * 0.5
	for y in range(size):
		var dy: float = (float(y) + 0.5 - half) / half
		for x in range(size):
			var dx: float = (float(x) + 0.5 - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			if r >= 1.0:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var angle: float = atan2(dy, dx)
			var rays: float = pow(maxf(0.0, absf(cos(angle * 2.0))), 8.0) * 0.72 + pow(maxf(0.0, absf(cos((angle + PI * 0.25) * 2.0))), 10.0) * 0.45
			var core: float = exp(-r * r * 14.0)
			var alpha: float = clampf(core + rays * pow(1.0 - r, 1.8), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)


static func _build_ring_texture(size: int) -> ImageTexture:
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half: float = float(size) * 0.5
	for y in range(size):
		var dy: float = (float(y) + 0.5 - half) / half
		for x in range(size):
			var dx: float = (float(x) + 0.5 - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			if r >= 1.0:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var d: float = absf(r - 0.80)
			var band: float = exp(-(d * d) / (0.065 * 0.065))
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(band, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)
