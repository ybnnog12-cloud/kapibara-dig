# Kapibara Dig: guía del proyecto para asistentes de IA

Juego **3D incremental en primera persona**: Kapi, una capibara, cava hacia abajo por capas de terreno destructible,
vende hallazgos, compra mejoras y sigue una historia de 3 actos hasta un manantial a 388 m.
Hecho con **Godot 4.8** (GDScript) y **Blender 5.3** (modelos generados por script). Versión actual: 2.6.
La dueña del proyecto habla español: responde en español.

## Cómo ejecutar y probar

Godot y Blender están instalados en carpetas del usuario (no en el PATH):

```bash
G=~/.local/opt/godot/godot
$G --path .                                          # jugar
$G --headless --path . res://tests/tests.tscn        # pruebas: deben salir "225 passed, 0 failed" o más
$G --headless --path . --quit 2>&1 | grep ERROR      # comprobar que todo compila (sin salida = bien)
$G --headless --path . --import                      # reimportar tras añadir assets o un class_name nuevo
DISPLAY=:0 $G --path . -- --shots=/tmp/tour          # recorrido automático que guarda 22 capturas
DISPLAY=:0 $G --path . -- --perf                     # medir FPS
```

Prueba de red (dos procesos):

```bash
($G --headless --path . -- --nettest=host > nh.log &); sleep 1; $G --headless --path . -- --nettest=join > nj.log
```

Después de **cualquier** cambio: ejecuta las pruebas y, si tocas gráficos, `--perf`.
El ordenador de la dueña es modesto (Intel UHD 600): unos 20 FPS en calidad media. No subas el coste gráfico sin medirlo.

## Estructura

| Carpeta / archivo | Qué hay |
| --- | --- |
| `main.gd`, `main.tscn` | Escena raíz: cambia entre pantallas (título, ranuras, mundo, menús) y lee argumentos `--shots`, `--perf`, etc. |
| `autoload/` | Singletons: `Events` (señales), `I18n` (textos es/en), `Content` (datos: capas, mejoras, historia), `Settings`, `GameState` (progreso), `SaveManager`, `Audio` (sonido sintetizado), `Net` (multijugador ENet) |
| `scripts/world3d.gd` | Mundo jugable: malla suave del terreno (surface nets por chunks), cavar, agua, efectos |
| `scripts/voxel_grid.gd` | La cuadrícula de celdas del terreno (`is_solid`, `break_cell`, ...) |
| `scripts/player3d.gd` | Capibara en primera persona: movimiento, colisión con el terreno suave, cámara, cavar |
| `scripts/paws_rig.gd` | Animación procedimental de las patas (hueso a hueso) |
| `scripts/hub3d.gd` | Jardín de la superficie, modelos y puesto de la garza |
| `scripts/remote_player.gd` | Avatar de otras jugadoras en red |
| `ui/` | Pantallas e interfaz. `ui_kit.gd` = tema y componentes comunes (botones, modales, fuentes); `hud.gd` = HUD |
| `shaders/` | Terreno (triplanar), agua, hierba, pelo (fur shells), postproceso |
| `assets/` | Modelos `.glb`, texturas, iconos, fuentes Noto (OFL) |
| `tools/blender/build_models.py` | Genera todos los modelos: `~/.local/opt/blender/blender -b --factory-startup -P tools/blender/build_models.py -- assets/models [nombres]` |
| `tools/textures/bake_textures.py` | Genera las texturas del terreno (numpy; tarda ~3,5 min) |
| `tests/run_tests.gd` | Todas las pruebas automáticas |
| `replica/` | Investigación de diseño (no es código del juego) |

## Reglas y trampas conocidas

- GDScript con tipos: si el tipo no se puede inferir, decláralo (`var d: float = ...`), o el proyecto no compila.
- Las pantallas son `Control` simples: usa `set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)` (no solo `set_anchors_preset`), o se quedan pegadas arriba a la izquierda.
- Dentro de `UiKit` llama a `UiKit.wrap(...)`, no a `wrap(...)` (choca con la función global).
- Textos visibles: siempre con clave en `autoload/i18n.gd` (`"CLAVE": ["español", "english"]`) y `tr("CLAVE")`.
- El terreno se dibuja suave pero se guarda en celdas de 1 m; la colisión del jugador usa el mismo campo suave (`player3d._overlaps`).
- La historia, los nombres y el arte son originales: no copies juegos existentes.
- No subas `build/` a git (los zip superan el límite de 100 MB de GitHub).

## Exportar

```bash
$G --headless --path . --export-pack "Linux" build/KapibaraDig-linux/kapibara-dig.pck
```

El mismo `.pck` sirve para Windows: se copia junto a `kapibara-dig.exe` en `build/KapibaraDig-windows/`.
