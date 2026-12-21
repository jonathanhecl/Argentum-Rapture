extends AudioStreamPlayer
## Plays 3 distinct woodland bird calls at calm, anti-clustered intervals.

@export var bird_streams: Array[AudioStream] = [
	preload("res://assets/audio/ambient_bird_songbird.wav"),
	preload("res://assets/audio/ambient_bird_pigeon.wav"),
	preload("res://assets/audio/ambient_bird_warbler.wav"),
]
@export_range(0.5, 30.0, 0.5) var initial_delay_min: float = 3.0
@export_range(0.5, 30.0, 0.5) var initial_delay_max: float = 6.5
@export_range(1.0, 60.0, 0.5) var min_interval_sec: float = 9.0
@export_range(1.0, 60.0, 0.5) var max_interval_sec: float = 19.0
@export_range(-40.0, 0.0, 0.5) var base_volume_db: float = -10.0
@export_range(0.0, 10.0, 0.5) var volume_variation_db: float = 2.0
@export_range(0.0, 0.25, 0.01) var pitch_variation: float = 0.05

var _rng := RandomNumberGenerator.new()
var _timer: Timer = null
var _shuffle_bag: Array[int] = []
var _last_bird_index: int = -1
var _last_delay_sec: float = -1.0


func _ready() -> void:
	_rng.randomize()
	autoplay = false
	stop()

	_timer = Timer.new()
	_timer.name = "BirdCallTimer"
	_timer.one_shot = true
	add_child(_timer)

	_timer.timeout.connect(_play_next_bird)
	finished.connect(_on_bird_finished)

	_schedule_initial_delay()


func _schedule_initial_delay() -> void:
	var low := minf(initial_delay_min, initial_delay_max)
	var high := maxf(initial_delay_min, initial_delay_max)
	var wait := _rng.randf_range(low, high)
	_timer.start(maxf(0.1, wait))


func _pick_next_bird_index() -> int:
	var count := bird_streams.size()
	if count <= 0:
		return -1
	if count == 1:
		return 0

	if _shuffle_bag.is_empty():
		var indices: Array[int] = []
		for i in count:
			indices.append(i)
		# Fisher-Yates shuffle using local RNG
		for i in range(count - 1, 0, -1):
			var j := _rng.randi_range(0, i)
			var tmp := indices[i]
			indices[i] = indices[j]
			indices[j] = tmp
		# Prevent back-to-back repeat across bag refills (pop_back draws from the end)
		if indices[count - 1] == _last_bird_index:
			var swap_idx := _rng.randi_range(0, count - 2)
			var tmp := indices[count - 1]
			indices[count - 1] = indices[swap_idx]
			indices[swap_idx] = tmp
		_shuffle_bag = indices

	var next_index: int = _shuffle_bag.pop_back()
	_last_bird_index = next_index
	return next_index


func _compute_next_delay() -> float:
	var low := minf(min_interval_sec, max_interval_sec)
	var high := maxf(min_interval_sec, max_interval_sec)
	var span := high - low
	if span <= 0.01:
		_last_delay_sec = low
		return low

	# Anti-clustering: if the previous silence fell in the lower 45%, bias this one into the upper half
	var effective_low := low
	if _last_delay_sec >= 0.0 and _last_delay_sec < low + span * 0.45:
		effective_low = low + span * 0.5

	var delay := _rng.randf_range(effective_low, high)
	_last_delay_sec = delay
	return delay


func _play_next_bird() -> void:
	if bird_streams.is_empty():
		_timer.start(_compute_next_delay())
		return

	var valid_indices: Array[int] = []
	for i in bird_streams.size():
		if bird_streams[i] != null:
			valid_indices.append(i)
	if valid_indices.is_empty():
		_timer.start(_compute_next_delay())
		return

	var idx := _pick_next_bird_index()
	if idx < 0 or idx >= bird_streams.size() or bird_streams[idx] == null:
		idx = valid_indices[_rng.randi_range(0, valid_indices.size() - 1)]
		_last_bird_index = idx

	var selected_stream := bird_streams[idx]
	if selected_stream is AudioStreamWAV:
		(selected_stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED

	stream = selected_stream
	volume_db = base_volume_db + _rng.randf_range(-volume_variation_db, volume_variation_db)
	pitch_scale = 1.0 + _rng.randf_range(-pitch_variation, pitch_variation)
	play()


func _on_bird_finished() -> void:
	_timer.start(_compute_next_delay())
