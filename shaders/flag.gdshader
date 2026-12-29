shader_type spatial;
render_mode cull_disabled;

void vertex() {
	float k = UV.x;
	VERTEX.z += sin(TIME * 6.0 + k * 7.0) * 0.07 * k;
	VERTEX.y += sin(TIME * 4.5 + k * 5.0) * 0.03 * k;
}

void fragment() {
	ALBEDO = vec3(0.92, 0.10, 0.04);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

#include "res://shaders/toon_light.gdshaderinc"
