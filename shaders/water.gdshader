shader_type spatial;

// Opaque comic water (the ink pass reads the screen, so nothing see-through goes under it)
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wpos.xz * 0.05;
	float a = texture(noise_tex, uv + TIME * vec2(0.012, 0.007)).r;
	float b = texture(noise_tex, uv * 1.7 - TIME * vec2(0.009, 0.013)).r;
	float wave = smoothstep(0.62, 0.66, a * 0.6 + b * 0.4);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 deep = vec3(0.10, 0.42, 0.45);
	vec3 shallow = vec3(0.35, 0.70, 0.68);
	vec3 c = mix(deep, shallow, step(0.55, fres));
	c = mix(c, vec3(0.85, 0.97, 0.92), wave * 0.8);
	ALBEDO = c;
	ROUGHNESS = 0.3;
	SPECULAR = 0.3;
}
