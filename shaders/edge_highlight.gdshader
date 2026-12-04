// Pixel-art edge pass: darker-shade outlines on silhouettes, lighter-shade highlights on
// convex creases. Both are derived from the surface colour under the line.
//
// Usage: put this on a 2x2 QuadMesh (flip_faces = true) parented to the Camera3D that
// renders inside a low-res SubViewport. The SubViewport does the pixelation; because
// this shader samples one VIEWPORT texel at a time, every line is exactly 1 pixel wide.
//
// Works in Compatibility (web) and Forward+/Mobile. Uses only the depth texture:
// normals are reconstructed from depth, since hint_normal_roughness_texture is not
// available in Compatibility.
shader_type spatial;
render_mode unshaded, fog_disabled, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;

group_uniforms outline;
uniform bool outlines_enabled = true;
// How much darker than the surface the outline is (0 = same, 1 = black).
uniform float outline_strength : hint_range(0.0, 1.0) = 0.4;
// Summed view-space depth step (world units) needed to draw an outline.
uniform float depth_threshold : hint_range(0.01, 2.0, 0.01) = 0.2;

group_uniforms highlight;
uniform bool highlights_enabled = true;
// How much lighter than the surface the highlight is (0 = same, 1 = white).
uniform float highlight_strength : hint_range(0.0, 1.0) = 0.2;
// How much the highlight loses saturation as it lightens. 0 keeps it fully saturated.
uniform float highlight_desaturate : hint_range(0.0, 1.0) = 0.5;
// How different neighbouring normals must be (0 = identical) to draw a highlight.
uniform float normal_threshold : hint_range(0.0, 2.0, 0.01) = 0.2;
// Which direction counts as "convex" when comparing normals (view space).
uniform vec3 normal_edge_bias = vec3(1.0, 1.0, 1.0);

group_uniforms debug;
uniform int debug_view : hint_enum("Off", "Depth edges", "Normal edges", "Normals", "Linear depth") = 0;

void vertex() {
	// Full-screen quad. z = 0.5 is inside the clip range of every renderer
	// (Compatibility: -1..1, Forward+/Mobile: 0..1).
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
}

float raw_depth(vec2 uv) {
	return textureLod(depth_texture, uv, 0.0).r;
}

bool is_background(float d) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return d >= 0.99999;
#else
	return d <= 0.00001; // reverse-z
#endif
}

vec3 view_pos(vec2 uv, mat4 inv_proj) {
	float d = raw_depth(uv);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(uv * 2.0 - 1.0, d * 2.0 - 1.0);
#else
	vec3 ndc = vec3(uv * 2.0 - 1.0, d);
#endif
	vec4 v = inv_proj * vec4(ndc, 1.0);
	return v.xyz / v.w;
}

// View-space normal from depth. On each axis, pick the side whose neighbour is
// coplanar with this pixel: extrapolate from 2 pixels out and keep the side that
// predicts this pixel's depth best (J. Turanszki, "Improved normal reconstruction
// from depth"). This keeps normals clean right up to creases and silhouettes.
vec3 view_normal(vec2 uv, vec2 texel, mat4 inv_proj, bool ortho) {
	vec2 tx = vec2(texel.x, 0.0);
	vec2 ty = vec2(0.0, texel.y);
	vec3 c = view_pos(uv, inv_proj);
	vec3 l = view_pos(uv - tx, inv_proj);
	vec3 r = view_pos(uv + tx, inv_proj);
	vec3 b = view_pos(uv - ty, inv_proj);
	vec3 t = view_pos(uv + ty, inv_proj);
	float l2 = view_pos(uv - 2.0 * tx, inv_proj).z;
	float r2 = view_pos(uv + 2.0 * tx, inv_proj).z;
	float b2 = view_pos(uv - 2.0 * ty, inv_proj).z;
	float t2 = view_pos(uv + 2.0 * ty, inv_proj).z;
	vec3 dx = abs(2.0 * r.z - r2 - c.z) < abs(2.0 * l.z - l2 - c.z) ? r - c : c - l;
	vec3 dy = abs(2.0 * t.z - t2 - c.z) < abs(2.0 * b.z - b2 - c.z) ? t - c : c - b;
	vec3 n = normalize(cross(dx, dy));
	// SCREEN_UV's Y direction differs between renderers, which flips the cross
	// product. Visible surfaces always face the camera, so orient explicitly.
	vec3 to_cam = ortho ? vec3(0.0, 0.0, 1.0) : -c;
	return dot(n, to_cam) < 0.0 ? -n : n;
}

// RGB <-> HSV (Sam Hocevar, public domain), so shades keep the surface's hue.
vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

// Darker shade of the same hue: scale value down.
vec3 darker_shade(vec3 c, float amount) {
	vec3 hsv = rgb2hsv(c);
	hsv.z *= 1.0 - amount;
	return hsv2rgb(hsv);
}

// Lighter shade of the same hue: push value toward 1 and ease off saturation,
// so even fully bright colours (e.g. pure red) can still get lighter.
vec3 lighter_shade(vec3 c, float amount, float desaturate) {
	vec3 hsv = rgb2hsv(c);
	hsv.z = mix(hsv.z, 1.0, amount);
	hsv.y *= 1.0 - amount * desaturate;
	return hsv2rgb(hsv);
}

// Highlight amount between this pixel and one neighbour.
// Inspired by three.js webgl_postprocessing_pixel (RenderPixelatedPass), MIT,
// with an explicit convexity test so inside corners (object meeting floor) stay clean.
float normal_indicator(vec3 base_p, vec3 base_n, vec3 new_p, vec3 new_n) {
	// Convex crease: the neighbour lies behind this pixel's tangent plane.
	float convex = step(dot(new_p - base_p, base_n), -0.0001);
	// Pick one side of the crease so lines stay 1 pixel wide.
	float side = step(0.0, dot(base_n - new_n, normal_edge_bias));
	return (1.0 - dot(base_n, new_n)) * convex * side;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 texel = 1.0 / VIEWPORT_SIZE;
	mat4 ip = INV_PROJECTION_MATRIX;
	bool ortho = abs(PROJECTION_MATRIX[2][3]) < 0.5; // perspective has -1 here

	vec3 col = textureLod(screen_texture, uv, 0.0).rgb;

	vec2 offs[4] = vec2[](
		vec2(texel.x, 0.0), vec2(-texel.x, 0.0),
		vec2(0.0, texel.y), vec2(0.0, -texel.y)
	);

	float depth_edge = 0.0;
	float normal_edge = 0.0;
	vec3 n = vec3(0.0, 0.0, 1.0);
	float center_depth = 0.0;

	// Skip the outer pixel rings: their neighbours would be clamped samples.
	bool inside = all(greaterThan(uv, texel * 3.0)) && all(lessThan(uv, 1.0 - texel * 3.0));

	if (inside && !is_background(raw_depth(uv))) {
		vec3 p = view_pos(uv, ip);
		center_depth = -p.z;
		n = view_normal(uv, texel, ip, ortho);

		float depth_sum = 0.0;
		float normal_sum = 0.0;
		for (int i = 0; i < 4; i++) {
			vec2 suv = uv + offs[i];
			vec3 np = view_pos(suv, ip);
			float diff = -np.z - center_depth; // > 0: neighbour is farther away
			depth_sum += clamp(diff, 0.0, 1.0);
			if (abs(diff) < depth_threshold) {
				normal_sum += normal_indicator(p, n, np, view_normal(suv, texel, ip, ortho));
			}
		}
		depth_edge = step(depth_threshold, depth_sum);
		normal_edge = step(normal_threshold, normal_sum);
	}

	if (debug_view == 1) {
		ALBEDO = vec3(depth_edge);
	} else if (debug_view == 2) {
		ALBEDO = vec3(normal_edge);
	} else if (debug_view == 3) {
		ALBEDO = n * 0.5 + 0.5;
	} else if (debug_view == 4) {
		ALBEDO = vec3(fract(center_depth));
	} else {
		if (outlines_enabled && depth_edge > 0.0) {
			col = darker_shade(col, outline_strength);
		} else if (highlights_enabled && normal_edge > 0.0) {
			col = lighter_shade(col, highlight_strength, highlight_desaturate);
		}
		ALBEDO = col;
	}
}
