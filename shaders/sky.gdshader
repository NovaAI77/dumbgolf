shader_type sky;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

void sky() {
	vec3 dir = EYEDIR;
	float t = clamp(dir.y, 0.0, 1.0);
	vec3 top = vec3(0.10, 0.30, 0.78);
	vec3 hor = vec3(0.62, 0.80, 0.95);
	vec3 col = mix(hor, top, pow(t, 0.42));
	if (dir.y < 0.0) {
		col = mix(hor, vec3(0.10, 0.22, 0.07), clamp(-dir.y * 6.0, 0.0, 1.0));
	}
	if (LIGHT0_ENABLED) {
		float d = distance(dir, LIGHT0_DIRECTION);
		col += LIGHT0_COLOR * (smoothstep(0.045, 0.035, d) * 4.0 + 0.25 * exp(-d * 6.0));
	}
	if (dir.y > 0.01) {
		vec2 uv = dir.xz / (dir.y + 0.12) * 0.11;
		float c = texture(noise_tex, uv).r * 0.65 + texture(noise_tex, uv * 2.7 + 0.37).r * 0.35;
		float cov = smoothstep(0.50, 0.72, c) * smoothstep(0.01, 0.16, dir.y);
		float shade = smoothstep(0.55, 0.9, c);
		vec3 cc = mix(vec3(1.0, 0.99, 0.96), vec3(0.72, 0.76, 0.84), shade * 0.6);
		col = mix(col, cc, cov * 0.92);
	}
	COLOR = col;
}
