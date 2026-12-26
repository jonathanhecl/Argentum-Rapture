extends Node3D
## Spinning lootable armor drop that players can inspect and equip with E.

const INTERACT_HIGHLIGHT_SHADER: Shader = preload("res://assets/shaders/interact_highlight.gdshader")
const SET_SCENES := {
	"knight": preload("res://assets/models/armor_sets/armor_knight.glb"),
	"raider": preload("res://assets/models/armor_sets/armor_raider.glb"),
	"blackguard": preload("res://assets/models/armor_sets/armor_blackguard.glb"),
	"paladin": preload("res://assets/models/armor_sets/armor_paladin.glb"),
	"hunter": preload("res://assets/models/armor_sets/armor_hunter.glb"),
	"mage": preload("res://assets/models/armor_sets/armor_mage.glb"),
}
const SET_CONFIG := {
	"knight": {
		"name": "Knight Armor",
		"scene": "res://assets/models/armor_sets/armor_knight.glb",
	},
	"raider": {
		"name": "Raider Armor",
		"scene": "res://assets/models/armor_sets/armor_raider.glb",
	},
	"blackguard": {
		"name": "Blackguard Armor",
		"scene": "res://assets/models/armor_sets/armor_blackguard.glb",
	},
	"paladin": {
		"name": "Paladin Armor",
		"scene": "res://assets/models/armor_sets/armor_paladin.glb",
	},
	"hunter": {
		"name": "Hunter Outfit",
		"scene": "res://assets/models/armor_sets/armor_hunter.glb",
	},
	"mage": {
		"name": "Mage Robes",
		"scene": "res://assets/models/armor_sets/armor_mage.glb",
	},
}

@export var armor_set_id: String = "raider"
@export var spin_speed: float = 1.45
@export var bob_amplitude: float = 0.08
@export var bob_speed: float = 2.4

var is_highlighted: bool = false
var _time: float = 0.0
var _display_name: String = "Raider Armor"
var _overlay_mat: ShaderMaterial = null
var _loot_meshes: Array[MeshInstance3D] = []

@onready var _visual_pivot: Node3D = $VisualPivot
@onready var _highlight_ring: MeshInstance3D = $HighlightRing
@onready var _interact_area: Area3D = $InteractArea


func _ready() -> void:
	if _visual_pivot != null:
		_visual_pivot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if INTERACT_HIGHLIGHT_SHADER != null:
		_overlay_mat = ShaderMaterial.new()
		_overlay_mat.shader = INTERACT_HIGHLIGHT_SHADER

	if _highlight_ring != null:
		_highlight_ring.visible = false

	if _interact_area != null:
		_interact_area.body_entered.connect(_on_body_entered)
		_interact_area.body_exited.connect(_on_body_exited)

	setup(armor_set_id)


func setup(set_id: String) -> void:
	armor_set_id = set_id if SET_CONFIG.has(set_id) else "raider"
	var cfg: Dictionary = SET_CONFIG[armor_set_id]
	_display_name = cfg["name"]

	if _visual_pivot == null:
		return
	for child in _visual_pivot.get_children():
		child.queue_free()
	_loot_meshes.clear()

	var ps: PackedScene = SET_SCENES.get(armor_set_id, null) as PackedScene
	if ps != null:
		var model := ps.instantiate() as Node3D
		model.scale = Vector3(0.54, 0.54, 0.54)
		model.position = Vector3(0.0, 0.05, 0.0)
		_visual_pivot.add_child(model)
		_collect_meshes(model)


func _collect_meshes(root: Node) -> void:
	if root == null:
		return
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.lod_bias = 0.45
		_loot_meshes.append(mi)
	for c in root.get_children():
		_collect_meshes(c)


func _process(delta: float) -> void:
	_time += delta
	if _visual_pivot != null:
		_visual_pivot.rotation.y += spin_speed * delta
		_visual_pivot.position.y = 0.16 + sin(_time * bob_speed) * bob_amplitude


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player") and body.has_method("register_interactable"):
		body.register_interactable(self)


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group("player") and body.has_method("unregister_interactable"):
		body.unregister_interactable(self)


func set_highlighted(active: bool) -> void:
	is_highlighted = active
	if _highlight_ring != null:
		_highlight_ring.visible = active
	var overlay: Material = _overlay_mat if active else null
	for m in _loot_meshes:
		if is_instance_valid(m):
			m.material_overlay = overlay


func get_key_label() -> String:
	return "E"


func get_prompt_text() -> String:
	return "Equip " + _display_name


func get_prompt_text_for(actor: Node3D) -> String:
	if actor != null and actor.has_method("can_equip_armor") and not actor.can_equip_armor(armor_set_id):
		var req_cls: String = actor.get_required_class_label_for_armor(armor_set_id) if actor.has_method("get_required_class_label_for_armor") else "Warrior"
		return "%s Only (%s)" % [req_cls, _display_name]
	return "Equip " + _display_name


func get_interaction_priority() -> int:
	return 0


func get_interaction_position() -> Vector3:
	return global_position


func interact(actor: Node3D) -> void:
	if actor != null and actor.has_method("equip_armor_set"):
		var equipped: bool = bool(actor.equip_armor_set(armor_set_id, true))
		if not equipped:
			return
	if actor != null and actor.has_method("unregister_interactable"):
		actor.unregister_interactable(self)
	queue_free()
