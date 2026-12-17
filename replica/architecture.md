# Architecture: Kapibara Dig (original first-person 3D digging game, Godot 4 + Blender)

> **v2 (3D, current).** The game is first-person 3D. What changed from the v1 plan below:
>
> | v1 (2D) | v2 (3D) |
> | --- | --- |
> | `WorldGrid` 40 x 410 tiles, TileMapLayer | `VoxelGrid` (`scripts/voxel_grid.gd`): 16 x 16 columns x 400 m deep, cell (x, r, z), r = depth |
> | `world.gd` + `capybara.gd` (side view) | `world3d.gd`: 8x8x8 chunk meshes (SurfaceTool, atlas UVs, face shading), water meshes, crack overlay, depth lighting and fog; `player3d.gd`: box-vs-voxel first-person controller, mouse/gamepad look, DDA raycast to dig (reach 3.2 m) and plug |
> | procedural sprites | Blender models built by script (`tools/blender/build_models.py` → `assets/models/*.glb`): animated paws (idle/walk/dig/swim), capybara (idle/soak), heron, kingfisher, monkey, turtle, duckling, stall, perch, bath (3 stages), tree, reeds, sign, fence, rock |
> | `surface_decor.gd` | `hub3d.gd`: lawn, river, stall, perch, bath that grows, fence, steam |
> | drawn title/ending | `showcase3d.gd`: a SubViewport 3D stage (day riverbank / night bath) |
> | save v2 (Vector2 player) | save v3: Vector3 position + yaw; v2 saves keep all progress and get a fresh 3D plot |
>
> Controls: WASD move, mouse look, Space jump/climb/swim up, C/Shift dive, left click or J dig, right click or F plug, E use, R rope, Tab journal, Esc pause. Gamepad supported.
> Rebuild the models with `blender -b -P tools/blender/build_models.py -- assets/models`.


Reads `recon.md` and `features.csv`. This is an offline, single-player
desktop game, so the skill's web-app steps are adapted:

| web-app step | here |
| --- | --- |
| database schema (SQL) | data definitions as Godot Resources, plus one versioned save file (`save-schema.json`) |
| API routes | autoload singletons, scenes and a signal bus |
| webhooks / jobs | none. In-game timers only. |
| auth / payments / email | none. Selling happens on the store (itch.io or Steam), not in the game. |

## Stack

| layer | choice | why |
| --- | --- | --- |
| engine | Godot 4, latest stable 4.x | free, small, very good 2D, exports to Linux/Windows/macOS. Not installed on this machine yet. |
| language | GDScript with static types (`var x: int`) | built in, fast to iterate. Typed code catches errors early and runs faster. |
| world | `TileMapLayer` nodes: terrain, water, decor | made for grid worlds. Changing a cell updates collision automatically. |
| player physics | `CharacterBody2D` + `move_and_slide` | simple, predictable platformer control. No rigid-body surprises. |
| content data | custom `Resource` classes saved as `.tres` in `data/` | balance numbers can be edited in the Inspector without touching code |
| save | JSON in `user://saves/slot_N.json`, with a version number | readable, easy to diff and to migrate |
| settings | `ConfigFile` in `user://settings.cfg` | built in, kept apart from the saves |
| localisation | Godot CSV translations (`es`, `en`) | built in. Text is written with `tr("KEY")` from the start. |
| audio | `AudioStreamPlayer` + buses (Master / Music / SFX / Ambience) | the volume sliders map directly to the buses |
| rendering | 640×360 base viewport, stretch mode `viewport`, integer scale | crisp pixel art at 720p/1080p/1440p/4K |
| version control | git (+ Git LFS if art and audio get big) | the folder is not a repository yet |
| distribution | itch.io via `butler` first. Steam via GodotSteam later. | itch needs no fee. Steam is a later choice (and $100, which is your call). |

One project. No servers, no network, no third-party plugins at the start.

## Project layout

```
project.godot
autoload/      events.gd  game_state.gd  save_manager.gd  audio.gd  settings.gd
data/          tiles/*.tres  finds/*.tres  upgrades/*.tres  riders/*.tres  layers/*.tres
scripts/defs/  tile_def.gd  find_def.gd  upgrade_def.gd  rider_def.gd  layer_def.gd
scenes/
  ui/          title.tscn(S01) slots.tscn(S02) settings.tscn(S03) pause.tscn(S07)
               stall.tscn(S06) perch.tscn(S08) journal.tscn(S09) hud.tscn toast.tscn
  world/       world.tscn (S04 surface + S05 dig: one continuous scene)
               capybara.tscn  water_sim.gd  terrain_gen.gd  interactable.tscn
  ending/      ending.tscn(S10)
assets/        art/ audio/ fonts/   (all original or openly licensed)
i18n/          strings.csv
tests/         GUT or plain headless test scripts
tools/         balance_sim.gd (runs the economy headless)
```

S04 and S05 are **one scene**. The surface is just the top rows of the
world, so walking into the shaft needs no loading screen. That's better
than the original's separate spaces and simpler to build.

## Data definitions (the "schema")

Content as Resources. Fields are typed, and every reference uses an `id: StringName`.

```gdscript
class_name TileDef extends Resource
@export var id: StringName              # &"mud", &"clay", &"bedrock_warm"
@export var atlas_coords: Vector2i
@export var hardness: float = 1.0       # hits = ceil(hardness / dig_power)
@export var min_tool_tier: int = 0      # the depth gate
@export var drops: Array[DropEntry]     # find_id, chance 0..1
@export var loose: bool = false         # can cave in
@export var water_pocket: bool = false  # releases water when broken

class_name FindDef extends Resource
@export var id: StringName
@export var name_key: String            # tr() key
@export var rarity: int                 # 0 common .. 3 legendary (check 0..3)
@export var yuzu_value: int             # integer, >= 0
@export var weight: int = 1             # bag slots used
@export var journal_key: String

class_name UpgradeDef extends Resource
@export var id: StringName
@export_enum("dig_power","bag","stamina","light","rope","rider_seat") var kind: String
@export var tiers: Array[UpgradeTier]   # cost (int yuzu), value (float)

class_name RiderDef extends Resource
@export var id: StringName              # &"kingfisher", &"orange_monkey", &"turtle", &"duckling"
@export_enum("spot","carry","shield","float") var perk: String
@export var perk_value: float
@export var unlock_depth: int           # tiles
@export var recruit_cost: int           # yuzu

class_name LayerDef extends Resource
@export var id: StringName
@export var depth_start: int
@export var depth_end: int              # check: end > start, no overlaps (validated at boot)
@export var tile_weights: Dictionary    # tile_id -> weight
@export var water_pocket_rate: float
@export var music: AudioStream
@export var ambient_color: Color
```

**Save file.** See `save-schema.json` (JSON Schema, draft 2020-12). In short:

```json
{ "version": 1, "slot": 1, "created_at": "UTC ISO", "updated_at": "UTC ISO",
  "playtime_s": 0, "seed": 12345, "depth_record": 0, "yuzu": 0,
  "bag": [{"id": "clay_shard", "n": 3}], "upgrades": {"dig_power": 0},
  "riders_owned": [], "riders_seated": [], "journal": [], "bath_stage": 0,
  "dug": "base64 of a packed bitset", "water": "base64 of water cells (optional)",
  "player": {"x": 0, "y": 0}, "finished": false }
```

Constraints, checked when a save is loaded (this is the game's version of database constraints):
- `riders_seated` is a subset of `riders_owned`, and `len(seated) <= seats` (1, or 2 with the upgrade).
- Every bag entry and journal id exists in `data/`. Unknown ids are dropped with a warning, never a crash.
- `yuzu >= 0`. Bag weight is at most bag capacity (anything over goes back into the world near the player).
- The world is regenerated from `seed`. Only **what changed** is saved (which tiles were dug, plus water), never the whole map.
- Older `version` numbers go through `SaveManager.migrate(dict)` step by step (v1 to v2 to v3...).
- Writes are atomic: write `slot_N.json.tmp`, then rename. The previous file is kept as `.bak`.

## Runtime structure (the "API")

**Autoloads**

| singleton | does | used by | flow |
| --- | --- | --- | --- |
| `Events` | the signal bus: `find_collected(id)`, `bag_changed`, `yuzu_changed`, `depth_changed(d)`, `layer_entered(id)`, `flood_started(cell)`, `surfaced`, `upgrade_bought(id,tier)`, `rider_seated(id)`, `spring_reached` | everything | all |
| `GameState` | the live run: yuzu, bag, upgrades, riders, journal. `can_afford()`, `buy_upgrade()`, `sell_all()`, `add_find()`, `seat_rider()` | world, UI | F02 F03 F04 |
| `SaveManager` | `list_slots()`, `load(slot)`, `save(slot)`, `delete(slot)`, `migrate()`, autosave on `Events.surfaced` | S02, S07 | F07 |
| `Settings` | volume, window mode, resolution, key binds, language. Saved to its own file. | S03 | — |
| `Audio` | music crossfades on `layer_entered`, SFX pool | world | — |

**World scene pieces**

| node / script | does | flow |
| --- | --- | --- |
| `TerrainGen` | `generate(seed, rows)` fills rows from `LayerDef` weights. Chunks of 32 rows are generated just in time, ahead of the player. | F02 |
| `Capybara` | moves (walk, climb shaft walls, fall, swim). `dig(dir)` → `World.damage_cell(cell, power)`. Stamina use. | F01 F02 |
| `World` | `damage_cell` → tile cracking → `break_cell` → rolls drops, marks the cell in the `dug` bitset, triggers water or cave-in | F02 F05 |
| `WaterSim` | cellular water on its own `TileMapLayer`. Ticks 10×/s **only within ±40 rows of the player**. Clay plug = place a solid cell. | F05 |
| `CaveIn` | a loose tile above an empty cell → wobble 1 s → falls. The turtle perk cancels damage. | F02 |
| `Interactable` (stall, perch, bath site, shaft) | shows the prompt and opens the S06 / S08 overlays | F03 F04 |
| `HUD` | listens to `Events` and never polls | all |

No background jobs. Timers: autosave on surfacing, plus a safety autosave every 5 minutes.

## The parts that bite

- **Tile performance at depth.** Generate in 32-row chunks and free chunks far above the player from the scene (they live in the bitset). Profile with 1,000+ rows before adding art.
- **Water simulation.** It is the riskiest system. Keep it a simple cellular model (fall, then spread sideways), limit it to the active area, and settle and freeze it when the player leaves. Prototype it alone in milestone 3 before tying it to anything.
- **Character physics on a changing grid.** Collision updates when a cell changes. The danger is getting stuck when a tile falls into the player, so push the player out in a safe direction.
- **Frame-rate independence.** All movement uses `delta`. Water and cave-ins run on fixed ticks, not per frame.
- **Save versioning.** `version` from day one, a migration function, atomic writes with a `.bak`. A corrupt save shows a message and offers the backup. It never crashes.
- **Economy balance.** `tools/balance_sim.gd` simulates trips headless (finds per trip × values against upgrade costs). Target 1–3 hours to the spring, with no grinding wall. All numbers live in `.tres`, none in code.
- **Pixel-art scaling.** Integer scale with letterboxing. Test at 1366×768 and on an ultrawide.
- **Input.** Everything goes through the InputMap so rebinding works. Gamepad from milestone 2.
- **Localisation.** No hard-coded UI strings. `tr()` everywhere from the first screen, `es` and `en`.
- **Determinism.** Same seed gives the same world. It uses `RandomNumberGenerator` seeded per chunk (`seed ^ chunk_index`), never the global `randi()`.
- Not applicable: time zones, webhooks, rate limits, multi-tenancy, GDPR (no data leaves the machine).

## Build order

1. **Vertical slice (ugly, about 1 week).** S04/S05 world with mud and clay only, a capybara that walks and digs, finds dropping into the bag with a limit, walking up to a placeholder stall (S06) to sell all and buy one `dig_power` upgrade, and a HUD. No menus, no saves.
   Data: TileDef, FindDef, UpgradeDef. Autoloads: Events, GameState.
   Proves the loop is fun before any art.
2. **Must-haves.**
   - Depth layers ×7 + tool-tier gate (LayerDef, TerrainGen chunks)
   - all upgrades (bag, stamina, light)
   - Title S01, Pause S07, Settings S03 (volume, resolution, fullscreen)
   - SaveManager with autosave on surfacing, one slot
   - Warm spring + ending S10
   - `balance_sim.gd` and a first balance pass
3. **Should-haves.**
   - WaterSim prototyped alone, then flooding, swimming and clay plugs (F05)
   - Riders: RiderDef, perch S08, the four perks (F04)
   - cave-ins
   - journal S09
   - three save slots S02
   - key rebinding and gamepad
   - music and ambience per layer
4. **Could-haves.** Bath site in stages and post-game visitors, rare finds with lore, day/night tint, ES/EN, second rider seat, stats screen.
5. **Fixes from `/replica-entrepreneur`.** It can still run on the genre's public reviews to find what players dislike (for example "too short", "grindy").
6. **Later, your choice.** Steam: Steamworks account, GodotSteam, achievements, cloud saves.

Milestone 1 → features.csv rows 2–6, 8–11. Milestone 2 → the rest of the musts.
