shader_type spatial;
render_mode cull_disabled, world_vertex_coords, shadows_disabled;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying float tip;

void vertex() {
	tip = UV.y;
	float w = texture(noise_tex, VERTEX.xz * 0.02 + TIME * 0.05).r - 0.5;
	VERTEX.x += w * 0.35 * tip * tip;
	VERTEX.z += w * 0.2 * tip * tip;
	wpos = VERTEX;
}

void fragment() {
	float n1 = texture(noise_tex, wpos.xz * 0.012).r;
	float n2 = texture(noise_tex, wpos.xz * 0.21).r;
	vec3 base = mix(vec3(0.055, 0.17, 0.035), vec3(0.12, 0.27, 0.05), n1) * (0.75 + 0.5 * n2);
	ALBEDO = mix(base * 0.8, base * 1.9 + vec3(0.03, 0.05, 0.0), tip);
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
}
