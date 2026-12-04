shader_type spatial;
// Pressure Washer jet (CombatFX._wash): a tight, glassy water core inside a
// frothy spray sheath. The mesh is two coaxial tubes from the nozzle
// (UV.y = 0) to the far end (UV.y = 1) along local -Z; COLOR.r = 0 marks the
// core, 1 the sheath, and UV.x goes once around. Local X/Y are in units of
// the sheath's end radius, Z in units of jet length.
// Everything is evaluated from `age`, so a pooled jet costs one uniform write
// per frame while it is live. Shots overlap (the washer fires every 0.11 s),
// so the held trigger reads as one unbroken stream; when the trigger lets go
// the last slug detaches from the nozzle and flies off.
// Alpha-blended rather than additive so overlapping jets do not stack into a
// glowing laser, and never depth-writing so it never hides what it hits.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform float age = 10.0;
uniform float life = 0.24;
uniform float seed = 0.0;
// World length of the jet in metres (cut short by whatever it hits).
uniform float reach_m = 12.0;
// Speed the water front and the detached tail travel at, m/s.
uniform float speed = 110.0;
// 1 when the jet struck something: the far end stays solid into the splash.
uniform float blocked = 0.0;
uniform vec3 tint : source_color = vec3(0.44, 0.91, 0.97);
uniform vec3 crest : source_color = vec3(0.93, 1.0, 1.0);
uniform float strength = 1.0;
// 1 for the shooter's own first-person jet: keep the crosshair clear.
uniform float clear_center = 0.0;
// Local-space offset of the arc's midpoint: high-pressure water still bows
// up a touch over its flight, which is what stops it reading as a beam.
// Zero at both ends, so it still leaves the nozzle and lands on the hit.
uniform vec3 arc = vec3(0.0);

varying float v_shell;
varying float v_along;
varying vec3 v_axis;

float hash(float n) {
	return fract(sin(n * 12.9898 + seed * 78.233) * 43758.5453);
}

void vertex() {
	float v = UV.y;
	v_shell = COLOR.r;
	v_along = v * reach_m;
	// The whole stream shimmies a little under pressure (more further out).
	float sway = v * v * 0.09;
	VERTEX.x += sway * sin(v_along * 0.8 - age * 46.0 + seed * 6.2831);
	VERTEX.y += sway * cos(v_along * 0.65 - age * 38.0 + seed * 3.1);
	// The sheath boils: its radius churns around and along the jet.
	float churn = sin(UV.x * TAU * 4.0 + v_along * 2.6 - age * 64.0 + seed * 9.0)
			* sin(UV.x * TAU * 3.0 - v_along * 1.7 + age * 31.0);
	VERTEX.xy *= 1.0 + v_shell * 0.22 * churn * smoothstep(0.0, 0.3, v);
	VERTEX += arc * 4.0 * v * (1.0 - v);
	v_axis = normalize((MODELVIEW_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).xyz);
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float along = v_along;
	float t = clamp(age / life, 0.0, 1.0);
	// Water front races out; after the hold the tail lets go of the nozzle.
	float front = age * speed;
	float tail = max(age - life * 0.55, 0.0) * speed * 0.85;
	float body = (1.0 - smoothstep(front - 0.9, front, along)) * smoothstep(tail, tail + 0.9, along);
	// A brighter slug riding the front while it is still in flight.
	float slug = exp(-abs(along - front + 0.35) * 2.6) * (1.0 - step(reach_m, front - 0.4));
	// Soft at the nozzle; the open end thins into spray unless it hit something.
	float far = mix(1.0 - smoothstep(0.82, 1.0, v), 1.0 - smoothstep(0.97, 1.0, v), blocked);
	float fade = 1.0 - smoothstep(0.7, 1.0, t);
	vec3 n = normalize(NORMAL);
	vec3 view = normalize(VIEW);
	float facing = abs(dot(n, view));
	// Seen down the barrel (the shooter's own view) the stacked tube would
	// smear over the crosshair: thin the sheath hard and the core a little.
	float down_barrel = smoothstep(0.86, 0.985, abs(dot(view, v_axis)));
	// Nothing on the lens.
	float near = smoothstep(0.1, 0.38, -VERTEX.z);

	// Streaky water texture: dashes in lanes around the tube, scrolling out.
	float lanes = mix(7.0, 16.0, v_shell);
	float lane = floor(u * lanes);
	float h = hash(lane + v_shell * 40.0);
	float run = fract(along / (0.35 + 0.55 * h) - age * (34.0 + 22.0 * h) + h * 9.0);
	float streak = smoothstep(0.0, 0.12, run) * (1.0 - smoothstep(0.4, 0.85, run));
	// Pressure pulses: bright bands thumping down the stream.
	float pulse = 0.5 + 0.5 * sin(along * 2.4 - age * 80.0 + seed * 5.0);
	pulse = pulse * pulse;
	// Glints: tiny sparkling cells that pop on and off along the stream.
	float cell = floor(u * 22.0) + floor(along * 7.0 - age * 40.0) * 23.0;
	float glint = step(0.955, hash(cell + floor(age * 60.0) * 3.0));

	float a;
	vec3 col;
	if (v_shell < 0.5) {
		// Core: a glassy rod, bright down its middle, soft at its edges,
		// breaking into dashes of spray near the far end.
		float rod = smoothstep(0.05, 0.6, facing);
		float breakup = smoothstep(0.55, 1.0, v) * (1.0 - blocked * 0.6);
		float dash = smoothstep(0.25, 0.5, fract(along * 1.9 - age * 42.0 + h * 3.0));
		a = rod * (0.5 + 0.25 * streak + 0.35 * pulse) * mix(1.0, dash, breakup);
		a *= smoothstep(0.0, 0.02, v) * (1.0 - 0.45 * down_barrel);
		a += slug * 0.5 * rod;
		float shine = pow(facing, 6.0);
		col = mix(tint, crest, clamp(0.35 + shine * 0.65 + pulse * 0.25 + slug, 0.0, 1.0));
		col += vec3(0.25, 0.3, 0.3) * shine * pulse;
	} else {
		// Sheath: frothy mist, denser toward the silhouette's middle,
		// widening and thickening as the spray fans out.
		float grow = smoothstep(0.03, 0.45, v);
		float froth = 0.5 + 0.5 * sin(u * TAU * 6.0 + along * 3.3 - age * 52.0 + seed);
		a = (0.15 + 0.17 * froth + 0.26 * streak * smoothstep(0.15, 0.6, v)) * facing * grow;
		a *= 1.0 - 0.8 * down_barrel;
		a += glint * 0.55 * grow;
		col = mix(tint, crest, 0.45 + 0.4 * froth);
		col = mix(col, vec3(1.25, 1.3, 1.3), glint);
	}
	a *= body * far * fade * near * strength;
	if (clear_center > 0.0) {
		vec2 p = (SCREEN_UV - 0.5) * vec2(VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, 1.0);
		a *= mix(1.0, smoothstep(0.018, 0.06, length(p)), clear_center);
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
