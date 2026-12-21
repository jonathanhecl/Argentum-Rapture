class_name WorldRegionConfig
extends Resource
## Configuration resource describing an open-world region and its chunk streaming grid.

@export var region_id: String = "overworld"
@export var region_name: String = "Tierras de Argentum"
@export var chunk_size: float = 128.0
@export var load_radius_chunks: int = 2
@export var unload_radius_chunks: int = 3
@export var initial_ready_radius: int = 1
@export var chunk_scene_template: String = "res://scenes/world/chunks/chunk_%d_%d.tscn"
@export var spawn_position: Vector3 = Vector3.ZERO
