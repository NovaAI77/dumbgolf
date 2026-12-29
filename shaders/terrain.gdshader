shader_type spatial;

uniform sampler2D mask : filter_linear, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec4 bounds;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float edge(float v, float w) {
	return smoothstep(0.5 - w, 0.5 + w, v);
}

void fragment() {
	vec2 uv = (wpos.xz - bounds.xy) * bounds.zw;
	vec4 m = texture(mask, uv);
	float n1 = texture(noise_tex, wpos.xz * 0.012).r;
	float n2 = texture(noise_tex, wpos.xz * 0.21).r;
	float n3 = texture(noise_tex, wpos.xz * 1.3).r;
	vec3 rough = mix(vec3(0.055, 0.17, 0.035), vec3(0.12, 0.27, 0.05), n1) * (0.75 + 0.5 * n2) * (0.85 + 0.3 * n3);
	float stripe = smoothstep(0.47, 0.53, abs(fract((wpos.x * 0.6 + wpos.z * 0.8) / 14.0) - 0.5) * 2.0);
	vec3 fair = mix(vec3(0.14, 0.33, 0.075), vec3(0.19, 0.41, 0.095), stripe) * (0.9 + 0.2 * n2);
	float cx = step(0.5, fract(wpos.x / 6.0));
	float cz = step(0.5, fract(wpos.z / 6.0));
	float chk = abs(cx - cz);
	vec3 green = mix(vec3(0.21, 0.46, 0.12), vec3(0.25, 0.52, 0.14), chk) * (0.95 + 0.1 * n2);
	vec3 fringe = vec3(0.16, 0.37, 0.08) * (0.9 + 0.2 * n2);
	vec3 sand = mix(vec3(0.62, 0.52, 0.32), vec3(0.74, 0.65, 0.44), n2) * (0.92 + 0.16 * n3);
	vec3 mud = vec3(0.16, 0.13, 0.07);

	vec3 col = rough;
	col = mix(col, rough * 1.35, smoothstep(0.30, 0.48, m.r));
	col = mix(col, fair, edge(m.r, 0.012));
	col = mix(col, fringe, edge(m.g + 0.12, 0.012));
	col = mix(col, green, edge(m.g, 0.010));
	float s = edge(m.b, 0.012);
	col = mix(col, sand, s);
	// darker lip around bunkers and the green's collar
	col *= 1.0 - 0.35 * smoothstep(0.40, 0.5, m.b) * (1.0 - s);
	col = mix(col, mud, edge(m.a + 0.13, 0.03));
	// drifting cloud shadows
	float cl = texture(noise_tex, wpos.xz * 0.0022 + TIME * vec2(0.004, 0.0025)).r;
	col *= mix(0.68, 1.0, smoothstep(0.38, 0.6, cl));
	ALBEDO = col;
	ROUGHNESS = mix(0.85, 1.0, s);
	SPECULAR = 0.25;
}
