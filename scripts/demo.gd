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
##
## To avoid hitches (notably on the web), every scene is instanced once at
## startup and warmed up behind %Loading (ShaderWarmup compiles all of its
## shader variants). Switching scenes then swaps those instances in and out
## instead of re-instancing.

## Test scenes, in the same order as the chips under %SceneChips.
@export var scenes: Array[PackedScene] = []
@export var stage: Node

var _index := -1
var _pixel_art := true
var _current: Node
var _instances: Array[Node] = []
var _loaded := false


func _ready() -> void:
	%Loading.show()
	# Let the loading cover reach the screen before the heavy first frames.
	await RenderingServer.frame_post_draw
	for packed in scenes:
		_instances.append(packed.instantiate())
	await ShaderWarmup.warm(stage, _instances)
	_show_scene(0)
	_loaded = true
	await RenderingServer.frame_post_draw
	create_tween().tween_property(%Loading, "modulate:a", 0.0, 0.3)
	%Loading.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _exit_tree() -> void:
	# Free the cached scenes that aren't currently in the tree.
	for inst in _instances:
		if is_instance_valid(inst) and not inst.is_inside_tree():
			inst.free()


func _unhandled_input(event: InputEvent) -> void:
	if not _loaded:
		return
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
	if _instances.is_empty():
		return
	index = wrapi(index, 0, _instances.size())
	if index == _index and _current != null:
		return
	_index = index
	if _current != null:
		stage.remove_child(_current)
	_current = _instances[_index]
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
