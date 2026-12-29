shader_type spatial;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying vec3 lpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lpos = VERTEX;
}

void fragment() {
	float n = texture(noise_tex, wpos.xz * 0.5 + wpos.y * 0.3).r;
	float b = fract(lpos.y * 2.2 + n * 0.6);
	vec3 c = COLOR.rgb * (b < 0.5 ? 1.0 : 0.82);
	ALBEDO = c;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

#include "res://shaders/toon_light.gdshaderinc"
