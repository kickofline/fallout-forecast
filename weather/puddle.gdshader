shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert, specular_schlick_ggx;

// Grounded atmospheric acid-rain puddle (desktop Forward+):
// - Organic multi-frequency silhouette with darkened porous wet-asphalt bleed ring
// - Deep oil-dark reflective water with 5-step SSR (neon signs, streetlamps, skyline)
//   plus storm sky, moon glint and lightning flash fallback
// - Swirling subsurface toxic emerald/chartreuse veins & subtle oil-film iridescence
// - Fine multi-scale raindrop ripple rings + micro-effervescent surface fizz
// - Broken natural chemical shoreline meniscus (shifts cyan-teal under Undertow)

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;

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

// Fine animated raindrop ripple ring in world XZ.
// Returns vec3(grad_x, grad_z, crisp_crest).
vec3 ripple_layer(vec2 xz, float scale, float speed, float seed_offset) {
	vec2 p = xz * scale;
	vec2 cell = floor(p);
	vec2 f = fract(p);

	vec2 rnd = hash22(cell + seed_offset);
	float cycle = TIME * speed + rnd.x * 7.13 + rnd.y * 3.71;
	float phase = fract(cycle);
	float gen = floor(cycle);

	// Stagger active drops by rain intensity so drizzle feels sparse and downpour lively.
	float active = step(1.0 - clamp(rain_intensity * 0.92 + 0.08, 0.0, 0.96), hash21(cell + seed_offset * 1.3 + gen * 17.1));
	if (active < 0.5) {
		return vec3(0.0);
	}

	vec2 center = 0.22 + 0.56 * hash22(cell + seed_offset + gen * 3.1);
	vec2 delta = f - center;
	float dist = length(delta);

	float ring_r = mix(0.02, 0.40, pow(phase, 0.78));
	float width = mix(0.015, 0.032, phase);
	float diff = dist - ring_r;
	float env = exp(-(diff * diff) / max(width * width, 0.00018));
	float life = smoothstep(0.0, 0.06, phase) * (1.0 - smoothstep(0.40, 1.0, phase));

	// Tight leading crest + subtle trailing oscillation.
	float wave = sin(diff * 74.0) * env * life;
	float crest = exp(-(diff * diff) / max((width * 0.52) * (width * 0.52), 0.00008)) * life;
	vec2 dir = dist > 0.0001 ? delta / dist : vec2(0.0);
	return vec3(dir * wave, crest);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Local puddle coordinates [-1.4, +1.4] on the 2.8x2.8 quad.
	// Physics hazard radius = 1.0; wet-asphalt bleed extends smoothly past 1.0.
	vec2 lp = (UV - 0.5) * 2.8;
	float ang = atan(lp.y, lp.x);
	float dist = length(lp);

	// Multi-frequency organic shoreline silhouette (angular harmonics + 2D noise lobes).
	vec2 seed_v = vec2(puddle_seed * 3.71, puddle_seed * 1.93);
	float n_lobe = vnoise(lp * 1.85 + seed_v);
	float n_detail = vnoise(lp * 5.2 - seed_v * 1.4);
	float wobble = 0.060 * sin(ang * 2.0 + puddle_seed * 5.1)
		+ 0.044 * cos(ang * 3.0 - puddle_seed * 8.7)
		+ 0.024 * sin(ang * 5.0 + puddle_seed * 14.3)
		+ (n_lobe - 0.5) * 0.14
		+ (n_detail - 0.5) * 0.045;
	float edge_r = clamp(0.97 + wobble, 0.79, 1.09);

	// Outer damp/darkened ground bleed extending organically past the liquid edge.
	float bleed_w = mix(0.16, 0.28, n_lobe) * mix(0.55, 1.0, growth);
	float outer_r = edge_r + bleed_w;
	if (dist > outer_r) {
		discard;
	}

	float grit = vnoise(v_world_pos.xz * 7.2 + seed_v);
	float bleed_t = smoothstep(outer_r, edge_r - 0.015, dist);
	float bleed_mask = bleed_t * bleed_t * mix(0.68, 1.08, grit);

	// Smooth transition from damp ground into liquid water at edge_r.
	float liquid_mask = smoothstep(edge_r + 0.018, edge_r - 0.024, dist);
	float depth_t = smoothstep(edge_r, edge_r - 0.34, dist);

	// Multi-scale crisp raindrop ripples + directional wind micro-chop.
	vec3 rip = vec3(0.0);
	if (rain_intensity > 0.02 && liquid_mask > 0.01) {
		rip += ripple_layer(v_world_pos.xz, 2.35, 1.45, 1.7);
		rip += ripple_layer(v_world_pos.xz + vec2(3.1, 1.9), 3.65, 2.05, 19.3) * 0.80;
		rip += ripple_layer(v_world_pos.xz + vec2(-2.4, 4.7), 5.10, 2.65, 43.1) * 0.55;
	}
	float wind_a = sin(v_world_pos.x * 7.5 + v_world_pos.z * 3.2 + TIME * 2.6);
	float wind_b = cos(v_world_pos.x * 4.1 - v_world_pos.z * 8.4 - TIME * 2.1);
	vec2 wind_grad = vec2(wind_a, wind_b) * (0.012 + 0.014 * rain_intensity);
	vec2 grad = (rip.xy * (0.14 + 0.18 * rain_intensity) + wind_grad) * liquid_mask;

	// Perturbed world & view normal.
	vec3 n_world = normalize(vec3(grad.x, 1.0, grad.y));
	vec3 n_view = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	NORMAL = n_view;

	vec3 v_view = normalize(-VERTEX);
	float ndotv = clamp(dot(n_view, v_view), 0.0, 1.0);
	float fresnel = mix(0.24, 0.96, pow(1.0 - ndotv, 2.3));

	vec3 r_view = reflect(-v_view, n_view);
	vec3 r_world = normalize((INV_VIEW_MATRIX * vec4(r_view, 0.0)).xyz);

	// Analytical storm sky + moon + lightning reflection fallback.
	float sky_up = clamp(r_world.y, 0.0, 1.0);
	vec3 sky_refl = mix(sky_reflect_color * 1.45, sky_reflect_color * 0.42, pow(sky_up, 0.65));
	float moon_spec = pow(max(dot(r_world, normalize(moon_dir)), 0.0), 36.0);
	sky_refl += vec3(0.76, 0.94, 0.88) * moon_spec * (0.60 - 0.30 * rain_intensity);
	sky_refl += vec3(0.76, 0.96, 1.0) * lightning_flash * (0.50 + 0.85 * clamp(rip.z, 0.0, 1.0));

	// 5-step Screen-Space Reflection (neon signs, streetlamps, buildings, trees).
	vec3 ssr_col = sky_refl;
	if (liquid_mask > 0.05 && r_view.z < 0.25) {
		float step_dists[5] = float[5](0.85, 2.1, 4.6, 9.2, 17.5);
		vec2 best_uv = vec2(-1.0);
		float ssr_hit = 0.0;
		for (int i = 0; i < 5; i++) {
			vec3 probe = VERTEX + r_view * step_dists[i];
			if (probe.z > -0.15) {
				continue;
			}
			vec4 clip = PROJECTION_MATRIX * vec4(probe, 1.0);
			vec2 suv = (clip.xy / clip.w) * 0.5 + 0.5;
			if (suv.x < 0.01 || suv.x > 0.99 || suv.y < 0.01 || suv.y > 0.99) {
				continue;
			}
			float sd = texture(depth_texture, suv).r;
			vec4 sview = INV_PROJECTION_MATRIX * vec4(suv * 2.0 - 1.0, sd, 1.0);
			sview.xyz /= sview.w;
			float dz = sview.z - probe.z;
			if (dz > -0.28 && dz < 5.5 && suv.y < SCREEN_UV.y + 0.02) {
				best_uv = suv;
				ssr_hit = 1.0;
				break;
			}
		}
		if (ssr_hit < 0.5) {
			vec3 far_probe = VERTEX + r_view * 11.0;
			if (far_probe.z < -0.2) {
				vec4 clip = PROJECTION_MATRIX * vec4(far_probe, 1.0);
				vec2 suv = (clip.xy / clip.w) * 0.5 + 0.5;
				if (suv.x > 0.02 && suv.x < 0.98 && suv.y > 0.02 && suv.y < SCREEN_UV.y) {
					best_uv = suv;
					ssr_hit = 0.72;
				}
			}
		}
		if (ssr_hit > 0.01) {
			vec2 edge_d = min(best_uv, 1.0 - best_uv);
			float border = smoothstep(0.01, 0.10, min(edge_d.x, edge_d.y));
			vec3 sampled = min(texture(screen_texture, best_uv).rgb, vec3(2.8));
			ssr_col = mix(sky_refl, sampled, ssr_hit * border);
		}
	}

	// Domain-warped swirling chemical currents & subsurface toxic veins.
	float t_flow = TIME * (0.14 + 0.10 * acid_amount);
	vec2 wuv = v_world_pos.xz * 0.85 + seed_v * 0.35;
	vec2 warp = vec2(
		vnoise(wuv + vec2(t_flow, -t_flow * 0.7)),
		vnoise(wuv * 1.45 - vec2(t_flow * 0.65, t_flow * 0.95))
	) - 0.5;
	float swirl = vnoise(wuv * 1.65 + warp * 1.45 + vec2(0.0, t_flow * 0.55));
	float swirl2 = vnoise(wuv * 3.4 - warp * 0.9 - vec2(t_flow * 0.4, 0.0));
	float vein_ridge = 1.0 - abs(swirl * 2.0 - 1.0);
	float veins = pow(clamp(vein_ridge, 0.0, 1.0), 3.6) * (0.50 + 0.50 * swirl2);

	// Subtle thin-film oil/chemical iridescence visible at oblique viewing angles.
	float film_p = swirl * 4.8 + swirl2 * 2.1 + ndotv * 3.4 + puddle_seed;
	vec3 oil_irid = 0.5 + 0.5 * cos(film_p + vec3(0.7, 2.1, 3.8));
	oil_irid = mix(oil_irid, vec3(0.18, 0.72, 0.36), 0.42);
	float oil_mask = smoothstep(0.32, 0.82, swirl2) * depth_t * (0.05 + 0.11 * (1.0 - ndotv));

	// Deep oil-dark reflective liquid base (preserves huge contrast for reflections & toxic veins).
	vec3 deep_downpour = vec3(0.012, 0.034, 0.025);
	vec3 deep_acid = vec3(0.018, 0.054, 0.016);
	vec3 body_col = mix(deep_downpour, deep_acid, acid_amount);
	body_col = mix(body_col, water_color.rgb * 0.14, 0.28);
	body_col = mix(body_col, vec3(0.014, 0.068, 0.092), undertow_mix * 0.82);

	// Subsurface toxic luminescence concentrated in sinuous veins (dark reflective pockets between them).
	vec3 vein_col = mix(vec3(0.18, 0.62, 0.16), vec3(0.36, 0.88, 0.16), acid_amount);
	vein_col = mix(vein_col, vec3(0.16, 0.86, 0.95), undertow_mix);
	float vein_strength = (0.14 + 0.22 * growth) * (0.46 + 0.48 * acid_amount) * (0.65 + 0.35 * is_raining);
	vec3 subsurface = vein_col * veins * vein_strength * (0.45 + 0.55 * depth_t);
	// Soft inner depth murk so center still reads as corrosive liquid, never washed out.
	subsurface += vein_col * (0.030 + 0.052 * acid_amount) * growth * depth_t;

	// Natural broken shoreline chemical meniscus (replaces thick solid cartoon sticker border).
	float shore_band = smoothstep(edge_r - 0.004, edge_r - 0.036, dist)
		* smoothstep(edge_r - 0.130, edge_r - 0.026, dist);
	float shore_break = smoothstep(0.18, 0.88, swirl2 * 0.65 + grit * 0.35);
	float shore_pulse = 0.86 + 0.14 * sin(TIME * 3.1 + ang * 3.0 + puddle_seed * 7.0);
	vec3 shore_col = mix(rim_color.rgb * 0.72, vec3(0.50, 0.94, 0.22), acid_amount);
	shore_col = mix(shore_col, vec3(0.28, 0.94, 1.0), undertow_mix);
	float shore_glow = shore_band * mix(0.40, 1.0, shore_break) * shore_pulse
		* (0.28 + 0.46 * is_raining) * (0.55 + 0.42 * acid_amount) * smoothstep(0.05, 0.45, growth);

	// Delicate dark contact crease right at liquid shoreline to anchor it to asphalt/gravel.
	float contact_crease = exp(-pow((dist - edge_r) / 0.022, 2.0)) * 0.55;

	// Effervescent micro-fizz flecks along veins and shallow edges.
	vec2 fgrid = v_world_pos.xz * 18.0;
	vec2 fcell = floor(fgrid);
	vec2 fpos = fract(fgrid);
	vec2 frnd = hash22(fcell + puddle_seed * 1.9);
	float fphase = fract(TIME * (1.2 + frnd.x * 1.4) + frnd.y * 9.3);
	float fdot = smoothstep(0.24, 0.08, length(fpos - (0.25 + 0.5 * frnd)));
	float fpop = smoothstep(0.0, 0.15, fphase) * (1.0 - smoothstep(0.22, 0.42, fphase));
	float fizz_zone = clamp(veins * 1.4 + shore_band * 1.2 + 0.18 * acid_amount, 0.0, 1.0);
	float fizz = fdot * fpop * step(0.68 - 0.22 * acid_amount, frnd.x) * fizz_zone * growth * liquid_mask;

	// Crisp delicate raindrop ripple crest glints (sky + muted toxic catch-light).
	float crest = clamp(rip.z, 0.0, 1.0) * (0.26 + 0.44 * rain_intensity) * liquid_mask;
	vec3 crest_col = mix(mix(sky_refl * 1.6 + vec3(0.18, 0.34, 0.22), vec3(0.56, 0.96, 0.32), 0.30 + 0.42 * acid_amount),
		vec3(0.36, 0.95, 1.0), undertow_mix);

	// Tinted liquid reflection: crisp on dark water, damped slightly in heavy murk.
	vec3 refl_tint = mix(vec3(0.84, 0.96, 0.90), vec3(0.76, 1.0, 0.72), acid_amount);
	vec3 liquid_refl = ssr_col * refl_tint * fresnel * (0.88 + 0.22 * lightning_flash);

	// Wet-asphalt bleed zone appearance outside the liquid edge.
	vec3 wet_albedo = vec3(0.010, 0.015, 0.012);
	vec3 wet_emission = sky_refl * fresnel * 0.14 * bleed_mask;

	vec3 final_albedo = mix(wet_albedo, body_col * (1.0 - contact_crease * 0.6), liquid_mask);
	vec3 liquid_emission = liquid_refl
		+ oil_irid * oil_mask
		+ subsurface
		+ shore_col * shore_glow * 0.62
		+ crest_col * crest * 0.42
		+ mix(vec3(0.66, 1.0, 0.38), vec3(0.45, 0.98, 1.0), undertow_mix) * fizz * (0.48 + 0.35 * acid_amount);

	ALBEDO = final_albedo;
	ROUGHNESS = mix(0.28, mix(0.03, 0.11, crest), liquid_mask);
	METALLIC = mix(0.04, 0.22, liquid_mask);
	SPECULAR = mix(0.45, 1.0, liquid_mask);
	EMISSION = mix(wet_emission, liquid_emission, liquid_mask);

	float wet_alpha = clamp(bleed_mask * 0.60 * smoothstep(0.02, 0.28, growth), 0.0, 0.68);
	float liq_alpha = clamp(mix(0.76, 0.95, fresnel * 0.65 + depth_t * 0.30), 0.0, 0.96);
	ALPHA = mix(wet_alpha, liq_alpha, liquid_mask);
}
