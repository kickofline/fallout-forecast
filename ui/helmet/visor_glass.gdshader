shader_type canvas_item;
// Procedural 1987 hazmat helmet visor glass overlay.
// Zero screen-texture reads (WebGL2/Compatibility safe & fast).
// Renders subtle peripheral glass tint, curved specular sheen, crisp micro rain
// droplets & thin trickle streaks when exposed, rhythmic breath fog rising from
// the lower respirator valves, faint edge smudge, and suit-breach gasket glow.

uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float acid_amount : hint_range(0.0, 1.0) = 0.0;
uniform float breath_amount : hint_range(0.0, 1.0) = 0.0;
uniform float breath_phase = 0.0;
uniform float breach_amount : hint_range(0.0, 1.0) = 0.0;
uniform float hurt_amount : hint_range(0.0, 1.0) = 0.0;
uniform float reduced_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec2 visor_shift = vec2(0.0, 0.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Crisp polycarbonate rain bead + slender trickle trail. Returns vec2(body, specular).
vec2 rain_layer(vec2 uv, float scale_x, float scale_y, float t) {
	vec2 grid = vec2(scale_x, scale_y);
	vec2 st = uv * grid;
	float col = floor(st.x);
	float seed = hash21(vec2(col, scale_x));
	float speed = 0.16 + seed * 0.24;
	st.y -= t * speed + seed * 19.0;
	vec2 id = floor(st);
	vec2 f = fract(st) - 0.5;
	float n = hash21(id + vec2(scale_x * 3.1, 7.3));
	if (n < 0.62) {
		return vec2(0.0);
	}
	float x_off = (n - 0.80) * 0.52 + sin(st.y * 2.2 + seed * 6.28) * 0.05;
	float y_off = -0.28 + 0.56 * fract(t * (0.24 + seed * 0.18) + n * 5.0);
	// Slightly teardrop-elongated aspect.
	vec2 d = vec2((f.x - x_off) * (scale_y / scale_x) * 2.3, (f.y - y_off) * 1.15);
	float dist = length(d);
	float bead = smoothstep(0.16, 0.09, dist);
	// Dark meniscus edge + sharp top-left specular highlight makes droplets read as glass!
	float rim = smoothstep(0.18, 0.12, dist) * (1.0 - smoothstep(0.11, 0.05, dist));
	float glint = smoothstep(0.065, 0.015, length(d - vec2(-0.035, -0.045)));
	// Slender wet trickle behind the sliding bead.
	float behind = step(f.y, y_off) * smoothstep(y_off - 0.42, y_off, f.y);
	float trail = smoothstep(0.055, 0.012, abs(d.x)) * behind * 0.34;
	return vec2(clamp(bead * 0.48 + rim * 0.45 + trail, 0.0, 1.0), clamp(glint * 0.95 + rim * 0.35, 0.0, 1.0));
}

void fragment() {
	vec2 uv = UV + visor_shift;
	vec2 p = uv * 2.0 - 1.0;
	vec2 ep = vec2(p.x * 0.92, p.y * 1.04);
	float rad = length(ep);

	// 1. Subtle tinted glass edge darkening + optical rim curvature.
	float edge_mask = smoothstep(0.60, 1.24, rad);
	vec3 col = vec3(0.025, 0.06, 0.075);
	float alpha = edge_mask * 0.22;

	// 2. Curved top visor polycarbonate specular sheen arc.
	float brow_arc = abs(p.y + 0.85 - 0.14 * p.x * p.x);
	float sheen = smoothstep(0.075, 0.0, brow_arc) * smoothstep(1.02, 0.25, abs(p.x));
	col = mix(col, vec3(0.48, 0.78, 0.82), sheen * 0.38);
	alpha += sheen * 0.05;

	// 3. Faint peripheral glass smudges (strictly outer ring, center stays crystal clear).
	float outer_ring = smoothstep(0.60, 1.04, rad);
	float smudge = vnoise(uv * vec2(8.0, 6.0) + vec2(1.4, 2.7)) * vnoise(uv * vec2(16.0, 12.0));
	float smudge_vis = smoothstep(0.32, 0.68, smudge) * outer_ring * 0.07;
	col = mix(col, vec3(0.50, 0.64, 0.68), smudge_vis * 2.0);
	alpha += smudge_vis;

	// 4. Crisp micro rain droplets & trickle trails on outer/upper visor glass.
	if (rain_amount > 0.01) {
		float t = mod(TIME, 900.0) * (1.0 - reduced_flash * 0.45);
		float drop_zone = clamp(smoothstep(0.38, 0.86, rad) + smoothstep(-0.42, -0.96, p.y) * 0.42, 0.0, 1.0);
		vec2 r1 = rain_layer(uv, 26.0, 11.0, t);
		vec2 r2 = rain_layer(uv + vec2(0.37, 0.19), 42.0, 17.0, t * 0.68) * 0.72;
		float body = clamp(r1.x + r2.x, 0.0, 1.0) * rain_amount * drop_zone;
		float spec = clamp(r1.y + r2.y, 0.0, 1.0) * rain_amount * drop_zone;
		vec3 rain_tint = mix(vec3(0.52, 0.86, 0.90), vec3(0.58, 0.94, 0.36), clamp(acid_amount * 0.75 + 0.22, 0.0, 1.0));
		col = mix(col, rain_tint, clamp(body * 1.15, 0.0, 1.0));
		col = mix(col, vec3(0.92, 1.0, 0.96), clamp(spec * 0.85, 0.0, 1.0));
		alpha += body * 0.28 + spec * 0.26;
	}

	// 5. Rhythmic breath fog rising from the twin lower respirator exhalation valves.
	if (breath_amount > 0.01) {
		float exhale = 0.5 + 0.5 * sin(breath_phase);
		float fog_pulse = mix(0.35, 1.0, exhale * (1.0 - reduced_flash * 0.55));
		vec2 b_left = (uv - vec2(0.34, 1.04)) * vec2(1.45, 2.4);
		vec2 b_right = (uv - vec2(0.66, 1.04)) * vec2(1.45, 2.4);
		float lobe = exp(-dot(b_left, b_left) * 2.4) + exp(-dot(b_right, b_right) * 2.4);
		float mist_tex = 0.62 + 0.38 * vnoise(uv * vec2(9.0, 7.0) + vec2(0.0, -TIME * 0.08));
		float fog = clamp(lobe * 0.65, 0.0, 1.0) * mist_tex * breath_amount * fog_pulse;
		vec3 fog_col = mix(vec3(0.70, 0.82, 0.84), vec3(0.76, 0.86, 0.66), acid_amount * 0.45);
		col = mix(col, fog_col, clamp(fog * 0.85, 0.0, 0.72));
		alpha += fog * 0.18;
	}

	// 6. Suit breach gasket warning glow (outer rim only; hairline glass crack drawn in VisorFrame).
	if (breach_amount > 0.01) {
		float b_pulse = 1.0 - reduced_flash * 0.55 + (0.24 * sin(TIME * 6.5)) * (1.0 - reduced_flash);
		float gasket = smoothstep(0.68, 1.12, rad) * breach_amount * b_pulse;
		col = mix(col, vec3(0.95, 0.22, 0.18), clamp(gasket * 0.85, 0.0, 1.0));
		alpha += gasket * 0.18;
	}

	// 7. Damage peripheral shock rim.
	if (hurt_amount > 0.01) {
		float rim = smoothstep(0.58, 1.12, rad) * hurt_amount;
		col = mix(col, vec3(0.95, 0.14, 0.16), clamp(rim * 0.85, 0.0, 1.0));
		alpha += rim * 0.20;
	}

	COLOR = vec4(col, clamp(alpha, 0.0, 0.62));
}
