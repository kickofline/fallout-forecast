shader_type spatial;
// Leaf Blower gust: a flared, open cone of rushing air (CombatFX._gust).
// The mesh runs from the nozzle (UV.y = 0) to the open end (UV.y = 1) along
// local -Z; UV.x goes once around. Everything is evaluated from `age`, so a
// pooled cone costs one uniform write per frame while it is live.
// Additive and depth-tested but never depth-writing: it brightens the night
// air without hiding what is behind it, and the open end keeps the crosshair
// clear.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform float age = 10.0;
uniform float life = 0.34;
uniform float seed = 0.0;
// World length of the cone in metres, so streak spacing stays the same when
// a wall cuts the blast short.
uniform float reach_m = 10.0;
// 1 when a wall cut the blast short: the air piles up against it.
uniform float blocked = 0.0;
uniform vec3 tint : source_color = vec3(0.72, 0.96, 0.84);
uniform vec3 crest : source_color = vec3(0.86, 1.0, 1.0);
uniform float strength = 1.0;

varying vec3 v_axis;

float hash(float n) {
	return fract(sin(n * 12.9898 + seed * 78.233) * 43758.5453);
}

void vertex() {
	float v = UV.y;
	// Turbulent lip and a slow twist so the sheet churns like a vortex.
	float churn = sin(UV.x * TAU * 3.0 + v * 7.0 - age * 34.0 + seed * 6.2831);
	VERTEX.xy *= 1.0 + 0.07 * v * churn;
	float twist = v * 0.4 + age * 1.6;
	VERTEX.xy = mat2(vec2(cos(twist), sin(twist)), vec2(-sin(twist), cos(twist))) * VERTEX.xy;
	v_axis = normalize((MODELVIEW_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).xyz);
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float t = clamp(age / life, 0.0, 1.0);
	// The blast front races out to the open end in the first ~40% of life.
	float front = 1.0 - pow(1.0 - clamp(age / (life * 0.4), 0.0, 1.0), 2.0);
	float filled = 1.0 - smoothstep(front - 0.2, front + 0.02, v);
	// Soft at the nozzle and the open end; the whole blast dies off late.
	float tip = mix(1.0 - smoothstep(0.55, 1.0, v), 0.6 + 0.4 * smoothstep(0.75, 1.0, v), blocked);
	float shape = smoothstep(0.0, 0.07, v) * tip;
	float fade = 1.0 - smoothstep(0.42, 1.0, t);
	// Brighter where the sheet is seen edge-on, so it reads as a volume.
	float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	rim = 0.3 + 0.7 * rim * rim;
	// Looking down the barrel (the shooter's own view) the sheet and rings
	// would stack into a bubble around the crosshair: thin them and let the
	// ribbons, which fan out from the nozzle, carry the read.
	float down_barrel = smoothstep(0.8, 0.97, abs(dot(normalize(VIEW), v_axis)));

	// Wind ribbons: thin strands that run outward along the cone.
	float strands = 26.0;
	float lane = floor(u * strands);
	float h = hash(lane);
	float across = abs(fract(u * strands) - 0.5) * 2.0;
	float ribbon = 1.0 - smoothstep(0.1, 0.55, across);
	float run = fract(v * reach_m / (1.4 + 2.2 * h) - age * (5.0 + 5.0 * h) + h * 7.0);
	float streak = smoothstep(0.0, 0.08, run) * (1.0 - smoothstep(0.35, 0.75, run)) * ribbon * step(0.25, h);

	// Pressure rings: crescents that shoot down the cone (and so widen).
	float rings = 0.0;
	for (int i = 0; i < 3; i++) {
		float fi = float(i);
		float ring_age = age - fi * 0.05;
		float pos = 1.0 - pow(1.0 - clamp(ring_age / (life * 0.72), 0.0, 1.0), 1.7);
		float band = 1.0 - smoothstep(0.008, 0.032, abs(v - pos));
		float arc = smoothstep(0.12, 0.38, fract(u * 2.0 + hash(fi + 31.0) + v * 0.6));
		float alive = step(0.0, ring_age) * (1.0 - smoothstep(0.6, 0.95, pos));
		rings += band * arc * alive * (0.9 - 0.2 * fi);
	}

	// Faint churning sheath of mist between the ribbons.
	float mist = 0.09 + 0.06 * sin(u * TAU * 5.0 + v * 11.0 - age * 22.0 + seed);
	// Keep it off the lens for the first-person shooter.
	float near = smoothstep(0.3, 1.1, -VERTEX.z);
	float thin = 1.0 - 0.65 * down_barrel;
	float a = (mist * rim * thin + streak * 0.6 + rings * 0.5 * thin) * filled * shape * fade * near * strength;
	ALBEDO = mix(tint, crest, clamp(rings + streak * 0.4, 0.0, 1.0));
	ALPHA = clamp(a, 0.0, 1.0);
}
