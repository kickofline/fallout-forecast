shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

// Single-draw-call GPU ground/street rain impact splashes for WebGL2 / Compatibility.
// Wraps splash crowns around the camera at street elevation, skips the player's
// shelter AABB, and animates crisp popping droplets & acid mist on the GPU.

uniform vec4 splash_color : source_color = vec4(0.62, 0.82, 0.70, 0.54);
uniform vec3 cam_pos = vec3(0.0);
uniform float ground_y = 0.04;
uniform float active_ratio : hint_range(0.0, 1.0) = 0.0;
uniform float acid_amount : hint_range(0.0, 1.0) = 0.0;
uniform float lightning_boost : hint_range(0.0, 2.0) = 0.0;
uniform float clock = 0.0;

uniform float hole_active = 0.0;
uniform vec3 hole_min = vec3(0.0);
uniform vec3 hole_max = vec3(0.0);

varying float v_age;
varying float v_cam_dist;
varying float v_seed;
varying vec3 v_world_pos;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	// INSTANCE_CUSTOM: (rx_01, rz_01, phase_01, order_01)
	float order = INSTANCE_CUSTOM.w;
	if (order > active_ratio) {
		v_age = 1.0;
		v_cam_dist = 999.0;
		v_seed = 0.0;
		v_world_pos = vec3(0.0);
		POSITION = vec4(0.0, 0.0, 2.0, 1.0);
	} else {
		float rate = 3.2 + fract(INSTANCE_CUSTOM.z * 7.13) * 1.4;
		float cyc = clock * rate + INSTANCE_CUSTOM.z * 11.0;
		v_age = fract(cyc);
		float gen = floor(cyc);

		// Re-scatter splash within [-13..13]m around camera on each cycle.
		float span = 26.0;
		float jx = hash12(vec2(INSTANCE_CUSTOM.x * 91.7 + gen * 3.1, INSTANCE_CUSTOM.y * 47.3));
		float jz = hash12(vec2(INSTANCE_CUSTOM.y * 83.1 + gen * 5.7, INSTANCE_CUSTOM.x * 29.9));
		vec2 cell_origin = cam_pos.xz - vec2(span * 0.5);
		vec2 wxz = cell_origin + mod(vec2(jx, jz) * span - cell_origin, vec2(span));
		vec3 center = vec3(wxz.x, ground_y, wxz.y);
		v_world_pos = center;
		v_seed = fract(jx + jz * 1.7);

		vec3 to_cam_full = cam_pos - center;
		v_cam_dist = length(to_cam_full);
		vec3 to_cam = vec3(to_cam_full.x, 0.0, to_cam_full.z);
		float len = length(to_cam);
		to_cam = len > 0.001 ? to_cam / len : vec3(0.0, 0.0, 1.0);
		vec3 right = cross(vec3(0.0, 1.0, 0.0), to_cam);

		float grow = mix(0.65, 1.28, pow(v_age, 0.55));
		float sx = 0.44 * grow * (0.82 + 0.36 * v_seed);
		float sy = 0.36 * (0.85 + 0.34 * fract(v_seed * 3.7));
		vec3 pos = center + right * (VERTEX.x * sx) + vec3(0.0, (VERTEX.y + 0.5) * sy, 0.0);
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(pos, 1.0);
	}
}

void fragment() {
	if (v_cam_dist > 28.0) {
		discard;
	}
	if (hole_active > 0.5) {
		if (v_world_pos.x > hole_min.x && v_world_pos.x < hole_max.x &&
			v_world_pos.z > hole_min.z && v_world_pos.z < hole_max.z &&
			v_world_pos.y < hole_max.y) {
			discard;
		}
	}

	vec2 uv = vec2(UV.x - 0.5, 1.0 - UV.y);
	float flip = v_seed > 0.5 ? 1.0 : -1.0;
	uv.x *= flip;

	float t = pow(v_age, 0.58);
	// Ground impact glint + horizontal surface spray.
	float impact = smoothstep(1.0, 0.15, abs(uv.x) * 8.0 + abs(uv.y - 0.05) * 22.0)
		* (1.0 - smoothstep(0.02, 0.28, v_age));

	// Flared liquid crown collar.
	float crown_t = smoothstep(0.0, 0.12, v_age) * (1.0 - smoothstep(0.26, 0.66, v_age));
	float crown_h = mix(0.10, 0.30, t);
	float flare_x = mix(0.05, 0.19, v_age) + uv.y * 0.42;
	float crown = smoothstep(0.070, 0.018, abs(abs(uv.x) - flare_x))
		* smoothstep(0.02, 0.06, uv.y) * smoothstep(crown_h + 0.04, crown_h - 0.04, uv.y) * crown_t;

	// Three popping ballistic droplets.
	float d1 = smoothstep(0.055, 0.015, length(uv - vec2(-0.28 * t, 0.06 + 0.85 * t - 0.72 * t * t)));
	float d2 = smoothstep(0.055, 0.015, length(uv - vec2( 0.26 * t, 0.06 + 0.92 * t - 0.76 * t * t)));
	float d3 = smoothstep(0.048, 0.012, length(uv - vec2( 0.05 * t, 0.08 + 1.05 * t - 0.85 * t * t)));
	float drops = max(max(d1, d2), d3) * (1.0 - smoothstep(0.55, 1.0, v_age));

	// Soft rising acid vapor puff.
	vec2 mp = vec2(uv.x * 1.45, (uv.y - mix(0.12, 0.36, v_age)) * 1.8);
	float mist_env = smoothstep(0.16, 0.44, v_age) * (1.0 - smoothstep(0.48, 1.0, v_age));
	float mist = exp(-dot(mp, mp) * 14.0) * mist_env * mix(0.28, 0.60, acid_amount);

	float mask = clamp(max(max(drops, crown), max(impact * 0.9, mist)), 0.0, 1.0);
	float near_fade = smoothstep(0.9, 2.2, v_cam_dist);
	float far_fade = 1.0 - smoothstep(14.0, 26.0, v_cam_dist);
	float life_fade = smoothstep(0.0, 0.06, v_age) * (1.0 - smoothstep(0.68, 1.0, v_age));

	float alpha = mask * splash_color.a * life_fade * near_fade * far_fade;
	if (alpha < 0.015) {
		discard;
	}
	vec3 col = mix(splash_color.rgb, splash_color.rgb * 1.32 + vec3(0.16, 0.22, 0.16), clamp(impact + drops * 0.6, 0.0, 1.0) * 0.55);
	col = mix(col, vec3(0.66, 1.0, 0.36), acid_amount * mist * 0.55);
	col += vec3(0.74, 0.95, 1.0) * lightning_boost * 0.85;
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 0.82);
}
