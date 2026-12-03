shader_type spatial;
// CombatFX screen-door pool: smoke, dust, steam, ichor, splats, scorches.
// Opaque with an ordered-dither cutout locked to the 240-line VHS grid, so
// it sorts for free, keeps depth and dissolves in chunky retro steps instead
// of alpha blending.
render_mode unshaded, cull_disabled, depth_draw_opaque, skip_vertex_transform, shadows_disabled;

#include "res://fx/fx_sprite.gdshaderinc"

uniform float lines = 240.0;
// Unshaded sprites sit a touch under the lit, fogged world.
uniform float tone = 0.8;
// Smoke lit from inside by a fireball: heat tints the early frames.
uniform vec3 ember = vec3(1.0, 0.42, 0.12);

const float BAYER[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

void fragment() {
	vec4 tex = texture(atlas, v_uv);
	float a = tex.a * v_color.a * v_fade;
	vec2 cell = floor(FRAGCOORD.xy / max(VIEWPORT_SIZE.y / lines, 1.0));
	int index = int(mod(cell.x, 4.0)) + int(mod(cell.y, 4.0)) * 4;
	if (a <= (BAYER[index] + 0.5) / 16.0) {
		discard;
	}
	vec3 col = tex.rgb * v_color.rgb;
	float glow = v_heat * (1.0 - smoothstep(0.02, 0.4, v_t));
	col = mix(col, ember * (0.7 + tex.r), glow * glow);
	ALBEDO = col * mix(tone, 1.0, glow);
}
