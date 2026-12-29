shader_type spatial;
render_mode blend_mix, cull_back;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wpos.xz * 0.06;
	float a = texture(noise_tex, uv + TIME * vec2(0.012, 0.007)).r;
	float b = texture(noise_tex, uv * 1.7 - TIME * vec2(0.009, 0.013)).r;
	NORMAL_MAP = vec3(0.5 + (a - 0.5) * 0.7, 0.5 + (b - 0.5) * 0.7, 1.0);
	NORMAL_MAP_DEPTH = 0.7;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = mix(vec3(0.015, 0.11, 0.14), vec3(0.22, 0.42, 0.52), fres);
	ROUGHNESS = 0.05;
	SPECULAR = 0.8;
	ALPHA = mix(0.82, 0.97, fres);
}
