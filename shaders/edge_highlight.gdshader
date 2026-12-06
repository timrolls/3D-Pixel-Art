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

// Light-aware edges. A post-process pass gets no light data from the engine, so
// edge_light_feed.gd copies up to two directional lights in here every frame
// (direction in view space, pointing toward the light; colour * energy).
group_uniforms lighting;
uniform bool light_shading_enabled = false;
// Highlight strength left on edges facing away from every light (0 = gone).
uniform float unlit_highlight : hint_range(0.0, 1.0) = 0.3;
// How much the highlight takes on the light's colour.
uniform float light_tint : hint_range(0.0, 1.0) = 0.6;
// Sharp glint where an edge lines up with the light and the camera.
uniform float specular_strength : hint_range(0.0, 2.0) = 1.0;
uniform float specular_shininess : hint_range(1.0, 128.0) = 16.0;
// Fade highlights where the pixel under them is dark (i.e. in shadow).
// The engine's shadow maps aren't readable here, so the lit image stands in.
uniform float shadow_follow : hint_range(0.0, 1.0) = 0.6;
uniform float shadow_luma_low : hint_range(0.0, 1.0) = 0.02;
uniform float shadow_luma_high : hint_range(0.0, 1.0) = 0.15;
// How much lighter outlines get on the lit side (0 = same everywhere).
uniform float outline_light_influence : hint_range(0.0, 1.0) = 0.4;
// Fed by edge_light_feed.gd.
uniform vec3 light_dir_a = vec3(0.0, 0.0, 1.0);
uniform vec3 light_color_a = vec3(0.0);
uniform vec3 light_dir_b = vec3(0.0, 0.0, 1.0);
uniform vec3 light_color_b = vec3(0.0);

group_uniforms debug;
uniform int debug_view : hint_enum("Off", "Depth edges", "Normal edges", "Normals", "Linear depth", "Edge lighting") = 0;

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

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

// Diffuse and specular from one light on a view-space normal.
// Returns (diffuse, specular) already scaled by the light's brightness.
vec2 light_terms(vec3 n, vec3 v, vec3 l, vec3 color) {
	float bright = max(max(color.r, color.g), color.b);
	if (bright <= 0.0001) {
		return vec2(0.0);
	}
	l = normalize(l);
	float ndl = max(dot(n, l), 0.0);
	float spec = pow(max(dot(n, normalize(l + v)), 0.0), specular_shininess) * step(0.0001, ndl);
	// sqrt eases the falloff so a dim light (dusk, moon) still reads on edges.
	return vec2(ndl, spec) * sqrt(min(bright, 1.0));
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
	vec3 bevel_n = n;
	vec3 view_dir = vec3(0.0, 0.0, 1.0);
	float center_depth = 0.0;

	// Skip the outer pixel rings: their neighbours would be clamped samples.
	bool inside = all(greaterThan(uv, texel * 3.0)) && all(lessThan(uv, 1.0 - texel * 3.0));

	if (inside && !is_background(raw_depth(uv))) {
		vec3 p = view_pos(uv, ip);
		center_depth = -p.z;
		n = view_normal(uv, texel, ip, ortho);
		view_dir = ortho ? vec3(0.0, 0.0, 1.0) : normalize(-p);

		float depth_sum = 0.0;
		float normal_sum = 0.0;
		vec3 neighbour_n = vec3(0.0);
		for (int i = 0; i < 4; i++) {
			vec2 suv = uv + offs[i];
			vec3 np = view_pos(suv, ip);
			float diff = -np.z - center_depth; // > 0: neighbour is farther away
			depth_sum += clamp(diff, 0.0, 1.0);
			if (abs(diff) < depth_threshold) {
				vec3 nn = view_normal(suv, texel, ip, ortho);
				float w = normal_indicator(p, n, np, nn);
				normal_sum += w;
				neighbour_n += nn * w;
			}
		}
		depth_edge = step(depth_threshold, depth_sum);
		normal_edge = step(normal_threshold, normal_sum);
		// Treat the crease as a tiny rounded bevel: its normal sits between
		// this face and the faces across the crease.
		if (normal_sum > 0.0) {
			bevel_n = normalize(n + neighbour_n / normal_sum);
		} else {
			bevel_n = n;
		}
	}

	// Lighting on the edge (only used when light_shading_enabled).
	vec2 la = light_terms(bevel_n, view_dir, light_dir_a, light_color_a);
	vec2 lb = light_terms(bevel_n, view_dir, light_dir_b, light_color_b);
	float edge_diffuse = clamp(la.x + lb.x, 0.0, 1.0);
	float edge_spec = la.y + lb.y;
	vec3 light_rgb = light_color_a * la.x + light_color_b * lb.x;
	vec3 spec_rgb = light_color_a * la.y + light_color_b * lb.y;
	float in_light = mix(1.0, smoothstep(shadow_luma_low, shadow_luma_high, luma(col)), shadow_follow);

	if (debug_view == 1) {
		ALBEDO = vec3(depth_edge);
	} else if (debug_view == 2) {
		ALBEDO = vec3(normal_edge);
	} else if (debug_view == 3) {
		ALBEDO = n * 0.5 + 0.5;
	} else if (debug_view == 4) {
		ALBEDO = vec3(fract(center_depth));
	} else if (debug_view == 5) {
		ALBEDO = vec3(edge_diffuse * in_light, edge_spec * in_light, normal_edge * 0.25);
	} else {
		if (outlines_enabled && depth_edge > 0.0) {
			float amount = outline_strength;
			if (light_shading_enabled) {
				amount *= 1.0 - outline_light_influence * edge_diffuse * in_light;
			}
			col = darker_shade(col, amount);
		} else if (highlights_enabled && normal_edge > 0.0) {
			if (light_shading_enabled) {
				float k = mix(unlit_highlight, 1.0, edge_diffuse) * in_light;
				// Brightening the highlight adds, tinted toward the light's hue.
				// Only the added part is tinted, so a coloured light never darkens.
				vec3 added = lighter_shade(col, highlight_strength, highlight_desaturate) - col;
				float lmax = max(max(light_rgb.r, light_rgb.g), light_rgb.b);
				vec3 hue = lmax > 0.0001 ? light_rgb / lmax : vec3(1.0);
				float added_luma = luma(added);
				vec3 tinted = hue * added_luma / max(luma(hue), 0.0001);
				col += mix(added, tinted, light_tint) * k;
				col += spec_rgb * specular_strength * in_light;
			} else {
				col = lighter_shade(col, highlight_strength, highlight_desaturate);
			}
		}
		ALBEDO = col;
	}
}
