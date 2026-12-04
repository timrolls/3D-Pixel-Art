shader_type spatial;

//render_mode ambient_light_disabled;


uniform vec4 albedo : source_color = vec4(1.0f);
uniform sampler2D albedo_texture : source_color, hint_default_white, filter_nearest;
uniform bool clamp_diffuse_to_max = false;

uniform int cuts : hint_range(1, 8) = 3;
uniform float wrap : hint_range(-2.0f, 2.0f) = 0.0f;
uniform float steepness : hint_range(1.0f, 8.0f) = 1.0f;

uniform bool use_attenuation = true;

// Dithering: blend between neighbouring cel bands with an ordered (Bayer)
// pattern instead of a hard edge. The pattern is one art pixel per cell and,
// with an orthographic camera, is pinned to the world (in the camera's plane)
// so it doesn't crawl when the snapped camera pans.
uniform bool use_dither = false;
// 2x2: only three patterns (sparse dots, checkerboard, inverse dots), so every
//      dither mark is a lone square pixel.
// 4x4: 16 levels for smoother gradients, but in-between levels form lines and clumps.
uniform int dither_pattern : hint_enum("2x2 (square dots)", "4x4 (fine)") = 0;
// Size of one dither cell in pixels (1 = finest checker).
uniform int dither_size : hint_range(1, 4) = 1;
// Width of the dithered zone at each band edge, as a fraction of a band.
// 0 = hard cel bands, ~0.3 = cel bands with dithered seams, 1 = fully dithered gradient.
uniform float dither_width : hint_range(0.0f, 1.0f) = 0.35f;

uniform bool use_specular = true;
uniform float specular_strength : hint_range(0.0f, 1.0f) = 1.0f;
uniform float specular_shininess : hint_range(0.0f, 32.0f) = 16.0f;
uniform sampler2D specular_map : source_color, hint_default_white;

uniform bool use_rim = true;
uniform float rim_width : hint_range(0.0f, 16.0f) = 8.0f;
uniform vec4 rim_color : source_color = vec4(1.0f);

uniform bool use_ramp = false;
uniform sampler2D ramp : source_color;

uniform bool use_borders = false;
uniform float border_width = 0.01f;

varying vec3 vertex_pos;
varying vec3 normal;
// Dither pattern coordinate, computed in fragment() (where the camera
// matrices are available) and read in light().
varying vec2 dither_px;

const float BAYER4[16] = float[16](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
);

const float BAYER2[4] = float[4](
	0.0, 2.0,
	3.0, 1.0
);

// Ordered-dither threshold in (0, 1) for an integer pixel coordinate.
float bayer(vec2 pixel) {
	vec2 cell = floor(pixel / float(dither_size));
	if (dither_pattern == 0) {
		ivec2 p = ivec2(mod(cell, 2.0));
		return (BAYER2[p.y * 2 + p.x] + 0.5) / 4.0;
	}
	ivec2 p = ivec2(mod(cell, 4.0));
	return (BAYER4[p.y * 4 + p.x] + 0.5) / 16.0;
}

// Integer pixel coordinate for the dither pattern.
// Orthographic: the pixel's position on the camera plane measured from the world
// origin, in texels. The pixel-snapped camera only ever moves in whole texels, so
// a surface keeps the same pattern while panning. (Rotation still re-rasterizes.)
// Perspective: falls back to plain screen pixels.
vec2 dither_pixel(vec3 view_pos, mat4 inv_view, mat4 proj, vec2 vp_size, vec2 frag) {
	if (abs(proj[2][3]) > 0.5) {
		return floor(frag);
	}
	float texel = 2.0 / (proj[1][1] * vp_size.y);
	vec3 cam = inv_view[3].xyz;
	vec2 cam_plane = vec2(dot(cam, inv_view[0].xyz), dot(cam, inv_view[1].xyz));
	// Pixel centres sit on half-texels for even viewport sizes, whole texels for odd.
	vec2 parity = 0.5 * mod(vp_size, 2.0);
	return floor((view_pos.xy + cam_plane) / texel + parity);
}

float split_specular(float specular) {
	return step(0.5f, specular);
}

void vertex() {
	vertex_pos = VERTEX;
	normal = NORMAL;
}

void fragment() {
	ALBEDO = albedo.rgb * texture(albedo_texture, UV).rgb;
	dither_px = dither_pixel(VERTEX, INV_VIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE, FRAGCOORD.xy);
}

void light() {
	// Attenuation.
	float attenuation = 1.0f;
	if (use_attenuation) {
		attenuation = ATTENUATION;
	}
	
	// Diffuse lighting.
	float NdotL = dot(NORMAL, LIGHT);
	float diffuse_amount = NdotL + (attenuation - 1.0) + wrap;
	//float diffuse_amount = NdotL * attenuation + wrap;
	diffuse_amount *= steepness;
	float cuts_inv = 1.0f / float(cuts);
	float diffuse_stepped;
	if (use_dither) {
		// Cel band = ceil(v), so band edges sit at whole numbers of v. Near the
		// closest edge, ramp t from 0 to 1 across dither_width and let the Bayer
		// threshold pick the band below or above. Away from edges t saturates and
		// this reduces to the plain cel band.
		// Not clamped first: a clamp would park fully unlit pixels right on the
		// first edge and dither them. The final clamp handles the range.
		float v = diffuse_amount * float(cuts);
		float edge = round(v);
		float t = clamp((v - edge) / max(dither_width, 0.001f) + 0.5f, 0.0f, 1.0f);
		diffuse_stepped = clamp((edge + step(bayer(dither_px), t)) * cuts_inv, 0.0f, 1.0f);
	} else {
		diffuse_stepped = clamp(diffuse_amount + mod(1.0f - diffuse_amount, cuts_inv), 0.0f, 1.0f);
	}

	// Calculate borders (optional outline band at the terminator).
	float border = 0.0f;
	if (use_borders) {
		float corr_border_width = length(cross(NORMAL, LIGHT)) * border_width * steepness;
		border = step(diffuse_stepped - corr_border_width, diffuse_amount)
				 - step(1.0 - corr_border_width, diffuse_amount);
	}
	
	// Apply diffuse result to different styles.
	vec3 diffuse = ALBEDO.rgb * LIGHT_COLOR / PI;
	if (use_ramp) {
		diffuse *= texture(ramp, vec2(diffuse_stepped * (1.0f - border), 0.0f)).rgb;
	} else {
		diffuse *= diffuse_stepped * (1.0f - border);
	}
	
	if (clamp_diffuse_to_max) {
		// Clamp diffuse to max for multiple light sources.
		DIFFUSE_LIGHT = max(DIFFUSE_LIGHT, diffuse);
	} else {
		DIFFUSE_LIGHT += diffuse;
	}
	
	// Specular lighting.
	if (use_specular) {
		vec3 H = normalize(LIGHT + VIEW);
		float NdotH = dot(NORMAL, H);
		float specular_amount = max(pow(NdotH, specular_shininess*specular_shininess), 0.0f)
							    * texture(specular_map, UV).r
								* attenuation;
		specular_amount = split_specular(specular_amount);
		SPECULAR_LIGHT += specular_strength * specular_amount * LIGHT_COLOR;
	}
	
	// Simple rim lighting.
	if (use_rim) {
		float NdotV = dot(NORMAL, VIEW);
		float rim_light = pow(1.0 - NdotV, rim_width);
		SPECULAR_LIGHT += rim_light * rim_color.rgb * rim_color.a * LIGHT_COLOR / PI; //Changed DIFFUSE_LIGHT to SPECULAR_LIGHT while migrating for similar result
	}
}