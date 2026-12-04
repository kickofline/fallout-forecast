shader_type spatial;
// Lightweight atmospheric acid puddle for Web Compatibility (GL3 / WebGL2):
// - Single unshaded pass (no screen/depth texture copy, no per-OmniLight shader
//   variants) with automatic exponential storm fog.
// - Matches desktop silhouette, darkened wet-asphalt bleed border, deep dark
//   reflective water, swirling toxic veins, iridescent sheen, and crisp ripples.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 water_color : source_color = vec4(0.06, 0.22, 0.12, 0.88);
uniform vec4 rim_color : source_color = vec4(0.46, 0.94, 0.26, 0.85);
uniform vec3 sky_reflect_color : source_color = vec3(0.14, 0.20, 0.26);
uniform vec3 moon_dir = vec3(-0.78, 0.34, -0.52);

uniform float rain_intensity : hint_range(0.0, 1.0) = 0.5;
uniform float acid_amount : hint_range(0.0, 1.0) = 0.0;
uniform float is_raining : hint_range(0.0, 1.0) = 1.0;
uniform float undertow_mix : hint_range(0.0, 1.0) = 0.0;
uniform float lightning_flash : hint_range(0.0, 1.5) = 0.0;
uniform float puddle_seed = 0.0;
uniform float growth : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

vec3 ripple_layer(vec2 xz, float scale, float speed, float seed_offset) {
	vec2 p = xz * scale;
	vec2 cell = floor(p);
	vec2 f = fract(p);

	vec2 rnd = hash22(cell + seed_offset);
	float cycle = TIME * speed + rnd.x * 7.13 + rnd.y * 3.71;
	float phase = fract(cycle);
	float gen = floor(cycle);
	float active = step(1.0 - clamp(rain_intensity * 0.90 + 0.08, 0.0, 0.95), hash21(cell + seed_offset + gen * 13.7));
	if (active < 0.5) {
		return vec3(0.0);
	}

	vec2 center = 0.24 + 0.52 * hash22(cell + seed_offset + gen * 2.7);
	vec2 delta = f - center;
	float dist = length(delta);

	float ring_r = mix(0.02, 0.39, pow(phase, 0.8));
	float width = mix(0.016, 0.034, phase);
	float diff = dist - ring_r;
	float env = exp(-(diff * diff) / max(width * width, 0.0002));
	float life = smoothstep(0.0, 0.07, phase) * (1.0 - smoothstep(0.42, 1.0, phase));
	float crest = exp(-(diff * diff) / max((width * 0.55) * (width * 0.55), 0.0001)) * life;
	vec2 dir = dist > 0.0001 ? delta / dist : vec2(0.0);
	return vec3(dir * sin(diff * 68.0) * env * life, crest);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 lp = (UV - 0.5) * 2.8;
	float ang = atan(lp.y, lp.x);
	float dist = length(lp);

	vec2 seed_v = vec2(puddle_seed * 3.71, puddle_seed * 1.93);
	float n_lobe = vnoise(lp * 1.85 + seed_v);
	float wobble = 0.060 * sin(ang * 2.0 + puddle_seed * 5.1)
		+ 0.044 * cos(ang * 3.0 - puddle_seed * 8.7)
		+ 0.024 * sin(ang * 5.0 + puddle_seed * 14.3)
		+ (n_lobe - 0.5) * 0.14;
	float edge_r = clamp(0.97 + wobble, 0.80, 1.08);

	float bleed_w = mix(0.16, 0.27, n_lobe) * mix(0.55, 1.0, growth);
	float outer_r = edge_r + bleed_w;
	if (dist > outer_r) {
		discard;
	}

	float grit = vnoise(v_world_pos.xz * 6.5 + seed_v);
	float bleed_t = smoothstep(outer_r, edge_r - 0.015, dist);
	float bleed_mask = bleed_t * bleed_t * mix(0.70, 1.06, grit);

	float liquid_mask = smoothstep(edge_r + 0.020, edge_r - 0.025, dist);
	float depth_t = smoothstep(edge_r, edge_r - 0.34, dist);

	vec3 rip = vec3(0.0);
	if (rain_intensity > 0.02 && liquid_mask > 0.01) {
		rip += ripple_layer(v_world_pos.xz, 2.45, 1.50, 1.7);
		rip += ripple_layer(v_world_pos.xz + vec2(3.1, 1.9), 3.85, 2.15, 19.3) * 0.72;
	}
	float shimmer = sin(v_world_pos.x * 6.5 + TIME * 2.3) * cos(v_world_pos.z * 5.8 - TIME * 1.9);
	vec2 grad = (rip.xy * (0.14 + 0.18 * rain_intensity) + vec2(shimmer, -shimmer) * 0.014) * liquid_mask;

	vec3 n_world = normalize(vec3(grad.x, 1.0, grad.y));
	vec3 cam_world = INV_VIEW_MATRIX[3].xyz;
	vec3 v_world = normalize(cam_world - v_world_pos);
	float ndotv = clamp(dot(n_world, v_world), 0.0, 1.0);
	float fresnel = mix(0.24, 0.94, pow(1.0 - ndotv, 2.2));
	vec3 r_world = reflect(-v_world, n_world);

	// Analytical storm sky + procedural warm streetlamp/neon sheen + moon glint + lightning.
	float sky_up = clamp(r_world.y, 0.0, 1.0);
	vec3 horizon_bounce = mix(vec3(0.20, 0.26, 0.26), vec3(0.24, 0.46, 0.16), acid_amount);
	vec3 sky_refl = mix(sky_reflect_color * 1.25 + horizon_bounce * 0.36, sky_reflect_color * 0.30, pow(sky_up, 0.68));
	// Soft localized streetlamp/neon reflection bands on grazing water (approximates desktop SSR).
	float street_glint = pow(max(0.0, sin(r_world.x * 5.2 + v_world_pos.x * 0.18) * cos(r_world.z * 4.7 + v_world_pos.z * 0.18)), 4.0);
	vec3 lamp_tint = mix(vec3(0.85, 0.58, 0.28), vec3(0.45, 0.92, 0.40), 0.35 + 0.45 * acid_amount);
	sky_refl += lamp_tint * street_glint * (1.0 - sky_up * 0.75) * (0.48 + 0.28 * clamp(rip.z, 0.0, 1.0));
	float moon_spec = pow(max(dot(r_world, normalize(moon_dir)), 0.0), 32.0);
	sky_refl += vec3(0.78, 0.94, 0.88) * moon_spec * (0.65 - 0.30 * rain_intensity);
	sky_refl += vec3(0.76, 0.96, 1.0) * lightning_flash * (0.55 + 0.85 * clamp(rip.z, 0.0, 1.0));

	// Domain-warped swirling subsurface toxic veins & subtle oil sheen.
	float t_flow = TIME * (0.14 + 0.10 * acid_amount);
	vec2 wuv = v_world_pos.xz * 0.85 + seed_v * 0.35;
	vec2 warp = vec2(
		vnoise(wuv + vec2(t_flow, -t_flow * 0.7)),
		vnoise(wuv * 1.45 - vec2(t_flow * 0.65, t_flow * 0.95))
	) - 0.5;
	float swirl = vnoise(wuv * 1.65 + warp * 1.35 + vec2(0.0, t_flow * 0.55));
	float swirl2 = vnoise(wuv * 3.2 - warp * 0.8 - vec2(t_flow * 0.4, 0.0));
	float veins = pow(clamp(1.0 - abs(swirl * 2.0 - 1.0), 0.0, 1.0), 3.5) * (0.50 + 0.50 * swirl2);

	float film_p = swirl * 4.5 + ndotv * 3.2 + puddle_seed;
	vec3 oil_irid = mix(0.5 + 0.5 * cos(film_p + vec3(0.7, 2.1, 3.8)), vec3(0.20, 0.74, 0.36), 0.45);
	float oil_mask = smoothstep(0.35, 0.82, swirl2) * depth_t * (0.06 + 0.12 * (1.0 - ndotv));

	// Contact crease grounds the liquid edge cleanly into the darkened asphalt bleed ring.
	float contact_crease = exp(-pow((dist - edge_r) / 0.024, 2.0)) * 0.55;
	vec3 body_col = mix(vec3(0.012, 0.036, 0.026), vec3(0.020, 0.064, 0.018), acid_amount);
	body_col = mix(body_col, vec3(0.016, 0.080, 0.108), undertow_mix * 0.82);
	body_col *= (1.0 - contact_crease * 0.6);

	vec3 vein_col = mix(vec3(0.22, 0.70, 0.18), vec3(0.42, 0.94, 0.18), acid_amount);
	vein_col = mix(vein_col, vec3(0.18, 0.88, 0.96), undertow_mix);
	float vein_str = (0.20 + 0.28 * growth) * (0.52 + 0.48 * acid_amount) * (0.68 + 0.32 * is_raining);
	vec3 subsurface = vein_col * veins * vein_str * (0.45 + 0.55 * depth_t)
		+ vein_col * (0.036 + 0.064 * acid_amount) * growth * depth_t;

	// Natural broken shoreline chemical meniscus.
	float shore_band = smoothstep(edge_r - 0.004, edge_r - 0.036, dist)
		* smoothstep(edge_r - 0.135, edge_r - 0.026, dist);
	float shore_break = smoothstep(0.18, 0.88, swirl2 * 0.65 + grit * 0.35);
	vec3 shore_col = mix(rim_color.rgb * 0.80, vec3(0.54, 0.96, 0.24), acid_amount);
	shore_col = mix(shore_col, vec3(0.28, 0.94, 1.0), undertow_mix);
	float shore_glow = shore_band * mix(0.42, 1.0, shore_break)
		* (0.34 + 0.48 * is_raining) * (0.58 + 0.42 * acid_amount) * smoothstep(0.05, 0.45, growth);

	// Crisp ripple crests & fine circular effervescent micro-fizz specks.
	float crest = clamp(rip.z, 0.0, 1.0) * (0.34 + 0.48 * rain_intensity) * liquid_mask;
	vec3 crest_col = mix(mix(sky_refl * 1.5 + vec3(0.22, 0.42, 0.26), vec3(0.58, 0.96, 0.32), 0.34 + 0.40 * acid_amount),
		vec3(0.38, 0.95, 1.0), undertow_mix);

	vec2 fgrid = v_world_pos.xz * 18.0;
	vec2 fcell = floor(fgrid);
	vec2 fpos = fract(fgrid);
	vec2 frnd = hash22(fcell + puddle_seed * 1.9);
	float fphase = fract(TIME * (1.2 + frnd.x * 1.4) + frnd.y * 9.3);
	float fdot = smoothstep(0.24, 0.08, length(fpos - (0.25 + 0.5 * frnd)));
	float fpop = smoothstep(0.0, 0.15, fphase) * (1.0 - smoothstep(0.22, 0.42, fphase));
	float fizz_zone = clamp(veins * 1.4 + shore_band * 1.2 + 0.18 * acid_amount, 0.0, 1.0);
	float fizz = fdot * fpop * step(0.66 - 0.20 * acid_amount, frnd.x) * fizz_zone * growth * liquid_mask;

	vec3 refl_tint = mix(vec3(0.84, 0.96, 0.90), vec3(0.76, 0.96, 0.72), acid_amount);
	vec3 liquid_col = body_col
		+ sky_refl * refl_tint * fresnel * (0.60 + 0.24 * lightning_flash)
		+ oil_irid * oil_mask
		+ subsurface
		+ shore_col * shore_glow * 0.64
		+ crest_col * crest * 0.46
		+ mix(vec3(0.66, 1.0, 0.38), vec3(0.45, 0.98, 1.0), undertow_mix) * fizz * (0.52 + 0.32 * acid_amount);

	vec3 wet_col = vec3(0.010, 0.015, 0.013) + sky_refl * fresnel * 0.14 * bleed_mask;

	ALBEDO = mix(wet_col, liquid_col, liquid_mask);
	float wet_alpha = clamp(bleed_mask * 0.68 * smoothstep(0.02, 0.28, growth), 0.0, 0.74);
	float liq_alpha = clamp(mix(0.80, 0.96, fresnel * 0.65 + depth_t * 0.30), 0.0, 0.96);
	ALPHA = mix(wet_alpha, liq_alpha, liquid_mask);
}
