extends StaticBody3D
## Flame fountain prop with continuous warm firelight, shadow-free flame mesh, and base-pinned pulse.

const FLAME_BASE_Y: float = 1.75
const BASE_MAIN_ENERGY: float = 2.85
const BASE_FILL_ENERGY: float = 1.15

@onready var _flame_light: OmniLight3D = $FlameLight
@onready var _fill_light: OmniLight3D = $BrazierFillLight

var _base_light_pos: Vector3 = Vector3.ZERO
var _flame_node: MeshInstance3D = null
var _base_flame_pos: Vector3 = Vector3.ZERO
var _base_flame_scale: Vector3 = Vector3.ONE
var _time: float = 0.0


func _ready() -> void:
	if _flame_light != null:
		_base_light_pos = _flame_light.position
		_flame_light.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	var model := get_node_or_null("Model")
	if model != null:
		var flame := model.find_child("Fountain_Flame", true, false) as MeshInstance3D
		if flame != null:
			flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			flame.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			_flame_node = flame
			_base_flame_pos = flame.position
			_base_flame_scale = flame.scale

		var embers := model.find_child("Fountain_Embers", true, false) as MeshInstance3D
		if embers != null:
			embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(delta: float) -> void:
	_time += delta

	var flicker := (
		0.52 * sin(_time * 6.7)
		+ 0.31 * sin(_time * 11.3 + 1.4)
		+ 0.17 * sin(_time * 19.1 + 2.9)
	)

	if _flame_light != null:
		_flame_light.light_energy = BASE_MAIN_ENERGY + flicker * 0.28
		_flame_light.position = _base_light_pos + Vector3(
			0.028 * sin(_time * 5.3 + 0.7),
			0.020 * sin(_time * 8.9 + 1.9),
			0.028 * cos(_time * 4.7 + 2.3)
		)

	if _fill_light != null:
		_fill_light.light_energy = BASE_FILL_ENERGY + flicker * 0.14

	if _flame_node != null:
		var pulse_y := 1.0 + 0.055 * sin(_time * 7.4) + 0.020 * sin(_time * 14.9 + 0.8)
		var pulse_xz := 1.0 + 0.030 * cos(_time * 6.2 + 0.4)
		_flame_node.scale = Vector3(
			_base_flame_scale.x * pulse_xz,
			_base_flame_scale.y * pulse_y,
			_base_flame_scale.z * pulse_xz
		)
		# Compensate Y translation so the flame base stays anchored at FLAME_BASE_Y = 1.75.
		_flame_node.position = Vector3(
			_base_flame_pos.x,
			_base_flame_pos.y + FLAME_BASE_Y * (1.0 - pulse_y),
			_base_flame_pos.z
		)
