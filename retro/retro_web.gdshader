shader_type canvas_item;
// Fast WebGL2 VHS overlay: zero screen_texture copies, pure alpha compositing.
// 240-line beam-profile scanlines, soft CRT vignette, tape grain that grows
// with the storm, head-switching noise on the bottom lines, a rolling tracking
// bar and static snow on lightning/downed, and a camcorder flash lift.

uniform float lines = 240.0;
uniform float scanline_strength = 0.28;
uniform float vignette_strength = 0.42;
uniform float glitch = 0.0;
uniform float storm = 0.0;
uniform float flash = 0.0;
uniform float interface_only = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = UV;
	float t = mod(TIME, 900.0);
	float frame = floor(t * 29.97);
	float fx = 1.0 - interface_only * 0.55;

	// Beam-profile scanlines: one soft dark gap per pair of the 240 lines, so
	// the pattern reads as chunky CRT rows instead of fine hatching on
	// high-DPI browser canvases.
	float vy = uv.y * lines;
	float row = floor(vy);
	float d = (fract(vy * 0.5) - 0.5) / 0.3;
	float scan = (1.0 - exp(-d * d)) * scanline_strength * fx;
	vec2 v = uv * 2.0 - 1.0;
	float r2 = dot(v * vec2(0.92, 1.0), v * vec2(0.92, 1.0));
	vec2 corner = max(abs(v) - 0.9, 0.0) * 10.0;
	float vig = clamp(vignette_strength * (r2 * r2 * 0.32 + r2 * 0.1) + 0.5 * dot(corner, corner), 0.0, 0.8);

	// Tape grain on the 240-line grid; heavier in the storm.
	float cellx = floor(uv.x * lines * 4.0 / 3.0);
	float grain = hash12(vec2(cellx, row) + frame * vec2(0.618, 1.37)) - 0.5;
	float grain_a = abs(grain) * (0.035 + 0.05 * storm) * fx;

	// Head switching: the last lines of the field fizz.
	float hs = clamp((row - (lines - 6.0)) / 6.0, 0.0, 1.0) * (1.0 - interface_only);
	float hs_a = hs * (0.18 + 0.25 * hash12(vec2(floor(uv.x * 80.0), row + frame)));

	// Tracking bands, rolling sync bar and snow on glitch.
	float band = step(1.0 - glitch * 0.45, hash12(vec2(floor(row / 7.0), floor(t * 14.0))));
	float bar = 1.0 - smoothstep(0.0, 0.025, abs(fract(uv.y + t * 0.18) - 0.5) - 0.475);
	float snow_a = clamp((bar * 0.28 + band * 0.22 + abs(grain) * 0.4) * glitch * fx, 0.0, 0.65);

	// Dark layer (scanlines, vignette, grain) under a light layer (snow, flash).
	float dark_a = clamp(scan + vig + grain_a + hs_a * 0.5, 0.0, 0.85);
	vec3 dark_col = vec3(0.03, 0.015, 0.05) + vec3(0.04, 0.0, 0.03) * abs(v.x);
	vec3 snow_col = mix(vec3(0.72, 0.84, 0.9), vec3(0.95, 0.85, 0.92), step(0.0, grain));
	float light_a = clamp(snow_a + flash * 0.3 * fx + hs_a * 0.3 * step(0.0, grain), 0.0, 0.8);
	vec3 light_col = mix(snow_col, vec3(0.85, 0.92, 1.0), clamp(flash * 2.0, 0.0, 1.0));

	float total_a = 1.0 - (1.0 - dark_a) * (1.0 - light_a);
	vec3 out_col = mix(dark_col, light_col, clamp(light_a / max(total_a, 0.001), 0.0, 1.0));
	COLOR = vec4(out_col, total_a);
}
