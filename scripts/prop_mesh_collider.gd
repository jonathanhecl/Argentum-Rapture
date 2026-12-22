class_name PropMeshCollider
extends Node
## Builds exact static ConcavePolygonShape3D colliders directly from solid
## visual MeshInstance3D geometry so projectiles and movement conform to the
## prop's true 3D silhouette instead of oversized primitive bounds.

const DEGENERATE_AREA_SQ_EPSILON: float = 1e-10

@export var body_path: NodePath = NodePath("..")
@export var model_path: NodePath = NodePath("../Model")
@export var include_mesh_names: PackedStringArray = PackedStringArray()
@export var exclude_mesh_names: PackedStringArray = PackedStringArray()
@export var include_materials: PackedStringArray = PackedStringArray()
@export var exclude_materials: PackedStringArray = PackedStringArray()
@export var keep_shape_names: PackedStringArray = PackedStringArray()
@export var remove_existing_shapes: bool = true
@export var backface_collision: bool = true
@export var generated_node_prefix: String = "ExactMeshCollider_"


func _ready() -> void:
	call_deferred("_apply")


func _apply() -> void:
	var body := get_node_or_null(body_path) as StaticBody3D
	var model := get_node_or_null(model_path) as Node3D
	if body == null or model == null:
		push_warning("PropMeshCollider on '%s': missing StaticBody3D or Model node." % name)
		return
	apply_to_body(
		body,
		model,
		include_mesh_names,
		exclude_mesh_names,
		include_materials,
		exclude_materials,
		keep_shape_names,
		remove_existing_shapes,
		backface_collision,
		generated_node_prefix
	)


static func apply_to_body(
	body: StaticBody3D,
	model: Node3D,
	include_names: PackedStringArray = PackedStringArray(),
	exclude_names: PackedStringArray = PackedStringArray(),
	include_mats: PackedStringArray = PackedStringArray(),
	exclude_mats: PackedStringArray = PackedStringArray(),
	keep_names: PackedStringArray = PackedStringArray(),
	clear_existing: bool = true,
	enable_backface: bool = true,
	prefix: String = "ExactMeshCollider_"
) -> int:
	if body == null or model == null:
		return 0

	if clear_existing:
		var to_remove: Array[Node] = []
		for child in body.get_children():
			if child is CollisionShape3D:
				if not keep_names.is_empty() and keep_names.has(child.name):
					continue
				to_remove.append(child)
		for node in to_remove:
			body.remove_child(node)
			node.queue_free()

	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(model, meshes)

	var created_count: int = 0
	for mi in meshes:
		if mi.mesh == null:
			continue
		if not include_names.is_empty() and not include_names.has(mi.name):
			continue
		if exclude_names.has(mi.name):
			continue

		var rel_xform: Transform3D = _compute_relative_transform(body, mi)
		var faces: PackedVector3Array = _extract_mesh_faces(mi.mesh, rel_xform, include_mats, exclude_mats)
		if faces.is_empty():
			continue

		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = enable_backface
		shape.set_faces(faces)

		var col_shape := CollisionShape3D.new()
		col_shape.name = prefix + str(mi.name)
		col_shape.shape = shape
		body.add_child(col_shape)
		created_count += 1

	return created_count


static func _collect_meshes(node: Node, out_meshes: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out_meshes.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_meshes(child, out_meshes)


static func _compute_relative_transform(ancestor: Node3D, node: Node3D) -> Transform3D:
	if ancestor == node:
		return Transform3D.IDENTITY
	var chain: Array[Transform3D] = []
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			chain.append((cur as Node3D).transform)
		cur = cur.get_parent()
	if cur != ancestor:
		# Fallback if model is not a descendant of body (e.g., sibling under a common prop root).
		if ancestor.is_inside_tree() and node.is_inside_tree():
			return ancestor.global_transform.affine_inverse() * node.global_transform
		var ancestor_parent := ancestor.get_parent()
		if ancestor_parent is Node3D:
			var body_local := ancestor.transform.affine_inverse()
			var node_from_parent := _compute_relative_transform(ancestor_parent as Node3D, node)
			return body_local * node_from_parent
		return Transform3D.IDENTITY

	var result := Transform3D.IDENTITY
	for i in range(chain.size() - 1, -1, -1):
		result = result * chain[i]
	return result


static func _extract_mesh_faces(
	mesh: Mesh,
	rel_xform: Transform3D,
	include_mats: PackedStringArray,
	exclude_mats: PackedStringArray
) -> PackedVector3Array:
	var out_faces := PackedVector3Array()
	var surface_count := mesh.get_surface_count()

	for surf_idx in range(surface_count):
		if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(surf_idx) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var mat := mesh.surface_get_material(surf_idx)
		var mat_name := mat.resource_name if mat != null else ""
		if not include_mats.is_empty() and not include_mats.has(mat_name):
			continue
		if exclude_mats.has(mat_name):
			continue

		var arrays := mesh.surface_get_arrays(surf_idx)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		if not (arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if verts.is_empty():
			continue

		var indices: PackedInt32Array = PackedInt32Array()
		if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
			indices = arrays[Mesh.ARRAY_INDEX]

		if indices.size() >= 3:
			var tri_count := indices.size() / 3
			for t in range(tri_count):
				var base := t * 3
				var a := rel_xform * verts[indices[base]]
				var b := rel_xform * verts[indices[base + 1]]
				var c := rel_xform * verts[indices[base + 2]]
				if (b - a).cross(c - a).length_squared() > DEGENERATE_AREA_SQ_EPSILON:
					out_faces.append(a)
					out_faces.append(b)
					out_faces.append(c)
		elif verts.size() >= 3:
			var tri_count := verts.size() / 3
			for t in range(tri_count):
				var base := t * 3
				var a := rel_xform * verts[base]
				var b := rel_xform * verts[base + 1]
				var c := rel_xform * verts[base + 2]
				if (b - a).cross(c - a).length_squared() > DEGENERATE_AREA_SQ_EPSILON:
					out_faces.append(a)
					out_faces.append(b)
					out_faces.append(c)

	return out_faces
