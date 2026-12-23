extends Node3D
## Living ambient pigeon AI: forages in clusters, startles on approach, perches in trees, and regroups.

enum State {
	GROUND_IDLE,
	GROUND_WALK,
	GROUND_PECK,
	TAKING_OFF,
	FLYING_TO_PERCH,
	PERCHED,
	FLYING_TO_GROUND,
}

const SFX_WING_FLAP: AudioStream = preload("res://assets/audio/pigeon_wing_flap.wav")
const SFX_PIGEON_COO: AudioStream = preload("res://assets/audio/ambient_bird_pigeon.wav")

const PLUMAGE_TINTS: Array[Color] = [
	Color(1.00, 1.00, 1.00, 1.0),  # Classic blue-grey rock dove
	Color(1.12, 1.12, 1.14, 1.0),  # Pale silver dove
	Color(0.82, 0.84, 0.89, 1.0),  # Dark slate city pigeon
	Color(1.05, 0.99, 0.94, 1.0),  # Warm taupe-grey dove
]

@export var walk_speed: float = 0.72
@export var flight_speed: float = 7.4
@export var startle_radius_idle: float = 4.6
@export var startle_radius_fast: float = 6.8
@export var fast_threat_speed: float = 4.2
@export var separation_radius: float = 0.65

var state: State = State.GROUND_IDLE
var manager: Node = null
var cluster_id: int = 0
var reserved_perch_idx: int = -1

var _rng := RandomNumberGenerator.new()
var _anim_player: AnimationPlayer = null
var _current_anim: String = ""
var _state_timer: float = 0.0
var _walk_target: Vector3 = Vector3.ZERO
var _cluster_center: Vector3 = Vector3.ZERO
var _pending_startle_delay: float = -1.0
var _pending_threat_pos: Vector3 = Vector3.ZERO

# Cubic Bezier 3D flight trajectory
var _flight_p0: Vector3 = Vector3.ZERO
var _flight_p1: Vector3 = Vector3.ZERO
var _flight_p2: Vector3 = Vector3.ZERO
var _flight_p3: Vector3 = Vector3.ZERO
var _flight_t: float = 0.0
var _flight_duration: float = 1.0
var _flight_prev_yaw: float = 0.0
var _takeoff_target_pos: Vector3 = Vector3.ZERO
var _takeoff_is_to_perch: bool = true

@onready var _model_pivot: Node3D = $ModelPivot
@onready var _pigeon_model: Node3D = $ModelPivot/PigeonModel
@onready var _wing_audio: AudioStreamPlayer3D = $WingAudio
@onready var _coo_audio: AudioStreamPlayer3D = $CooAudio


func _ready() -> void:
	_rng.randomize()
	_configure_meshes(_pigeon_model)
	_apply_plumage_variation()
	_setup_animations()
	_enter_ground_idle()


func _configure_meshes(node: Node) -> void:
	if node == null:
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.lod_bias = 0.25
	for child in node.get_children():
		_configure_meshes(child)


func setup(p_manager: Node, initial_cluster_id: int, initial_center: Vector3, spawn_pos: Vector3) -> void:
	manager = p_manager
	cluster_id = initial_cluster_id
	_cluster_center = initial_center
	global_position = spawn_pos
	rotation.y = _rng.randf_range(-PI, PI)
	_flight_prev_yaw = rotation.y


func _apply_plumage_variation() -> void:
	var s: float = _rng.randf_range(0.90, 1.08)
	_model_pivot.scale = Vector3(s, s, s)
	var tint: Color = PLUMAGE_TINTS[_rng.randi_range(0, PLUMAGE_TINTS.size() - 1)]
	if tint.is_equal_approx(Color.WHITE):
		return
	_tint_meshes_recursive(_pigeon_model, tint)


func _tint_meshes_recursive(node: Node, tint: Color) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for surf_idx in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(surf_idx)
				if mat is BaseMaterial3D:
					var mname := mat.resource_name
					if "Body" in mname or "Wing" in mname or "Tail" in mname:
						var dup := mat.duplicate() as BaseMaterial3D
						dup.albedo_color = dup.albedo_color * tint
						mi.set_surface_override_material(surf_idx, dup)
	for child in node.get_children():
		_tint_meshes_recursive(child, tint)


func _setup_animations() -> void:
	_anim_player = _find_animation_player(_pigeon_model)
	if _anim_player == null:
		return
	for loop_name in ["Idle", "Walk", "Peck", "Fly", "Glide", "Perch"]:
		if _anim_player.has_animation(loop_name):
			_anim_player.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
	if _anim_player.has_animation("Takeoff"):
		_anim_player.get_animation("Takeoff").loop_mode = Animation.LOOP_NONE
	_play_anim("Idle", 0.0)


func _find_animation_player(root: Node) -> AnimationPlayer:
	if root == null:
		return null
	if root is AnimationPlayer:
		return root
	for child in root.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _play_anim(anim_name: String, blend: float = 0.14, speed: float = 1.0) -> void:
	if _anim_player == null:
		return
	if not _anim_player.has_animation(anim_name):
		return
	_anim_player.speed_scale = speed
	if _current_anim == anim_name:
		return
	_current_anim = anim_name
	_anim_player.play(anim_name, blend)


func _physics_process(delta: float) -> void:
	if _pending_startle_delay > 0.0:
		_pending_startle_delay -= delta
		if _pending_startle_delay <= 0.0:
			_pending_startle_delay = -1.0
			if is_grounded():
				startle_flee(_pending_threat_pos, false)
				return

	match state:
		State.GROUND_IDLE:
			_process_ground_idle(delta)
		State.GROUND_WALK:
			_process_ground_walk(delta)
		State.GROUND_PECK:
			_process_ground_peck(delta)
		State.TAKING_OFF:
			_process_taking_off(delta)
		State.FLYING_TO_PERCH:
			_process_flying_to_perch(delta)
		State.PERCHED:
			_process_perched(delta)
		State.FLYING_TO_GROUND:
			_process_flying_to_ground(delta)


func is_grounded() -> bool:
	return state == State.GROUND_IDLE or state == State.GROUND_WALK or state == State.GROUND_PECK


func is_perched() -> bool:
	return state == State.PERCHED


func schedule_contagious_startle(threat_pos: Vector3, delay: float) -> void:
	if not is_grounded():
		return
	if _pending_startle_delay > 0.0 and _pending_startle_delay <= delay:
		return
	_pending_startle_delay = delay
	_pending_threat_pos = threat_pos


func summon_to_ground(spot_center: Vector3, new_cluster_id: int, delay: float) -> void:
	if state != State.PERCHED:
		return
	cluster_id = new_cluster_id
	_cluster_center = spot_center
	# Shorten perch timer so flockmates swoop down staggered together
	_state_timer = minf(_state_timer, delay)


func startle_flee(threat_pos: Vector3, propagate: bool = true) -> void:
	if state == State.TAKING_OFF or state == State.FLYING_TO_PERCH:
		return
	_pending_startle_delay = -1.0
	if propagate and manager != null and manager.has_method("alert_nearby_pigeons"):
		manager.alert_nearby_pigeons(global_position, threat_pos, self)

	var perch_pos: Vector3 = _reserve_safe_perch(threat_pos)
	_begin_takeoff_to(perch_pos, true)


func _reserve_safe_perch(threat_pos: Vector3) -> Vector3:
	if manager != null and manager.has_method("reserve_tree_perch"):
		var res: Dictionary = manager.reserve_tree_perch(global_position, threat_pos, reserved_perch_idx)
		if res.get("ok", false):
			reserved_perch_idx = int(res["idx"])
			return res["pos"] as Vector3
	# Fallback high canopy point near perimeter
	var away := (global_position - threat_pos)
	away.y = 0.0
	if away.length_squared() < 0.01:
		away = Vector3(1.0, 0.0, 0.0)
	away = away.normalized()
	return Vector3(clampf(away.x * 12.0, -16.0, 16.0), 4.2, clampf(away.z * 12.0, -16.0, 16.0))


func _begin_takeoff_to(target_pos: Vector3, to_perch: bool) -> void:
	state = State.TAKING_OFF
	_state_timer = 0.24
	_takeoff_target_pos = target_pos
	_takeoff_is_to_perch = to_perch
	_play_anim("Takeoff", 0.05, _rng.randf_range(0.95, 1.08))
	_play_wing_flap_sfx()

	# Face roughly toward flight direction
	var dir := target_pos - global_position
	dir.y = 0.0
	if dir.length_squared() > 0.001:
		rotation.y = atan2(-dir.x, -dir.z)
	_flight_prev_yaw = rotation.y
	_model_pivot.rotation = Vector3.ZERO


func _play_wing_flap_sfx() -> void:
	if _wing_audio == null:
		return
	_wing_audio.stream = SFX_WING_FLAP
	_wing_audio.pitch_scale = _rng.randf_range(0.90, 1.14)
	_wing_audio.play()


func _maybe_coo() -> void:
	if _coo_audio == null or _coo_audio.playing:
		return
	if manager != null and manager.has_method("can_coo_now"):
		if not manager.can_coo_now():
			return
	_coo_audio.stream = SFX_PIGEON_COO
	_coo_audio.pitch_scale = _rng.randf_range(0.92, 1.12)
	_coo_audio.play()


func _check_threat_startle() -> bool:
	if manager == null or not manager.has_method("get_threats"):
		return false
	var threats: Array = manager.get_threats()
	for entry in threats:
		var t_pos: Vector3 = entry["pos"]
		var t_speed: float = entry["speed"]
		var trigger_r: float = startle_radius_fast if t_speed >= fast_threat_speed else startle_radius_idle
		var flat_d := Vector2(global_position.x - t_pos.x, global_position.z - t_pos.z).length()
		if flat_d <= trigger_r and absf(global_position.y - t_pos.y) < 3.5:
			startle_flee(t_pos, true)
			return true
	return false


func _enter_ground_idle() -> void:
	state = State.GROUND_IDLE
	_state_timer = _rng.randf_range(0.8, 2.2)
	_model_pivot.rotation = Vector3.ZERO
	_play_anim("Idle", 0.16, _rng.randf_range(0.92, 1.08))


func _enter_ground_peck() -> void:
	state = State.GROUND_PECK
	_state_timer = _rng.randf_range(1.1, 2.6)
	_model_pivot.rotation = Vector3.ZERO
	_play_anim("Peck", 0.14, _rng.randf_range(0.92, 1.12))
	if _rng.randf() < 0.16:
		_maybe_coo()


func _enter_ground_walk() -> void:
	state = State.GROUND_WALK
	_state_timer = _rng.randf_range(1.4, 3.2)
	_model_pivot.rotation = Vector3.ZERO
	# Ask manager if cluster drifted to a new gathering center
	if manager != null and manager.has_method("get_cluster_center"):
		_cluster_center = manager.get_cluster_center(cluster_id)
	_walk_target = _pick_local_forage_target()
	_play_anim("Walk", 0.14, _rng.randf_range(0.94, 1.12))


func _pick_local_forage_target() -> Vector3:
	for _attempt in range(8):
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = _rng.randf_range(0.4, 2.2)
		var cand := Vector3(_cluster_center.x + cos(ang) * rad, 0.0, _cluster_center.z + sin(ang) * rad)
		if manager == null or not manager.has_method("is_ground_pos_clear") or manager.is_ground_pos_clear(cand):
			return cand
	return _cluster_center


func _process_ground_idle(delta: float) -> void:
	if _check_threat_startle():
		return
	_state_timer -= delta
	if _state_timer <= 0.0:
		if _rng.randf() < 0.55:
			_enter_ground_peck()
		else:
			_enter_ground_walk()


func _process_ground_peck(delta: float) -> void:
	if _check_threat_startle():
		return
	_state_timer -= delta
	if _state_timer <= 0.0:
		if _rng.randf() < 0.62:
			_enter_ground_walk()
		else:
			_enter_ground_idle()


func _process_ground_walk(delta: float) -> void:
	if _check_threat_startle():
		return
	_state_timer -= delta
	var to_target := _walk_target - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	if dist < 0.14 or _state_timer <= 0.0:
		if _rng.randf() < 0.68:
			_enter_ground_peck()
		else:
			_enter_ground_idle()
		return

	var desired := to_target / dist
	# Soft separation from sibling pigeons so the flock looks organic
	var sep := Vector3.ZERO
	for node in get_tree().get_nodes_in_group("pigeons"):
		if node == self or not (node is Node3D):
			continue
		var other := node as Node3D
		if absf(other.global_position.y - global_position.y) > 0.6:
			continue
		var diff := global_position - other.global_position
		diff.y = 0.0
		var d := diff.length()
		if d > 0.001 and d < separation_radius:
			sep += diff.normalized() * ((separation_radius - d) / separation_radius)

	var move_dir := (desired + sep * 1.15)
	move_dir.y = 0.0
	if move_dir.length_squared() > 0.0001:
		move_dir = move_dir.normalized()

	var next_pos := global_position + move_dir * walk_speed * delta
	next_pos.y = 0.0
	if manager != null and manager.has_method("is_ground_pos_clear") and not manager.is_ground_pos_clear(next_pos):
		_walk_target = _pick_local_forage_target()
		return

	global_position = next_pos
	var target_yaw := atan2(-move_dir.x, -move_dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, minf(1.0, 9.0 * delta))


func _process_taking_off(delta: float) -> void:
	_state_timer -= delta
	# Spring upward rapidly off the ground / branch
	global_position.y += 2.4 * delta
	if _state_timer <= 0.0:
		_launch_flight_bezier(_takeoff_target_pos, _takeoff_is_to_perch)


func _launch_flight_bezier(target_pos: Vector3, to_perch: bool) -> void:
	_flight_p0 = global_position
	_flight_p3 = target_pos
	var span := _flight_p3 - _flight_p0
	var flat_dist := Vector2(span.x, span.z).length()
	var total_dist := maxf(2.0, span.length())

	var apex_y: float = maxf(_flight_p0.y, _flight_p3.y) + clampf(flat_dist * 0.24, 1.6, 4.2)
	var mid_side := Vector3(-span.z, 0.0, span.x)
	if mid_side.length_squared() > 0.01:
		mid_side = mid_side.normalized() * _rng.randf_range(-1.8, 1.8)

	_flight_p1 = _flight_p0.lerp(_flight_p3, 0.28) + mid_side * 0.6
	_flight_p1.y = lerpf(_flight_p0.y, apex_y, 0.78)
	_flight_p2 = _flight_p0.lerp(_flight_p3, 0.74) + mid_side * 0.4
	_flight_p2.y = apex_y if to_perch else lerpf(apex_y, _flight_p3.y + 1.1, 0.45)

	_flight_t = 0.0
	_flight_duration = clampf(total_dist / flight_speed, 0.95, 3.8)
	_flight_prev_yaw = rotation.y
	state = State.FLYING_TO_PERCH if to_perch else State.FLYING_TO_GROUND
	_play_anim("Fly", 0.08, _rng.randf_range(0.95, 1.12))


func _eval_bezier(t: float) -> Vector3:
	var u := 1.0 - t
	return (
		(u * u * u) * _flight_p0
		+ (3.0 * u * u * t) * _flight_p1
		+ (3.0 * u * t * t) * _flight_p2
		+ (t * t * t) * _flight_p3
	)


func _eval_bezier_tangent(t: float) -> Vector3:
	var u := 1.0 - t
	return (
		(3.0 * u * u) * (_flight_p1 - _flight_p0)
		+ (6.0 * u * t) * (_flight_p2 - _flight_p1)
		+ (3.0 * t * t) * (_flight_p3 - _flight_p2)
	)


func _step_flight_along_curve(delta: float, is_landing_descent: bool) -> bool:
	_flight_t = minf(1.0, _flight_t + delta / maxf(0.25, _flight_duration))
	var pos := _eval_bezier(_flight_t)
	var vel := _eval_bezier_tangent(_flight_t)
	global_position = pos

	var flat_len := Vector2(vel.x, vel.z).length()
	if flat_len > 0.05:
		var yaw := atan2(-vel.x, -vel.z)
		var yaw_delta := wrapf(yaw - _flight_prev_yaw, -PI, PI)
		var yaw_rate := yaw_delta / maxf(0.005, delta)
		_flight_prev_yaw = yaw
		rotation.y = yaw
		var pitch := clampf(atan2(vel.y, flat_len), -0.65, 0.65)
		var bank := clampf(-yaw_rate * 0.18, -0.58, 0.58)
		_model_pivot.rotation.x = lerpf(_model_pivot.rotation.x, pitch * 0.65, minf(1.0, 10.0 * delta))
		_model_pivot.rotation.z = lerpf(_model_pivot.rotation.z, bank, minf(1.0, 8.0 * delta))

	# Switch naturally between Fly (climb / final flare) and Glide (mid-swoop descent)
	if is_landing_descent and _flight_t > 0.35 and _flight_t < 0.84 and vel.y < -0.25:
		_play_anim("Glide", 0.16, 1.0)
	elif _flight_t >= 0.84:
		_play_anim("Fly", 0.10, 1.15)
	else:
		_play_anim("Fly", 0.12, 1.02)

	return _flight_t >= 1.0


func _process_flying_to_perch(delta: float) -> void:
	if _step_flight_along_curve(delta, false):
		global_position = _flight_p3
		_model_pivot.rotation = Vector3.ZERO
		# Face roughly toward meadow center while perched
		var look_dir := Vector3(-global_position.x, 0.0, -global_position.z)
		if look_dir.length_squared() > 0.01:
			rotation.y = atan2(-look_dir.x, -look_dir.z) + _rng.randf_range(-0.55, 0.55)
		state = State.PERCHED
		_state_timer = _rng.randf_range(4.2, 9.2)
		_play_anim("Perch", 0.16, _rng.randf_range(0.92, 1.08))


func _process_perched(delta: float) -> void:
	_state_timer -= delta
	if _rng.randf() < 0.006:
		_maybe_coo()
	if _state_timer > 0.0:
		return

	if manager != null and manager.has_method("request_gathering_spot"):
		var spot: Dictionary = manager.request_gathering_spot(self)
		if spot.get("ok", false):
			var target_ground: Vector3 = spot["pos"]
			cluster_id = int(spot["cluster_id"])
			_cluster_center = spot["center"]
			if reserved_perch_idx >= 0 and manager.has_method("release_tree_perch"):
				manager.release_tree_perch(reserved_perch_idx)
				reserved_perch_idx = -1
			_play_wing_flap_sfx()
			_launch_flight_bezier(target_ground, false)
			return
	# No safe ground spot yet; keep watching from the branch
	_state_timer = _rng.randf_range(2.0, 4.0)


func _process_flying_to_ground(delta: float) -> void:
	# Abort landing mid-descent if a person/enemy enters the landing zone
	if manager != null and manager.has_method("is_point_safe_from_threats"):
		if not manager.is_point_safe_from_threats(_flight_p3, 5.4):
			var threats: Array = manager.get_threats()
			var threat_pos: Vector3 = threats[0]["pos"] if not threats.is_empty() else _flight_p3
			var perch_pos: Vector3 = _reserve_safe_perch(threat_pos)
			_play_wing_flap_sfx()
			_launch_flight_bezier(perch_pos, true)
			return

	if _step_flight_along_curve(delta, true):
		global_position = Vector3(_flight_p3.x, 0.0, _flight_p3.z)
		_model_pivot.rotation = Vector3.ZERO
		if _rng.randf() < 0.55:
			_enter_ground_peck()
		else:
			_enter_ground_idle()
