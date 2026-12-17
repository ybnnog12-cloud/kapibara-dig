extends Node
## Global signal bus. Systems talk through here instead of holding references.

signal find_collected(id: StringName)
signal bag_changed
signal yuzu_changed
signal stamina_changed
signal depth_changed(depth: int)
signal layer_entered(layer_index: int)
signal flood_started(cell: Vector2i)
signal surfaced
signal upgrade_bought(kind: StringName, level: int)
signal riders_changed
signal spring_reached
signal toast(text: String, kind: int)
signal language_changed
signal quality_changed
signal dialogue(speaker: StringName, key: String)
signal chapter_changed
