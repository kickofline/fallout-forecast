shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert, specular_schlick_ggx;

// Glossy toxic-rain puddle (desktop Forward+):
// - Organic irregular wet silhouette matching physics radius
// - Multi-octave animated raindrop ripple rings perturbing normal & reflections
// - Screen-space reflections (neon signs, buildings, streetlamps) + storm sky/lightning fallback
// - Luminous toxic hazard meniscus rim when raining (shifts cyan-teal under Undertow mutation)

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;

uniform vec4 water_color : source_color = vec4(0.14, 0.36, 0.16, 0.78);
uniform vec4 rim_color : source_color = vec4(0.68, 1.0, 0.32, 0.85);
uniform vec3 sky_reflect_color : source_color = vec3(0.16, 0.20, 0.28);
uniform vec3 moon_dir = vec3(-0.78, 0.34, -0.52);

uniform float rain_intensity : hint_range(0.0, 1.0) = 0.5;
uniform float acid_amount : hint_range(0.0, 1.0) = 0.0;
uniform float is_raining : hint_range(0.0, 1.0) = 1.0;
uniform float undertow_mix : hint_range(0.0, 1.0) = 0.0;
uniform float lightning_flash : hint_range(0.0, 1.5) = 0.0;
uniform float puddle_seed = 0.0;
// 0 = just wet, 1 = full size: the acid tint and fizz deepen as it grows.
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

// Single animated expanding raindrop ripple layer in world XZ.
// Returns vec3(grad_x, grad_z, ring_crest_highlight).
vec3 ripple_layer(vec2 xz, float scale, float speed, float seed_offset) {
	vec2 p = xz * scale;
	vec2 cell = floor(p);
	vec2 f = fract(p);

	vec2 rnd = hash22(cell + seed_offset);
	float phase = fract(TIME * speed + rnd.x * 7.13 + rnd.y * 3.71);
	// Center of drop within cell, kept away from borders to avoid seam clipping.
	vec2 center = 0.24 + 0.52 * rnd;
	vec2 delta = f - center;
	float dist = length(delta);

	float ring_r = phase * 0.44;
	float width = mix(0.045, 0.085, phase);
	float diff = dist - ring_r;
	float env = exp(-(diff * diff) / max(width * width, 0.0004));
	float life = smoothstep(0.0, 0.08, phase) * (1.0 - smoothstep(0.45, 1.0, phase));
	// Only some cells fire at lower rain intensities.
	float active = step(1.0 - clamp(rain_intensity * 1.15 + 0.12, 0.0, 1.0), hash21(cell + seed_offset + floor(TIME * speed + rnd.x * 7.13)));

	float wave = sin(diff * 42.0) * env * life * active;
	vec2 dir = dist > 0.0001 ? delta / dist : vec2(0.0);
	float crest = max(0.0, cos(diff * 36.0)) * env * life * active;
	return vec3(dir * wave, crest);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Local puddle coordinates [-1.1, +1.1] on the quad.
	vec2 lp = (UV - 0.5) * 2.2;
	float ang = atan(lp.y, lp.x);
	// Organic irregular puddle edge staying close to unit physics radius.
	float wobble = 0.065 * sin(ang * 3.0 + puddle_seed * 6.28)
		+ 0.04 * cos(ang * 5.0 - puddle_seed * 11.4)
		+ 0.022 * sin(ang * 7.0 + puddle_seed * 19.2);
	float edge_r = 0.98 + wobble;
	float dist = length(lp);

	if (dist > edge_r) {
		discard;
	}

	float edge_t = smoothstep(edge_r, edge_r - 0.14, dist);
	float rim_band = smoothstep(edge_r - 0.085, edge_r - 0.025, dist) * smoothstep(edge_r, edge_r - 0.012, dist);

	// Animated multi-layer raindrop ripples (pixel-crisp quantize slightly for retro texture).
	vec2 q_xz = floor(v_world_pos.xz * 24.0) / 24.0;
	vec3 rip = vec3(0.0);
	if (rain_intensity > 0.02) {
		rip += ripple_layer(q_xz, 1.25, 1.35, 1.7);
		rip += ripple_layer(q_xz + vec2(3.1, 1.9), 1.85, 1.75, 19.3) * 0.85;
		rip += ripple_layer(q_xz + vec2(-2.4, 4.7), 0.85, 1.05, 43.1) * 0.7;
	}
	// Gentle wind micro-shimmer even as puddle dries.
	float shimmer = sin(v_world_pos.x * 5.2 + TIME * 2.1) * cos(v_world_pos.z * 4.7 - TIME * 1.7);
	vec2 grad = rip.xy * (0.20 + 0.24 * rain_intensity) + vec2(shimmer, -shimmer) * 0.014;

	// Perturbed world & view normal.
	vec3 n_world = normalize(vec3(grad.x, 1.0, grad.y));
	vec3 n_view = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	NORMAL = n_view;

	vec3 v_view = normalize(-VERTEX);
	float ndotv = clamp(dot(n_view, v_view), 0.0, 1.0);
	float fresnel = mix(0.32, 0.98, pow(1.0 - ndotv, 2.4));

	// Screen-space reflection: 4-step raymarch along reflected view vector.
	vec3 r_view = reflect(-v_view, n_view);
	vec3 r_world = normalize((INV_VIEW_MATRIX * vec4(r_view, 0.0)).xyz);

	// Analytical storm sky + moon + lightning reflection fallback.
	float sky_up = clamp(r_world.y, 0.0, 1.0);
	vec3 sky_refl = mix(sky_reflect_color * 1.45, sky_reflect_color * 0.45, pow(sky_up, 0.7));
	float moon_spec = pow(max(dot(r_world, normalize(moon_dir)), 0.0), 28.0);
	sky_refl += vec3(0.75, 0.92, 0.88) * moon_spec * (0.65 - 0.35 * rain_intensity);
	sky_refl += vec3(0.72, 0.95, 1.0) * lightning_flash * (0.55 + 0.75 * rip.z);

	vec3 ssr_col = sky_refl;
	float ssr_hit = 0.0;
	if (r_view.z < 0.25) {
		float step_dists[4] = float[4](1.0, 2.6, 5.8, 12.0);
		vec2 best_uv = vec2(-1.0);
		for (int i = 0; i < 4; i++) {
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
			// Hit opaque geometry (neon sign, facade, streetlamp, car, sky backdrop).
			if (dz > -0.25 && dz < 5.0 && suv.y < SCREEN_UV.y + 0.02) {
				best_uv = suv;
				ssr_hit = 1.0;
				break;
			}
		}
		// If no close hit, sample the upper sky/horizon direction on screen for neon/lamp bounce.
		if (ssr_hit < 0.5) {
			vec3 far_probe = VERTEX + r_view * 10.0;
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
			// Soft screen-edge vignette so reflections fade cleanly into sky fallback.
			vec2 edge_d = min(best_uv, 1.0 - best_uv);
			float border = smoothstep(0.01, 0.11, min(edge_d.x, edge_d.y));
			vec3 sampled = texture(screen_texture, best_uv).rgb;
			sampled = min(sampled, vec3(2.8));
			ssr_col = mix(sky_refl, sampled, ssr_hit * border);
		}
	}

	// Water body: deep murky fallout green in the core, brighter toxic sheen in Acid Storm.
	vec3 body_col = mix(water_color.rgb * 0.45, water_color.rgb * 0.75, acid_amount);
	// Undertow mutation gives an unmistakable eerie cyan-teal bioluminescent pulse.
	body_col = mix(body_col, vec3(0.08, 0.52, 0.58), undertow_mix * 0.75);
	// The bigger it gets, the sicklier: yellow-green and lit from within.
	body_col = mix(body_col, body_col * vec3(1.2, 1.3, 0.55) + vec3(0.06, 0.08, 0.0), growth * 0.65);
	vec3 sick_glow = vec3(0.30, 0.62, 0.06) * growth * (0.10 + 0.26 * acid_amount) * edge_t;
	// Fizz: pixel specks winking on and off across the surface.
	vec2 fcell = floor(v_world_pos.xz * 9.0);
	float fh = hash21(fcell + puddle_seed);
	float wink = step(0.86, fract(TIME * (0.9 + fh) + fh * 7.0));
	float fizz = step(0.94 - 0.08 * growth, fh) * wink * growth * edge_t;

	// Ripple crest highlights catch acid rain glow & overhead lights.
	vec3 crest_col = mix(vec3(0.55, 0.98, 0.40), vec3(0.42, 0.95, 1.0), undertow_mix);
	float crest = clamp(rip.z, 0.0, 1.0) * (0.45 + 0.55 * rain_intensity);

	// Luminous hazard meniscus rim when raining so combat puddle boundaries read instantly.
	vec3 hazard_col = mix(rim_color.rgb, vec3(0.32, 0.94, 1.0), undertow_mix);
	float rim_pulse = 0.82 + 0.18 * sin(TIME * 4.5 + ang * 4.0 + puddle_seed * 10.0);
	float rim_glow = rim_band * is_raining * rim_pulse * (0.72 + 0.38 * acid_amount);

	// Tint reflection slightly green-teal so it sits inside the toxic water rather than pure chrome.
	vec3 refl_tinted = ssr_col * mix(vec3(0.86, 0.98, 0.88), vec3(0.78, 1.0, 0.74), acid_amount);

	ALBEDO = body_col;
	ROUGHNESS = mix(0.03, 0.12, crest);
	METALLIC = 0.24;
	SPECULAR = 1.0;

	// Combine glossy reflection + ripple glints + hazard meniscus rim into emission.
	EMISSION = refl_tinted * fresnel * 0.95
		+ crest_col * crest * 0.46
		+ hazard_col * rim_glow * 0.95
		+ sick_glow
		+ vec3(0.70, 1.0, 0.36) * fizz * 0.55;

	float base_alpha = mix(water_color.a * 0.72, 0.94, fresnel * 0.75);
	ALPHA = clamp(max(base_alpha * edge_t, rim_glow * 0.92), 0.0, 0.96);
}
