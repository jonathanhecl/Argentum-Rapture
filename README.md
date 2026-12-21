# Argentum Rapture

Proyecto 3D en **Godot 4.7** (`Forward Plus` + `Jolt Physics`) con assets, escenarios, shaders, audio y scripts de generación procedural con Blender y Python.

- **Escena principal:** `res://scenes/ui/title_screen.tscn` (pantalla de bienvenida que transiciona vía `SceneLoader` y `res://scenes/ui/loading_screen.tscn` hacia `res://scenes/world/medieval_world.tscn`)
- **Motor:** Godot 4.7 (`project.godot` en la raíz del repositorio)

## Estructura del repositorio

| Ruta | Contenido |
| --- | --- |
| `project.godot` | Configuración principal del proyecto Godot |
| `assets/` | Recursos importados por Godot: `audio/`, `models/` (GLB), `shaders/` (`.gdshader`), `textures/` |
| `scenes/` | Escenas `.tscn` organizadas por categoría (`ambient/`, `assets/`, `effects/`, `enemies/`, `items/`, `player/`, `ui/`, `world/`) |
| `scripts/` | Scripts GDScript (`.gd`) y sus `.uid`, incluyendo `core/` (`SceneLoader`), `ui/` (título y pantalla de carga) y `world/` (`WorldRegionConfig`, `WorldStreamer`) |
| `addons/godot_ai/` | Plugin de integración Godot AI habilitado en el editor |
| `art/` | Archivos fuente de arte (ignorado por Godot vía `.gdignore`): `blender/` (`.blend`) y `previews/` (renders de verificación `.png`) |
| `tools/` | Scripts de pipeline y generación (ignorado por Godot vía `.gdignore`): `blender/` (construcción y exportación) y `generators/` (texturas y audio) |

## Abrir en Godot

1. Abrir **Godot 4.7**.
2. Importar o abrir el archivo `project.godot` en la raíz de este repositorio.
3. Esperar a que finalice la importación inicial (la caché `.godot/` se genera localmente y está ignorada por Git).

## Pipeline de assets (`tools/`)

Todos los scripts en `tools/` usan rutas relativas a la raíz del repositorio.

- **Generadores de texturas y audio (`tools/generators/`):**
  ```bash
  python3 tools/generators/generate_textures.py
  python3 tools/generators/generate_audio.py
  ```
  También están disponibles los generadores específicos (`generate_cascade_fountain_textures.py`, `generate_fountain_textures.py`, `generate_majora_sun_textures.py`, `generate_pigeon_textures.py`, `generate_water_fountain_textures.py`).

- **Construcción y exportación en Blender (`tools/blender/`):**
  ```bash
  blender --background --python tools/blender/build_modular_knight.py
  blender --background art/blender/modular_knight.blend --python tools/blender/export_blender_to_godot.py
  ```
  Los demás scripts (`build_apocalipsis_vfx.py`, `build_cascade_fountain.py`, `build_fountain.py`, `build_majora_sun.py`, `build_pigeon.py`, `build_water_fountain.py`) guardan los `.blend` en `art/blender/`, los previews en `art/previews/` y exportan los `.glb` directamente a `assets/models/`.
