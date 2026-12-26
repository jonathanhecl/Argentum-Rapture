extends Node3D

const SFX_PICKUP_HEART: AudioStream = preload("res://assets/audio/pickup_heart.wav")

@export var heal_amount: float = 35.0
@export var lifetime_sec: float = 45.0

var _elapsed: float = 0.0
var _collected: bool = false
var _pickup_audio: AudioStreamPlayer3D = null

@onready var _spin_pivot: Node3D = $SpinPivot
@onready var _pickup_area: Area3D = $PickupArea


func _ready() -> void:
	add_to_group("health_hearts")
	if _spin_pivot != null:
		_spin_pivot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_pickup_area.body_entered.connect(_on_body_entered)

	_pickup_audio = AudioStreamPlayer3D.new()
	_pickup_audio.name = "PickupAudio"
	_pickup_audio.max_distance = 18.0
	_pickup_audio.volume_db = -3.0
	if SFX_PICKUP_HEART != null:
		_pickup_audio.stream = SFX_PICKUP_HEART
	add_child(_pickup_audio)


func _process(delta: float) -> void:
	if _collected:
		return
	_elapsed += delta
	_spin_pivot.rotation.y += 2.2 * delta
	_spin_pivot.position.y = 0.56 + sin(_elapsed * 3.1) * 0.08
	if _elapsed >= lifetime_sec:
		queue_free()


func _physics_process(_delta: float) -> void:
	if _collected:
		return
	for body in _pickup_area.get_overlapping_bodies():
		if _try_collect(body):
			return


func _on_body_entered(body: Node3D) -> void:
	_try_collect(body)


func _try_collect(body: Node3D) -> bool:
	if _collected or body == null:
		return false
	if not body.is_in_group("player") or not body.has_method("heal_with_heart"):
		return false
	var healed: bool = bool(body.heal_with_heart(heal_amount))
	if not healed:
		return false

	_collected = true
	_pickup_area.set_deferred("monitoring", false)
	if _pickup_audio != null and _pickup_audio.stream != null:
		_pickup_audio.play()

	var tw: Tween = create_tween()
	tw.tween_property(_spin_pivot, "scale", Vector3.ONE * 1.45, 0.16)
	tw.parallel().tween_property(_spin_pivot, "position:y", _spin_pivot.position.y + 0.35, 0.16)
	tw.tween_property(_spin_pivot, "scale", Vector3.ZERO, 0.14)
	tw.tween_interval(0.25)
	tw.tween_callback(queue_free)
	return true
