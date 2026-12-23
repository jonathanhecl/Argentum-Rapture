extends StaticBody3D
## Four-tier grey stone water fountain with gentle surface water shimmer.

var _water_node: Node3D = null
var _base_water_y: float = 0.0
var _time: float = 0.0


func _ready() -> void:
	var model := get_node_or_null("Model")
	if model != null:
		_water_node = model.find_child("WaterFountain_Water", true, false) as Node3D
		if _water_node != null:
			_base_water_y = _water_node.position.y
			_water_node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _process(delta: float) -> void:
	if _water_node == null:
		return
	_time += delta
	_water_node.rotate_y(delta * 0.08)
	_water_node.position.y = _base_water_y + 0.004 * sin(_time * 2.6)
