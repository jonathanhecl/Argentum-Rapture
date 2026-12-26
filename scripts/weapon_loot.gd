extends Node3D
## Spinning standalone weapon or shield loot pickup that equips independently from armor/outfits.

const INTERACT_HIGHLIGHT_SHADER: Shader = preload("res://assets/shaders/interact_highlight.gdshader")
const ITEM_SCENES := {
	"sword": preload("res://assets/models/weapons/weapon_sword.glb"),
	"battle_axe": preload("res://assets/models/weapons/weapon_battle_axe.glb"),
	"greatsword": preload("res://assets/models/weapons/weapon_greatsword.glb"),
	"warhammer": preload("res://assets/models/weapons/weapon_warhammer.glb"),
	"bow": preload("res://assets/models/weapons/weapon_bow.glb"),
	"mage_staff": preload("res://assets/models/weapons/weapon_mage_staff.glb"),
	"knight_shield": preload("res://assets/models/weapons/shield_knight.glb"),
	"round_shield": preload("res://assets/models/weapons/shield_round.glb"),
	"kite_shield": preload("res://assets/models/weapons/shield_kite.glb"),
	"tower_shield": preload("res://assets/models/weapons/shield_tower.glb"),
}
const ITEM_CONFIG := {
	"sword": {
		"name": "Knight Sword",
		"scene": "res://assets/models/weapons/weapon_sword.glb",
		"slot": "weapon",
	},
	"battle_axe": {
		"name": "Battle Axe",
		"scene": "res://assets/models/weapons/weapon_battle_axe.glb",
		"slot": "weapon",
	},
	"greatsword": {
		"name": "Greatsword",
		"scene": "res://assets/models/weapons/weapon_greatsword.glb",
		"slot": "weapon",
	},
	"warhammer": {
		"name": "Warhammer",
		"scene": "res://assets/models/weapons/weapon_warhammer.glb",
		"slot": "weapon",
	},
	"bow": {
		"name": "Hunter Bow",
		"scene": "res://assets/models/weapons/weapon_bow.glb",
		"slot": "weapon",
	},
	"mage_staff": {
		"name": "Mage Staff",
		"scene": "res://assets/models/weapons/weapon_mage_staff.glb",
		"slot": "weapon",
	},
	"knight_shield": {
		"name": "Heater Shield",
		"scene": "res://assets/models/weapons/shield_knight.glb",
		"slot": "shield",
	},
	"round_shield": {
		"name": "Round Shield",
		"scene": "res://assets/models/weapons/shield_round.glb",
		"slot": "shield",
	},
	"kite_shield": {
		"name": "Kite Shield",
		"scene": "res://assets/models/weapons/shield_kite.glb",
		"slot": "shield",
	},
	"tower_shield": {
		"name": "Tower Shield",
		"scene": "res://assets/models/weapons/shield_tower.glb",
		"slot": "shield",
	},
}

@export var item_id: String = "bow"
@export var spin_speed: float = 1.55
@export var bob_amplitude: float = 0.08
@export var bob_speed: float = 2.5

var is_highlighted: bool = false
var _time: float = 0.0
var _display_name: String = "Hunter Bow"
var _slot: String = "weapon"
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

	setup(item_id)


func setup(target_id: String) -> void:
	item_id = target_id if ITEM_CONFIG.has(target_id) else "bow"
	var cfg: Dictionary = ITEM_CONFIG[item_id]
	_display_name = cfg["name"]
	_slot = cfg["slot"]

	if _visual_pivot == null:
		return
	for child in _visual_pivot.get_children():
		child.queue_free()
	_loot_meshes.clear()

	var ps: PackedScene = ITEM_SCENES.get(item_id, null) as PackedScene
	if ps != null:
		var model := ps.instantiate() as Node3D
		model.scale = Vector3(0.85, 0.85, 0.85)
		model.position = Vector3(0.0, 0.0, 0.0)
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
		_visual_pivot.position.y = 0.72 + sin(_time * bob_speed) * bob_amplitude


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
	if actor != null:
		if _slot == "shield" and actor.has_method("can_equip_shield") and not actor.can_equip_shield(item_id):
			var req_cls: String = actor.get_required_class_label_for_shield(item_id) if actor.has_method("get_required_class_label_for_shield") else "Warrior"
			return "%s Only (%s)" % [req_cls, _display_name]
		if _slot == "weapon" and actor.has_method("can_equip_weapon") and not actor.can_equip_weapon(item_id):
			var req_w: String = actor.get_required_class_label_for_weapon(item_id) if actor.has_method("get_required_class_label_for_weapon") else "Warrior"
			return "%s Only (%s)" % [req_w, _display_name]
	return "Equip " + _display_name


func get_interaction_priority() -> int:
	return 0


func get_interaction_position() -> Vector3:
	return global_position


func interact(actor: Node3D) -> void:
	if actor != null:
		var equipped := false
		if _slot == "shield" and actor.has_method("equip_shield"):
			equipped = bool(actor.equip_shield(item_id, true))
		elif actor.has_method("equip_weapon"):
			equipped = bool(actor.equip_weapon(item_id, true))
		if not equipped:
			return
		if actor.has_method("unregister_interactable"):
			actor.unregister_interactable(self)
	queue_free()
