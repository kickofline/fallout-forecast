shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled;

uniform float snap = 120.0;
uniform int surface_kind = 0; // cloud, sac, core, lightning
uniform vec4 shadow_color : source_color = vec4(0.15, 0.10, 0.23, 1.0);
uniform vec4 mid_color : source_color = vec4(0.31, 0.24, 0.43, 1.0);
uniform vec4 rim_color : source_color = vec4(0.59, 0.51, 0.68, 1.0);
uniform float charge = 0.0;
uniform float phase = 0.0;

varying vec3 local_point;
varying vec3 local_normal;

void vertex() {
	local_point = VERTEX;
	local_normal = NORMAL;
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (snap > 0.0) {
		vec2 grid = vec2(snap * VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, snap);
		clip.xy = round(clip.xy / clip.w * grid) / grid * clip.w;
	}
	POSITION = clip;
}

float grain(vec3 p) {
	vec3 s = fract(p * 0.1031);
	s += dot(s, s.yzx + 31.32);
	return fract((s.x + s.y) * s.z);
}

void fragment() {
	vec3 n = normalize(local_normal);
	vec3 texel = floor(local_point * (surface_kind == 0 ? 8.0 : 21.0));
	float noise = grain(texel) - 0.5;
	float edge = 1.0 - max(0.0, dot(normalize(NORMAL), normalize(VIEW)));
	if (surface_kind == 0) {
		vec3 p = texel * 0.125;
		float roll = sin(p.y * 2.9 + sin(p.x * 1.15) * 1.6 + sin(p.z * 1.22) * 1.4 + phase);
		float wave = sin(p.z * 1.1 + p.y * 2.0 - phase * 0.7);
		float light = dot(n, vec3(-0.39, 0.77, 0.5)) * 0.27 + 0.41;
		light += roll * 0.102 + wave * 0.045 + noise * 0.065;
		light += edge * 0.06 + charge * max(0.0, 0.48 - n.y * 0.7) * 0.28;
		float band = floor(clamp(light, 0.0, 0.999) * 8.0) / 7.0;
		float tone = mix(light, band, 0.65);
		ALBEDO = mix(mix(shadow_color.rgb, mid_color.rgb, min(tone * 1.65, 1.0)),
			rim_color.rgb, max(0.0, (tone - 0.53) * 1.70));
	} else if (surface_kind == 3) {
		ALBEDO = mid_color.rgb * (0.6 + charge * 0.4);
		EMISSION = rim_color.rgb * charge * 0.58;
	} else {
		vec3 p = texel / 21.0;
		float vein = sin(p.y * 5.4 + sin(p.x * 6.5) + sin(p.z * 7.5) * 1.6);
		float fissure = 1.0 - step(0.18, abs(vein + noise * 0.22));
		float light = dot(n, vec3(-0.39, 0.77, 0.5)) * 0.4 + 0.5;
		float fluid = step(p.y + noise * 0.18, sin(phase + p.x * 1.9) * 0.16 + 0.26);
		float band = floor(clamp(light + noise * 0.22, 0.0, 0.999) * 5.0) / 4.0;
		float inside = surface_kind == 1 ? fluid * 0.75 + band * 0.25 : 0.64 + band * 0.36;
		vec3 shell = mix(shadow_color.rgb, mid_color.rgb, inside * (0.40 + band * 0.60));
		float fault = 0.0;
		if (surface_kind == 2) {
			float folded = abs(abs(p.x) - abs(p.z));
			fault = 1.0 - smoothstep(0.075, 0.21, abs(folded - 0.37 + sin(p.y * 2.3) * 0.21 + noise * 0.12));
		}
		float glow = surface_kind == 1 ? fissure * 0.48 + edge * 0.34 : max(fault, fissure * 0.47) * 0.78 + edge * 0.16;
		ALBEDO = mix(shell, rim_color.rgb, glow * (0.65 + charge * 0.35));
		EMISSION = rim_color.rgb * max(fissure * 0.55, fault * 0.83) * charge * 0.43;
	}
}
