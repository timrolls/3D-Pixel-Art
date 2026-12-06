class_name PixelSnapCamera
extends Camera3D
## Keeps an orthographic camera locked to the low-res pixel grid so still
## geometry doesn't crawl or shimmer while the camera moves.
##
## Every frame the camera's ideal position (wherever its parent / animation
## puts it) is rounded to the nearest texel in camera space. The leftover
## sub-pixel error is then applied as a whole-screen-pixel shift of the
## SubViewportContainer, so the motion still looks smooth at full resolution.
##
## This fixes crawl from camera *translation*. Rotation changes the angle of
## the pixel grid relative to the world, so a rotating camera will still
## re-rasterize edges; that is inherent to the technique.

## Turn snapping off to compare against the raw camera.
@export var enabled := true
## The SubViewportContainer that displays this camera's SubViewport.
@export var container: SubViewportContainer
## Extra low-res pixels rendered on every side so the sub-pixel shift never
## reveals a gap at the screen edge. 1 is enough.
@export_range(0, 4) var margin_pixels := 1

var _rest_local: Transform3D


func _ready() -> void:
	_rest_local = transform
	# Run after the AnimationPlayer (and anything else) has moved the rig.
	process_priority = 1000


func _process(_delta: float) -> void:
	var parent := get_parent_node_3d()
	var ideal := _rest_local if parent == null else parent.global_transform * _rest_local

	var shift := Vector2.ZERO
	if enabled and projection == PROJECTION_ORTHOGONAL:
		var vp_size := get_viewport().get_visible_rect().size
		var extent := vp_size.y if keep_aspect == KEEP_HEIGHT else vp_size.x
		var texel := size / extent  # world units per low-res pixel

		var cam_basis := ideal.basis.orthonormalized()
		var local := cam_basis.inverse() * ideal.origin
		var snapped_local := Vector3(
			roundf(local.x / texel) * texel,
			roundf(local.y / texel) * texel,
			local.z  # depth doesn't affect an orthographic image
		)
		ideal.origin = cam_basis * snapped_local

		# Sub-pixel error in low-res pixels -> screen pixels (screen Y points down).
		var err := (local - snapped_local) / texel
		if container != null:
			shift = Vector2(-err.x, err.y) * container.stretch_shrink

	global_transform = ideal
	_apply_container_shift(shift)


func _apply_container_shift(shift: Vector2) -> void:
	if container == null:
		return
	var m := float(margin_pixels * container.stretch_shrink)
	shift = shift.round()  # stay on whole screen pixels so the image stays crisp
	container.offset_left = -m + shift.x
	container.offset_right = m + shift.x
	container.offset_top = -m + shift.y
	container.offset_bottom = m + shift.y
