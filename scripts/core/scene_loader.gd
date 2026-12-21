extends Node
## Central scene loader for Argentum Rapture.
## Separates direct immediate loading (used for Modo Oleada to avoid Godot 4 Vulkan
## sub-thread preload deadlocks) from safe threaded loading with a stall watchdog
## (used for the upcoming Mundo Libre open-world streaming scene).

signal load_started(target_path: String, metadata: Dictionary)
signal load_progress(progress: float, status_text: String)
signal load_finished(target_path: String)
signal load_failed(target_path: String, error_text: String)

const TITLE_SCENE_PATH: String = "res://scenes/ui/title_screen.tscn"
const LOADING_SCENE_PATH: String = "res://scenes/ui/loading_screen.tscn"
const STALL_FALLBACK_SECONDS: float = 12.0

const WORLDS: Dictionary = {
	"wave_mode": {
		"title": "Modo Oleada",
		"subtitle": "Claro Medieval  •  Modo de pruebas por oleadas",
		"scene_path": "res://scenes/world/medieval_world.tscn",
		"enabled": true,
		"is_open_world": false,
		"use_threaded_load": false,
	},
	"free_world": {
		"title": "Mundo Libre",
		"subtitle": "Mundo abierto de Argentum  •  En construcción",
		"scene_path": "res://scenes/world/open_world.tscn",
		"enabled": false,
		"is_open_world": true,
		"use_threaded_load": true,
	},
}

const WORLD_ALIASES: Dictionary = {
	"medieval_clearing": "wave_mode",
	"open_world": "free_world",
}

enum Phase {
	IDLE,
	WAIT_LOADING_FRAME,
	DIRECT_LOAD,
	THREAD_LOADING,
	WAITING_STREAMER,
	WAIT_MIN_TIME,
	FAILED,
}

@export var min_display_time: float = 0.0

var _phase: Phase = Phase.IDLE
var _target_scene_path: String = ""
var _current_metadata: Dictionary = {}
var _current_progress: float = 0.0
var _current_status: String = ""
var _last_error: String = ""
var _elapsed_time: float = 0.0
var _loading_frames: int = 0
var _last_raw_progress: float = -1.0
var _stall_timer: float = 0.0
var _thread_progress: Array = []
var _loaded_packed: PackedScene = null
var _pending_instance: Node = null
var _pending_streamer: Node = null
var _pending_loading_scene: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	if _phase == Phase.IDLE or _phase == Phase.FAILED:
		return

	_elapsed_time += delta

	match _phase:
		Phase.WAIT_LOADING_FRAME:
			_loading_frames += 1
			if bool(_current_metadata.get("use_threaded_load", false)):
				_begin_threaded_request()
			elif _loading_frames >= 2:
				_phase = Phase.DIRECT_LOAD
				_set_progress(0.5, "Cargando %s..." % str(_current_metadata.get("title", "escena")))
		Phase.DIRECT_LOAD:
			_execute_direct_load()
		Phase.THREAD_LOADING:
			_poll_threaded_load(delta)
		Phase.WAITING_STREAMER:
			_poll_world_streamer()
		Phase.WAIT_MIN_TIME:
			_set_progress(1.0, "Listo para entrar...")
			if _has_met_min_display_time():
				_commit_standard_scene()


func is_loading() -> bool:
	return _phase != Phase.IDLE and _phase != Phase.FAILED


func get_current_metadata() -> Dictionary:
	return _current_metadata.duplicate()


func get_current_progress() -> float:
	return _current_progress


func get_current_status() -> String:
	return _current_status


func get_last_error() -> String:
	return _last_error


func resolve_world_id(world_id: String) -> String:
	if WORLDS.has(world_id):
		return world_id
	if WORLD_ALIASES.has(world_id):
		return str(WORLD_ALIASES[world_id])
	return world_id


func get_world_info(world_id: String) -> Dictionary:
	var resolved: String = resolve_world_id(world_id)
	if WORLDS.has(resolved):
		return WORLDS[resolved].duplicate()
	return {}


func load_world(world_id: String) -> bool:
	var resolved: String = resolve_world_id(world_id)
	if not WORLDS.has(resolved):
		_fail_load(world_id, "Modo o mundo desconocido: %s" % world_id)
		return false
	var info: Dictionary = WORLDS[resolved]
	if not bool(info.get("enabled", false)):
		_fail_load(str(info.get("scene_path", resolved)), "Este modo aún no está disponible.")
		return false
	var scene_path: String = str(info.get("scene_path", ""))
	return load_scene(scene_path, info)


func load_scene(scene_path: String, metadata: Dictionary = {}) -> bool:
	if is_loading():
		return false

	_cleanup_pending_instance()
	_target_scene_path = scene_path
	_current_metadata = metadata.duplicate()
	if not _current_metadata.has("title"):
		_current_metadata["title"] = "Argentum Rapture"
	if not _current_metadata.has("subtitle"):
		_current_metadata["subtitle"] = ""
	if not _current_metadata.has("use_threaded_load"):
		_current_metadata["use_threaded_load"] = bool(_current_metadata.get("is_open_world", false))
	_current_progress = 0.0
	_current_status = "Preparando carga..."
	_last_error = ""
	_elapsed_time = 0.0
	_loading_frames = 0
	_last_raw_progress = -1.0
	_stall_timer = 0.0
	_loaded_packed = null
	_thread_progress.clear()

	if not ResourceLoader.exists(_target_scene_path):
		_fail_load(_target_scene_path, "No se encontró la escena:\n%s" % _target_scene_path)
		return false

	if not ResourceLoader.exists(LOADING_SCENE_PATH):
		_fail_load(LOADING_SCENE_PATH, "No se encontró la pantalla de carga.")
		return false

	_phase = Phase.WAIT_LOADING_FRAME
	load_started.emit(_target_scene_path, _current_metadata.duplicate())

	var err: Error = get_tree().change_scene_to_file(LOADING_SCENE_PATH)
	if err != OK:
		_fail_load(_target_scene_path, "Error al abrir la pantalla de carga (código %d)." % err)
		return false

	return true


func return_to_title() -> void:
	_cleanup_pending_instance()
	_phase = Phase.IDLE
	_target_scene_path = ""
	_loaded_packed = null
	_last_error = ""
	_current_progress = 0.0
	_current_status = ""
	_loading_frames = 0
	_last_raw_progress = -1.0
	_stall_timer = 0.0
	_thread_progress.clear()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(TITLE_SCENE_PATH)


func _execute_direct_load() -> void:
	var target: String = _target_scene_path
	_phase = Phase.IDLE
	_set_progress(1.0, "Listo.")

	var err: Error = get_tree().change_scene_to_file(target)
	if err != OK:
		_fail_load(target, "Error al activar la escena (código %d)." % err)
		return

	load_finished.emit(target)


func _begin_threaded_request() -> void:
	_set_progress(0.05, "Solicitando recursos del mundo...")
	_last_raw_progress = 0.0
	_stall_timer = 0.0
	# use_sub_threads = false avoids Godot 4 Vulkan WorkerThreadPool deadlocks on nested preloads.
	var err: Error = ResourceLoader.load_threaded_request(_target_scene_path, "PackedScene", false)
	if err != OK:
		_fail_load(_target_scene_path, "No se pudo iniciar la carga en segundo plano (código %d)." % err)
		return
	_phase = Phase.THREAD_LOADING


func _poll_threaded_load(delta: float) -> void:
	var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(
		_target_scene_path,
		_thread_progress
	)

	match status:
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			var raw: float = float(_thread_progress[0]) if _thread_progress.size() > 0 else 0.0
			if raw > _last_raw_progress + 0.001:
				_last_raw_progress = raw
				_stall_timer = 0.0
			else:
				_stall_timer += delta
				if _stall_timer >= STALL_FALLBACK_SECONDS:
					push_warning("SceneLoader: threaded load stalled at %.0f%%; falling back to direct load." % (raw * 100.0))
					_phase = Phase.DIRECT_LOAD
					_set_progress(0.95, "Completando carga directa...")
					return
			var scaled: float = 0.08 + clampf(raw, 0.0, 1.0) * (0.62 if bool(_current_metadata.get("is_open_world", false)) else 0.87)
			_set_progress(scaled, _progress_label_for(raw))
		ResourceLoader.THREAD_LOAD_LOADED:
			var res: Resource = ResourceLoader.load_threaded_get(_target_scene_path)
			if not (res is PackedScene):
				_fail_load(_target_scene_path, "El recurso cargado no es una escena válida.")
				return
			_loaded_packed = res as PackedScene
			if bool(_current_metadata.get("is_open_world", false)):
				_begin_open_world_mount()
			else:
				_phase = Phase.WAIT_MIN_TIME
				if _has_met_min_display_time():
					_commit_standard_scene()
		ResourceLoader.THREAD_LOAD_FAILED:
			_fail_load(_target_scene_path, "Falló la carga de la escena:\n%s" % _target_scene_path)
		ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_fail_load(_target_scene_path, "Recurso inválido:\n%s" % _target_scene_path)


func _begin_open_world_mount() -> void:
	_pending_loading_scene = get_tree().current_scene
	_pending_instance = _loaded_packed.instantiate()
	if _pending_instance == null:
		_fail_load(_target_scene_path, "No se pudo instanciar el mundo libre.")
		return

	get_tree().root.add_child(_pending_instance)
	_pending_streamer = _find_world_streamer(_pending_instance)

	if _pending_streamer == null:
		_commit_mounted_scene()
		return

	_set_progress(0.72, "Inicializando regiones del mundo...")
	_phase = Phase.WAITING_STREAMER


func _poll_world_streamer() -> void:
	if _pending_streamer == null or not is_instance_valid(_pending_streamer):
		_commit_mounted_scene()
		return

	var stream_progress: float = 1.0
	if _pending_streamer.has_method("get_world_load_progress"):
		stream_progress = clampf(float(_pending_streamer.call("get_world_load_progress")), 0.0, 1.0)

	var stream_status: String = "Transmitiendo terreno..."
	if _pending_streamer.has_method("get_world_load_status"):
		stream_status = str(_pending_streamer.call("get_world_load_status"))

	_set_progress(0.72 + stream_progress * 0.28, stream_status)

	var ready: bool = true
	if _pending_streamer.has_method("is_world_ready"):
		ready = bool(_pending_streamer.call("is_world_ready"))

	if ready and _has_met_min_display_time():
		_commit_mounted_scene()


func _commit_standard_scene() -> void:
	var target: String = _target_scene_path
	var packed: PackedScene = _loaded_packed
	_loaded_packed = null
	_phase = Phase.IDLE
	_set_progress(1.0, "Listo.")

	if packed == null:
		_fail_load(target, "La escena no está lista para mostrarse.")
		return

	var err: Error = get_tree().change_scene_to_packed(packed)
	if err != OK:
		_fail_load(target, "Error al activar la escena (código %d)." % err)
		return

	load_finished.emit(target)


func _commit_mounted_scene() -> void:
	var target: String = _target_scene_path
	var world_node: Node = _pending_instance
	var loading_node: Node = _pending_loading_scene
	_pending_instance = null
	_pending_streamer = null
	_pending_loading_scene = null
	_loaded_packed = null
	_phase = Phase.IDLE
	_set_progress(1.0, "Listo.")

	if world_node != null and is_instance_valid(world_node):
		get_tree().current_scene = world_node
	if loading_node != null and is_instance_valid(loading_node):
		loading_node.queue_free()

	load_finished.emit(target)


func _find_world_streamer(root_node: Node) -> Node:
	if root_node.is_in_group("world_streamer") or root_node.has_method("is_world_ready"):
		return root_node
	for child in root_node.find_children("*", "", true, false):
		if child.is_in_group("world_streamer") or child.has_method("is_world_ready"):
			return child
	return null


func _cleanup_pending_instance() -> void:
	if _pending_instance != null and is_instance_valid(_pending_instance):
		_pending_instance.queue_free()
	_pending_instance = null
	_pending_streamer = null
	_pending_loading_scene = null


func _has_met_min_display_time() -> bool:
	var required: float = 0.0 if DisplayServer.get_name() == "headless" else min_display_time
	return _elapsed_time >= required


func _progress_label_for(raw: float) -> String:
	if raw < 0.25:
		return "Cargando terreno y atmósfera..."
	if raw < 0.60:
		return "Cargando modelos, texturas y shaders..."
	if raw < 0.90:
		return "Preparando escenas y sistemas..."
	return "Finalizando carga..."


func _set_progress(value: float, status_text: String) -> void:
	_current_progress = clampf(value, 0.0, 1.0)
	_current_status = status_text
	load_progress.emit(_current_progress, _current_status)


func _fail_load(target_path: String, error_text: String) -> void:
	_cleanup_pending_instance()
	_phase = Phase.FAILED
	_last_error = error_text
	_current_status = "Error de carga"
	load_failed.emit(target_path, error_text)
