shader_type sky;

// Pandora-style sky: hot blue overhead, dusty peach haze at the horizon, inked cartoon clouds.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

void sky() {
	vec3 dir = EYEDIR;
	float t = clamp(dir.y, 0.0, 1.0);
	vec3 top = vec3(0.05, 0.27, 0.72);
	vec3 mid = vec3(0.28, 0.58, 0.88);
	vec3 hor = vec3(0.96, 0.80, 0.58);
	vec3 col = mix(hor, mid, smoothstep(0.0, 0.18, t));
	col = mix(col, top, smoothstep(0.18, 0.75, t));
	if (dir.y < 0.0) {
		col = mix(hor, vec3(0.55, 0.38, 0.24), clamp(-dir.y * 5.0, 0.0, 1.0));
	}
	if (LIGHT0_ENABLED) {
		float d = distance(dir, LIGHT0_DIRECTION);
		col = mix(col, vec3(1.0, 0.98, 0.85), smoothstep(0.05, 0.045, d));
		col += vec3(1.0, 0.8, 0.5) * 0.15 * exp(-d * 5.0);
	}
	if (dir.y > 0.01) {
		vec2 uv = dir.xz / (dir.y + 0.15) * 0.10 + TIME * vec2(0.0015, 0.0006);
		float c = texture(noise_tex, uv).r * 0.65 + texture(noise_tex, uv * 2.7 + 0.37).r * 0.35;
		float fade = smoothstep(0.02, 0.18, dir.y);
		float body = smoothstep(0.585, 0.6, c) * fade;
		float rim = (smoothstep(0.57, 0.585, c) - smoothstep(0.585, 0.6, c)) * fade;
		float lit = smoothstep(0.66, 0.68, c);
		vec3 cc = mix(vec3(0.78, 0.85, 0.95), vec3(1.0, 0.99, 0.95), lit);
		col = mix(col, cc, body);
		col = mix(col, vec3(0.30, 0.36, 0.50), rim * 0.6);
	}
	COLOR = col;
}
