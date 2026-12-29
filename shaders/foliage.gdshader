shader_type spatial;
render_mode world_vertex_coords;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying float up;
varying vec3 wpos;

void vertex() {
	float w = texture(noise_tex, VERTEX.xz * 0.01 + TIME * 0.03).r - 0.5;
	VERTEX.x += w * 0.25;
	VERTEX.z += w * 0.15;
	up = NORMAL.y;
	wpos = VERTEX;
}

void fragment() {
	float n = texture(noise_tex, wpos.xz * 0.6 + wpos.y * 0.4).r;
	vec3 c = COLOR.rgb * mix(0.45, 1.25, up * 0.5 + 0.5) * (0.8 + 0.4 * n);
	ALBEDO = c;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	BACKLIGHT = COLOR.rgb * 0.25;
}
