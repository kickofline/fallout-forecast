shader_type spatial;
// Shelter "island of light" (props/shelter_beacons.gd): one merged mesh per
// map holds every fixture body, its camera-facing halo and the warm pool it
// throws on the ground. Additive, unshaded, no textures, so it costs one draw
// call and one cheap program on web and desktop alike.
//
// Per vertex: COLOR.rgb = tint, COLOR.a = fixture seed (< 0.5 warm bulb,
// >= 0.5 fluorescent/neon that stutters now and then). UV is the radial
// falloff coordinate (0.5, 0.5 = full bright for fixture bodies). A non-zero
// UV2 makes the vertex a halo corner, expanded in view space by UV2 metres.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, fog_disabled, shadows_disabled;

// 0 in Calm .. 1 in the Acid Storm (smoothed by ShelterBeacons).
uniform float storm : hint_range(0.0, 1.0) = 0.0;
// Wrapped clock (seconds) from ShelterBeacons so desktop lights flicker in sync.
uniform float clock = 0.0;
uniform float energy = 2.4;
// No fog on additive geometry: fade with distance instead.
uniform float fade_start = 26.0;
uniform float fade_length = 42.0;

varying float v_flicker;

// Keep in sync with ShelterBeacons.flicker().
float flicker(float seed, float t) {
	if (seed < 0.5) {
		return 0.93 + 0.04 * sin(t * 3.1 + seed * 40.0) + 0.03 * sin(t * 7.7 + seed * 13.0);
	}
	float a = fract(t * 0.23 + seed * 0.71);
	float b = fract(t * 0.61 + seed * 0.37);
	if (a < 0.07 && b < 0.5) {
		return fract(t * 13.0 + seed) < 0.5 ? 0.18 : 0.85;
	}
	return 1.0;
}

void vertex() {
	vec4 c = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	c.xy += UV2;
	VERTEX = c.xyz;
	v_flicker = flicker(COLOR.a, clock);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float fall = 1.0 - smoothstep(0.05, 1.0, length(p));
	fall *= fall;
	float lit = (0.34 + 0.66 * storm) * v_flicker * energy;
	float dist = length(VERTEX);
	float fade = clamp(1.0 - (dist - fade_start) / fade_length, 0.0, 1.0);
	ALBEDO = COLOR.rgb * fall * lit * fade;
}
