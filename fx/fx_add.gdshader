shader_type spatial;
// CombatFX additive pool: muzzle flashes, fireballs, tracers, sparks, glows.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, skip_vertex_transform, shadows_disabled;

#include "res://fx/fx_sprite.gdshaderinc"

// Stand-in for fog: far flashes still read, but dimmer.
uniform float far_fade = 70.0;

void fragment() {
	vec4 tex = texture(atlas, v_uv);
	float a = tex.a * v_color.a * v_fade;
	if (a < 0.004) {
		discard;
	}
	ALBEDO = tex.rgb * v_color.rgb;
	ALPHA = a * clamp(1.4 - (-VERTEX.z) / far_fade, 0.3, 1.0);
}
