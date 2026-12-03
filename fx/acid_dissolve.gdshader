shader_type spatial;
// Corpse overlay: acid eats the body in chunky 10 cm cells. Charred cells
// go near-black, a glowing ichor rim leads the burn. Drawn as
// material_overlay on the toppled infected (desktop only).
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

uniform float progress = 0.0;
uniform vec4 char_color : source_color = vec4(0.03, 0.06, 0.02, 1.0);
uniform vec4 edge_color : source_color = vec4(0.62, 1.0, 0.22, 1.0);

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void fragment() {
	float n = hash(floor(local_pos * 10.0)) * 0.55 + hash(floor(local_pos * 3.0) + 7.0) * 0.45;
	// Burn from the bottom up a little faster than the top.
	n += clamp(local_pos.y, -1.0, 2.0) * 0.08;
	if (n > progress + 0.07) {
		discard;
	}
	if (n > progress) {
		ALBEDO = edge_color.rgb * 1.6;
		ALPHA = 1.0;
	} else {
		ALBEDO = char_color.rgb;
		ALPHA = 0.8;
	}
}
