extends Node3D

const CELL_SIZE: float = 0.5
const GRID_W: int = 120
const GRID_H: int = 120
const ORIGIN_XZ: Vector2 = Vector2(-30.0, -30.0)
const PROBE_CENTER_Y: float = 1.00
const PROBE_RADIUS: float = 0.38
const PROBE_HEIGHT: float = 1.30
const WALL_ADJACENT_WEIGHT: float = 2.2

var astar: AStarGrid2D = AStarGrid2D.new()
var _probe_shape: CylinderShape3D = CylinderShape3D.new()
var _built: bool = false


func _ready() -> void:
	add_to_group("nav_grid")
	_probe_shape.radius = PROBE_RADIUS
	_probe_shape.height = PROBE_HEIGHT
	_configure_astar()
	call_deferred("_deferred_build")


func _configure_astar() -> void:
	astar.region = Rect2i(0, 0, GRID_W, GRID_H)
	astar.cell_size = Vector2(CELL_SIZE, CELL_SIZE)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_AT_LEAST_ONE_WALKABLE
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()


func _deferred_build() -> void:
	await get_tree().physics_frame
	rebuild_grid()


func rebuild_grid() -> void:
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space_state == null:
		return
	for gz in range(GRID_H):
		for gx in range(GRID_W):
			var cell: Vector2i = Vector2i(gx, gz)
			astar.set_point_solid(cell, _probe_cell_solid(cell, space_state))
	_update_wall_weights(Vector2i(0, 0), Vector2i(GRID_W - 1, GRID_H - 1))
	_built = true


func refresh_region(world_pos: Vector3, radius: float = 2.4) -> void:
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space_state == null:
		return
	var min_cell: Vector2i = world_to_cell(world_pos - Vector3(radius, 0.0, radius))
	var max_cell: Vector2i = world_to_cell(world_pos + Vector3(radius, 0.0, radius))
	for gz in range(min_cell.y, max_cell.y + 1):
		for gx in range(min_cell.x, max_cell.x + 1):
			var cell: Vector2i = Vector2i(gx, gz)
			astar.set_point_solid(cell, _probe_cell_solid(cell, space_state))
	_update_wall_weights(min_cell, max_cell)


func _update_wall_weights(min_cell: Vector2i, max_cell: Vector2i) -> void:
	var x0: int = clampi(min_cell.x - 1, 0, GRID_W - 1)
	var y0: int = clampi(min_cell.y - 1, 0, GRID_H - 1)
	var x1: int = clampi(max_cell.x + 1, 0, GRID_W - 1)
	var y1: int = clampi(max_cell.y + 1, 0, GRID_H - 1)
	for gz in range(y0, y1 + 1):
		for gx in range(x0, x1 + 1):
			var cell: Vector2i = Vector2i(gx, gz)
			if astar.is_point_solid(cell):
				astar.set_point_weight_scale(cell, 1.0)
				continue
			var adjacent_wall: bool = false
			for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nb: Vector2i = cell + offset
				if nb.x >= 0 and nb.x < GRID_W and nb.y >= 0 and nb.y < GRID_H:
					if astar.is_point_solid(nb):
						adjacent_wall = true
						break
			astar.set_point_weight_scale(cell, WALL_ADJACENT_WEIGHT if adjacent_wall else 1.0)


func _probe_cell_solid(cell: Vector2i, space_state: PhysicsDirectSpaceState3D) -> bool:
	var wx: float = ORIGIN_XZ.x + (float(cell.x) + 0.5) * CELL_SIZE
	var wz: float = ORIGIN_XZ.y + (float(cell.y) + 0.5) * CELL_SIZE
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = _probe_shape
	query.transform = Transform3D(Basis.IDENTITY, Vector3(wx, PROBE_CENTER_Y, wz))
	query.collision_mask = 1
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var hits: Array[Dictionary] = space_state.intersect_shape(query, 4)
	return not hits.is_empty()


func world_to_cell(pos: Vector3) -> Vector2i:
	var gx: int = clampi(int(floor((pos.x - ORIGIN_XZ.x) / CELL_SIZE)), 0, GRID_W - 1)
	var gz: int = clampi(int(floor((pos.z - ORIGIN_XZ.y) / CELL_SIZE)), 0, GRID_H - 1)
	return Vector2i(gx, gz)


func cell_to_world(cell: Vector2i, y_ref: float = 0.0) -> Vector3:
	var wx: float = ORIGIN_XZ.x + (float(cell.x) + 0.5) * CELL_SIZE
	var wz: float = ORIGIN_XZ.y + (float(cell.y) + 0.5) * CELL_SIZE
	return Vector3(wx, y_ref, wz)


func is_world_solid(pos: Vector3) -> bool:
	var cell: Vector2i = world_to_cell(pos)
	return astar.is_point_solid(cell)


func _nearest_walkable_cell(origin: Vector2i, max_radius: int = 5) -> Vector2i:
	if not astar.is_point_solid(origin):
		return origin
	var best_cell: Vector2i = origin
	var best_dist_sq: int = 999999
	for r in range(1, max_radius + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var cx: int = origin.x + dx
				var cz: int = origin.y + dz
				if cx < 0 or cx >= GRID_W or cz < 0 or cz >= GRID_H:
					continue
				var c: Vector2i = Vector2i(cx, cz)
				if not astar.is_point_solid(c):
					var d2: int = dx * dx + dz * dz
					if d2 < best_dist_sq:
						best_dist_sq = d2
						best_cell = c
		if best_dist_sq < 999999:
			return best_cell
	return origin


func find_path_info(from_pos: Vector3, to_pos: Vector3) -> Dictionary:
	if not _built:
		rebuild_grid()
	var start_cell: Vector2i = _nearest_walkable_cell(world_to_cell(from_pos), 5)
	var end_raw: Vector2i = world_to_cell(to_pos)
	var end_was_solid: bool = astar.is_point_solid(end_raw)
	var end_cell: Vector2i = _nearest_walkable_cell(end_raw, 5)
	var id_path: Array[Vector2i] = astar.get_id_path(start_cell, end_cell, true)

	var reached_end: bool = (not end_was_solid) and (not id_path.is_empty()) and (id_path[id_path.size() - 1] == end_cell)

	var out: PackedVector3Array = PackedVector3Array()
	for i in range(id_path.size()):
		var wp: Vector3 = cell_to_world(id_path[i], to_pos.y)
		if i == 0 and Vector2(wp.x - from_pos.x, wp.z - from_pos.z).length() < CELL_SIZE * 0.65 and id_path.size() > 1:
			continue
		out.append(wp)

	if reached_end:
		if out.is_empty():
			out.append(to_pos)
		else:
			out[out.size() - 1] = to_pos
	elif out.is_empty():
		out.append(cell_to_world(end_cell, to_pos.y))
	return {"path": out, "reachable": reached_end}


func find_path(from_pos: Vector3, to_pos: Vector3) -> PackedVector3Array:
	var info: Dictionary = find_path_info(from_pos, to_pos)
	return info["path"]
