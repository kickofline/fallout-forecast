shader_type sky;
// Moody Halloween 1987 night storm sky:
// - Rich multi-scale two-layer parallax storm clouds with backlit moonlight silver lining
// - Hazy harvest full moon occluded naturally by passing storm clouds
// - Subtle twinkling stars in clear breaks
// - Per-phase color grading (cold Calm, bruised Drizzle/Downpour, toxic Acid Storm, warm Clearing)
// - Live cloud-belly lightning illumination from active strikes and distant sheet lightning

uniform vec3 zenith_color : source_color = vec3(0.024, 0.036, 0.105);
uniform vec3 horizon_color : source_color = vec3(0.20, 0.15, 0.30);
uniform vec3 ground_color : source_color = vec3(0.03, 0.03, 0.06);
uniform vec3 cloud_dark_color : source_color = vec3(0.04, 0.05, 0.11);
uniform vec3 cloud_belly_color : source_color = vec3(0.22, 0.20, 0.34);
uniform vec3 moon_color : source_color = vec3(0.90, 0.94, 1.0);
uniform vec3 moon_dir = vec3(-0.78, 0.34, -0.52);

// 0 = Calm clear night, 0.3 = Drizzle, 0.7 = Downpour, 1.0 = Acid Storm
uniform float storm_intensity : hint_range(0.0, 1.0) = 0.0;
// 0..1 warm post-storm clearing break
uniform float clearing_amount : hint_range(0.0, 1.0) = 0.0;
// 0..1 radioactive green supercell boost (Wave 5 Acid Storm)
uniform float acid_amount : hint_range(0.0, 1.0) = 0.0;
uniform float cloud_clock = 0.0;

// Active strike illumination on cloud undersides
uniform float lightning_flash : hint_range(0.0, 1.5) = 0.0;
uniform vec3 lightning_dir = vec3(0.0, 0.55, -0.83);
// Subtle distant in-cloud sheet flicker during heavy storms
uniform float sheet_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 sheet_dir = vec3(0.6, 0.4, -0.7);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// 3 octaves on WebGL2/Compatibility: ~40% cheaper sky ALU with matching 240p silhouette.
	for (int i = 0; i < 3; i++) {
		v += a * value_noise(p);
		p = rot * p * 2.08 + vec2(11.3, 7.7);
		a *= 0.50;
	}
	return v * 1.07;
#else
	for (int i = 0; i < 5; i++) {
		v += a * value_noise(p);
		p = rot * p * 2.08 + vec2(11.3, 7.7);
		a *= 0.48;
	}
	return v;
#endif
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float y = dir.y;
	float up = clamp(y, 0.0, 1.0);

	// Base night sky gradient with dramatic horizon band.
	float horizon_curve = pow(1.0 - up, 3.0);
	vec3 sky_col = mix(zenith_color, horizon_color, horizon_curve);

	// Subtle distant town/suburb horizon haze glow (warm amber-magenta in calm/clearing, sickly green in acid).
	vec3 town_glow_col = mix(vec3(0.38, 0.18, 0.28), vec3(0.18, 0.44, 0.14), acid_amount);
	town_glow_col = mix(town_glow_col, vec3(0.68, 0.36, 0.24), clearing_amount * 0.82);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float town_band = exp(-abs(y) * 9.0) * (0.36 + 0.28 * clearing_amount);
#else
	float town_band = exp(-abs(y) * 9.5) * (0.24 + 0.24 * clearing_amount);
#endif
	sky_col += town_glow_col * town_band;

	if (y < 0.0) {
		sky_col = mix(horizon_color * 0.55, ground_color, clamp(-y * 4.0, 0.0, 1.0));
	}

	vec3 mdir = normalize(moon_dir);
	float moon_dot = max(dot(dir, mdir), 0.0);

	// Fast simplified path for radiance cubemap bake.
	if (AT_CUBEMAP_PASS) {
		float storm_dim = mix(1.0, 0.72, storm_intensity);
		vec3 cubemap_col = sky_col * storm_dim;
		cubemap_col += cloud_belly_color * (0.34 * storm_intensity) * clamp(y + 0.25, 0.0, 1.0);
		cubemap_col += vec3(0.60, 0.88, 1.0) * lightning_flash * 0.42 * clamp(y + 0.3, 0.0, 1.0);
		COLOR = cubemap_col;
	} else {
		// Stars in upper clear sky (hidden by clouds & storm).
		float star_vis = smoothstep(0.08, 0.42, y) * (1.0 - storm_intensity * 0.95);
		if (star_vis > 0.01) {
			vec2 star_uv = dir.xz / (y + 0.35) * 48.0;
			vec2 cell = floor(star_uv);
			vec2 f = fract(star_uv) - 0.5;
			float rnd = hash21(cell);
			if (rnd > 0.968) {
				float d = length(f);
				float twinkle = 0.65 + 0.35 * sin(cloud_clock * 2.5 + rnd * 90.0);
				float star = smoothstep(0.16, 0.02, d) * twinkle * star_vis;
				vec3 scol = mix(vec3(0.75, 0.86, 1.0), vec3(1.0, 0.90, 0.76), fract(rnd * 37.0));
				sky_col += scol * star * 1.1;
			}
		}

		// Crisp harvest-moon size + atmospheric corona (drawn before cloud deck so clouds naturally occlude it!).
		vec3 m_col = mix(moon_color, vec3(0.74, 1.0, 0.62), acid_amount * 0.75);
		m_col = mix(m_col, vec3(1.0, 0.86, 0.68), clearing_amount * 0.58);
		float moon_disc = smoothstep(0.9985, 0.9991, moon_dot);
		float crater = 0.82 + 0.18 * value_noise(dir.xy * 78.0 + dir.z * 34.0);
		float moon_halo_inner = pow(moon_dot, 54.0) * 0.58;
		float moon_halo_outer = pow(moon_dot, 9.0) * 0.20;
		float clear_moon = clamp(1.0 - storm_intensity * 0.35 + clearing_amount * 0.3, 0.35, 1.0);
		sky_col += m_col * (moon_halo_inner + moon_halo_outer) * clear_moon;
		sky_col = mix(sky_col, m_col * 1.75 * crater, moon_disc * smoothstep(-0.02, 0.05, y));

		// Two-layer parallax storm clouds above horizon.
		if (y > -0.02) {
			float horizon_fade = smoothstep(-0.02, 0.13, y);
			vec2 proj = dir.xz / (max(y, 0.01) + 0.24);
			vec2 wind1 = vec2(cloud_clock * 0.036, cloud_clock * 0.015);
			vec2 wind2 = vec2(cloud_clock * 0.068, -cloud_clock * 0.020);

			// Upper fast ragged stratus layer
			float n_hi = fbm(proj * 1.45 + wind2);
			// Lower dense rolling thunderhead deck with turbulent domain warp
			vec2 warp = vec2(n_hi - 0.5, value_noise(proj * 1.1 - wind1) - 0.5) * 0.55;
			float n_lo = fbm(proj * 0.88 + wind1 + warp);
			// Fine crisp billow & crevice detail so clouds read with painterly punch at 240p
			float billow = value_noise(proj * 3.1 + wind1 * 1.8);
			float crevice = 1.0 - abs(value_noise(proj * 2.2 - wind1 * 1.3) * 2.0 - 1.0);

			// Coverage grows from broken moody clouds in Calm to brooding storm deck in Downpour/Acid Storm.
			float cover = mix(0.40, 0.90, clamp(storm_intensity * 1.15, 0.0, 1.0));
			cover = mix(cover, 0.44, clearing_amount * 0.68);

			float hi_mask = smoothstep(0.60 - cover * 0.34, 0.84 - cover * 0.22, n_hi) * 0.58;
			float lo_raw = n_lo * 0.72 + billow * 0.18 + crevice * 0.10;
			float lo_mask = smoothstep(0.72 - cover * 0.54, 0.90 - cover * 0.38, lo_raw);

			// Edge silver-lining vs brooding thick cloud cores (softer in Calm/Clearing, dramatic in storms).
			float edge_thin = smoothstep(0.12, 0.62, lo_mask) * (1.0 - smoothstep(0.58, 0.96, lo_mask));
			float core_dark = smoothstep(0.38, 0.95, lo_mask);

			// Backlit moonlight glowing softly near the moon; avoid artificial rings far from moon.
			float moon_near = pow(moon_dot, 16.0);
			float moon_backlit = moon_near * (0.35 + 0.85 * edge_thin) + pow(moon_dot, 52.0) * 0.45;
			float core_weight = core_dark * mix(0.45, 0.95, storm_intensity);
			vec3 c_col = mix(cloud_belly_color, cloud_dark_color, core_weight);
			c_col += m_col * moon_backlit * (0.50 + 0.35 * (1.0 - storm_intensity));

			// Toxic green radioactive under-lighting on cloud bellies in Downpour / Acid Storm.
			float acid_belly = 0.28 * smoothstep(0.28, 0.72, storm_intensity) + 0.88 * acid_amount;
			float belly_pattern = smoothstep(0.20, 0.78, (1.0 - core_dark * 0.62) * (0.55 + 0.45 * crevice));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
			// Compatibility renders in sRGB where small additive terms lift less than in linear Forward+.
			c_col += cloud_belly_color * (0.52 * storm_intensity) * belly_pattern;
			c_col += vec3(0.28, 0.88, 0.26) * acid_belly * belly_pattern * (0.56 + 0.60 * (1.0 - up));
#else
			c_col += vec3(0.20, 0.82, 0.16) * acid_belly * belly_pattern * (0.35 + 0.48 * (1.0 - up));
#endif

			// Warm post-storm amber-rose rim on cloud undersides during Clearing.
			if (clearing_amount > 0.01) {
				c_col += vec3(0.86, 0.46, 0.28) * clearing_amount * (edge_thin * 0.35 + (1.0 - up) * 0.38);
			}

			// Localized cloud-belly lightning veins & internal scattering (never flat whiteout!).
			if (lightning_flash > 0.005) {
				float ldot = max(dot(dir, normalize(lightning_dir)), 0.0);
				float l_cone = pow(ldot, 4.0) * 0.85 + pow(ldot, 16.0) * 1.15 + 0.08;
				float scatter = mix(0.28, 1.45, edge_thin * 0.8 + crevice * 0.65);
				vec3 l_col = mix(vec3(0.62, 0.90, 1.0), vec3(0.72, 1.0, 0.68), acid_amount * 0.45);
				c_col += l_col * lightning_flash * l_cone * scatter * 1.35;
				sky_col += l_col * lightning_flash * pow(ldot, 6.0) * 0.55;
			}
			if (sheet_flash > 0.005) {
				float sdot = max(dot(dir, normalize(sheet_dir)), 0.0);
				float s_glow = pow(sdot, 6.0) * (0.35 + edge_thin * 1.1 + crevice * 0.5);
				vec3 s_col = mix(vec3(0.55, 0.82, 1.0), vec3(0.62, 1.0, 0.55), acid_amount * 0.5);
				c_col += s_col * sheet_flash * s_glow * 1.15;
			}

			// Blend upper wisps then lower brooding storm deck over sky & moon.
			vec3 hi_col = mix(cloud_belly_color * 0.92, m_col * 0.75, pow(moon_dot, 6.0) * 0.45);
			sky_col = mix(sky_col, hi_col, hi_mask * horizon_fade * 0.68);
			// Heavy storm clouds occlude the moon disc naturally while preserving eerie backlit haze.
			float lo_opacity = lo_mask * horizon_fade * mix(0.86, 0.96, storm_intensity);
			sky_col = mix(sky_col, c_col, lo_opacity);
		}

		COLOR = sky_col;
	}
}
