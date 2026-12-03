shader_type canvas_item;
render_mode blend_disabled;
// RetroScreen desktop post: a 1987 camcorder signal model on the 3D view.
// Drawn on a CanvasLayer under the HUD, so it only touches the world.
//
// Signal path, per virtual 240-line cell:
//   timing errors (jitter, tracking wobble, head switching, tears, V-hold slip)
//   -> supersampled luma with VHS peaking halo
//   -> band-limited, delayed chroma (YIQ) with crawling chroma noise
//   -> in-signal bloom on bright sources -> tape noise and dropouts
//   -> camcorder AGC, grade and soft knee -> ordered dither into 15-bit colour.
// Then, at output resolution: beam-profile scanlines, phosphor halation and a
// soft CRT vignette.

// One screen copy, bilinear taps only (a mip chain costs more than the rest
// of the pass combined on integrated GPUs).
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;

// Virtual vertical resolution (PS1 era: 240 lines). Width follows the aspect.
uniform float lines = 240.0;
// Colour levels per channel after dithering (32 = 15-bit colour).
uniform float levels = 32.0;
uniform float dither_strength = 1.0;
// Chroma low-pass width and delay, in virtual pixels.
uniform float chroma_width = 1.8;
uniform float chroma_delay = 0.9;
uniform float chroma_saturation = 1.0;
// VHS edge enhancement (bright/dark halo around luma edges).
uniform float sharpen = 0.55;
uniform float scanline_strength = 0.42;
uniform float vignette_strength = 0.30;
uniform float bloom_strength = 0.55;
uniform float bloom_threshold = 0.72;
uniform float halation_strength = 0.22;
// 0 = clean tape, 1 = full tracking glitch (lightning, downed).
uniform float glitch = 0.0;
// WeatherManager.storm_intensity: more tape noise and wobble in the storm.
uniform float storm = 0.0;
// Camcorder exposure blowout (lightning) and the AGC dip after it.
uniform float flash = 0.0;
uniform float agc = 0.0;
// Vertical hold slip, as a fraction of the screen.
uniform float roll = 0.0;
// Heavy-damage line tear, 0-1.
uniform float tear = 0.0;
// 1 normally, lower with reduced flash: idle jitter, wobble and noise.
uniform float noise_scale = 1.0;
// Subtle per-phase grade (lift/gain/saturation) set by retro_screen.gd.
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

float vnoise(float x, float seed) {
	float i = floor(x);
	float f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(hash12(vec2(i, seed)), hash12(vec2(i + 1.0, seed)), f);
}

float bayer4(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return m[x + y * 4] / 16.0 - 0.5;
}

vec3 tap(vec2 uv) {
	return textureLod(screen_tex, uv, 0.0).rgb;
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
	float jitter = (hash12(vec2(row, frame)) - 0.5) * (0.10 + 0.30 * storm) * n;
	float wobble = sin(row * 0.05 + t * 1.9) * (0.5 + 0.5 * sin(t * 0.43)) * (0.12 + 0.45 * storm) * n;
	float band = step(1.0 - glitch * 0.45, hash12(vec2(floor(row / 7.0), floor(t * 14.0))));
	float tear_x = band * (hash12(vec2(row, floor(t * 22.0))) - 0.5) * 22.0 * glitch;
	// Damage: a few thick bands rip sideways.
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

	// --- Luma: supersampled cell average, peaking against the neighbours.
	vec2 q = 0.25 / res;
	vec3 c0 = 0.25 * (tap(cuv + vec2(-q.x, -q.y)) + tap(cuv + vec2(q.x, -q.y))
		+ tap(cuv + vec2(-q.x, q.y)) + tap(cuv + vec2(q.x, q.y)));
	vec3 cl = tap(cuv - step_x);
	vec3 cr = tap(cuv + step_x);
	float yl = dot(cl, LUMA);
	float yr = dot(cr, LUMA);
	float y0 = dot(c0, LUMA);
	float Y = y0 + sharpen * (y0 - 0.5 * (yl + yr)) * smoothstep(0.0, 0.12, abs(yl - yr) + abs(2.0 * y0 - yl - yr));

	// --- Chroma: band-limited and delayed (colour lags luma to the right).
	float cx = cuv.x - chroma_delay / res.x;
	float w = chroma_width / res.x;
	vec3 ca = tap(vec2(cx - w, cuv.y));
	vec3 cb = tap(vec2(cx + w, cuv.y));
	vec3 cc = 0.25 * ca + 0.25 * cb + 0.5 * mix(c0, cl, clamp(chroma_delay, 0.0, 1.0));
	vec2 iq = (RGB2YIQ * cc).yz * chroma_saturation;
	// Chroma noise crawls along the line in soft blobs.
	vec2 cn = vec2(vnoise(cellx / 5.0, row * 1.7 + frame), vnoise(cellx / 5.0, row * 2.3 + frame + 91.0)) - 0.5;
	iq += cn * (0.018 + 0.05 * storm + 0.12 * glitch) * n;

	// --- Highlight overload inside the signal: lamps, neon and muzzle flashes
	// bloom into their cell and smear right along the line, like a hot tape.
	vec3 hot = max(c0 - bloom_threshold, 0.0) * 0.5
		+ max(cl - bloom_threshold, 0.0) * 0.6 + max(ca - bloom_threshold, 0.0) * 0.45
		+ max(cr - bloom_threshold, 0.0) * 0.25 + max(cb - bloom_threshold, 0.0) * 0.2;
	vec3 hot_yiq = RGB2YIQ * hot;
	Y += hot_yiq.x * bloom_strength;
	iq += hot_yiq.yz * bloom_strength * 0.8;

	// --- Tape noise: luma grain, then sparse dropout streaks.
	Y += (hash12(cell + vec2(frame * 0.618, frame * 1.37)) - 0.5) * (0.022 + 0.035 * storm) * n;
	float drop_rate = (0.0004 + 0.004 * storm + 0.03 * glitch + 0.01 * tear) * n;
	if (hash12(vec2(row * 1.13, frame * 1.37 + 11.0)) < drop_rate) {
		float start = hash12(vec2(row, frame + 5.0)) * res.x;
		float len = 3.0 + 22.0 * hash12(vec2(frame, row + 9.0));
		float d = vx - start;
		float m = step(0.0, d) * (1.0 - smoothstep(len * 0.35, len, d));
		Y = mix(Y, 0.92, m * 0.85);
		iq *= 1.0 - m;
	}
	// Head switching band is noisy and slightly lifted.
	Y += hs * (hash12(vec2(cellx, row + frame)) - 0.4) * 0.12;

	vec3 col = YIQ2RGB * vec3(Y, iq);

	// --- Camcorder AGC: lightning blows the exposure out, then it dips.
	col = col * (1.0 + flash * 1.6) + flash * vec3(0.10, 0.13, 0.16);
	col *= 1.0 - agc * 0.3;

	// --- Grade (subtle; the environment does the heavy lifting).
	float gl = dot(col, LUMA);
	col = mix(vec3(gl), col, grade_saturation);
	col = col * grade_gain + grade_lift * (1.0 - col);
	// Tape black level and a soft highlight knee.
	col = max(col, 0.0);
	col = col / (1.0 + max(col - 0.82, 0.0) * 1.4);
	col = col * 0.975 + 0.012;

	// --- Glitch snow and the sync bar.
	float snow = hash12(cell * vec2(1.31, 7.7) + frame);
	col = mix(col, vec3(snow * 0.9), glitch * 0.22 * step(0.55, hash12(vec2(row, floor(t * 18.0)))));
	col = mix(col, vec3(0.02) + snow * 0.15, seam);

	// --- Ordered dither into 15-bit colour.
	col += bayer4(cell) * dither_strength / levels;
	col = floor(col * levels + 0.5) / levels;

	// --- Output resolution: beam-profile scanlines (bright lines bloom wider).
	float sl = scanline_strength * smoothstep(1.7, 3.2, cell_px);
	float lum = clamp(dot(col, LUMA), 0.0, 1.0);
	float beam_w = mix(0.26, 0.46, lum);
	float d = (yfrac - 0.5) / beam_w;
	float beam = exp(-d * d);
	col *= mix(1.0, beam, sl) / (1.0 - sl * 0.42);

	// Phosphor halation: bright lines glow warm into the scanline gaps.
	col += max(col - 0.6, 0.0) * vec3(1.0, 0.8, 0.7) * halation_strength * (1.0 - beam) * sl * 2.0;

	// Soft CRT vignette with gently shaded corners.
	vec2 v = SCREEN_UV * 2.0 - 1.0;
	float r2 = dot(v * vec2(0.92, 1.0), v * vec2(0.92, 1.0));
	vec2 corner = max(abs(v) - 0.9, 0.0) * 10.0;
	col *= (1.0 - vignette_strength * r2 * r2 * 0.55 - vignette_strength * r2 * 0.2) * (1.0 - 0.5 * dot(corner, corner));

	COLOR = vec4(max(col, 0.0), 1.0);
}
