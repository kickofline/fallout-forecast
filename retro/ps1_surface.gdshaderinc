uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_nearest_mipmap, repeat_enable;
uniform bool use_texture = false;
uniform bool triplanar = false;
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);
// Snap grid in clip space; 0 turns snapping off.
uniform float snap = 120.0;
uniform bool affine = false;
uniform bool use_vertex_color = false;
#ifdef PS1_STORM_SURFACE
uniform float dry_roughness = 1.0;
// One RGB data texture shared by all exterior materials. Red is broad wear,
// green is rain-film coverage, and blue is tightly spaced runoff channels.
uniform sampler2D surface_wear : filter_nearest_mipmap, repeat_enable;
uniform float surface_profile = 0.0;
global uniform float ff_storm_intensity;
global uniform float ff_acid_residue;
#endif
// Wind bend for leaves (WeatherFX drives wind/wind_time on desktop). foliage
// scales it; 0 keeps the surface rigid. Offsets grow with height above the
// ground and the phase varies across the map so trees don't sway in lockstep.
uniform float foliage = 0.0;
uniform float wind = 0.0;
uniform float wind_time = 0.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying float affine_w;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec4 clip;
	if (foliage > 0.0 && wind > 0.0) {
		float bend = wind * foliage * max(world_pos.y, 0.0);
		float phase = wind_time * 2.8 + dot(world_pos.xz, vec2(0.13, 0.09));
		world_pos.x += (sin(phase * 0.8) + 0.45) * bend * 0.045;
		world_pos.z += sin(phase) * bend * 0.026;
		clip = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world_pos, 1.0));
	} else {
		clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	}
	// Keep layered roads, curbs and markings on their true geometry. Fade
	// snapping in beyond the near plane so large clipped triangles stay put.
	if (snap > 0.0 && !triplanar && clip.w > 0.075) {
		vec2 grid = vec2(snap * VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, snap);
		vec2 snapped = round(clip.xy / clip.w * grid) / grid * clip.w;
		clip.xy = mix(clip.xy, snapped, smoothstep(0.075, 0.3, clip.w));
	}
	POSITION = clip;
	affine_w = clip.w;
	UV = UV * uv_scale.xy + uv_offset.xy;
	if (affine) {
		UV *= affine_w;
	}
}

vec4 sample_world_texture() {
	vec3 p = world_pos * uv_scale + uv_offset;
	p.y = -p.y;
	vec3 dx = dFdx(p);
	vec3 dy = dFdy(p);
	vec3 w = world_normal * world_normal;
	w *= w;
	// On flat floors and walls only one projection contributes. Compute
	// footprints before choosing an axis so mip selection stays consistent.
	if (w.y > 0.999) {
		return textureGrad(albedo_texture, p.xz, dx.xz, dy.xz);
	}
	if (w.x > 0.999) {
		return textureGrad(albedo_texture, p.zy, dx.zy, dy.zy);
	}
	if (w.z > 0.999) {
		return textureGrad(albedo_texture, p.xy, dx.xy, dy.xy);
	}
	return (textureGrad(albedo_texture, p.zy, dx.zy, dy.zy) * w.x
		+ textureGrad(albedo_texture, p.xz, dx.xz, dy.xz) * w.y
		+ textureGrad(albedo_texture, p.xy, dx.xy, dy.xy) * w.z) / (w.x + w.y + w.z);
}

#ifdef PS1_STORM_SURFACE
float rain_ripple(vec2 world_xz) {
	vec2 grid = world_xz * 1.28;
	float phase = fract(dot(floor(grid), vec2(0.7549, 0.5698)));
	vec2 drop = fract(grid) - vec2(0.38 + phase * 0.24, 0.49);
	float age = fract(TIME * 1.7 + phase);
	float radius_sq = 0.14 * age * age;
	float ring = 1.0 - smoothstep(0.002, 0.014, abs(dot(drop, drop) - radius_sq));
	return ring * (1.0 - age);
}

#endif

void fragment() {
	vec4 c = albedo;
	if (use_vertex_color) {
		// Vertex colours are authored in sRGB (MeshMerge); match albedo's space.
		vec3 v = COLOR.rgb;
		vec3 lin = mix(pow((v + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), v * (1.0 / 12.92), lessThan(v, vec3(0.04045)));
		c *= vec4(lin, COLOR.a);
	}
	if (use_texture) {
		if (triplanar) {
			c *= sample_world_texture();
		} else {
			vec2 uv = affine ? UV / max(affine_w, 0.001) : UV;
			c *= texture(albedo_texture, uv);
		}
	}
	ALBEDO = c.rgb;
	SPECULAR = 0.0;
#ifdef PS1_STORM_SURFACE
	ROUGHNESS = dry_roughness;
	vec2 patch_uv = world_pos.xz * 0.075 + world_pos.y * vec2(0.031, 0.074);
	vec3 wear = texture(surface_wear, patch_uv).rgb;
	// Broad, stationary weathering breaks up the high-frequency tile.
	ALBEDO *= 0.85 + 0.30 * wear.r;
	float stain = ff_acid_residue * smoothstep(0.50, 0.75, wear.r) * surface_profile;
	ALBEDO *= mix(vec3(1.0), vec3(0.74, 1.13, 0.55), stain);

	float wet = smoothstep(0.03, 0.80, ff_storm_intensity) * surface_profile;
	if (wet > 0.01) {
		float film = wet * mix(0.28, 1.0, smoothstep(0.23, 0.73, wear.g));
		// Dirt, foliage and cloth absorb rain. Hard surfaces hold a film.
		if (surface_profile > 0.5) {
			float overhead = smoothstep(0.50, 0.90, world_normal.y);
			float detail = 1.0 - smoothstep(5.0, 20.0, -VERTEX.z);
			if (detail > 0.0 && abs(world_normal.y) < 0.5) {
				float wall_u = mix(world_pos.x, world_pos.z, abs(world_normal.x));
				float channel = texture(surface_wear, vec2(wall_u * 0.45, world_pos.y * 0.13)).b;
				float flow = fract(world_pos.y * 0.65 + TIME * 1.4 + channel * 2.3);
				float runoff = smoothstep(0.58, 0.77, channel) * (0.55 + 0.45 * flow);
				film += runoff * detail * wet * 0.45;
			}
			float rings = 0.0;
			if (detail > 0.0 && overhead > 0.0) {
				rings = rain_ripple(world_pos.xz) * wet * detail * overhead * smoothstep(0.33, 0.68, wear.g);
			}
			float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
			float sheen = grazing * grazing * film * (0.22 + 0.78 * overhead);
			// A little overcast sky sheen remains visible in deep shadow.
			EMISSION = vec3(0.029, 0.042, 0.047) * sheen + vec3(0.018, 0.058, 0.038) * rings;
			ROUGHNESS = mix(dry_roughness, 0.23, clamp(film + rings * 0.5, 0.0, 1.0));
			SPECULAR = min(0.52, 0.58 * film + 0.30 * rings);
		}
		ALBEDO *= 1.0 - 0.41 * film;
	}
#else
	ROUGHNESS = 1.0;
#endif
}
