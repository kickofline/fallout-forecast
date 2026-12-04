shader_type spatial;
// Acid puddle warning layer (weather/puddle.gd): steam wisps rising off the
// surface and bubbles that swell and pop. One small merged mesh per puddle,
// animated entirely here so it costs no CPU; works on web (Compatibility).
//
// Per vertex: VERTEX = particle centre on the unit puddle disc (the node
// inherits the puddle's radius scale), COLOR.r = seed, COLOR.g = kind
// (0 steam, 1 bubble), UV2 = corner offset (-0.5..0.5), expanded in view
// space so the sprites keep their size at any puddle radius.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;

uniform float growth : hint_range(0.0, 1.0) = 0.0;
uniform float acid : hint_range(0.0, 1.0) = 0.0;
uniform float rain : hint_range(0.0, 1.0) = 0.0;
// Per puddle, so neighbours don't bubble in lockstep.
uniform float time_offset = 0.0;
uniform vec4 steam_color : source_color = vec4(0.76, 0.92, 0.60, 0.40);
uniform vec4 bubble_color : source_color = vec4(0.80, 1.0, 0.36, 0.95);

varying float v_alpha;
varying float v_kind;

float bayer4(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	int i = x + y * 4;
	float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return m[i] / 16.0;
}

void vertex() {
	float seed = COLOR.r;
	v_kind = step(0.5, COLOR.g);
	vec3 local = VERTEX;
	vec2 size;
	// Only part of the set is live on a small puddle; all of it once grown.
	float live = step(seed, 0.2 + growth * 0.9);
	float t = TIME + time_offset;
	if (v_kind < 0.5) {
		float ph = fract(t * (0.28 + 0.16 * seed) + seed * 7.31);
		local.y += ph * (0.7 + 0.7 * seed) * (0.6 + 0.6 * acid);
		local.x += sin(ph * 5.0 + seed * 20.0) * 0.06;
		local.z += cos(ph * 4.0 + seed * 11.0) * 0.06;
		size = vec2(0.55, 0.75) * (0.55 + ph * 1.0);
		v_alpha = sin(ph * 3.14159) * smoothstep(0.12, 0.6, growth) * (0.45 + 0.55 * max(acid, rain * 0.6)) * live;
	} else {
		float ph = fract(t * (0.55 + 0.7 * seed) + seed * 5.17);
		float swell = smoothstep(0.0, 0.8, ph);
		float pop = smoothstep(0.8, 0.86, ph);
		size = vec2(0.12) * (0.35 + 0.65 * swell) * (1.0 + pop * 0.9);
		v_alpha = (1.0 - smoothstep(0.86, 1.0, ph)) * smoothstep(0.05, 0.35, growth) * (0.55 + 0.45 * acid) * live;
	}
	vec4 c = MODELVIEW_MATRIX * vec4(local, 1.0);
	c.xy += UV2 * size;
	VERTEX = c.xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a;
	vec3 col;
	if (v_kind < 0.5) {
		// Soft wisp, broken into a few bands and dithered: no blending smear.
		p.x += 0.22 * sin(p.y * 2.8 + TIME * 1.6);
		r = length(p);
		float blob = clamp(1.0 - r, 0.0, 1.0);
		blob *= blob * (0.75 + 0.25 * sin(p.y * 7.0 + p.x * 3.0));
		float q = floor(blob * v_alpha * 5.0 + bayer4(FRAGCOORD.xy)) / 5.0;
		a = q * steam_color.a;
		col = steam_color.rgb;
	} else {
		// Bubble: bright rim, darker dome, a glint.
		float disc = step(r, 1.0);
		float rim = smoothstep(0.55, 0.95, r);
		col = mix(bubble_color.rgb * 0.55, bubble_color.rgb * 1.25, rim);
		col += vec3(0.5) * step(length(p - vec2(-0.35, -0.35)), 0.22);
		a = disc * bubble_color.a * v_alpha;
	}
	if (a < 0.01) {
		discard;
	}
	ALBEDO = col;
	ALPHA = a;
}
