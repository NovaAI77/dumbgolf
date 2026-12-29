shader_type spatial;
render_mode world_vertex_coords, cull_disabled;

// Fluffy canopy: every quad turns to face the camera and is cut out with a leaf-clump texture.
uniform sampler2D leaf_tex : source_color, filter_linear_mipmap, repeat_disable;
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
	VERTEX += vec3(sway * 0.35, sway * 0.08, sway * 0.22);
	up = NORMAL.y;
	vn = (VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec4 t = texture(leaf_tex, UV);
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.3;
	NORMAL = normalize(vn);
	vec3 c = COLOR.rgb * t.rgb * mix(0.5, 1.45, up * 0.5 + 0.5);
	ALBEDO = c;
	ROUGHNESS = 0.8;
	SPECULAR = 0.15;
	BACKLIGHT = COLOR.rgb * 0.35;
}
