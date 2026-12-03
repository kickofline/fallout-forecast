shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform vec4 warning_color : source_color = vec4(1.0, 0.64, 0.2, 1.0);
uniform float countdown = -1.0;
uniform int glyph = 1;

float line_at(float d, float width) {
	return 1.0 - smoothstep(width * 0.65, width, abs(d));
}

void fragment() {
	vec2 p = (floor(UV * 80.0) + 0.5) / 40.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}

	float segments = glyph == 5 ? 6.0 : 12.0;
	float spoke = fract(atan(p.y, p.x) * segments / TAU + 0.5);
	float tick = step(0.73, spoke) * smoothstep(0.68, 0.80, r) * (1.0 - smoothstep(0.86, 0.88, r));
	float outline = line_at(r - 0.947, 0.034);
	float hatch = step(0.79, fract((p.x + p.y) * 6.0)) * (1.0 - smoothstep(0.77, 0.91, r));
	float sweep = line_at(r - countdown, 0.032);
	vec2 center = abs(p);
	float symbol;
	if (glyph == 1) {
		// Downburst: the center marker and three satellite marks form a triangle.
		symbol = line_at(max(center.x * 0.866 + p.y * 0.5, -p.y) - 0.19, 0.037);
	} else if (glyph == 2) {
		// Crosswind: twin wind bars crossing the strike point.
		symbol = line_at(center.y - 0.09, 0.036) * step(center.x + p.y * 0.5, 0.26);
	} else if (glyph == 3) {
		// Squall: falling forks, distinct from the lateral bars.
		symbol = line_at(center.x + p.y * 0.67 - 0.07, 0.035) * step(center.y, 0.24);
		symbol = max(symbol, line_at(center.x - 0.19, 0.027) * step(center.y, 0.13));
	} else if (glyph == 4) {
		// Cloudburst rain front: three staggered rain slashes.
		symbol = line_at(mod(p.x - p.y * 0.46 + 0.067, 0.134) - 0.067, 0.030)
			* step(center.x, 0.24) * step(center.y, 0.20);
	} else {
		symbol = max(line_at(r - 0.20, 0.038), line_at(r - 0.072, 0.03));
	}
	float luminous = max(outline, max(tick * 0.8, max(sweep * 0.8, symbol)));
	vec3 dark = vec3(0.021, 0.015, 0.027);
	ALBEDO = mix(dark + warning_color.rgb * hatch * 0.28, warning_color.rgb, luminous);
	EMISSION = warning_color.rgb * luminous * 0.14;
	ALPHA = max(max(0.23 + hatch * 0.21, smoothstep(0.87, 0.90, r) * 0.82), luminous * 0.96);
}
