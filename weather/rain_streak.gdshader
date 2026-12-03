shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Tapered retro rain streak aligned to each particle's velocity vector (MODEL_MATRIX[1])
// and billboarded horizontally toward the camera.
uniform vec4 rain_color : source_color = vec4(0.45, 0.96, 0.38, 0.48);
uniform vec3 glint_color : source_color = vec3(0.82, 1.0, 0.72);
uniform float lightning_boost : hint_range(0.0, 2.0) = 0.0;
uniform float near_fade_start = 0.7;
uniform float near_fade_end = 1.8;

varying float v_cam_dist;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 axis = MODEL_MATRIX[1].xyz;
	float axis_len = max(length(axis), 0.001);
	vec3 up = axis / axis_len;

	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	vec3 to_cam = cam_pos - center;
	v_cam_dist = length(to_cam);
	vec3 view_dir = to_cam / max(v_cam_dist, 0.001);

	vec3 side = cross(up, view_dir);
	float side_len = length(side);
	if (side_len < 0.001) {
		side = vec3(1.0, 0.0, 0.0);
	} else {
		side /= side_len;
	}

	float sx = length(MODEL_MATRIX[0].xyz);
	vec3 world_pos = center + side * (VERTEX.x * sx) + up * (VERTEX.y * axis_len);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world_pos, 1.0);
}

void fragment() {
	// Taper top and bottom cleanly, slightly thicker & brighter near the falling drop head (UV.y near 1).
	float v = UV.y;
	float tail_fade = smoothstep(0.0, 0.45, v) * smoothstep(1.0, 0.82, v);
	float edge_fade = 1.0 - smoothstep(0.2, 0.5, abs(UV.x - 0.5));
	float near_fade = smoothstep(near_fade_start, near_fade_end, v_cam_dist);
	float head_glint = smoothstep(0.65, 0.92, v);

	vec3 col = mix(rain_color.rgb, glint_color, head_glint * 0.55);
	col += vec3(0.72, 0.96, 1.0) * lightning_boost * 0.85;
	float alpha = rain_color.a * tail_fade * edge_fade * near_fade * COLOR.a;
	if (alpha < 0.01) {
		discard;
	}
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 0.92);
}
