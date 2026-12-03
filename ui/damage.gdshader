shader_type canvas_item;
// Elliptical visor-edge damage & acid impact flash.
// Keeps the central aiming aperture clear while pulsing sharply along the curved
// helmet perimeter. Zero screen reads (WebGL2 friendly).

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 tint : source_color = vec3(0.95, 0.14, 0.18);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec2 ep = vec2(p.x * 0.90, p.y * 1.05);
	float r = length(ep);
	float edge = smoothstep(0.42, 1.18, r);
	float inner_mist = smoothstep(0.18, 0.85, r) * 0.12;
	COLOR = vec4(tint, strength * (edge * 0.72 + inner_mist));
}
