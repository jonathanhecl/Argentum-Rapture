extends Node3D
## Spawns escalating enemy waves (starting 1v1) and drops spinning lootable armor on death.

signal wave_updated(wave_num: int, enemies_remaining: int, status_text: String)
signal countdown_updated(wave_num: int, seconds_left: int, active: bool)

const ENEMY_SCENE: PackedScene = preload("res://scenes/enemies/enemy.tscn")
const LOOT_SCENE: PackedScene = preload("res://scenes/items/armor_loot.tscn")
const WEAPON_LOOT_SCENE: PackedScene = preload("res://scenes/items/weapon_loot.tscn")
const HEART_SCENE: PackedScene = preload("res://scenes/items/health_heart.tscn")
const APOCALIPSIS_SCENE: PackedScene = preload("res://scenes/effects/apocalipsis_vfx.tscn")
const SPAWN_STAGGER_SEC: float = 0.14
const ARCHETYPE_WEAPONS := {
	"raider": "battle_axe",
	"paladin": "warhammer",
	"blackguard": "greatsword",
	"hunter": "bow",
	"mage": "mage_staff",
}
const ARCHETYPE_SHIELDS := {
	"raider": "round_shield",
	"paladin": "tower_shield",
	"blackguard": "kite_shield",
}

@export var first_wave_delay: float = 10.0
@export var between_wave_delay: float = 10.0
@export var loot_drop_chance: float = 0.65
@export var max_ground_loot: int = 6
@export var heart_drop_base_chance: float = 0.40
@export var heart_drop_low_hp_chance: float = 0.70
@export var max_ground_hearts: int = 5

const SPAWN_POINTS: Array[Vector3] = [
	Vector3(-12.5, 0.05, 8.5),
	Vector3(12.5, 0.05, 8.0),
	Vector3(-13.2, 0.05, -1.0),
	Vector3(13.0, 0.05, -1.5),
	Vector3(-9.5, 0.05, 14.5),
	Vector3(9.5, 0.05, 14.2),
	Vector3(0.0, 0.05, 15.8),
	Vector3(-12.0, 0.05, -11.0),
	Vector3(12.0, 0.05, -10.5),
	Vector3(-20.0, 0.05, 14.0),
	Vector3(-21.0, 0.05, -2.0),
	Vector3(-18.5, 0.05, -18.5),
	Vector3(18.5, 0.05, -18.5),
	Vector3(0.0, 0.05, 22.0),
	Vector3(18.5, 0.05, 19.5),
]

var current_wave: int = 0
var _active_enemies: Array[Node] = []
var _ground_loot: Array[Node] = []
var _first_kill_done: bool = false
var _wave_pending: bool = false
var _spawn_timer: float = 10.0
var _last_countdown_sec: int = -1
var _pending_spawns: Array[Dictionary] = []
var _stagger_timer: float = 0.0


var _waves_started: bool = false


func _ready() -> void:
	var host := get_parent()
	if host != null:
		ApocalipsisVfx.prewarm_pool.call_deferred(host, APOCALIPSIS_SCENE)
		EnemySpawnVfx.prewarm_pool.call_deferred(host)
	var selector := get_parent().get_node_or_null("ControlsHUD/ClassSelectorOverlay")
	if selector == null or not selector.visible:
		start_waves()
	else:
		wave_updated.emit(1, 0, "Choose your Class...")


func start_waves() -> void:
	if _waves_started:
		return
	_waves_started = true
	_schedule_next_wave(first_wave_delay)


func _schedule_next_wave(delay_sec: float) -> void:
	_wave_pending = true
	_spawn_timer = maxf(0.1, delay_sec)
	_last_countdown_sec = -1
	_emit_countdown_if_changed()


func _emit_countdown_if_changed() -> void:
	var secs: int = maxi(1, ceili(_spawn_timer))
	if secs == _last_countdown_sec:
		return
	_last_countdown_sec = secs
	var next_wave: int = current_wave + 1
	wave_updated.emit(next_wave, 0, "Wave %d in %ds..." % [next_wave, secs])
	countdown_updated.emit(next_wave, secs, true)


func _process(delta: float) -> void:
	if _wave_pending:
		_spawn_timer -= delta
		if _spawn_timer <= 0.0:
			_wave_pending = false
			_last_countdown_sec = -1
			countdown_updated.emit(current_wave + 1, 0, false)
			_start_next_wave()
		else:
			_emit_countdown_if_changed()
	elif not _pending_spawns.is_empty():
		_stagger_timer -= delta
		if _stagger_timer <= 0.0:
			_spawn_one_pending_enemy()
			_stagger_timer = SPAWN_STAGGER_SEC


func _get_wave_roster(wave_num: int) -> Array[String]:
	if wave_num == 1:
		return ["raider", "archer"]
	if wave_num == 2:
		return ["raider", "archer", "mage"]
	if wave_num == 3:
		return ["paladin", "archer", "mage"]
	var count := mini(6, wave_num)
	var roster: Array[String] = ["paladin", "blackguard", "archer", "mage"]
	var pool := ["raider", "paladin", "blackguard", "archer", "mage"]
	while roster.size() < count:
		roster.append(pool[randi() % pool.size()])
	return roster


func _start_next_wave() -> void:
	current_wave += 1
	var roster := _get_wave_roster(current_wave)
	var player := get_tree().get_first_node_in_group("player") as Node3D

	var candidates: Array[Vector3] = []
	for pt in SPAWN_POINTS:
		if player == null or player.global_position.distance_to(pt) >= 6.0:
			candidates.append(pt)
	if candidates.is_empty():
		candidates = SPAWN_POINTS.duplicate()

	_pending_spawns.clear()
	for i in range(roster.size()):
		var arch := roster[i]
		var spawn_pos: Vector3 = candidates[i % candidates.size()]
		spawn_pos.x += randf_range(-0.6, 0.6)
		spawn_pos.z += randf_range(-0.6, 0.6)
		_pending_spawns.append({"archetype": arch, "pos": spawn_pos})

	if not _pending_spawns.is_empty():
		_spawn_one_pending_enemy()
		_stagger_timer = SPAWN_STAGGER_SEC if not _pending_spawns.is_empty() else 0.0

	wave_updated.emit(current_wave, _active_enemies.size() + _pending_spawns.size(), "")


func _spawn_one_pending_enemy() -> void:
	if _pending_spawns.is_empty():
		return
	var entry: Dictionary = _pending_spawns.pop_front()
	var enemy := ENEMY_SCENE.instantiate()
	enemy.set("archetype_id", String(entry["archetype"]))
	get_parent().add_child(enemy)
	(enemy as Node3D).global_position = entry["pos"] as Vector3
	enemy.died.connect(_on_enemy_died)
	if enemy.has_method("play_spawn_emergence"):
		enemy.play_spawn_emergence(0.0)
	_active_enemies.append(enemy)


func _on_enemy_died(enemy: Node3D, armor_set_id: String, drop_pos: Vector3) -> void:
	_active_enemies.erase(enemy)

	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_focus"):
		player.add_focus(25.0)

	var should_drop := (not _first_kill_done) or (randf() <= loot_drop_chance)
	_first_kill_done = true
	if should_drop:
		_spawn_loot(armor_set_id, drop_pos)
		var weapon_id: String = ARCHETYPE_WEAPONS.get(armor_set_id, "")
		if weapon_id != "":
			_spawn_weapon_loot(weapon_id, drop_pos + Vector3(-0.75, 0.0, 0.35))
		var shield_id: String = ARCHETYPE_SHIELDS.get(armor_set_id, "")
		if shield_id != "":
			_spawn_weapon_loot(shield_id, drop_pos + Vector3(0.75, 0.0, -0.45))

	var heart_chance: float = heart_drop_base_chance
	if player != null and int(player.get("health")) < int(float(player.get("max_health")) * 0.6):
		heart_chance = heart_drop_low_hp_chance
	if randf() <= heart_chance:
		var heart_offset: Vector3 = Vector3(0.75, 0.0, 0.25) if should_drop else Vector3.ZERO
		_spawn_heart(drop_pos + heart_offset)

	var remaining: int = _active_enemies.size() + _pending_spawns.size()
	if remaining == 0:
		if player != null and player.has_method("heal"):
			player.heal(25)
		_schedule_next_wave(between_wave_delay)
	else:
		wave_updated.emit(current_wave, remaining, "")


func _spawn_heart(drop_pos: Vector3) -> void:
	var existing: Array[Node] = get_tree().get_nodes_in_group("health_hearts")
	if existing.size() >= max_ground_hearts:
		var oldest := existing[0]
		if is_instance_valid(oldest):
			oldest.queue_free()

	var heart := HEART_SCENE.instantiate() as Node3D
	get_parent().add_child(heart)
	heart.global_position = Vector3(drop_pos.x, maxf(0.0, drop_pos.y), drop_pos.z)


func _spawn_loot(armor_set_id: String, drop_pos: Vector3) -> void:
	var valid_loot: Array[Node] = []
	for item in _ground_loot:
		if is_instance_valid(item) and not item.is_queued_for_deletion():
			valid_loot.append(item)
	_ground_loot = valid_loot

	var player := get_tree().get_first_node_in_group("player")
	while _ground_loot.size() >= max_ground_loot:
		var oldest := _ground_loot.pop_front() as Node
		if is_instance_valid(oldest):
			if oldest.is_in_group("loot_drops"):
				oldest.remove_from_group("loot_drops")
			if player != null and player.has_method("unregister_interactable"):
				player.unregister_interactable(oldest)
			oldest.queue_free()

	var loot := LOOT_SCENE.instantiate() as Node3D
	loot.set("armor_set_id", armor_set_id)
	get_parent().add_child(loot)
	loot.global_position = Vector3(drop_pos.x, maxf(0.0, drop_pos.y), drop_pos.z)
	_ground_loot.append(loot)


func _spawn_weapon_loot(weapon_id: String, drop_pos: Vector3) -> void:
	var loot := WEAPON_LOOT_SCENE.instantiate() as Node3D
	loot.set("item_id", weapon_id)
	get_parent().add_child(loot)
	loot.global_position = Vector3(drop_pos.x, maxf(0.0, drop_pos.y), drop_pos.z)
	_ground_loot.append(loot)


func reset_waves() -> void:
	for p in get_tree().get_nodes_in_group("enemy_projectiles"):
		if is_instance_valid(p):
			p.queue_free()
	for e in _active_enemies:
		if is_instance_valid(e):
			e.queue_free()
	_pending_spawns.clear()
	_stagger_timer = 0.0
	_active_enemies.clear()
	current_wave = 0
	_schedule_next_wave(first_wave_delay)
