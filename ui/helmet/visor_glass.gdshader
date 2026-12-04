shader_type canvas_item;
// Procedural 1987 hazmat helmet visor glass overlay.
// Zero screen-texture reads (WebGL2/Compatibility safe & fast).
// Renders subtle peripheral glass tint, curved specular sheen, acid drops that
// hit, bead and run down the glass while the wearer is exposed (and slide off
// when they reach shelter), rhythmic breath fog rising from the lower
// respirator valves, faint edge smudge, suit-breach gasket glow, and the
// stressed-polycarbonate haze behind the VisorCracks fracture webs.

// Acid drops: density (0 = clean glass), slide-off progress on reaching
// shelter (0..1), time since the wet spell began, and the Acid Storm tint.
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float rain_wipe : hint_range(0.0, 1.0) = 0.0;
uniform float rain_time = 0.0;
uniform float rain_acid : hint_range(0.0, 1.0) = 0.0;
uniform float acid_amount : hint_range(0.0, 1.0) = 0.0;
uniform float breath_amount : hint_range(0.0, 1.0) = 0.0;
uniform float breath_phase = 0.0;
uniform float breach_amount : hint_range(0.0, 1.0) = 0.0;
uniform float hurt_amount : hint_range(0.0, 1.0) = 0.0;
uniform float reduced_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec2 visor_shift = vec2(0.0, 0.0);
// Crack cluster growth per corner (x upper-right, y lower-left, z upper-left,
// w lower-right), breach-stage depth, and the stress-glint pulse.
uniform vec4 crack_corners = vec4(0.0);
uniform float crack_deep : hint_range(0.0, 1.0) = 0.0;
uniform float crack_pulse : hint_range(0.0, 1.0) = 0.0;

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

// The drops live on the 240-line grid so they read as chunky tape pixels.
const vec2 VIRT = vec2(320.0, 240.0);

// One drop per tall cell: it hits (splash ring), beads, then runs down the
// cell leaving a thin wet trail, and reseeds each cycle. `big` drops run;
// small ones only bead. Returns vec4(body, outline, glint, trail) and the
// lit lower crescent (light refracted through the bead).
vec4 drop_layer(vec2 puv, vec2 grid, float seed, float big, float rad_px, float t, out float crescent) {
	crescent = 0.0;
	vec2 st = puv * grid;
	vec2 cell = floor(st);
	vec2 cell_px = VIRT / grid;
	vec2 at = fract(st) * cell_px;
	// The small beads sit high in each row and never run. Skip the rest of
	// that row before hashing its cell, including space for an impact ring.
	if (big < 0.5 && at.y > cell_px.y * 0.3 + (rad_px * 3.7 + 0.6) * (1.0 + rain_wipe * 1.6)) {
		return vec4(0.0);
	}
	// Fewer drops across the middle of the view than at the edges.
	vec2 centre = ((cell + 0.5) / grid * 2.0 - 1.0) * vec2(0.92, 1.04);
	float zone = mix(0.42, 1.0, smoothstep(0.0225, 0.64, dot(centre, centre)));
	float h_period = hash21(cell + vec2(seed, 3.7));
	float h_phase = hash21(cell + vec2(11.3, seed));
	float period = mix(2.6, 5.4, h_period);
	float cyc_f = t / period + h_phase;
	float cyc = floor(cyc_f);
	float ph = fract(cyc_f);
	float h_on = hash21(cell + vec2(cyc * 1.37 + seed, 5.1));
	if (h_on > rain_amount * zone * 0.9) {
		return vec4(0.0);
	}
	float h_x = hash21(cell + vec2(seed * 2.1, cyc * 2.71 + 0.3));
	// The drop lands at its cycle start, or staggered just after this wet
	// spell began, whichever is later.
	float cycle_start = (cyc - h_phase) * period;
	float land = max(cycle_start, h_x * 0.9);
	float age = t - land;
	if (age < 0.0) {
		return vec4(0.0);
	}
	float h_y = hash21(cell + vec2(cyc * 0.53 + 9.0, seed));
	float r = rad_px * mix(0.75, 1.3, h_y) * mix(0.55, 1.0, smoothstep(0.0, 0.1, age));
	vec2 c = vec2(mix(0.2, 0.8, h_x), mix(0.1, 0.3, h_y)) * cell_px;
	float run = big * smoothstep(mix(0.4, 0.6, h_period), 1.0, age / period);
	float run_px = run * run * cell_px.y * 0.55;
	vec2 d = at - (c + vec2(0.0, run_px));
	// A running drop stretches; a sliding one (wipe) stretches more.
	d.y /= 1.0 + run * 0.5 + rain_wipe * 1.6;
	r *= 1.0 - run * 0.25;
	float dist = length(d);
	float body = step(dist, r);
	float rim = body * step(r - 1.0, dist);
	crescent = body * (1.0 - rim) * step(r * 0.2, d.y);
	float glint = body * step(length(d + vec2(r * 0.4, r * 0.45)), 0.7);
	// Splash ring for the first moment after impact.
	float k = clamp(age / 0.16, 0.0, 1.0);
	float splash = (1.0 - reduced_flash) * step(abs(dist - r * (1.0 + 1.8 * k)), 0.6) * (1.0 - k);
	// Wet trail above a running drop.
	float trail = big * step(abs(d.x), 0.5) * step(c.y, at.y) * step(at.y, c.y + run_px) * (1.0 - ph) * 0.8;
	float fade = smoothstep(0.0, mix(0.06, 0.2, reduced_flash), age) * (1.0 - smoothstep(0.9, 1.0, ph));
	crescent *= fade;
	return vec4(body * fade, rim * fade, max(glint * fade, splash), trail);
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

	// 4. Acid drops on the outer glass (no screen reads: tinted beads with a
	// dark meniscus and a one-pixel glint). They slide off as a sheet when the
	// wearer reaches shelter.
	if (rain_amount > 0.01) {
		vec2 puv = (floor(UV * VIRT) + 0.5) / VIRT;
		float slide = rain_wipe * rain_wipe * mix(0.62, 0.86, abs(puv.x * 2.0 - 1.0));
		puv.y -= slide;
		float lit_big;
		float lit_small;
		vec4 big = drop_layer(puv, vec2(14.0, 4.0), 1.0, 1.0, 2.8, rain_time, lit_big);
		vec4 small = drop_layer(puv + vec2(0.031, 0.017), vec2(30.0, 9.0), 7.0, 0.0, 1.5, rain_time * 0.9, lit_small);
		float clear = step(0.0, puv.y) * (1.0 - smoothstep(0.22, 1.0, rain_wipe));
		float body = max(big.x, small.x) * clear;
		float rim = max(big.y, small.y) * clear;
		float glint = max(big.z, small.z * 0.7) * clear;
		float lit = max(lit_big, lit_small) * clear;
		float trail = big.w * clear;
		// Pixel-art bead: dark outline, see-through tinted body, a lit lower
		// crescent and a one-pixel glint. Acid Storm drops go sickly green.
		vec3 tint = mix(vec3(0.5, 0.72, 0.66), vec3(0.6, 0.95, 0.12), rain_acid);
		float soft = 1.0 - reduced_flash * 0.3;
		col = mix(col, tint * 0.6, trail * 0.7);
		col = mix(col, tint * 0.35, body);
		col = mix(col, tint, lit * 0.85);
		col = mix(col, vec3(0.01, 0.03, 0.02), rim);
		col = mix(col, vec3(0.95, 1.0, 0.88), glint * soft);
		alpha = max(alpha, body * 0.34 + rim * 0.22 + lit * 0.14 + trail * 0.2 + glint * 0.4 * soft);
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

	// 7. Stressed polycarbonate around each fracture cluster: a faint dark
	// refraction shadow with a cool milky craze sheen, corners only (the
	// sightline ellipse is masked out). Deepens and edge-lights at breach.
	if (dot(crack_corners, vec4(1.0)) > 0.001) {
		vec2 a = vec2(p.x * 1.333, p.y);
		float c_ur = exp(-dot(a - vec2(1.20, -0.86), a - vec2(1.20, -0.86)) * 5.0) * crack_corners.x;
		float c_ll = exp(-dot(a - vec2(-1.21, 0.86), a - vec2(-1.21, 0.86)) * 5.5) * crack_corners.y;
		float c_ul = exp(-dot(a - vec2(-1.20, -0.84), a - vec2(-1.20, -0.84)) * 5.8) * crack_corners.z;
		float c_lr = exp(-dot(a - vec2(1.21, 0.85), a - vec2(1.21, 0.85)) * 6.0) * crack_corners.w;
		float stress = (c_ur + c_ll + c_ul + c_lr) * smoothstep(0.86, 1.08, length(p));
		float craze = smoothstep(0.55, 0.9, vnoise(uv * vec2(42.0, 31.0)) * vnoise(uv * vec2(9.0, 7.0) + 3.1));
		vec3 shadow = vec3(0.0, 0.012, 0.02);
		col = mix(col, shadow, clamp(stress * (0.55 + 0.35 * crack_deep), 0.0, 0.8));
		col = mix(col, vec3(0.70, 0.86, 0.92), clamp(stress * craze * (0.45 + 0.8 * crack_pulse), 0.0, 0.6));
		alpha += stress * (0.10 + 0.08 * crack_deep) + stress * craze * 0.05 + stress * crack_pulse * 0.06;
		float b_pulse = 0.78 + 0.22 * sin(TIME * 5.2) * (1.0 - reduced_flash);
		col = mix(col, vec3(0.95, 0.24, 0.18), clamp(stress * crack_deep * 0.35 * b_pulse, 0.0, 0.5));
	}

	// 8. Damage peripheral shock rim.
	if (hurt_amount > 0.01) {
		float rim = smoothstep(0.58, 1.12, rad) * hurt_amount;
		col = mix(col, vec3(0.95, 0.14, 0.16), clamp(rim * 0.85, 0.0, 1.0));
		alpha += rim * 0.20;
	}

	COLOR = vec4(col, clamp(alpha, 0.0, 0.62));
}
