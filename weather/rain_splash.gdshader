shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Crisp pixel-retro rain impact splash (rooftops, awnings, car hoods, asphalt).
// Driven by GPUParticles3D sub-emitter on heightfield collision.
uniform vec4 splash_color : source_color = vec4(0.55, 1.0, 0.44, 0.52);
uniform float lightning_boost : hint_range(0.0, 2.0) = 0.0;

varying float v_age;

void vertex() {
	v_age = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	// Fixed-Y billboard so splash crowns stand upright on horizontal surfaces.
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	vec3 to_cam = vec3(cam_pos.x - center.x, 0.0, cam_pos.z - center.z);
	float len = length(to_cam);
	to_cam = len > 0.001 ? to_cam / len : vec3(0.0, 0.0, 1.0);
	vec3 right = cross(vec3(0.0, 1.0, 0.0), to_cam);

	// Grow quickly outward and slightly upward over particle lifetime.
	float grow = mix(0.45, 1.45, v_age);
	float sx = length(MODEL_MATRIX[0].xyz) * grow;
	float sy = length(MODEL_MATRIX[1].xyz) * mix(0.7, 1.15, sin(v_age * 3.14159));
	vec3 pos = center + right * (VERTEX.x * sx) + vec3(0.0, (VERTEX.y + 0.5) * sy, 0.0);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(pos, 1.0);
}

void fragment() {
	// UV.y = 0 at top, 1 at bottom of QuadMesh -> flip so y=0 is ground, y=1 is top.
	vec2 uv = vec2(UV.x - 0.5, 1.0 - UV.y);
	// Three crisp fan-shaped droplets arcing outward from impact point.
	float radius = mix(0.08, 0.42, v_age);
	float arc_h = sin(v_age * 3.14159) * 0.58 + 0.08;

	float d_left = length((uv - vec2(-radius, arc_h * 0.78)) * vec2(1.4, 1.1));
	float d_right = length((uv - vec2(radius, arc_h * 0.78)) * vec2(1.4, 1.1));
	float d_mid = length((uv - vec2(0.0, arc_h)) * vec2(1.5, 0.95));
	float base_ring = length(vec2(uv.x, (uv.y - 0.06) * 4.5));

	float drops = smoothstep(0.16, 0.05, min(min(d_left, d_right), d_mid));
	float crown = smoothstep(0.44, 0.22, base_ring) * smoothstep(0.0, 0.14, abs(uv.x) + 0.05) * (1.0 - v_age);
	float mask = max(drops, crown * 0.75);

	float life_fade = smoothstep(0.0, 0.12, v_age) * (1.0 - smoothstep(0.55, 1.0, v_age));
	float alpha = mask * splash_color.a * life_fade * COLOR.a;
	if (alpha < 0.02) {
		discard;
	}
	vec3 col = splash_color.rgb + vec3(0.55, 0.85, 1.0) * lightning_boost * 0.65;
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 0.85);
}
