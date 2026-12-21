class_name WorldStreamer
extends Node3D
## Asynchronous chunk streaming foundation for Argentum Rapture's open world.
## Safely handles sparse/unbuilt chunk grids and exposes readiness hooks for SceneLoader.

signal world_ready()
signal chunk_loaded(coord: Vector2i)
signal chunk_unloaded(coord: Vector2i)

@export var region_config: WorldRegionConfig
@export var target_node_path: NodePath
@export var max_concurrent_loads: int = 4
@export var max_instantiations_per_frame: int = 1

var _loaded_chunks: Dictionary = {}      # Vector2i -> Node
var _pending_loads: Dictionary = {}      # Vector2i -> String (resource path)
var _load_queue: Array[Vector2i] = []
var _ready_queue: Array[Dictionary] = [] # { "coord": Vector2i, "packed": PackedScene }
var _initial_coords: Array[Vector2i] = []
var _world_ready: bool = false
var _last_center_chunk: Vector2i = Vector2i(2147483647, 2147483647)
var _target_node: Node3D = null


func _ready() -> void:
	add_to_group("world_streamer")
	if region_config == null:
		region_config = WorldRegionConfig.new()
	if not target_node_path.is_empty():
		_target_node = get_node_or_null(target_node_path) as Node3D

	var origin: Vector3 = _get_focus_position()
	var center: Vector2i = world_to_chunk(origin)
	_last_center_chunk = center
	_collect_initial_coords(center)
	_refresh_desired_chunks(center)
	_evaluate_world_ready()


func _process(_delta: float) -> void:
	var center: Vector2i = world_to_chunk(_get_focus_position())
	if center != _last_center_chunk:
		_last_center_chunk = center
		_refresh_desired_chunks(center)

	_dispatch_load_queue()
	_poll_pending_loads()
	_instantiate_ready_chunks()
	_evaluate_world_ready()


func world_to_chunk(world_pos: Vector3) -> Vector2i:
	var size: float = maxf(region_config.chunk_size, 1.0) if region_config != null else 128.0
	return Vector2i(int(floor(world_pos.x / size)), int(floor(world_pos.z / size)))


func chunk_to_world_center(coord: Vector2i) -> Vector3:
	var size: float = maxf(region_config.chunk_size, 1.0) if region_config != null else 128.0
	return Vector3((float(coord.x) + 0.5) * size, 0.0, (float(coord.y) + 0.5) * size)


func get_chunk_path(coord: Vector2i) -> String:
	var tpl: String = region_config.chunk_scene_template if region_config != null else "res://scenes/world/chunks/chunk_%d_%d.tscn"
	return tpl % [coord.x, coord.y]


func is_world_ready() -> bool:
	return _world_ready


func get_world_load_progress() -> float:
	if _world_ready or _initial_coords.is_empty():
		return 1.0
	var done: int = 0
	for coord in _initial_coords:
		if _loaded_chunks.has(coord):
			done += 1
	return clampf(float(done) / float(_initial_coords.size()), 0.0, 1.0)


func get_world_load_status() -> String:
	if _world_ready:
		return "Regiones listas."
	if _initial_coords.is_empty():
		return "Sin regiones iniciales pendientes."
	var done: int = 0
	for coord in _initial_coords:
		if _loaded_chunks.has(coord):
			done += 1
	var rname: String = region_config.region_name if region_config != null else "Mundo Abierto"
	return "Transmitiendo %s (%d/%d sectores)..." % [rname, done, _initial_coords.size()]


func _get_focus_position() -> Vector3:
	if _target_node != null and is_instance_valid(_target_node):
		return _target_node.global_position
	if region_config != null:
		return region_config.spawn_position
	return Vector3.ZERO


func _collect_initial_coords(center: Vector2i) -> void:
	_initial_coords.clear()
	var r: int = maxi(region_config.initial_ready_radius, 0) if region_config != null else 0
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var coord := Vector2i(center.x + dx, center.y + dz)
			if ResourceLoader.exists(get_chunk_path(coord)):
				_initial_coords.append(coord)


func _refresh_desired_chunks(center: Vector2i) -> void:
	var load_r: int = maxi(region_config.load_radius_chunks, 0)
	var unload_r: int = maxi(region_config.unload_radius_chunks, load_r)

	# Queue existing chunks within load_radius_chunks sorted closest-first
	var candidates: Array[Vector2i] = []
	for dz in range(-load_r, load_r + 1):
		for dx in range(-load_r, load_r + 1):
			var coord := Vector2i(center.x + dx, center.y + dz)
			if _loaded_chunks.has(coord) or _pending_loads.has(coord) or _load_queue.has(coord):
				continue
			if _has_ready_entry(coord):
				continue
			if ResourceLoader.exists(get_chunk_path(coord)):
				candidates.append(coord)

	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(center) < b.distance_squared_to(center)
	)
	for coord in candidates:
		_load_queue.append(coord)

	# Unload chunks outside unload_radius_chunks
	var to_unload: Array[Vector2i] = []
	for coord_key in _loaded_chunks.keys():
		var coord: Vector2i = coord_key as Vector2i
		if maxi(absi(coord.x - center.x), absi(coord.y - center.y)) > unload_r:
			to_unload.append(coord)

	for coord in to_unload:
		var node: Node = _loaded_chunks[coord]
		_loaded_chunks.erase(coord)
		if node != null and is_instance_valid(node):
			node.queue_free()
		chunk_unloaded.emit(coord)


func _dispatch_load_queue() -> void:
	while _pending_loads.size() < maxi(max_concurrent_loads, 1) and not _load_queue.is_empty():
		var coord: Vector2i = _load_queue.pop_front()
		if _loaded_chunks.has(coord) or _pending_loads.has(coord):
			continue
		var path: String = get_chunk_path(coord)
		if not ResourceLoader.exists(path):
			continue
		var err: Error = ResourceLoader.load_threaded_request(path, "PackedScene", false)
		if err == OK:
			_pending_loads[coord] = path


func _poll_pending_loads() -> void:
	var finished_coords: Array[Vector2i] = []
	for coord_key in _pending_loads.keys():
		var coord: Vector2i = coord_key as Vector2i
		var path: String = str(_pending_loads[coord])
		var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var res: Resource = ResourceLoader.load_threaded_get(path)
			finished_coords.append(coord)
			if res is PackedScene:
				_ready_queue.append({ "coord": coord, "packed": res as PackedScene })
		elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			finished_coords.append(coord)
			_initial_coords.erase(coord)

	for coord in finished_coords:
		_pending_loads.erase(coord)


func _instantiate_ready_chunks() -> void:
	var budget: int = maxi(max_instantiations_per_frame, 1)
	var instantiated: int = 0
	while instantiated < budget and not _ready_queue.is_empty():
		var entry: Dictionary = _ready_queue.pop_front()
		var coord: Vector2i = entry["coord"] as Vector2i
		var packed: PackedScene = entry["packed"] as PackedScene
		if _loaded_chunks.has(coord) or packed == null:
			continue
		var inst: Node = packed.instantiate()
		if inst is Node3D:
			(inst as Node3D).position = chunk_to_world_center(coord)
		add_child(inst)
		_loaded_chunks[coord] = inst
		instantiated += 1
		chunk_loaded.emit(coord)


func _has_ready_entry(coord: Vector2i) -> bool:
	for entry in _ready_queue:
		if (entry["coord"] as Vector2i) == coord:
			return true
	return false


func _evaluate_world_ready() -> void:
	if _world_ready:
		return
	for coord in _initial_coords:
		if not _loaded_chunks.has(coord):
			return
	_world_ready = true
	world_ready.emit()
