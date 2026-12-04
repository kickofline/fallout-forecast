shader_type spatial;
// Acid wear on the first-person hazmat gloves and sleeves, drawn as a
// material_overlay on the glove meshes ItemPose builds (it never edits the
// shared gear shader). As suit integrity falls the rubber bleaches and the
// coated fabric yellows in whole 64x64-detail texels, then scorches dark.
//
// The vertex stage mirrors gear.gdshader's first-person path (depth squash
// toward the near plane + clip-space snap) so the overlay lands on the same
// pixels, then pulls a hair toward the eye so it wins the depth test.

render_mode blend_mix, depth_draw_never, cull_back, diffuse_lambert, specular_disabled;

uniform sampler2D detail : filter_nearest_mipmap, repeat_enable;
uniform float density = 120.0;
uniform float snap = 120.0;
uniform float depth_squash = 0.3;
uniform float near_plane = 0.06;
// 0 = factory fresh, 1 = suit integrity gone.
uniform float wear : hint_range(0.0, 1.0) = 0.0;
// Acid Storm: fresh stains read greener.
uniform float acid : hint_range(0.0, 1.0) = 0.0;

const float K_RUBBER = 4.0;
const float K_FABRIC = 6.0;

void vertex() {
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (PROJECTION_MATRIX[3][3] == 0.0) {
		float d = max(-view.z, 0.0001);
		float squashed = near_plane + max(d - near_plane, 0.0) * depth_squash;
		view.xyz *= min(squashed / d, 1.0);
		view.xyz *= 0.996;
	}
	vec4 clip = PROJECTION_MATRIX * view;
	if (snap > 0.0) {
		vec2 grid = vec2(snap * VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, snap);
		clip.xy = round(clip.xy / clip.w * grid) / grid * clip.w;
	}
	POSITION = clip;
}

void fragment() {
	float kind = floor(COLOR.a * 8.0);
	float rubber = float(kind == K_RUBBER);
	float fabric = float(kind == K_FABRIC);
	vec2 uv = UV * density;
	vec4 t = texture(detail, uv / 64.0);
	float blotch = texture(detail, (uv * 0.35 + vec2(23.0, 11.0)) / 64.0).r;
	// Stains spread texel by texel from the most worn spots (edges first).
	float n = blotch * 0.75 + t.r * 0.25 - UV2.x * 0.14;
	float stain = step(n, wear * 1.25 - 0.1) * (rubber + fabric);
	float scorch = step(n, (wear - 0.42) * 1.48) * (rubber + fabric);
	vec3 bleach = mix(vec3(0.34, 0.32, 0.25), vec3(0.38, 0.52, 0.17), acid);
	vec3 tarnish = mix(vec3(0.16, 0.13, 0.065), vec3(0.22, 0.31, 0.045), acid);
	vec3 stain_col = mix(tarnish, bleach, rubber);
	vec3 col = mix(stain_col, vec3(0.028, 0.019, 0.013) * (0.75 + t.r * 0.5), scorch);
	ALBEDO = col;
	// Keep the flecks visible in shadow on the Compatibility renderer.
	EMISSION = col * 0.18 * (1.0 - 0.8 * scorch);
	ROUGHNESS = 0.95;
	ALPHA = max(stain * mix(0.66, 0.58, rubber), scorch * 0.9);
}
