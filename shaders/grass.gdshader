shader_type spatial;
render_mode cull_disabled, world_vertex_coords, depth_draw_always;
// Written as see-through so it draws after the ink pass: no outlines on every blade.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec4 ball = vec4(0.0, -100.0, 0.0, 0.5); // xyz = ball, w = how wide it parts the grass
varying vec3 wpos;
varying float tip;

void vertex() {
	tip = UV.y;
	float w = texture(noise_tex, VERTEX.xz * 0.02 + TIME * 0.05).r - 0.5;
	VERTEX.x += w * 0.35 * tip * tip;
	VERTEX.z += w * 0.2 * tip * tip;
	vec2 d = VERTEX.xz - ball.xz;
	float push = (1.0 - smoothstep(0.0, ball.w, length(d))) * (1.0 - smoothstep(0.3, 0.8, abs(VERTEX.y - ball.y)));
	VERTEX.xz += normalize(d + 1e-4) * push * tip * 0.22;
	VERTEX.y -= push * tip * 0.16;
	wpos = VERTEX;
}

void fragment() {
	float cl = texture(noise_tex, wpos.xz * 0.0022 + TIME * vec2(0.004, 0.0025)).r;
	vec3 c = COLOR.rgb * (tip > 0.55 ? 1.25 : 0.85);
	ALBEDO = c * mix(0.72, 1.0, smoothstep(0.47, 0.5, cl));
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ALPHA = 1.0;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

#include "res://shaders/toon_light.gdshaderinc"
