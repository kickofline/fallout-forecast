shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

// Soft volumetric streetlamp light shaft cone cutting through Halloween rain & mist.
// Additive, view-angle Fresnel edge fade so cone sides never show hard geometry edges.
uniform vec3 shaft_color : source_color = vec3(1.0, 0.64, 0.26);
uniform float shaft_energy : hint_range(0.0, 2.0) = 0.28;
uniform float storm_boost : hint_range(0.0, 2.0) = 1.0;
uniform float clock = 0.0;

varying vec3 v_world_pos;
varying float v_height_t;

float hash12(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// CylinderMesh UV.y = 0 at top (near bulb), 1 at bottom (near street).
	v_height_t = UV.y;
}

void fragment() {
	if (shaft_energy <= 0.002) {
		discard;
	}
	// Softly fade grazing edges using NdotV so the cone silhouette dissolves smoothly into fog.
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = pow(ndotv, 1.85);

	// Bright warm core near bulb, smoothly tapering down toward the wet street.
	float top_fade = smoothstep(0.0, 0.14, v_height_t);
	float bottom_fade = pow(clamp(1.0 - v_height_t, 0.0, 1.0), 1.45);

	// Distance fade so shafts don't pop harshly at the camera or clutter the far horizon.
	float cam_dist = length(INV_VIEW_MATRIX[3].xyz - v_world_pos);
	float near_fade = smoothstep(1.2, 3.2, cam_dist);
	float far_fade = 1.0 - smoothstep(32.0, 56.0, cam_dist);

	// Subtle falling rain grain catching light inside the cone.
	float rain_shimmer = 0.88 + 0.18 * sin(v_world_pos.y * 5.5 + clock * 14.0 + v_world_pos.x * 2.3);

	float strength = edge * top_fade * bottom_fade * near_fade * far_fade * shaft_energy * storm_boost * rain_shimmer;
	if (strength < 0.003) {
		discard;
	}
	// Hotter core tint near the lamp head, warmer amber toward the street.
	vec3 col = mix(shaft_color * 1.25, shaft_color * 0.85, v_height_t);
	ALBEDO = col * strength;
	ALPHA = clamp(strength, 0.0, 0.65);
}
