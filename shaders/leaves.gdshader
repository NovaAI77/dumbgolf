shader_type spatial;
render_mode world_vertex_coords, cull_disabled;

// Fluffy canopy: every quad turns to face the camera and is cut out with an inked leaf-clump texture.
uniform sampler2D leaf_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float size = 2.3;

varying vec3 vn;
varying float up;

void vertex() {
	vec2 c = UV - 0.5;
	float ang = UV2.x * 6.2831;
	float cs = cos(ang);
	float sn = sin(ang);
	c = vec2(c.x * cs - c.y * sn, c.x * sn + c.y * cs);
	float sc = length(MODEL_MATRIX[1].xyz);
	float sway = texture(noise_tex, VERTEX.xz * 0.012 + TIME * 0.035).r - 0.5;
	VERTEX += (INV_VIEW_MATRIX * vec4(c * size * UV2.y * sc, 0.0, 0.0)).xyz;
	VERTEX += vec3(sway * 0.2, sway * 0.05, sway * 0.12);
	up = NORMAL.y;
	vn = (VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec4 t = texture(leaf_tex, UV);
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.3;
	NORMAL = normalize(vn);
	ALBEDO = COLOR.rgb * t.rgb * (up > 0.0 ? 1.1 : 0.75);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

#include "res://shaders/toon_light.gdshaderinc"
