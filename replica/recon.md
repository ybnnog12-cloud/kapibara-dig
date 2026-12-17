# Recon map: capybara digging game (desktop, Godot 4)

> Updated: the game is now **first-person 3D** (voxel plot + Blender models), as the reference genre is. Screens, flows and the data model below still hold; see architecture.md (v2 table) for the 3D structure.

Scope: an **original** game in the dig → sell → upgrade → dig deeper genre.
This is not a rebuild of the reference game. Its name, story, secret and
ending, art, audio, upgrade list, numbers and first-person voxel look stay
out. Only the genre-level loop carries over.
For: the user's own game project (*juego kapibara*), possibly to sell on itch.io or Steam later.
Date: 2026-12-17
Working title: **Kapibara Dig** (placeholder; `/replica-brand` names it later)

## Sources

| # | source | URL | notes |
| --- | --- | --- | --- |
| 1 | Steam store page (reference game) | https://store.steampowered.com/app/3244220/A_Game_About_Digging_A_Hole/ | Used for genre-level facts only: dig in your garden, sell what you find, buy upgrades, dig deeper toward a secret. It is short (1–2 h) with a handful of upgrades and a set ending. It sells for 4,99 EUR and is rated Very Positive (90% of ~11.6k reviews), with recent reviews Mixed. |
| 2 | Genre knowledge (incremental mining games in general) | n/a | Shared patterns: a depth gate, tool tiers, an ore value curve, a sell point at the surface, and a carry limit that forces trips back up. |

No other sources were read, the game was not played, and no files from it were opened.

## Concept (original)

A capybara wants to find the warm spring that the old riverbank stories talk
about. Behind its burrow by the river it digs **down through layers of a
wetland cross-section**: mud, clay, roots, gravel, fossil beds, an
underground river, then bedrock warm with steam.

The game shows the dig **from the side, in 2D**, like an ant farm. That is
deliberately not first-person, so it looks and plays nothing like the
reference game.

What makes it different:
- **Head-riders.** Animal friends sit on the capybara's head, and each one gives a perk. A kingfisher spots buried items, an orange monkey carries extra, a turtle shields you from cave-ins, and a duckling floats you up through flooded shafts. You can only seat one or two at a time, so choosing them is a decision.
- **Water.** If you break into a water pocket, the shaft floods. Capybaras swim well, so water is both a hazard and a fast way back up. Blocking or draining water with clay plugs is a puzzle.
- **Yuzu economy.** You trade finds at the riverside stall for yuzu fruit, which is the currency. Upgrades and new friends cost yuzu.
- **Goal.** Open the warm spring and turn the burrow into a hot-spring bath that the animals come to visit. The cozy ending is a populated spa, not a mystery reveal.

## Core loop

Dig down → collect finds until your carry limit is full → climb or swim back
up → trade at the stall for yuzu → buy tool upgrades and recruit head-riders
→ reach the next depth layer.

## Screens

| ID | screen | how to reach | purpose | key components | states |
| --- | --- | --- | --- | --- | --- |
| S01 | Title | launch | start, continue, settings, quit | menu list, background art | first launch (no save), save exists |
| S02 | Save slots | S01 → Play | choose or create one of 3 slots | slot card ×3 | empty slot, filled slot, confirm delete |
| S03 | Settings | S01 or S07 | audio, video, controls, language | sliders, toggles, key-rebind rows | default, rebinding, unsaved |
| S04 | Surface (burrow and riverbank) | start of a run | hub: shaft entrance, stall, riders' perch, bath site | world, HUD | day/night tint, bath at each build stage |
| S05 | Dig (underground cross-section) | walk into the shaft | the core loop | tile map, capybara, HUD (depth, bag, yuzu, stamina), toast | normal, bag full, flooding, cave-in, layer boundary |
| S06 | Trading stall | interact at the stall in S04 | sell finds, buy upgrades | item list, sell-all, upgrade cards, yuzu total | empty bag, can't afford, maxed |
| S07 | Pause | Esc | resume, settings, save and quit | menu list | — |
| S08 | Riders' perch | interact at the perch in S04 | recruit friends and pick who rides | friend cards, seat slots (1→2) | locked, recruitable, seated |
| S09 | Field journal | Tab | discovered finds, layers, rare items | grid of entries, detail panel | undiscovered (silhouette), discovered |
| S10 | Ending: the warm spring | reach the spring | the bath fills, friends arrive, credits | cutscene, credits roll | — |

## Flows

```
F01 First dig (tutorial)
    S01 -> S02 (new slot) -> S04 -> S05 dig 10 tiles -> back to S04 -> S06 sell -> buy first upgrade
    happy path inputs: about 6 menu clicks plus play
    edge: quit mid-tutorial, bag full on the first trip

F02 Dig trip
    S04 -> S05 dig -> bag full / stamina low -> climb or swim up -> S04
    edge: shaft flooded, cave-in blocks the way up, a layer the tool can't break

F03 Trade and upgrade
    S04 -> S06 -> sell all -> buy upgrade -> S04
    happy path clicks: 3
    edge: can't afford, upgrade maxed, empty bag

F04 Recruit and seat a rider
    S04 -> S08 -> pay yuzu or hand over a find -> seat the friend -> S04
    edge: seats full (swap), friend locked behind a depth layer

F05 Handle water
    S05 hit a water pocket -> shaft floods -> swim up, or plug it with clay
    edge: flood rises to the surface (water stops at the top tile and does not spill into the hub), duckling seated (fast float up)

F06 Finish the game
    S05 reach the warm spring -> S10 -> credits -> S04 with the spa open (post-game)

F07 Save and load
    autosave on surfacing plus S07 save and quit -> S01 -> S02 continue
    edge: corrupt save, a save from an older version
```

## Components

| component | variants | states | used on |
| --- | --- | --- | --- |
| Menu button | primary, secondary | default, hover/focus, pressed, disabled | S01, S02, S03, S07 |
| HUD bar | depth meter, bag fill, yuzu counter, stamina | normal, warning (bag 90%), full | S04, S05 |
| Toast | find picked up, rare find, layer reached | appear, stack, fade | S05 |
| Item row | common, rare | sellable, locked | S06, S09 |
| Upgrade card | tool, bag, stamina, light | affordable, too expensive, owned, maxed | S06 |
| Friend card | each rider | locked, recruitable, seated | S08 |
| Slot card | — | empty, filled, confirm delete | S02 |
| Prompt | interact key hint | visible near interactables | S04, S05 |

## Inferred data model (Godot Resources / save JSON)

```
SaveGame     slot, version, playtime, depth_record, yuzu, bag[], upgrades{}, riders_owned[], riders_seated[], journal[], bath_stage, world_seed, dug_tiles (delta)
             confidence: design
TileType     id, layer, hardness, drop_table, is_water, is_unbreakable_until_tier
             confidence: design
Find         id, name, layer, rarity, yuzu_value, journal_text
Upgrade      id, kind (dig_power | bag | stamina | light | rope), tier, cost, effect
Rider        id, perk_kind, perk_value, unlock_depth, recruit_cost
Layer        id, depth_start, depth_end, tiles[], ambient, music
```

Relationships: SaveGame 1-n Upgrade levels, SaveGame n-n Rider (owned, seated ≤ seats), Layer 1-n TileType, TileType 1-n Find (drop table).

## Feature matrix

See `features.csv`. Must: 14, should: 10, could: 7, skip: 3.
Because this is an original game and not a clone, the `original` column means **"part of this game's design"**. It is `yes` on every row except the skips, so `/replica-diff` scores the game against its own design and not against the reference game. Rows that come from the genre and rows specific to the capybara game are told apart in the notes and in the concept section above.

## Out of scope

- The reference game's name, story, mystery and ending, art, sound and music, upgrade list and its numbers, and its first-person voxel look.
- Steam Achievements and Cloud for now. They need a Steamworks account, which is your job to set up later (row `skip`).
- Procedural 3D voxel terrain. The design is 2D tile-based by choice.

## Size

Screens 10, flows 7, entities 6. Hard parts:
1. Digging a destructible tile map that stays fast at depth and saves only the changes.
2. Water flow and flooding in a tile grid.
3. Balancing the economy (find values against upgrade costs) so a 1–3 h run feels good.

Size: **M** (a few weeks for one developer in Godot, using placeholder art first).
