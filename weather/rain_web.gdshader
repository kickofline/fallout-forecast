shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

// Single-draw-call GPU rain volume for WebGL2 / Compatibility (MultiMeshInstance3D).
// Zero CPU particle simulation: wraps drops in world space around cam_pos,
// velocity-aligns to wind slant, billboards horizontally toward the camera,
// tapers with a bright head glint, responds to lightning, and cuts a dry hole
// over the local player's shelter AABB.

uniform vec4 rain_color : source_color = vec4(0.45, 0.96, 0.38, 0.48);
uniform vec3 glint_color : source_color = vec3(0.84, 1.0, 0.74);
uniform vec3 cam_pos = vec3(0.0);
uniform vec3 wind_vel = vec3(2.4, -23.0, 0.6);
uniform float active_ratio : hint_range(0.0, 1.0) = 0.0;
uniform float lightning_boost : hint_range(0.0, 2.0) = 0.0;
uniform float clock = 0.0;

uniform float hole_active = 0.0;
uniform vec3 hole_min = vec3(0.0);
uniform vec3 hole_max = vec3(0.0);

varying vec3 v_world_pos;
varying float v_cam_dist;
varying float v_alpha_scale;

void vertex() {
	// INSTANCE_CUSTOM: (rx, ry, rz, order_01)
	// COLOR: (box_half_xz, box_height, streak_w, streak_h)
	float order = INSTANCE_CUSTOM.w;
	if (order > active_ratio) {
		v_world_pos = vec3(0.0);
		v_cam_dist = 0.0;
		v_alpha_scale = 0.0;
		POSITION = vec4(0.0, 0.0, 2.0, 1.0);
	} else {
		float half_xz = COLOR.r;
		float box_h = COLOR.g;
		float sw = COLOR.b;
		float sh = COLOR.a;
		float span_xz = half_xz * 2.0;

		// Near layer has smaller box_half_xz: give slightly faster fall + softer alpha.
		bool is_near = half_xz < 10.0;
		float spd_mul = (is_near ? 1.18 : 1.0) * (0.88 + 0.28 * fract(INSTANCE_CUSTOM.x * 13.7 + INSTANCE_CUSTOM.z * 7.3));
		vec3 vel = wind_vel * spd_mul;

		// World-locked repeating rain cell wrapped smoothly around camera.
		vec3 seed_pos = vec3(
			INSTANCE_CUSTOM.x * span_xz,
			INSTANCE_CUSTOM.y * box_h,
			INSTANCE_CUSTOM.z * span_xz
		) + vel * clock;

		vec3 box_origin = cam_pos - vec3(half_xz, box_h * 0.35, half_xz);
		vec3 rel = mod(seed_pos - box_origin, vec3(span_xz, box_h, span_xz));
		vec3 center = box_origin + rel;

		vec3 up = normalize(-vel);
		vec3 to_cam = cam_pos - center;
		v_cam_dist = length(to_cam);
		vec3 view_dir = to_cam / max(v_cam_dist, 0.001);

		vec3 side = cross(up, view_dir);
		float side_len = length(side);
		side = side_len < 0.001 ? vec3(1.0, 0.0, 0.0) : (side / side_len);

		vec3 pos = center + side * (VERTEX.x * sw) + up * (VERTEX.y * sh);
		v_world_pos = pos;
		v_alpha_scale = is_near ? 0.62 : 1.0;
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(pos, 1.0);
	}
}

void fragment() {
	if (v_alpha_scale <= 0.001) {
		discard;
	}
	if (hole_active > 0.5) {
		if (v_world_pos.x > hole_min.x && v_world_pos.x < hole_max.x &&
			v_world_pos.z > hole_min.z && v_world_pos.z < hole_max.z &&
			v_world_pos.y < hole_max.y) {
			discard;
		}
	}
	float v = UV.y;
	float tail_fade = smoothstep(0.0, 0.40, v) * smoothstep(1.0, 0.80, v);
	float edge_fade = 1.0 - smoothstep(0.14, 0.5, abs(UV.x - 0.5));
	float near_fade = smoothstep(0.9, 2.2, v_cam_dist);
	float head_glint = smoothstep(0.56, 0.90, v);

	vec3 col = mix(rain_color.rgb, glint_color * 1.25, head_glint * 0.72);
	col += vec3(0.76, 0.96, 1.0) * lightning_boost * 0.95;
	float alpha = rain_color.a * tail_fade * edge_fade * near_fade * v_alpha_scale;
	if (alpha < 0.015) {
		discard;
	}
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 0.94);
}
