shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Crisp, organic per-instance acid rain impact splash (rooftops, awnings, car hoods, asphalt).
// Driven by GPUParticles3D sub-emitter on heightfield collision:
// - Per-instance seed from world impact position varies lean, scale, timing & droplet trajectories
// - Sharp ground contact glint & scattered surface streaks
// - Tight jagged splash crown collar + 5 asymmetric ballistic needle-droplet streaks
// - Soft dissipating vapor mist (intensifies into sizzling acid mist in Acid Storm)

uniform vec4 splash_color : source_color = vec4(0.60, 0.78, 0.66, 0.44);
uniform float acid_amount : hint_range(0.0, 1.0) = 0.0;
uniform float lightning_boost : hint_range(0.0, 2.0) = 0.0;

varying float v_age;
varying float v_cam_dist;
varying vec4 v_rnd;

vec4 hash43(vec3 p) {
	vec4 p4 = fract(vec4(p.xyzx) * vec4(0.1031, 0.1030, 0.0973, 0.1099));
	p4 += dot(p4, p4.wzxy + 33.33);
	return fract((p4.xxyz + p4.yzzw) * p4.zywx);
}

// Fine velocity-aligned ballistic droplet streak.
float drop_streak(vec2 uv, float age, float vx, float vy, float grav, float delay, float thick) {
	float t = clamp((age - delay) / max(1.0 - delay, 0.1), 0.0, 1.0);
	if (age < delay || t >= 0.98) {
		return 0.0;
	}
	vec2 pos = vec2(vx * t, 0.045 + vy * t - 0.5 * grav * t * t);
	if (pos.y < 0.015) {
		return 0.0;
	}
	vec2 vel = vec2(vx, vy - grav * t);
	float spd = max(length(vel), 0.001);
	vec2 dir = vel / spd;
	vec2 perp = vec2(-dir.y, dir.x);
	vec2 d = uv - pos;
	float along = dot(d, dir);
	float across = dot(d, perp);
	// Slender liquid streak that shortens into a tiny droplet as it decelerates.
	float half_len = clamp(spd * 0.078, 0.024, 0.092) * (1.0 - 0.40 * t);
	float w = thick * mix(1.0, 0.58, t);
	float dist_seg = length(vec2(max(abs(along) - half_len, 0.0), across));
	float fade = smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.55, 1.0, t));
	return smoothstep(w * 2.0, w * 0.35, dist_seg) * fade;
}

void vertex() {
	v_age = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	vec3 center = MODEL_MATRIX[3].xyz;
	// Quantized world position stays constant for the splash lifetime (zero velocity).
	v_rnd = hash43(floor(center * 24.0) + vec3(1.7, 3.1, 5.3));

	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	vec3 to_cam_full = cam_pos - center;
	v_cam_dist = length(to_cam_full);

	// Fixed-Y billboard so splash crowns stand upright on horizontal surfaces.
	vec3 to_cam = vec3(to_cam_full.x, 0.0, to_cam_full.z);
	float len = length(to_cam);
	to_cam = len > 0.001 ? to_cam / len : vec3(0.0, 0.0, 1.0);
	vec3 right = cross(vec3(0.0, 1.0, 0.0), to_cam);

	// Snappy initial burst outward, slight per-instance aspect variation.
	float grow = mix(0.65, 1.28, pow(v_age, 0.55));
	float sx = length(MODEL_MATRIX[0].xyz) * grow * mix(0.80, 1.22, v_rnd.x);
	float sy = length(MODEL_MATRIX[1].xyz) * mix(0.82, 1.24, v_rnd.y);
	vec3 pos = center + right * (VERTEX.x * sx) + vec3(0.0, (VERTEX.y + 0.5) * sy, 0.0);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(pos, 1.0);
}

void fragment() {
	// UV.y = 0 at top, 1 at bottom of QuadMesh -> flip so y = 0 is surface contact, y = 1 is top.
	vec2 uv = vec2(UV.x - 0.5, 1.0 - UV.y);
	float flip = v_rnd.w > 0.5 ? 1.0 : -1.0;
	uv.x *= flip;
	// Slight per-splash wind lean.
	float lean = mix(-0.10, 0.22, v_rnd.z);
	uv.x -= uv.y * lean;

	// An uneven pair of streaks at the point of contact.
	float t = pow(v_age, 0.55);
	float contact_y = 0.04 + uv.x * mix(-0.09, 0.11, v_rnd.x);
	float left_spray = smoothstep(0.09, 0.01, abs(uv.x + 0.16 * t))
		* smoothstep(0.025, 0.005, abs(uv.y - contact_y));
	float right_spray = smoothstep(0.08, 0.01, abs(uv.x - 0.30 * t))
		* smoothstep(0.021, 0.004, abs(uv.y - contact_y - 0.018));
	float surface_spray = max(left_spray, right_spray * 0.7)
		* (1.0 - smoothstep(0.16, 0.64, v_age));
	float impact_flash = smoothstep(1.0, 0.15, abs(uv.x) * 8.0 + abs(uv.y - contact_y) * 25.0)
		* (1.0 - smoothstep(0.02, 0.26, v_age));

	// 2. Tight flared asymmetric splash crown / liquid collar near ground contact.
	float crown_t = smoothstep(0.0, 0.12, v_age) * (1.0 - smoothstep(0.26, 0.64, v_age));
	float crown_h = mix(0.10, 0.30, pow(v_age, 0.62)) * (0.78 + 0.28 * sin(uv.x * 32.0 + v_rnd.x * 18.0));
	float flare_x = mix(0.05, 0.18, v_age) + uv.y * 0.44;
	float collar_wall = smoothstep(0.068, 0.016, abs(abs(uv.x) - flare_x))
		* smoothstep(0.02, 0.06, uv.y) * smoothstep(crown_h + 0.035, crown_h - 0.035, uv.y);
	float crown = collar_wall * crown_t * 0.95;

	// 3. Five fine asymmetric ballistic micro-droplet spray streaks.
	float s1 = drop_streak(uv, v_age, -0.34 - 0.15 * v_rnd.x, 0.88 + 0.32 * v_rnd.y, 1.65, 0.02, 0.024);
	float s2 = drop_streak(uv, v_age,  0.30 + 0.18 * v_rnd.y, 0.98 + 0.28 * v_rnd.z, 1.70, 0.00, 0.024);
	float s3 = drop_streak(uv, v_age, -0.10 + 0.18 * v_rnd.z, 1.18 + 0.34 * v_rnd.x, 1.85, 0.04, 0.021);
	float s4 = drop_streak(uv, v_age,  0.14 - 0.08 * v_rnd.w, 0.72 + 0.26 * v_rnd.y, 1.55, 0.06, 0.020);
	float s5 = drop_streak(uv, v_age, -0.22 + 0.44 * v_rnd.x, 0.60 + 0.22 * v_rnd.w, 1.50, 0.08, 0.019);
	float streaks = max(max(s1, s2), max(s3, max(s4, s5)));

	// 4. Soft dissipating vapor mist (subtle in Downpour, livelier sizzling acid mist in Acid Storm).
	vec2 mist_p = vec2(uv.x * 1.40, (uv.y - mix(0.12, 0.36, v_age)) * 1.75);
	float mist_env = smoothstep(0.16, 0.44, v_age) * (1.0 - smoothstep(0.48, 1.0, v_age));
	float mist = exp(-dot(mist_p, mist_p) * 14.0) * mist_env * mix(0.28, 0.58, acid_amount);

	float core_glint = clamp(impact_flash + streaks * 0.65 + surface_spray * 0.45, 0.0, 1.0);
	float mask = clamp(max(max(streaks, max(crown, surface_spray * 0.72)), max(impact_flash * 0.90, mist)), 0.0, 1.0);

	float near_fade = smoothstep(0.65, 1.85, v_cam_dist);
	float far_fade = 1.0 - smoothstep(18.0, 32.0, v_cam_dist);
	float life_fade = smoothstep(0.0, 0.06, v_age) * (1.0 - smoothstep(0.68, 1.0, v_age));

	float alpha = mask * splash_color.a * life_fade * near_fade * far_fade * COLOR.a;
	if (alpha < 0.015) {
		discard;
	}

	vec3 base_col = mix(splash_color.rgb, splash_color.rgb * 1.32 + vec3(0.14, 0.20, 0.15), core_glint * 0.55);
	base_col = mix(base_col, vec3(0.66, 1.0, 0.36), acid_amount * mist * 0.55);
	base_col += vec3(0.72, 0.94, 1.0) * lightning_boost * 0.85;

	ALBEDO = base_col;
	ALPHA = clamp(alpha, 0.0, 0.82);
}
