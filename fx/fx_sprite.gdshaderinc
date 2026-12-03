// Shared vertex stage for CombatFX sprite pools (MultiMesh of unit quads).
// Each instance is one particle whose whole life is evaluated analytically
// here, so the CPU only writes an instance once, when it is spawned:
//   origin      start position (world)
//   basis.x     start velocity, or the surface normal for decals/rings
//   basis.y     (vertical accel, drag, extra)  extra = floor y for
//               billboards, stop time for streaks
//   basis.z     (birth time, lifetime, start size / streak width)
//   COLOR       tint (rgb may exceed 1 for HDR glow), a = opacity
//   CUSTOM      (end size / streak trail seconds, frame code, mode + heat, spin)
// frame code = first atlas cell * 16 + flipbook length.
// mode: 0 billboard, 1 streak, 2 decal (grow fast, hold), 3 ring (grow).

uniform sampler2D atlas : source_color, filter_nearest, repeat_disable;
uniform float now = 0.0;
// PS1 vertex snap grid (lines); 0 = off (web / retro disabled).
uniform float snap = 120.0;

varying vec4 v_color;
varying vec2 v_uv;
varying float v_fade;
varying float v_heat;
varying float v_t;

vec3 fx_travel(vec3 p0, vec3 v0, float accel, float drag, float age) {
	vec3 d = drag > 0.001 ? v0 * (1.0 - exp(-drag * age)) / drag : v0 * age;
	d.y += 0.5 * accel * age * age;
	return p0 + d;
}

vec2 fx_rotate(vec2 c, float a) {
	float s = sin(a);
	float k = cos(a);
	return vec2(k * c.x - s * c.y, s * c.x + k * c.y);
}

void vertex() {
	vec3 p0 = MODEL_MATRIX[3].xyz;
	vec3 v0 = MODEL_MATRIX[0].xyz;
	float accel = MODEL_MATRIX[1].x;
	float drag = MODEL_MATRIX[1].y;
	float extra = MODEL_MATRIX[1].z;
	float birth = MODEL_MATRIX[2].x;
	float life = MODEL_MATRIX[2].y;
	float size0 = MODEL_MATRIX[2].z;
	float size1 = INSTANCE_CUSTOM.x;
	float code = INSTANCE_CUSTOM.y;
	float mode = floor(INSTANCE_CUSTOM.z + 0.001);
	float spin = INSTANCE_CUSTOM.w;
	float age = now - birth;
	v_color = COLOR;
	v_heat = clamp(INSTANCE_CUSTOM.z - mode, 0.0, 1.0);
	v_uv = vec2(0.0);
	v_fade = 0.0;
	v_t = 0.0;
	if (life <= 0.0 || age < 0.0 || age > life) {
		VERTEX = vec3(0.0, 0.0, 10.0);
		POSITION = vec4(4.0, 4.0, 4.0, 1.0);
	} else {
		float t = age / life;
		v_t = t;
		float first = floor(code / 16.0 + 0.001);
		float count = max(code - first * 16.0, 1.0);
		float frame = first + min(floor(t * count), count - 1.0);
		vec2 corner = VERTEX.xy;
		vec3 view;
		if (mode < 0.5) {
			vec3 p = fx_travel(p0, v0, accel, drag, age);
			p.y = max(p.y, extra);
			float s = mix(size0, size1, 1.0 - (1.0 - t) * (1.0 - t));
			float a = spin + age * (fract(spin * 3.7) - 0.5) * 2.4;
			view = (VIEW_MATRIX * vec4(p, 1.0)).xyz + vec3(fx_rotate(corner, a) * s, 0.0);
			v_fade = (1.0 - t * t) * min(age * 40.0 + 0.35, 1.0);
		} else if (mode < 1.5) {
			float head_age = extra > 0.0 ? min(age, extra) : age;
			float tail_age = max(age - size1, 0.0);
			tail_age = extra > 0.0 ? min(tail_age, extra) : tail_age;
			vec3 hv = (VIEW_MATRIX * vec4(fx_travel(p0, v0, accel, drag, head_age), 1.0)).xyz;
			vec3 tv = (VIEW_MATRIX * vec4(fx_travel(p0, v0, accel, drag, tail_age), 1.0)).xyz;
			vec3 axis = hv - tv;
			// Keep at least a dot's worth of length so a stalled streak stays visible.
			float len = length(axis);
			if (len < size0) {
				vec3 dir_v = len > 1e-5 ? axis / len : vec3(0.0, 1.0, 0.0);
				hv = tv + dir_v * size0;
				axis = hv - tv;
			}
			vec3 side = cross(axis, (hv + tv) * 0.5);
			side = length(side) > 1e-6 ? normalize(side) : vec3(1.0, 0.0, 0.0);
			view = mix(tv, hv, corner.y + 0.5) + side * corner.x * size0;
			v_fade = 1.0 - smoothstep(0.7, 1.0, t);
		} else {
			vec3 n = normalize(v0);
			vec3 tangent = normalize(cross(n, abs(n.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
			vec3 bitangent = cross(n, tangent);
			float s;
			if (mode < 2.5) {
				float g = min(t * 8.0, 1.0);
				s = mix(size0, size1, 1.0 - (1.0 - g) * (1.0 - g));
				v_fade = 1.0 - smoothstep(0.6, 1.0, t);
			} else {
				s = mix(size0, size1, sqrt(t));
				v_fade = 1.0 - t;
			}
			vec2 r = fx_rotate(corner, spin) * s;
			vec3 w = p0 + n * (mode < 2.5 ? 0.012 + fract(spin * 13.0) * 0.01 : 0.03) + tangent * r.x + bitangent * r.y;
			view = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
		}
		VERTEX = view;
		vec2 cell = vec2(mod(frame, 8.0), floor(frame / 8.0 + 0.001));
		v_uv = (cell + clamp(UV, vec2(0.5 / 32.0), vec2(1.0 - 0.5 / 32.0))) / 8.0;
		POSITION = PROJECTION_MATRIX * vec4(view, 1.0);
		if (snap > 0.0) {
			vec2 grid = vec2(snap * VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, snap);
			POSITION.xy = round(POSITION.xy / POSITION.w * grid) / grid * POSITION.w;
		}
	}
}
