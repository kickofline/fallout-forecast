shader_type canvas_item;
// RetroScreen interface pass: a zero-copy overlay that lays faint 240-line
// beam scanlines, a soft vignette and a whisper of tape grain over interface
// layers drawn below it (and the title screen), without resampling the screen
// so text stays sharp. Pure alpha darkening; no screen texture read.

uniform float lines = 240.0;
uniform float scanline_strength = 0.07;
uniform float vignette_strength = 0.10;
uniform float grain = 0.025;
// Faint rolling hum bar (title screen idle).
uniform float hum = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 size = 1.0 / SCREEN_PIXEL_SIZE;
	float cell_px = size.y / lines;
	float t = mod(TIME, 900.0);
	float yf = fract(SCREEN_UV.y * lines);
	float d = (yf - 0.5) / 0.44;
	float gap = 1.0 - exp(-d * d);
	float dark = gap * scanline_strength * smoothstep(1.7, 3.2, cell_px);

	vec2 v = SCREEN_UV * 2.0 - 1.0;
	float r2 = dot(v, v) * 0.5;
	dark += vignette_strength * r2 * r2 * 1.4;

	vec2 cell = floor(SCREEN_UV * vec2(lines * size.x / size.y, lines));
	dark += hash12(cell + floor(t * 29.97) * vec2(0.618, 1.37)) * grain;
	float bar = 1.0 - smoothstep(0.0, 0.08, abs(fract(SCREEN_UV.y - t * 0.06) - 0.5));
	dark += bar * hum;

	COLOR = vec4(0.0, 0.0, 0.0, clamp(dark, 0.0, 0.6));
}
