// Before/after wipe for a SubViewportContainer: the layer only shows to the
// left of wipe_x (0..1 across the screen), revealing whatever is underneath on
// the right. Screen-based, so the line stays put when the container is shifted
// by the pixel-snap camera.
shader_type canvas_item;

uniform float wipe_x : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	if (SCREEN_UV.x > wipe_x) {
		discard;
	}
}
