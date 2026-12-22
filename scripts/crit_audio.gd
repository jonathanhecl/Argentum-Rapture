class_name CritAudio
extends RefCounted
## Spatialized + non-occluded confirmation audio helper for headshot critical hits.
##
## Uses preloaded 44.1 kHz mono 16-bit PCM WAV assets under res://assets/audio/:
##   - headshot_crit.wav: visceral bone crack + punchy thump + bright B6 crystalline ping
##   - headshot_crit_kill.wav: heavier lethal crack/thump + rising B6->D#7 steel-gold chime
##   - headshot_crit_helm.wav: piercing armored-helm ricochet crunch + forged-steel ping
##   - player_headshot_taken.wav: non-celebratory cranial thwack + subtle ear-ringing tone

const SFX_HEADSHOT_CRIT: AudioStream = preload("res://assets/audio/headshot_crit.wav")
const SFX_HEADSHOT_CRIT_KILL: AudioStream = preload("res://assets/audio/headshot_crit_kill.wav")
const SFX_HEADSHOT_CRIT_HELM: AudioStream = preload("res://assets/audio/headshot_crit_helm.wav")
const SFX_PLAYER_HEADSHOT_TAKEN: AudioStream = preload("res://assets/audio/player_headshot_taken.wav")

const _MIN_2D_INTERVAL_MSEC: int = 35
const _FALLBACK_CLEANUP_MARGIN_SEC: float = 0.35

static var _last_confirm_2d_msec: int = -1000
static var _last_victim_2d_msec: int = -1000


## Selects the 3D spatial stream and optional 2D confirmation stream for a headshot event.
## Exposed so tests can verify cue selection deterministically without mutating the scene tree.
static func select_streams(
	is_kill: bool = false,
	is_armored: bool = false,
	is_player_victim: bool = false
) -> Dictionary:
	if is_player_victim:
		return {
			"spatial": null,
			"confirm_2d": SFX_PLAYER_HEADSHOT_TAKEN,
			"spatial_vol_db": 0.0,
			"confirm_vol_db": -1.5,
		}

	var spatial_stream: AudioStream = SFX_HEADSHOT_CRIT_HELM if is_armored else SFX_HEADSHOT_CRIT
	var confirm_stream: AudioStream
	var spatial_vol_db: float = -2.2 if is_armored else -2.8
	var confirm_vol_db: float = -6.0

	if is_kill:
		confirm_stream = SFX_HEADSHOT_CRIT_KILL
		confirm_vol_db = -4.5
		spatial_vol_db = -1.8 if is_armored else -2.5
	elif is_armored:
		confirm_stream = SFX_HEADSHOT_CRIT
		confirm_vol_db = -6.8
	else:
		confirm_stream = SFX_HEADSHOT_CRIT
		confirm_vol_db = -6.5

	return {
		"spatial": spatial_stream,
		"confirm_2d": confirm_stream,
		"spatial_vol_db": spatial_vol_db,
		"confirm_vol_db": confirm_vol_db,
	}


## Plays a distinct headshot critical cue at world_pos and auto-frees spawned players.
## Pass any Node (victim, attacker, scene) or SceneTree as parent_or_tree; nodes are
## attached to current_scene (or root) so freeing a killed enemy never cuts off the ding.
## Returns the array of spawned AudioStreamPlayer / AudioStreamPlayer3D nodes.
static func play_headshot(
	parent_or_tree: Object,
	world_pos: Vector3,
	is_kill: bool = false,
	is_armored: bool = false,
	is_player_victim: bool = false,
	play_2d_confirm: bool = true
) -> Array[Node]:
	var spawned: Array[Node] = []
	var host := _resolve_host(parent_or_tree)
	if host == null:
		return spawned

	var tree := host.get_tree()
	var selection := select_streams(is_kill, is_armored, is_player_victim)
	var base_pitch := randf_range(0.96, 1.04)

	if is_player_victim:
		var victim_stream := selection["confirm_2d"] as AudioStream
		if victim_stream != null and _can_play_victim_2d():
			var victim_player := _spawn_2d(
				host,
				tree,
				"PlayerHeadshotTakenAudio",
				victim_stream,
				float(selection["confirm_vol_db"]),
				randf_range(0.95, 1.05)
			)
			if victim_player != null:
				spawned.append(victim_player)
		return spawned

	var spatial_stream := selection["spatial"] as AudioStream
	if spatial_stream != null:
		var spatial_player := AudioStreamPlayer3D.new()
		spatial_player.name = "HeadshotCritAudio3D"
		spatial_player.stream = spatial_stream
		spatial_player.volume_db = float(selection["spatial_vol_db"])
		spatial_player.unit_size = 13.0
		spatial_player.max_distance = 55.0
		spatial_player.pitch_scale = base_pitch
		spatial_player.attenuation_filter_cutoff_hz = 12000.0
		host.add_child(spatial_player)
		if spatial_player.is_inside_tree():
			spatial_player.global_position = world_pos
		else:
			spatial_player.position = world_pos
		_bind_auto_cleanup(spatial_player, tree, spatial_stream, spatial_player.pitch_scale)
		spatial_player.play()
		spawned.append(spatial_player)

	if play_2d_confirm:
		var confirm_stream := selection["confirm_2d"] as AudioStream
		if confirm_stream != null and _can_play_confirm_2d():
			# Slight pitch offset when layering the same stream avoids static comb filtering at point-blank range.
			var confirm_pitch := 1.0
			if confirm_stream == spatial_stream:
				confirm_pitch = clampf(base_pitch + 0.022 if base_pitch <= 1.0 else base_pitch - 0.022, 0.94, 1.06)
			else:
				confirm_pitch = randf_range(0.985, 1.015)
			var confirm_player := _spawn_2d(
				host,
				tree,
				"HeadshotCritConfirmAudio2D",
				confirm_stream,
				float(selection["confirm_vol_db"]),
				confirm_pitch
			)
			if confirm_player != null:
				spawned.append(confirm_player)

	return spawned


## Convenience wrapper matching the shared combat hit_info dictionary contract.
## Only triggers when hit_info.get("is_headshot", false) is true.
static func play_from_hit_info(
	parent_or_tree: Object,
	hit_info: Dictionary,
	is_kill: bool = false
) -> Array[Node]:
	if not bool(hit_info.get("is_headshot", false)):
		return []
	var world_pos: Vector3 = hit_info.get("hit_pos", Vector3.ZERO)
	if world_pos == Vector3.ZERO and parent_or_tree is Node3D:
		world_pos = (parent_or_tree as Node3D).global_position + Vector3(0.0, 1.45, 0.0)
	var is_armored := bool(hit_info.get("is_armored", false))
	var is_player_victim := bool(hit_info.get("victim_is_player", false))
	var source_is_player := bool(hit_info.get("source_is_player", true))
	return play_headshot(
		parent_or_tree,
		world_pos,
		is_kill,
		is_armored,
		is_player_victim,
		source_is_player
	)


static func _can_play_confirm_2d() -> bool:
	var now := Time.get_ticks_msec()
	if now >= _last_confirm_2d_msec and now - _last_confirm_2d_msec < _MIN_2D_INTERVAL_MSEC:
		return false
	_last_confirm_2d_msec = now
	return true


static func _can_play_victim_2d() -> bool:
	var now := Time.get_ticks_msec()
	if now >= _last_victim_2d_msec and now - _last_victim_2d_msec < _MIN_2D_INTERVAL_MSEC:
		return false
	_last_victim_2d_msec = now
	return true


static func _spawn_2d(
	host: Node,
	tree: SceneTree,
	node_name: String,
	stream: AudioStream,
	vol_db: float,
	pitch: float
) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = node_name
	player.stream = stream
	player.volume_db = vol_db
	player.pitch_scale = pitch
	host.add_child(player)
	_bind_auto_cleanup(player, tree, stream, pitch)
	player.play()
	return player


static func _bind_auto_cleanup(player: Node, tree: SceneTree, stream: AudioStream, pitch: float) -> void:
	player.connect("finished", Callable(player, "queue_free"), Object.CONNECT_ONE_SHOT)
	if tree == null or stream == null:
		return
	var stream_len := maxf(stream.get_length(), 0.25)
	var safe_pitch := maxf(pitch, 0.5)
	var fallback_delay := (stream_len / safe_pitch) + _FALLBACK_CLEANUP_MARGIN_SEC
	# Capture a WeakRef so the fallback timer never logs "Lambda capture was freed"
	# after the finished signal has already freed the player node.
	var player_ref: WeakRef = weakref(player)
	var timer := tree.create_timer(fallback_delay)
	timer.timeout.connect(func() -> void:
		var p: Node = player_ref.get_ref() as Node
		if p != null and is_instance_valid(p):
			p.queue_free()
	)


static func _resolve_host(parent_or_tree: Object) -> Node:
	if parent_or_tree == null:
		return null
	if parent_or_tree is SceneTree:
		var tree := parent_or_tree as SceneTree
		if tree.current_scene != null and is_instance_valid(tree.current_scene):
			return tree.current_scene
		return tree.root
	if parent_or_tree is Node:
		var node := parent_or_tree as Node
		if not is_instance_valid(node):
			return null
		if node.is_inside_tree():
			var tree := node.get_tree()
			if tree != null:
				if tree.current_scene != null and is_instance_valid(tree.current_scene):
					return tree.current_scene
				if tree.root != null and is_instance_valid(tree.root):
					return tree.root
		return node
	return null
