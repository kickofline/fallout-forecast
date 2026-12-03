shader_type spatial;
// Shield Dome shell: thin tinted glass with a bright fresnel rim, slow
// rising scan bands on the 240-line grid, a faint lattice, and rain beads
// that sparkle where drops hit the shell. `warn` (0..1) drives the amber
// expiry warning, `pop` the deploy flash.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.4, 0.95, 1.0, 1.0);
uniform float strength = 1.0;
uniform float pop = 0.0;
uniform float rain = 0.0;
uniform float lines = 240.0;

varying vec3 local_pos;

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float rim = pow(1.0 - facing, 2.2);
	// Lattice: latitude rings and longitude ribs in object space.
	float lat = asin(clamp(local_pos.y / max(length(local_pos), 1e-4), -1.0, 1.0));
	float lon = atan(local_pos.z, local_pos.x);
	float ribs = step(0.92, fract(lon * 24.0 / 6.2831853)) + step(0.9, fract(lat * 7.0 / 1.5707963));
	// Scan bands on the VHS line grid, drifting upward.
	float row = floor(FRAGCOORD.y / max(VIEWPORT_SIZE.y / lines, 1.0));
	float band = step(0.82, fract(local_pos.y * 1.6 - TIME * 0.35)) * (0.6 + 0.4 * step(0.5, fract(row * 0.5)));
	// Rain beads: random cells flare briefly.
	vec2 cell = floor(vec2(lon * 18.0, lat * 22.0));
	float tick = floor(TIME * 9.0);
	float bead = step(1.0 - 0.05 * rain, hash2(cell + tick * 1.37));
	float glow = 0.05 + rim * 0.75 + clamp(ribs, 0.0, 1.0) * 0.1 + band * 0.07 + bead * 0.45 + pop * 0.2;
	ALBEDO = mix(tint.rgb, vec3(1.0), clamp(rim * 0.3 + bead * 0.5 + pop * 0.3, 0.0, 1.0));
	// Cap opacity so a squad standing inside the dome can still see out.
	ALPHA = clamp(glow * strength * tint.a, 0.0, 0.55);
}
