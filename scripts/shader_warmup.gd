class_name ShaderWarmup
extends RefCounted
## Compiles every shader variant a set of test scenes will need, up front.
##
## GL Compatibility (and especially WebGL) compiles a shader the first time it
## is drawn and blocks the frame while doing so, which shows up as a hitch the
## first time a look or scene appears. warm() draws each scene briefly in raw
## 3D and in pixel-art mode (toon, edge pass, StandardMaterial3D, shadow
## passes, the scene's light setup), so later switches only reuse compiled
## programs. Run it behind a loading cover.
##
## Instances are added to `parent`, rendered for `frames` frames per look, and
## removed again (not freed), ending in pixel-art mode.

static func warm(parent: Node, instances: Array[Node], frames := 2) -> void:
	for inst in instances:
		parent.add_child(inst)
		var toggle := inst.get_node_or_null(^"%PixelArtToggle") as PixelArtToggle
		for pixel_art: bool in [false, true]:
			if toggle != null:
				toggle.set_pixel_art(pixel_art)
			for i in frames:
				await RenderingServer.frame_post_draw
		parent.remove_child(inst)
