shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

// Distant wind-driven rain curtain & mist sheet cylinder surrounding the camera.
// Adds dramatic sheets of blowing storm rain at mid-to-far range without blocking close sightlines.
uniform vec4 sheet_color : source_color = vec4(0.32, 0.56, 0.34, 0.22);
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float wind_slant = 0.18;
uniform float lightning_boost : hint_range(0.0, 2.0) = 0.0;
uniform float clock = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 19.19);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void fragment() {
	if (intensity <= 0.01) {
		discard;
	}
	// Cylinder UV.x wraps around [0..1] azimuth; UV.y goes 0..1 vertically.
	vec2 uv1 = vec2(UV.x * 28.0 + UV.y * wind_slant * 8.0 + clock * 0.35, UV.y * 3.5 - clock * 2.4);
	vec2 uv2 = vec2(UV.x * 46.0 + UV.y * wind_slant * 11.0 - clock * 0.22, UV.y * 5.0 - clock * 3.4);

	// Stretched vertical rain streaks + soft blowing mist gusts.
	float streaks1 = vnoise(vec2(uv1.x, uv1.y * 0.42));
	float streaks2 = vnoise(vec2(uv2.x, uv2.y * 0.35));
	float gust_band = vnoise(vec2(UV.x * 6.0 + clock * 0.25, UV.y * 1.4 - clock * 0.18));

	float curtain = smoothstep(0.38, 0.85, streaks1 * 0.6 + streaks2 * 0.4) * (0.45 + 0.55 * gust_band);
	float mist = gust_band * 0.38;

	// Soft vertical fade at bottom and top of cylinder so there is never a hard seam.
	float v_fade = smoothstep(0.0, 0.18, UV.y) * smoothstep(1.0, 0.72, UV.y);

	float alpha = (curtain * 0.75 + mist * 0.45) * sheet_color.a * intensity * v_fade;
	if (alpha < 0.008) {
		discard;
	}
	vec3 col = sheet_color.rgb * (0.85 + 0.45 * curtain);
	col += vec3(0.55, 0.84, 0.96) * lightning_boost * (0.18 + 0.28 * curtain);
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 0.45);
}
