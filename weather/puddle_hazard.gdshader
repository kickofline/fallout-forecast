shader_type spatial;
// Refined acid puddle surface fizz & curling vapor (weather/puddle.gd):
// - Delicate, low-profile translucent acid blisters that swell and rupture into
//   micro-fizz spray right on the liquid surface (no oversized cartoon spheres)
// - Thin, sinuous curling toxic vapor tendrils scaling with growth & Acid Storm
// One shared merged mesh per puddle, 100% GPU-animated; works on Desktop & Web.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;

uniform float growth : hint_range(0.0, 1.0) = 0.0;
uniform float acid : hint_range(0.0, 1.0) = 0.0;
uniform float rain : hint_range(0.0, 1.0) = 0.0;
uniform float undertow : hint_range(0.0, 1.0) = 0.0;
uniform float lightning : hint_range(0.0, 1.5) = 0.0;
uniform bool steady = false;
// Per puddle, so neighbours don't bubble or steam in lockstep.
uniform float time_offset = 0.0;
uniform vec4 steam_color : source_color = vec4(0.52, 0.72, 0.48, 0.30);
uniform vec4 bubble_color : source_color = vec4(0.56, 0.94, 0.30, 0.85);

varying float v_alpha;
varying float v_kind;
varying float v_phase;
varying float v_seed;

float bayer4(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	int i = x + y * 4;
	float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return m[i] / 16.0;
}

void vertex() {
	float seed = COLOR.r;
	v_seed = seed;
	v_kind = step(0.5, COLOR.g);
	vec3 local = VERTEX;
	vec2 size;
	// Only part of the set is live on a small puddle; all of it once grown.
	float live = step(seed, 0.18 + growth * 0.92);
	float t = (steady ? 0.0 : TIME) + time_offset;
	if (v_kind < 0.5) {
		float ph = fract(t * (0.24 + 0.14 * seed) + seed * 7.31);
		v_phase = ph;
		local.y += 0.03 + ph * (0.58 + 0.55 * seed) * (0.65 + 0.55 * acid);
		local.x += sin(ph * 4.2 + seed * 19.0) * 0.07;
		local.z += cos(ph * 3.6 + seed * 11.0) * 0.07;
		size = vec2(0.34, 0.82) * mix(0.60, 1.28, ph) * mix(0.85, 1.15, acid);
		float env = smoothstep(0.0, 0.20, ph) * (1.0 - smoothstep(0.55, 1.0, ph));
		v_alpha = env * smoothstep(0.14, 0.62, growth) * (0.36 + 0.44 * max(acid, rain * 0.55)) * live;
	} else {
		float ph = fract(t * (0.68 + 0.78 * seed) + seed * 5.17);
		v_phase = ph;
		float swell = smoothstep(0.0, 0.72, ph);
		float pop = smoothstep(0.72, 1.0, ph);
		// Small, low-profile surface blister (~5-7 cm) that expands slightly as micro-spray on pop.
		float base_w = mix(0.042, 0.072, fract(seed * 7.3));
		size = vec2(base_w * 1.18, base_w * 0.88) * mix(0.45, 1.0, swell) * (1.0 + pop * 0.55);
		local.y += 0.012 + pop * 0.025;
		v_alpha = smoothstep(0.0, 0.12, ph) * (1.0 - smoothstep(0.84, 1.0, ph))
			* smoothstep(0.08, 0.40, growth) * (0.48 + 0.52 * max(acid, rain * 0.45)) * live;
	}
	vec4 c = MODELVIEW_MATRIX * vec4(local, 1.0);
	c.xy += UV2 * size;
	VERTEX = c.xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a = 0.0;
	vec3 col = vec3(0.0);
	float t = steady ? 0.0 : TIME;

	if (v_kind < 0.5) {
		// Slender curling acid vapor tendril (v = 0 at water, 1 at top).
		float v = 1.0 - UV.y;
		float sway = 0.24 * sin(v * 5.2 - t * 1.85 + v_seed * 12.6)
			+ 0.11 * cos(v * 8.6 + v_seed * 23.1);
		float width = mix(0.26, 0.58, v);
		float dx = abs(p.x - sway) / max(width, 0.08);
		float core = clamp(1.0 - dx, 0.0, 1.0);
		float vert_env = smoothstep(0.0, 0.26, v) * smoothstep(1.0, 0.18, v);
		float curl_tex = 0.68 + 0.32 * sin((p.x - sway) * 10.0 + v * 8.0 - t * 2.2);
		float density = core * core * vert_env * curl_tex * v_alpha;
		// Subtle retro Bayer dither so vapor reads cleanly through 240p VHS without milky banding.
		float q = floor(density * 6.0 + bayer4(FRAGCOORD.xy)) / 6.0;
		a = q * steam_color.a * mix(0.85, 1.25, acid);
		vec3 vapor_col = mix(steam_color.rgb, vec3(0.68, 0.94, 0.42), acid * 0.65);
		vapor_col = mix(vapor_col, vec3(0.42, 0.90, 0.96), undertow * 0.85);
		vapor_col += vec3(0.60, 0.82, 0.95) * lightning * 0.35;
		col = vapor_col;
	} else {
		vec3 bub_tint = mix(bubble_color.rgb, vec3(0.74, 1.0, 0.30), acid);
		bub_tint = mix(bub_tint, vec3(0.36, 0.96, 1.0), undertow * 0.85);
		if (v_phase < 0.72) {
			// Flattened translucent acid blister dome sitting right on the water.
			vec2 bp = vec2(p.x, (p.y - 0.12) * 1.25);
			float r = length(bp);
			float dome = smoothstep(0.95, 0.82, r) * step(p.y, 0.62);
			float rim = smoothstep(0.48, 0.88, r);
			float glint = smoothstep(0.24, 0.08, length(bp - vec2(-0.28, -0.32)));
			vec3 body = mix(bub_tint * 0.22, bub_tint * 0.95, rim);
			col = body + vec3(0.75, 0.95, 0.78) * glint * 0.72 + vec3(0.45, 0.70, 0.85) * lightning * 0.30;
			// Translucent center, crisp rim so it never reads as a solid yellow ball.
			a = dome * mix(0.22, 0.88, max(rim, glint)) * bubble_color.a * v_alpha;
		} else {
			// Rupture pop: crisp expanding micro-ring + 3 tiny fizz droplets flicking upward.
			float pop_t = clamp((v_phase - 0.72) / 0.28, 0.0, 1.0);
			vec2 rp = vec2(p.x, (p.y - 0.18) * 1.55);
			float rr = length(rp);
			float ring_rad = mix(0.48, 0.95, pop_t);
			float ring = smoothstep(0.14, 0.03, abs(rr - ring_rad)) * (1.0 - pop_t);
			float flip = v_seed > 0.5 ? 1.0 : -1.0;
			float d1 = smoothstep(0.16, 0.04, length(p - vec2(-0.34 * flip * (0.4 + pop_t), 0.15 - pop_t * 0.78)));
			float d2 = smoothstep(0.14, 0.04, length(p - vec2(0.28 * flip * (0.5 + pop_t), 0.10 - pop_t * 0.92)));
			float d3 = smoothstep(0.12, 0.03, length(p - vec2(0.05 * flip, 0.08 - pop_t * 0.65)));
			float spray = max(ring * 0.75, max(d1, max(d2, d3)));
			col = bub_tint * 1.15 + vec3(0.5, 0.7, 0.6) * lightning * 0.35;
			a = spray * (1.0 - pop_t * 0.65) * bubble_color.a * v_alpha;
		}
	}

	if (a < 0.015) {
		discard;
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 0.85);
}
