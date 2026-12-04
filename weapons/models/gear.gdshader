shader_type spatial;
// Hand-painted retro gear: every gun, item, glove and pickup built by
// ModelKit draws with this one shader (one program on web, too).
//
// Vertex colour carries the paint (sRGB) and, in alpha, the surface kind.
// UV is a per-part planar projection in metres (texels stick to the part),
// UV2.x is the painted edge band (1 at a part's outer edges), UV2.y the glow
// energy for emissive parts. Detail comes from one 64x64 nearest-filtered
// texture so the texel scale matches the 240-line look.
//
// First-person copies set `viewmodel`: depth is squashed toward the near
// plane (no poking through walls), and a soft rim/fill keeps the silhouette
// readable at night. `wet` adds a rain sheen and sliding droplets.

render_mode diffuse_lambert, specular_schlick_ggx;

uniform sampler2D detail : filter_nearest_mipmap, repeat_enable;
uniform float density = 120.0;
// Clip-space snap grid (PS1 wobble); 0 turns it off.
uniform float snap = 120.0;
uniform float viewmodel = 0.0;
uniform float depth_squash = 0.3;
uniform float near_plane = 0.06;
uniform vec4 rim_color : source_color = vec4(0.55, 0.7, 0.85, 1.0);
uniform float rim = 0.0;
uniform float fill = 0.0;
uniform float flash = 0.0;
uniform float wet = 0.0;
uniform float lift = 0.0;

varying vec3 local_pos;

const float K_PAINT = 0.0;
const float K_METAL = 1.0;
const float K_WOOD = 2.0;
const float K_POLY = 3.0;
const float K_RUBBER = 4.0;
const float K_GLOW = 5.0;
const float K_FABRIC = 6.0;
const float K_DECAL = 7.0;

vec3 to_linear(vec3 v) {
	return mix(pow((v + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), v * (1.0 / 12.92), lessThan(v, vec3(0.04045)));
}

void vertex() {
	local_pos = VERTEX;
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (viewmodel > 0.5 && PROJECTION_MATRIX[3][3] == 0.0) {
		// Uniform scale toward the eye keeps the screen position and only
		// pulls depth in front of nearby walls.
		float d = max(-view.z, 0.0001);
		float squashed = near_plane + max(d - near_plane, 0.0) * depth_squash;
		view.xyz *= min(squashed / d, 1.0);
	}
	vec4 clip = PROJECTION_MATRIX * view;
	if (snap > 0.0) {
		vec2 grid = vec2(snap * VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, snap);
		clip.xy = round(clip.xy / clip.w * grid) / grid * clip.w;
	}
	POSITION = clip;
}

void fragment() {
	// ModelKit packs (kind + 0.5) / 8.0, centered in each kind's bin.
	float kind = floor(COLOR.a * 8.0);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// Compatibility shades directly in sRGB; linearizing vertex colour would
	// crush dark gunmetal and wood toward black.
	vec3 base = COLOR.rgb;
#else
	vec3 base = to_linear(COLOR.rgb);
#endif
	vec2 uv = UV * density;
	vec4 t = texture(detail, uv / 64.0);
	float grime = t.r;
	highp float edge = UV2.x;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// At Web's half resolution, point-sampled chips can turn into a dotted
	// white outline. Average coverage across the pixel and fade shallow chips.
	// Compute the overlap relative to edge to retain small pixel widths.
	highp float pixel_width = max(fwidth(edge), 1e-4);
	highp float half_pixel = pixel_width * 0.5;
	highp float chip_start = max((1.0 - (t.r * 0.6 + t.b * 0.5)) / 0.85, 0.05);
	highp float overlap = min(half_pixel, 1.0 - edge) - max(-half_pixel, chip_start - edge);
	highp float coverage = clamp(overlap / pixel_width, 0.0, 1.0);
	float chip = coverage * smoothstep(0.6, 1.6, (1.0 - chip_start) / pixel_width);
#else
	float chip = step(1.0 - edge * 0.85, t.r * 0.6 + t.b * 0.5) * step(0.05, edge);
#endif
	float rough = 0.8;
	float metal = 0.0;
	float spec = 0.35;
	vec3 emit = vec3(0.0);
	if (kind == K_METAL) {
		base *= mix(0.7, 1.16, grime);
		base = mix(base, vec3(0.72, 0.72, 0.7), chip * 0.75 + t.b * 0.12);
		base *= 1.0 + 0.35 * edge;
		rough = 0.34 + 0.3 * grime;
		metal = 0.45;
		spec = 0.65;
	} else if (kind == K_WOOD) {
		// Grain lines run along the part's long (u) axis.
		float grain = texture(detail, vec2(uv.y * 1.5, uv.x * 0.2) / 64.0).g;
		base *= mix(0.66, 1.12, grain) * mix(0.92, 1.04, grime);
		base = mix(base, base * 1.45 + vec3(0.02, 0.012, 0.0), chip * 0.8);
		rough = 0.55;
		spec = 0.45;
	} else if (kind == K_POLY) {
		base *= mix(0.76, 1.14, grime);
		base = mix(base, base * 1.8 + vec3(0.025), chip * 0.6);
		base *= 1.0 + 0.25 * edge;
		rough = 0.62;
		spec = 0.4;
	} else if (kind == K_RUBBER) {
		base *= mix(0.82, 1.06, grime);
		base *= 1.0 + 0.18 * edge;
		rough = 0.88;
		spec = 0.2;
	} else if (kind == K_FABRIC) {
		float weave = texture(detail, uv * 2.0 / 64.0).r;
		base *= mix(0.8, 1.1, weave) * (1.0 + 0.15 * edge);
		rough = 0.95;
		spec = 0.12;
	} else if (kind == K_GLOW) {
		emit = base * UV2.y * 4.0 * mix(0.85, 1.1, grime);
		rough = 0.3;
		spec = 0.6;
	} else if (kind == K_DECAL) {
		// Printed labels: worn through to a lighter backing at the scuffs.
		base = mix(base, base * 0.55 + vec3(0.08), step(0.82, t.b));
		rough = 0.7;
	} else {
		// Enamel paint over metal: edges chip to bare steel.
		base *= mix(0.8, 1.1, grime);
		base *= 1.0 + 0.3 * edge;
		base = mix(base, vec3(0.42, 0.43, 0.45), chip * 0.85);
		rough = 0.5 - 0.1 * edge;
		spec = 0.5;
	}

	// Rain: darker, glossier, with droplets that slide down the part.
	float drop = 0.0;
	if (wet > 0.0 && kind != K_GLOW) {
		vec2 duv = vec2(uv.x * 0.6, uv.y * 0.6 + TIME * 6.0 * (0.4 + t.r));
		float d = texture(detail, duv / 64.0).a;
		float still = texture(detail, (uv * 0.9 + vec2(17.0, 5.0)) / 64.0).a;
		drop = max(step(0.9, d), step(0.94, still)) * wet;
		base *= 1.0 - 0.28 * wet * (kind == K_METAL ? 0.4 : 1.0);
		rough = mix(rough, 0.12, wet * 0.85);
		spec = mix(spec, 0.75, wet);
		base = mix(base, vec3(0.75, 0.82, 0.86), drop * 0.55);
		rough = mix(rough, 0.04, drop);
	}

	// Painted key light: up-facing planes a touch brighter, undersides
	// darker, the way hand-painted retro textures fake occlusion.
	vec3 world_n = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	base *= mix(0.7, 1.1, clamp(world_n.y * 0.5 + 0.5, 0.0, 1.0));
	ALBEDO = base * (1.0 + lift);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;

	// Viewmodel rim and fill: cheap fake key light so guns read in the dark.
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float r = pow(1.0 - facing, 4.0);
	vec3 lit = rim_color.rgb * (r * rim + fill + flash * (0.4 + r));
	emit += base * lit + rim_color.rgb * drop * (0.25 + flash) * (rim + fill * 2.0);
	EMISSION = emit;
}
