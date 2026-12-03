shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform vec4 tint : source_color = vec4(0.52, 0.39, 0.63, 1.0);
uniform float opacity = 0.22;
uniform bool curtain = false;
uniform bool steady = false;
uniform float strands = 0.46;
uniform bool pressure_wave = false;

void fragment() {
	vec2 p = floor(UV * vec2(64.0, 48.0)) / vec2(64.0, 48.0);
	float t = steady ? 0.0 : TIME;
	float alpha;
	if (pressure_wave) {
		vec2 offset = p * 2.0 - 1.0;
		float r = length(offset);
		float band = 1.0 - smoothstep(0.018, 0.065, abs(r - 0.80));
		float wisps = 0.62 + 0.38 * sin(atan(offset.y, offset.x) * 11.0 + t * 2.7);
		alpha = band * wisps;
	} else if (curtain) {
		float column = abs(sin(p.x * 52.0 + sin(p.y * 6.0 + t) * 0.5));
		float strand = mix(pow(column, 9.0), 1.0, strands);
		float drops = smoothstep(0.37, 0.91, fract(p.y * 3.0 + p.x * 14.0 + t * 1.4));
		float edge = smoothstep(0.02, 0.21, p.x) * (1.0 - smoothstep(0.79, 0.98, p.x));
		alpha = strand * sin(p.y * PI) * smoothstep(0.04, 0.28, p.y) * edge;
		alpha *= mix(0.31 + drops * 0.69, 1.0, strands);
	} else {
		float d = length(p * 2.0 - 1.0);
		float wisps = sin(p.x * 26.0 - p.y * 16.0 - t * 1.45 + sin(p.y * 21.0 + t * 0.6));
		alpha = (0.46 + 0.54 * step(-0.2, wisps)) * (1.0 - smoothstep(0.02, 0.98, d));
	}
	ALBEDO = tint.rgb;
	ALPHA = opacity * alpha;
}
