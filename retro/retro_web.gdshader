shader_type canvas_item;
render_mode blend_disabled;
// Fast single-pass WebGL2 1987 camcorder signal model (Compatibility renderer).
// Drawn on CanvasLayer 0 under the HUD so it grades/quantizes the 3D view
// cleanly while keeping UI text razor sharp.
//
// Uses 3 bilinear taps (center + left/right virtual pixel) instead of desktop's
// 8 taps to keep mobile/ANGLE fillrate fast while preserving desktop's look:
//   timing errors (jitter, storm wobble, tracking glitch, damage tear, V-hold
//   roll, head switching) -> luma peaking -> delayed band-limited YIQ chroma
//   -> hot-tape horizontal highlight bloom -> tape noise & dropouts ->
//   lightning blowout + AGC dip -> per-phase grade + tape black lift ->
//   4x4 ordered Bayer dither into 15-bit colour -> luminance-compensated
//   240-line CRT beam scanlines, warm phosphor halation & soft CRT vignette.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;

uniform float lines = 240.0;
uniform float levels = 32.0;
uniform float dither_strength = 1.0;
uniform float chroma_saturation = 1.0;
uniform float sharpen = 0.50;
uniform float scanline_strength = 0.42;
uniform float vignette_strength = 0.30;
// Slightly stronger in-signal bloom/halation compensates for disabling
// multi-pass Environment glow on WebGL2.
uniform float bloom_strength = 0.72;
uniform float bloom_threshold = 0.62;
uniform float halation_strength = 0.28;
uniform float glitch = 0.0;
uniform float storm = 0.0;
uniform float flash = 0.0;
uniform float agc = 0.0;
uniform float roll = 0.0;
uniform float tear = 0.0;
uniform float noise_scale = 1.0;
uniform vec3 grade_lift = vec3(0.0);
uniform vec3 grade_gain = vec3(1.0);
uniform float grade_saturation = 1.0;
uniform float time_offset = 0.0;

const mat3 RGB2YIQ = mat3(
	vec3(0.299, 0.596, 0.211),
	vec3(0.587, -0.274, -0.523),
	vec3(0.114, -0.322, 0.312));
const mat3 YIQ2RGB = mat3(
	vec3(1.0, 1.0, 1.0),
	vec3(0.956, -0.272, -1.106),
	vec3(0.621, -0.647, 1.703));
const vec3 LUMA = vec3(0.299, 0.587, 0.114);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x * 0.5 + a.y * a.y * 0.75);
}

float bayer4(vec2 p) {
	return bayer2(p * 0.5) * 0.25 + bayer2(p) - 0.46875;
}

vec3 tap(vec2 uv) {
	return texture(screen_tex, clamp(uv, vec2(0.001), vec2(0.999))).rgb;
}

void fragment() {
	vec2 size = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 res = vec2(floor(lines * size.x / size.y + 0.5), lines);
	float t = mod(TIME, 900.0) + time_offset;
	float frame = floor(t * 29.97);
	float cell_px = size.y / res.y;
	float n = noise_scale;

	// --- Vertical hold slip: the picture slides down, a sync bar at the seam.
	float sy = fract(SCREEN_UV.y - roll);
	float seam = roll > 0.0005 ? 1.0 - smoothstep(0.0, 0.03, abs(SCREEN_UV.y - roll)) : 0.0;

	float vy = sy * res.y;
	float row = floor(vy);
	float yfrac = fract(vy);

	// --- Horizontal timing errors, in virtual pixels.
	float jitter = (hash12(vec2(row, frame)) - 0.5) * (0.10 + 0.28 * storm) * n;
	float wobble = sin(row * 0.05 + t * 1.9) * (0.5 + 0.5 * sin(t * 0.43)) * (0.12 + 0.42 * storm) * n;
	float band = step(1.0 - glitch * 0.45, hash12(vec2(floor(row / 7.0), floor(t * 14.0))));
	float tear_x = band * (hash12(vec2(row, floor(t * 22.0))) - 0.5) * 22.0 * glitch;
	float hit_band = step(1.0 - tear * 0.5, hash12(vec2(floor(row / 11.0), floor(t * 18.0) + 3.0)));
	tear_x += hit_band * (hash12(vec2(floor(row / 11.0), floor(t * 30.0))) - 0.35) * 14.0 * tear;
	// Head switching noise on the last few lines of the field.
	float hs = clamp((row - (res.y - 6.0)) / 6.0, 0.0, 1.0);
	float hs_x = hs * hs * (3.0 + 5.0 * hash12(vec2(row, frame + 7.0)));
	float vx = SCREEN_UV.x * res.x + jitter + wobble + tear_x + hs_x;

	float cellx = floor(vx);
	vec2 cell = vec2(cellx, row);
	vec2 cuv = (cell + 0.5) / res;
	vec2 step_x = vec2(1.0 / res.x, 0.0);

	// --- 3-tap signal reconstruction: luma peaking + delayed chroma + bloom.
	vec3 c0 = tap(cuv);
	vec3 cl = tap(cuv - step_x);
	vec3 cr = tap(cuv + step_x);

	float y0 = dot(c0, LUMA);
	float yl = dot(cl, LUMA);
	float yr = dot(cr, LUMA);
	float Y = y0 + sharpen * (y0 - 0.5 * (yl + yr)) * smoothstep(0.0, 0.12, abs(yl - yr) + abs(2.0 * y0 - yl - yr));

	// Band-limited delayed chroma (colour lags slightly to the right).
	vec3 cc = 0.45 * c0 + 0.40 * cl + 0.15 * cr;
	vec2 iq = (RGB2YIQ * cc).yz * chroma_saturation;
	float cn_cell = floor(cellx * 0.2);
	vec2 cn = vec2(hash12(vec2(cn_cell, row * 1.7 + frame)), hash12(vec2(cn_cell, row * 2.3 + frame + 91.0))) - 0.5;
	iq += cn * (0.014 + 0.042 * storm + 0.11 * glitch) * n;

	// In-signal highlight overload: lamps, neon, flares and muzzle flashes
	// bloom and smear slightly right along the scanline.
	vec3 hot = max(c0 - bloom_threshold, 0.0) * 0.60
		+ max(cl - bloom_threshold, 0.0) * 0.72
		+ max(cr - bloom_threshold, 0.0) * 0.34;
	vec3 hot_yiq = RGB2YIQ * hot;
	Y += hot_yiq.x * bloom_strength;
	iq += hot_yiq.yz * bloom_strength * 0.75;

	// --- Tape noise: luma grain, sparse dropout streaks & head switching.
	Y += (hash12(cell + vec2(frame * 0.618, frame * 1.37)) - 0.5) * (0.022 + 0.035 * storm) * n;
	float drop_rate = (0.0004 + 0.004 * storm + 0.03 * glitch + 0.01 * tear) * n;
	if (hash12(vec2(row * 1.13, frame * 1.37 + 11.0)) < drop_rate) {
		float start = hash12(vec2(row, frame + 5.0)) * res.x;
		float len = 3.0 + 22.0 * hash12(vec2(frame, row + 9.0));
		float d_drop = vx - start;
		float m = step(0.0, d_drop) * (1.0 - smoothstep(len * 0.35, len, d_drop));
		Y = mix(Y, 0.92, m * 0.85);
		iq *= 1.0 - m;
	}
	Y += hs * (hash12(vec2(cellx, row + frame)) - 0.4) * 0.12;

	vec3 col = YIQ2RGB * vec3(Y, iq);

	// --- Camcorder AGC: lightning blows exposure out, then it dips.
	col = col * (1.0 + flash * 1.6) + flash * vec3(0.10, 0.13, 0.16);
	col *= 1.0 - agc * 0.3;

	// --- Per-phase colour grade + tape black lift & soft highlight knee.
	float gl = dot(col, LUMA);
	col = mix(vec3(gl), col, grade_saturation);
	col = col * grade_gain + grade_lift * (1.0 - col);
	col = max(col, 0.0);
	col = col / (1.0 + max(col - 0.82, 0.0) * 1.4);
	col = col * 0.975 + 0.014;

	// --- Glitch snow and vertical-hold sync bar.
	float snow = hash12(cell * vec2(1.31, 7.7) + frame);
	col = mix(col, vec3(snow * 0.9), glitch * 0.22 * step(0.55, hash12(vec2(row, floor(t * 18.0)))));
	col = mix(col, vec3(0.02) + snow * 0.15, seam);

	// --- Ordered 4x4 Bayer dither into 15-bit colour.
	col += bayer4(cell) * dither_strength / levels;
	col = floor(col * levels + 0.5) / levels;

	// --- Luminance-compensated 240-line CRT beam scanlines.
	float sl = scanline_strength * smoothstep(1.7, 3.2, cell_px);
	float lum = clamp(dot(col, LUMA), 0.0, 1.0);
	float beam_w = mix(0.26, 0.46, lum);
	float d = (yfrac - 0.5) / beam_w;
	float beam = exp(-d * d);
	col *= mix(1.0, beam, sl) / (1.0 - sl * 0.42);

	// Warm phosphor halation into scanline gaps.
	col += max(col - 0.56, 0.0) * vec3(1.0, 0.82, 0.70) * halation_strength * (1.0 - beam) * sl * 2.0;

	// Neutral CRT vignette with softly shaded corners (matching desktop).
	vec2 v = SCREEN_UV * 2.0 - 1.0;
	float r2 = dot(v * vec2(0.92, 1.0), v * vec2(0.92, 1.0));
	vec2 corner = max(abs(v) - 0.9, 0.0) * 10.0;
	col *= (1.0 - vignette_strength * r2 * r2 * 0.55 - vignette_strength * r2 * 0.2) * (1.0 - 0.5 * dot(corner, corner));

	COLOR = vec4(max(col, 0.0), 1.0);
}
