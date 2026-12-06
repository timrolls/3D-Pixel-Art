extends Node
## Before/after demo: flips between test scenes and between the pixel-art
## look and the raw 3D render.
##
## Each test scene is instanced from `scenes` into `stage`; it must contain a
## %PixelArtToggle node (see pixel_art_toggle.gd). Controls are InputMap
## actions (Project Settings > Input Map):
##   demo_toggle_effects  Space      pixel art <-> raw 3D
##   demo_next_scene      Tab / Right
##   demo_prev_scene      Left
##   demo_scene_1/2       1 / 2
##   demo_toggle_help     H
##
## The UI (demo.tscn) uses the shared pixel-font theme and PassChip scene in
## scenes/ui/; the lit chips show the current scene and mode.

## Test scenes, in the same order as the chips under %SceneChips.
@export var scenes: Array[PackedScene] = []
@export var stage: Node

var _index := -1
var _pixel_art := true
var _current: Node


func _ready() -> void:
	_show_scene(0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"demo_toggle_effects"):
		_pixel_art = not _pixel_art
		_apply_pixel_art()
	elif event.is_action_pressed(&"demo_next_scene"):
		_show_scene(_index + 1)
	elif event.is_action_pressed(&"demo_prev_scene"):
		_show_scene(_index - 1)
	elif event.is_action_pressed(&"demo_scene_1"):
		_show_scene(0)
	elif event.is_action_pressed(&"demo_scene_2"):
		_show_scene(1)
	elif event.is_action_pressed(&"demo_toggle_help"):
		%HelpPanel.visible = not %HelpPanel.visible
	else:
		return
	get_viewport().set_input_as_handled()


func _show_scene(index: int) -> void:
	if scenes.is_empty():
		return
	index = wrapi(index, 0, scenes.size())
	if index == _index and _current != null:
		return
	_index = index
	if _current != null:
		stage.remove_child(_current)
		_current.queue_free()
	_current = scenes[_index].instantiate()
	stage.add_child(_current)
	_apply_pixel_art()


func _apply_pixel_art() -> void:
	var toggle: PixelArtToggle = null
	if _current != null:
		toggle = _current.get_node_or_null(^"%PixelArtToggle") as PixelArtToggle
	if toggle != null:
		toggle.set_pixel_art(_pixel_art)
	_update_status()


## Light up the chip for the current scene and mode.
func _update_status() -> void:
	var chips := %SceneChips.get_children()
	for i in chips.size():
		chips[i].set_active(i == _index)
	%PixelChip.set_active(_pixel_art)
	%RawChip.set_active(not _pixel_art)
