extends Node
## Automated before/after showcase of the pixel-art pipeline (~50 s).
##
## Two copies of the current test scene run in lockstep under %Stage: "under"
## shows the look before a pass, "over" the look after it. `over` is clipped by
## wipe.gdshader, so sweeping wipe_x reveals the new pass behind a glowing
## divider. Once the wipe finishes, `under` catches up and the wipe resets,
## ready for the next pass. Both copies start on the same frame and play the
## same animations, so they stay in sync.
##
## The timeline is _play_once(). UI pieces live in showcase.tscn (%UniqueName).

@export var basic_scene: PackedScene
@export var hex_scene: PackedScene
## Material put on the "over" copy's SubViewportContainer (wipe.gdshader).
@export var wipe_material: ShaderMaterial
## Restart after the outro. Pass `-- --once` on the command line to play once and quit.
@export var loop := true
## Where the hex scene's 30 s day/night cycle starts (just after sunrise).
@export var hex_day_start := 9.0

@export_group("Framing")
## Output frame size (4:5 Instagram feed post). The showcase always renders this
## many pixels and letterboxes them into the window; record with a matching
## --resolution so the frame maps 1:1.
@export var output_size := Vector2i(1080, 1350)
## Low-res pixel size per scene. Big pixels survive Instagram compression and
## phone scaling (at 1080 px wide, 6 = roughly 2 pt per art pixel on a phone).
@export var basic_pixel_scale := 6
@export var hex_pixel_scale := 4
## Orthographic camera size (visible height in world units) per scene.
@export var basic_camera_size := 4.8
@export var hex_camera_size := 5.6
## The basic scene's camera_pan swing is sized for 16:9; scale it down so a
## portrait frame keeps the shapes in view (any slow pan still shows crawl).
@export var basic_pan_scale := 0.3

# Pass states: [cel, pixel, snap, edges]
const RAW := [false, false, false, false]
const CEL := [true, false, false, false]
const PIXEL := [true, true, false, false]
const SNAP := [true, true, true, false]
const EDGES := [true, true, true, true]

const WORLD := "PixelViewportContainer/PixelViewport/World/"
const CARD_X := 36.0
## Gap between the card's bottom edge and the bottom of the frame.
const CARD_BOTTOM := -45.0
const CARD_HIDDEN_X := -1200.0
## Card slides move in whole steps of this many pixels, like a sprite.
const CARD_STEP := 8.0
## Typewriter speed for card text.
const CHARS_PER_SEC := 70.0

var _under: Node
var _over: Node
var _under_toggle: PixelArtToggle
var _over_toggle: PixelArtToggle
var _card_tween: Tween


func _ready() -> void:
	_setup_window()
	_run()


## Render exactly output_size regardless of the project's 1280x720 settings.
## When previewing (F6 in the editor), also resize the window to
## a 4:5 shape that fits the screen. An embedded game view can't be resized;
## there the frame is letterboxed instead.
func _setup_window() -> void:
	var win := get_window()
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	win.content_scale_size = output_size
	# Leave the window alone while Movie Maker is recording (--write-movie), or
	# when it is already the right size. (--resolution itself isn't visible to
	# scripts, so it can't be checked directly.)
	if not Engine.get_write_movie_path().is_empty() or win.size == output_size 			or win.mode != Window.MODE_WINDOWED:
		return
	var usable := DisplayServer.screen_get_usable_rect(win.current_screen).size
	var k := minf(1.0, minf(usable.x * 0.95 / output_size.x, usable.y * 0.9 / output_size.y))
	win.size = Vector2i((Vector2(output_size) * k).round())
	win.move_to_center()


func _run() -> void:
	while true:
		await _play_once()
		# `-- --once` on the command line: play once and quit on the final black
		# frame (used for Movie Maker recordings).
		if OS.get_cmdline_user_args().has("--once"):
			await get_tree().process_frame
			get_tree().quit()
			return
		if not loop:
			return


func _play_once() -> void:
	_reset_ui()

	# --- Primitives: build the look up one pass at a time -------------------
	_load_scene(basic_scene, _setup_basic, basic_pixel_scale, basic_camera_size)
	create_tween().tween_property(%Fade, "color:a", 0.0, 0.6)
	_fade_in(%Chips)
	_show_card("00", "Raw 3D", "Standard materials, full resolution")
	await _wait(2.4)

	_show_card("01", "Cel shading", "Light stepped into bands, dithered at the seams")
	_chip("Cel")
	await _reveal(CEL, 1.1)
	await _wait(2.9)

	_show_card("02", "Pixelation", "Low-res render. Watch the edges crawl as the camera pans")
	_chip("Pixel")
	await _reveal(PIXEL, 1.1)
	await _wait(2.9)

	_show_card("03", "Stabilization", "Camera snaps to the pixel grid. Edges hold still")
	_chip("Snap")
	await _reveal(SNAP, 1.1)
	await _wait(2.9)

	_show_card("04", "Edge pass", "Outlines and highlights lit by the sun, with specular glints")
	_chip("Edges")
	create_tween().tween_method(_set_light_yaw, -50.0, 70.0, 6.0) 		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await _reveal(EDGES, 1.1)
	await _wait(3.9)

	_show_card("VS", "Before / after", "Raw 3D against the full pipeline")
	await _split(0.8)
	await _wait(3.7)

	# --- Hex island: same passes, no lower thirds (the basic section explains
	# them), then a long split over one day ---------------------------------
	_hide_card()
	await _flash_to(hex_scene, _setup_hex, hex_pixel_scale, hex_camera_size)
	for chip in %Chips.get_children():
		chip.set_active(false, false)
	await _wait(1.4)

	_chip("Cel")
	await _reveal(CEL, 0.8)
	await _wait(1.0)

	_chip("Pixel")
	_chip("Snap")
	await _reveal(SNAP, 0.8)
	await _wait(1.0)

	_chip("Edges")
	await _reveal(EDGES, 0.8)
	await _wait(1.4)

	await _split(0.8)
	await _wait(15.0)

	# --- Outro ---------------------------------------------------------------
	_hide_card()
	_fade_out(%Chips)
	var t := create_tween()
	t.tween_property(%Divider, "modulate:a", 0.0, 0.4)
	t.tween_property(%Fade, "color:a", 1.0, 1.0)
	await t.finished


# --- Scenes ------------------------------------------------------------------

func _load_scene(packed: PackedScene, setup: Callable, pixel_scale: int, camera_size: float) -> void:
	for child in %Stage.get_children():
		%Stage.remove_child(child)
		child.queue_free()
	_under = packed.instantiate()
	_over = packed.instantiate()
	%Stage.add_child(_under)
	%Stage.add_child(_over)
	_under_toggle = _under.get_node(^"%PixelArtToggle")
	_over_toggle = _over.get_node(^"%PixelArtToggle")
	_over_toggle.container.material = wipe_material
	for toggle: PixelArtToggle in [_under_toggle, _over_toggle]:
		toggle.pixel_scale = pixel_scale
		toggle.camera.size = camera_size
	_apply(_under_toggle, RAW)
	_apply(_over_toggle, RAW)
	_set_wipe(0.0)
	%Divider.modulate.a = 0.0
	# BEFORE/AFTER tags only belong to the final split, not the pass reveals.
	%AfterTag.modulate.a = 0.0
	%BeforeTag.modulate.a = 0.0
	setup.call()


func _setup_basic() -> void:
	for inst: Node in [_under, _over]:
		var ap: AnimationPlayer = inst.get_node(WORLD + "AnimationPlayer")
		ap.play(&"RESET")
		ap.advance(0.0)
		ap.add_animation_library(&"showcase", _scaled_pan_library(ap))
		ap.play(&"showcase/pan")
	_set_light_yaw(-50.0)


## A copy of camera_pan with its position keys scaled by basic_pan_scale, in its
## own library so the scene's shared animation resource is left untouched.
func _scaled_pan_library(ap: AnimationPlayer) -> AnimationLibrary:
	var pan: Animation = ap.get_animation(&"camera_pan").duplicate()
	for track in pan.get_track_count():
		for key in pan.track_get_key_count(track):
			var v: Variant = pan.track_get_key_value(track, key)
			if v is Vector3:
				pan.track_set_key_value(track, key, v * basic_pan_scale)
	var lib := AnimationLibrary.new()
	lib.add_animation(&"pan", pan)
	return lib


func _setup_hex() -> void:
	for inst: Node in [_under, _over]:
		var dn: AnimationPlayer = inst.get_node(WORLD + "DayNightPlayer")
		dn.play(&"day_night")
		dn.seek(hex_day_start, true)


## Basic scene's directional light, 45° up, swung around the vertical axis.
## Yaw 0 points it from behind the camera, where edges catch specular glints.
func _set_light_yaw(degrees: float) -> void:
	for inst: Node in [_under, _over]:
		var light: Node3D = inst.get_node_or_null(WORLD + "DirectionalLight3D")
		if light != null:
			light.rotation = Vector3(deg_to_rad(-45.0), deg_to_rad(degrees), 0.0)


func _apply(toggle: PixelArtToggle, passes: Array) -> void:
	toggle.set_passes(passes[0], passes[1], passes[2], passes[3])


# --- Wipe --------------------------------------------------------------------

func _set_wipe(x: float) -> void:
	wipe_material.set_shader_parameter(&"wipe_x", x)
	%Divider.position.x = x * get_viewport().get_visible_rect().size.x


## Sweep the next pass in from the left, then let the under copy catch up.
func _reveal(passes: Array, duration: float) -> void:
	_apply(_over_toggle, passes)
	_set_wipe(0.0)
	var t := create_tween()
	t.tween_property(%Divider, "modulate:a", 1.0, 0.12)
	t.parallel().tween_method(_set_wipe, 0.0, 1.0, duration) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	t.tween_property(%Divider, "modulate:a", 0.0, 0.15)
	await t.finished
	_apply(_under_toggle, passes)
	# Let the under copy render its new state before uncovering it.
	await get_tree().process_frame
	await get_tree().process_frame
	_set_wipe(0.0)


## Final look on the left, raw 3D on the right, divider parked mid-screen.
func _split(duration: float) -> void:
	_set_wipe(1.0)
	_apply(_under_toggle, RAW)
	var t := create_tween()
	t.tween_property(%Divider, "modulate:a", 1.0, 0.15)
	t.parallel().tween_method(_set_wipe, 1.0, 0.5, duration) 		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(%AfterTag, "modulate:a", 1.0, 0.25)
	t.parallel().tween_property(%BeforeTag, "modulate:a", 1.0, 0.25)
	await t.finished


func _flash_to(packed: PackedScene, setup: Callable, pixel_scale: int, camera_size: float) -> void:
	var t := create_tween()
	t.tween_property(%Flash, "color:a", 1.0, 0.12)
	await t.finished
	_load_scene(packed, setup, pixel_scale, camera_size)
	create_tween().tween_property(%Flash, "color:a", 0.0, 0.45).set_ease(Tween.EASE_OUT)


# --- UI ----------------------------------------------------------------------

func _reset_ui() -> void:
	%Fade.color.a = 1.0
	%Flash.color.a = 0.0
	%Chips.modulate.a = 0.0
	%StepCard.position.x = CARD_HIDDEN_X
	for chip in %Chips.get_children():
		chip.set_active(false, false)


func _fade_in(node: CanvasItem) -> void:
	create_tween().tween_property(node, "modulate:a", 1.0, 0.4)


func _fade_out(node: CanvasItem) -> void:
	create_tween().tween_property(node, "modulate:a", 0.0, 0.4)


func _chip(chip_name: String) -> void:
	%Chips.get_node(chip_name).set_active(true)


## Slide the card out, swap its text, slide it back in, then type the text out.
func _show_card(number: String, title: String, subtitle: String) -> void:
	if _card_tween != null:
		_card_tween.kill()
	_card_tween = create_tween()
	if %StepCard.position.x > CARD_HIDDEN_X + 1.0:
		_card_tween.tween_method(_set_card_x, %StepCard.position.x, CARD_HIDDEN_X, 0.18) 			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_card_tween.tween_callback(func() -> void:
		%Number.text = number
		%StepTitle.text = title
		%StepSubtitle.text = subtitle
		%StepTitle.visible_characters = 0
		%StepSubtitle.visible_characters = 0
		_fit_card())
	_card_tween.tween_method(_set_card_x, CARD_HIDDEN_X, CARD_X, 0.22) 		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_card_tween.tween_property(%StepTitle, "visible_characters", title.length(), title.length() / CHARS_PER_SEC)
	_card_tween.tween_property(%StepSubtitle, "visible_characters", subtitle.length(), subtitle.length() / CHARS_PER_SEC)


func _hide_card() -> void:
	if _card_tween != null:
		_card_tween.kill()
	_card_tween = create_tween()
	_card_tween.tween_method(_set_card_x, %StepCard.position.x, CARD_HIDDEN_X, 0.25) 		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)


## Shrink-wrap the card to its text with its bottom edge pinned, so it grows
## upward. (reset_size() keeps the top fixed instead, which made the card
## creep up the screen whenever the text got shorter.)
func _fit_card() -> void:
	var card: Control = %StepCard
	card.offset_bottom = CARD_BOTTOM
	card.offset_top = CARD_BOTTOM
	card.offset_right = card.offset_left


## Card position snapped to CARD_STEP so the slide moves in visible steps.
func _set_card_x(x: float) -> void:
	%StepCard.position.x = CARD_X + snappedf(x - CARD_X, CARD_STEP)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
