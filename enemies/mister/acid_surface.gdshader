shader_type spatial;
// The ground mesh supplies signed distance to the merged liquid edge in UV.x
// and fades out at unsupported ground in UV.y. Both renderers use one pass.
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform float opacity = 0.86;
uniform float bleed_width = 0.28;
uniform bool steady = false;
uniform vec4 wet_color : source_color = vec4(0.028, 0.049, 0.033, 1.0);
uniform vec4 murk_color : source_color = vec4(0.13, 0.23, 0.045, 1.0);
uniform vec4 lime_color : source_color = vec4(0.58, 0.77, 0.09, 1.0);
uniform vec4 glint_color : source_color = vec4(0.84, 0.96, 0.34, 1.0);

varying vec2 world_point;

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float cell_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(cell_hash(i), cell_hash(i + vec2(1.0, 0.0)), u.x),
		mix(cell_hash(i + vec2(0.0, 1.0)), cell_hash(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void fragment() {
	float edge = UV.x;
	if (edge > bleed_width || UV.y < 0.01) {
		discard;
	}
	vec2 p = world_point;
	float t = steady ? 0.0 : TIME;
	float grit = vnoise(p * 7.2);
	float bleed = 1.0 - smoothstep(-0.04, bleed_width * mix(0.53, 1.0, grit), edge);
	float liquid = 1.0 - smoothstep(-0.045, 0.030, edge);
	float depth = 1.0 - smoothstep(-0.43, 0.025, edge);

	// Domain-warped currents pull the caustics into curved, broken veins.
	vec2 flow = p * 0.92;
	vec2 warp = vec2(vnoise(flow + vec2(t * 0.22, 0.0)),
		vnoise(flow * 1.3 + vec2(19.0, -t * 0.25))) - 0.5;
	float swirl = vnoise(flow * 1.5 + warp * 1.65 + vec2(0.0, t * 0.17));
	float eddies = vnoise(flow * 3.1 - warp * 1.3 + vec2(-t * 0.18, 8.0));
	float veins = pow(clamp(1.0 - abs(swirl * 2.0 - 1.0), 0.0, 1.0), 5.0);
	float caustics = veins * mix(0.25, 1.0, eddies);
	float hot = smoothstep(0.28, 0.82, eddies) * depth;
	vec3 body = mix(murk_color.rgb, lime_color.rgb, depth * 0.12 + hot * 0.29 + caustics * 0.18);
	body = mix(body, glint_color.rgb, caustics * depth * 0.29);

	// A broken meniscus lives inside the real liquid edge, over dark wet asphalt.
	float meniscus = smoothstep(-0.17, -0.065, edge) * (1.0 - smoothstep(-0.042, 0.004, edge));
	float edge_light = meniscus * smoothstep(0.28, 0.72, eddies * 0.65 + grit * 0.35);
	body = mix(body, lime_color.rgb, edge_light * 0.40);

	// Small blisters swell and break into short-lived surface ripples.
	vec2 cells = p * 2.7;
	vec2 cell = floor(cells);
	float seed = cell_hash(cell);
	vec2 center = vec2(0.33 + seed * 0.34, 0.33 + cell_hash(cell + 17.0) * 0.34);
	float age = fract(t * (0.57 + seed * 0.34) + seed * 9.76);
	float radius = mix(0.046, 0.27, age);
	vec2 offset = fract(cells) - center;
	float d = length(offset);
	float rim = 1.0 - smoothstep(0.013, 0.046, abs(d - radius));
	float cap = (1.0 - smoothstep(radius * 0.40, radius, d)) * (1.0 - smoothstep(0.58, 0.70, age));
	float spec = rim * smoothstep(-0.045, 0.10, -offset.y - offset.x * 0.72);
	float bubble = smoothstep(0.0, 0.13, age) * (1.0 - smoothstep(0.62, 0.94, age)) * step(0.62, seed) * depth;
	body = mix(body, murk_color.rgb, cap * bubble * 0.76);
	body = mix(body, glint_color.rgb, bubble * (rim * 0.24 + spec * 0.42));

	ALBEDO = mix(wet_color.rgb, body, liquid);
	ALPHA = mix(bleed * 0.65, 1.0, liquid) * opacity * smoothstep(0.04, 0.87, UV.y);
}
