shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform float opacity = 0.86;
uniform bool steady = false;

varying vec2 local_point;

void vertex() {
	local_point = VERTEX.xz;
}

float cell_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void fragment() {
	vec2 p = floor(local_point * 21.0) / 21.0;
	float t = steady ? 0.0 : TIME;
	float interference = sin(p.x * 5.4 + sin(p.y * 2.0) - t * 1.7);
	float ripples = sin(p.y * 7.2 - p.x * 1.4 + interference * 1.6 + t * 2.1);
	float band = floor(clamp(ripples * 0.22 + interference * 0.20 + 0.5, 0.0, 0.999) * 5.0) / 4.0;
	vec3 dark = vec3(0.039, 0.075, 0.012);
	vec3 lime = vec3(0.32, 0.49, 0.055);
	ALBEDO = mix(dark, lime, band * 0.84);
	float glint = step(0.92, ripples) * step(0.06, interference);

	// Bubbles rise in offset cells. Each has a dark center, a colored meniscus,
	// and a small shock ring that spreads out from the break.
	vec2 cells = p * 1.68;
	vec2 cell = floor(cells);
	float seed = cell_hash(cell);
	vec2 center = vec2(0.27 + seed * 0.42, 0.32 + cell_hash(cell + 17.0) * 0.36);
	float age = fract(t * (0.55 + seed * 0.23) + seed * 9.76);
	float radius = age < 0.69 ? (0.055 + age * 0.15) : (0.16 + (age - 0.69) * 0.45);
	vec2 offset = fract(cells) - center;
	float d = length(offset);
	float bubble_rim = 1.0 - smoothstep(0.021, 0.051, abs(d - radius));
	float bubble_cap = (1.0 - smoothstep(radius * 0.55, radius, d)) * step(age, 0.69);
	float spec = bubble_rim * smoothstep(-0.03, 0.12, -offset.y - offset.x * 0.65);
	float bubble = step(0.30, seed) * (1.0 - smoothstep(0.83, 1.0, age));
	ALBEDO = mix(ALBEDO, dark * 0.62, bubble_cap * bubble * 0.69);
	ALBEDO += vec3(0.44, 0.53, 0.12) * (glint * 0.28 + bubble * (bubble_rim * 0.31 + spec * 0.43));
	EMISSION = vec3(0.18, 0.22, 0.04) * (glint * 0.22 + spec * bubble * 0.38);
	ALPHA = opacity;
}
