shader_type spatial;
render_mode cull_disabled;

void vertex() {
	float k = UV.x;
	VERTEX.z += sin(TIME * 6.0 + k * 7.0) * 0.07 * k;
	VERTEX.y += sin(TIME * 4.5 + k * 5.0) * 0.03 * k;
}

void fragment() {
	ALBEDO = vec3(0.85, 0.04, 0.03);
	ROUGHNESS = 0.7;
}
