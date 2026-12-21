extends StaticBody3D
## Cascade water fountain with animated 4-stream waterfalls and rippling pools.

const FLOW_SHADER: Shader = preload("res://assets/shaders/cascade_water_flow.gdshader")
const POOL_SHADER: Shader = preload("res://assets/shaders/cascade_pool_water.gdshader")


func _ready() -> void:
	var model := get_node_or_null("Model")
	if model == null:
		return

	var streams := model.find_child("Cascade_Streams", true, false) as MeshInstance3D
	if streams != null:
		streams.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var flow_mat := ShaderMaterial.new()
		flow_mat.shader = FLOW_SHADER
		streams.material_override = flow_mat

	var moat_water := model.find_child("Cascade_Water", true, false) as MeshInstance3D
	if moat_water != null:
		var moat_mat := ShaderMaterial.new()
		moat_mat.shader = POOL_SHADER
		moat_mat.set_shader_parameter("is_top_pool", false)
		moat_water.material_override = moat_mat

	var top_pool := model.find_child("Cascade_TopPool", true, false) as MeshInstance3D
	if top_pool != null:
		var top_mat := ShaderMaterial.new()
		top_mat.shader = POOL_SHADER
		top_mat.set_shader_parameter("is_top_pool", true)
		top_pool.material_override = top_mat
