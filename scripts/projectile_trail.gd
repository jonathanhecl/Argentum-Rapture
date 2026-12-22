extends Node3D
class_name ProjectileTrail
## World-space ribbon trail for arrows and magic projectiles.
## Tracks a target node (its parent by default) and builds a camera-facing
## tapered ribbon using ImmediateMesh. Call detach_and_fade() on impact or
## dissolve so the trail lingers briefly and frees itself with no leaks.

var trail_lifetime: float = 0.26
var start_width: float = 0.08
var end_width: float = 0.01
var head_color: Color = Color(1.0, 0.94, 0.80, 0.78)
var tail_color: Color = Color(0.95, 0.82, 0.62, 0.0)
var min_segment_distance: float = 0.08
var max_points: int = 36
var fade_out_only: bool = false

var _points: Array[Dictionary] = []
var _mesh_instance: MeshInstance3D = null
var _mesh: ImmediateMesh = null
var _material: StandardMaterial3D = null
var _emitting: bool = true
var _detached: bool = false
var _elapsed_since_detach: float = 0.0
var _target_node: Node3D = null


func setup(
	p_lifetime: float,
	p_start_width: float,
	p_head_color: Color,
	p_tail_color: Color,
	p_end_width: float = 0.008,
	p_min_dist: float = 0.08
) -> void:
	trail_lifetime = maxf(0.08, p_lifetime)
	start_width = maxf(0.01, p_start_width)
	end_width = maxf(0.0, p_end_width)
	head_color = p_head_color
	tail_color = p_tail_color
	min_segment_distance = maxf(0.02, p_min_dist)
	if _material != null:
		_material.emission = Color(head_color.r, head_color.g, head_color.b)


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	_target_node = get_parent() as Node3D

	_mesh = ImmediateMesh.new()
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "TrailRibbonMesh"
	_mesh_instance.mesh = _mesh
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_mesh_instance.material_override = _material
	add_child(_mesh_instance)

	if _target_node != null and is_instance_valid(_target_node):
		_add_point(_target_node.global_position)


func detach_and_fade() -> void:
	if _detached:
		return
	_detached = true
	_emitting = false
	_elapsed_since_detach = 0.0

	if _target_node != null and is_instance_valid(_target_node):
		_add_point(_target_node.global_position)
	_target_node = null

	var tree := get_tree()
	var new_parent: Node = tree.current_scene if (tree != null and tree.current_scene != null) else null
	if new_parent == null or not is_instance_valid(new_parent):
		queue_free()
		return
	if get_parent() != new_parent:
		var old_parent := get_parent()
		if old_parent != null:
			old_parent.remove_child(self)
		new_parent.add_child(self)
		top_level = true
		global_transform = Transform3D.IDENTITY


func _add_point(pos: Vector3) -> void:
	if not _points.is_empty():
		var last_pos: Vector3 = _points[_points.size() - 1]["pos"]
		if last_pos.distance_squared_to(pos) < min_segment_distance * min_segment_distance:
			return
	_points.append({"pos": pos, "age": 0.0})
	if _points.size() > max_points:
		_points.pop_front()


func _process(delta: float) -> void:
	if _emitting:
		if _target_node != null and is_instance_valid(_target_node):
			_add_point(_target_node.global_position)
		else:
			_emitting = false
			_detached = true

	if _detached:
		_elapsed_since_detach += delta

	# Age and prune expired points
	var kept: Array[Dictionary] = []
	for pt in _points:
		var age: float = float(pt["age"]) + delta
		if age < trail_lifetime:
			pt["age"] = age
			kept.append(pt)
	_points = kept

	_rebuild_mesh()

	if _detached and (_points.size() < 2 or _elapsed_since_detach > trail_lifetime + 0.15):
		queue_free()


func _rebuild_mesh() -> void:
	if _mesh == null:
		return
	_mesh.clear_surfaces()
	var count := _points.size()
	if count < 2:
		return

	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	var cam_pos := cam.global_position if cam != null else Vector3(0.0, 4.0, 6.0)

	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in range(count):
		var pt: Dictionary = _points[i]
		var pos: Vector3 = pt["pos"]
		var age: float = float(pt["age"])
		var life_t := clampf(age / trail_lifetime, 0.0, 1.0)
		var alpha_t := 1.0 - life_t
		# Smooth ease-out fade so the ribbon tapers gracefully
		var fade := alpha_t * alpha_t
		var col := tail_color.lerp(head_color, fade)
		col.a = lerpf(tail_color.a, head_color.a, fade)
		var half_w := lerpf(end_width, start_width, alpha_t) * 0.5

		var tangent: Vector3
		if i == 0:
			tangent = (_points[1]["pos"] as Vector3) - pos
		elif i == count - 1:
			tangent = pos - (_points[i - 1]["pos"] as Vector3)
		else:
			tangent = (_points[i + 1]["pos"] as Vector3) - (_points[i - 1]["pos"] as Vector3)
		if tangent.length_squared() < 0.00001:
			tangent = Vector3.FORWARD
		else:
			tangent = tangent.normalized()

		var to_cam := cam_pos - pos
		if to_cam.length_squared() < 0.00001:
			to_cam = Vector3.UP
		else:
			to_cam = to_cam.normalized()

		var side := tangent.cross(to_cam)
		if side.length_squared() < 0.0001:
			side = tangent.cross(Vector3.UP)
			if side.length_squared() < 0.0001:
				side = tangent.cross(Vector3.RIGHT)
		side = side.normalized() * half_w

		_mesh.surface_set_color(col)
		_mesh.surface_add_vertex(pos - side)
		_mesh.surface_set_color(col)
		_mesh.surface_add_vertex(pos + side)
	_mesh.surface_end()
