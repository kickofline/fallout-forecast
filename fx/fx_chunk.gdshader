shader_type spatial;
// CombatFX debris pool: lit, PS1-snapped boxes (rubble, splinters, ichor
// chunks, hot shrapnel) flying a ballistic arc, landing and settling.
//   origin   start position     basis.x  start velocity
//   basis.y  (gravity, spin rad/s, floor y)
//   basis.z  (birth, lifetime, size)
//   COLOR    albedo; a <= 1 metallic, a > 1 glow (a - 1)
//   CUSTOM   (spin axis xyz, elongation)
render_mode skip_vertex_transform, diffuse_lambert, specular_schlick_ggx, cull_back;

uniform float now = 0.0;
uniform float snap = 120.0;

varying vec4 v_color;

void vertex() {
	vec3 p0 = MODEL_MATRIX[3].xyz;
	vec3 v0 = MODEL_MATRIX[0].xyz;
	float g = MODEL_MATRIX[1].x;
	float spin = MODEL_MATRIX[1].y;
	float floor_y = MODEL_MATRIX[1].z;
	float birth = MODEL_MATRIX[2].x;
	float life = MODEL_MATRIX[2].y;
	float size = MODEL_MATRIX[2].z;
	float age = now - birth;
	v_color = COLOR;
	if (life <= 0.0 || age < 0.0 || age > life) {
		VERTEX = vec3(0.0, 0.0, 10.0);
		POSITION = vec4(4.0, 4.0, 4.0, 1.0);
	} else {
		float rest = floor_y + size * 0.35;
		float land = 1e6;
		float A = 0.5 * g;
		float C = p0.y - rest;
		float disc = v0.y * v0.y - 4.0 * A * C;
		if (A < -1e-4 && disc >= 0.0) {
			land = max((-v0.y - sqrt(disc)) / (2.0 * A), 0.0);
		}
		float ta = min(age, land);
		vec3 p = p0 + v0 * ta;
		p.y += A * ta * ta;
		if (age > land) {
			// Skid a little after touching down.
			p += vec3(v0.x, 0.0, v0.z) * 0.06 * (1.0 - exp(-(age - land) * 5.0));
			p.y = rest;
		}
		vec3 axis = length(INSTANCE_CUSTOM.xyz) > 1e-4 ? normalize(INSTANCE_CUSTOM.xyz) : vec3(0.0, 1.0, 0.0);
		float ang = spin * ta;
		float s = sin(ang);
		float c = cos(ang);
		mat3 k = mat3(vec3(0.0, axis.z, -axis.y), vec3(-axis.z, 0.0, axis.x), vec3(axis.y, -axis.x, 0.0));
		mat3 rot = mat3(1.0) + s * k + (1.0 - c) * (k * k);
		float t = age / life;
		float shrink = 1.0 - smoothstep(0.72, 1.0, t);
		vec3 local = VERTEX * vec3(1.0, 1.0, max(INSTANCE_CUSTOM.w, 1.0)) * size * shrink;
		vec3 world = p + rot * local;
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
		NORMAL = normalize((VIEW_MATRIX * vec4(rot * NORMAL, 0.0)).xyz);
		POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
		if (snap > 0.0) {
			vec2 grid = vec2(snap * VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, snap);
			POSITION.xy = round(POSITION.xy / POSITION.w * grid) / grid * POSITION.w;
		}
	}
}

void fragment() {
	ALBEDO = v_color.rgb;
	float metal = clamp(v_color.a, 0.0, 1.0);
	METALLIC = metal;
	ROUGHNESS = mix(0.9, 0.2, metal);
	EMISSION = v_color.rgb * max(v_color.a - 1.0, 0.0) * 1.6;
}
