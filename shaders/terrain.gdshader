shader_type spatial;

uniform sampler2D mask : filter_linear, repeat_disable;
uniform sampler2D mask2 : filter_linear, repeat_disable;
uniform sampler2D mask3 : filter_linear, repeat_disable; // ice, mud, bouncy, boost
uniform vec2 tee_at = vec2(0.0);
uniform vec2 flag_dir = vec2(0.0, -1.0);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec4 bounds;
uniform float putt_grid = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float edge(float v, float w) {
	return smoothstep(0.5 - w, 0.5 + w, v);
}

// posterise a 0..1 value into flat painted steps
float steps(float v, float n) {
	return floor(v * n + 0.5) / n;
}

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

// distance to the nearest crack between voronoi cells
float cracks(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = hash2(i + g);
			float d = length(g + o - f);
			if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
		}
	}
	return d2 - d1;
}

void fragment() {
	vec2 uv = (wpos.xz - bounds.xy) * bounds.zw;
	vec4 m = texture(mask, uv);
	vec4 m2 = texture(mask2, uv);
	float n1 = texture(noise_tex, wpos.xz * 0.012).r;
	float n2 = texture(noise_tex, wpos.xz * 0.11).r;
	float n3 = texture(noise_tex, wpos.xz * 0.9).r;
	float paint = steps(n2, 3.0);

	// rough: deep olive green, painted in clumps
	vec3 rough = mix(vec3(0.10, 0.24, 0.05), vec3(0.16, 0.32, 0.07), paint) * (0.88 + 0.2 * steps(n3, 2.0));
	// fairway: rich green mown in a diamond cross-cut, like a tour course
	float sa = step(0.5, fract((wpos.x + wpos.z) / 9.0));
	float sb = step(0.5, fract((wpos.x - wpos.z) / 9.0));
	float diamond = abs(sa - sb);
	vec3 fair = mix(vec3(0.17, 0.42, 0.08), vec3(0.24, 0.52, 0.11), diamond) * (0.94 + 0.1 * paint);
	float tee = step(abs(wpos.x - tee_at.x), 7.0) * step(abs(wpos.z - tee_at.y), 9.0);
	fair = mix(fair, mix(vec3(0.17, 0.42, 0.08), vec3(0.23, 0.50, 0.11), step(0.5, fract(wpos.x / 1.8))) * (0.94 + 0.1 * paint), tee);
	float cx = step(0.5, fract(wpos.x / 4.0));
	float cz = step(0.5, fract(wpos.z / 4.0));
	vec3 green = mix(vec3(0.24, 0.55, 0.13), vec3(0.29, 0.62, 0.16), abs(cx - cz));
	vec3 fringe = vec3(0.19, 0.45, 0.10);
	vec3 sand = mix(vec3(0.90, 0.78, 0.52), vec3(0.96, 0.86, 0.62), paint);
	vec3 mud = vec3(0.22, 0.19, 0.12);

	// wasteland: cracked ochre hardpan
	float cr = cracks(wpos.xz * 0.28 + n1 * 2.0);
	float cr2 = cracks(wpos.xz * 1.1);
	vec3 dirt = mix(vec3(0.70, 0.49, 0.28), vec3(0.80, 0.60, 0.36), paint);
	dirt = mix(dirt, vec3(0.60, 0.38, 0.22), step(0.62, n1) * 0.6);
	dirt *= mix(0.55, 1.0, smoothstep(0.02, 0.07, cr));
	dirt *= mix(0.8, 1.0, smoothstep(0.01, 0.05, cr2));
	// rock strata on the steep faces of the mesas
	float band_y = wpos.y + n2 * 2.0;
	float b = fract(band_y / 3.2);
	vec3 rock = b < 0.33 ? vec3(0.62, 0.32, 0.18) : (b < 0.6 ? vec3(0.78, 0.56, 0.36) : vec3(0.50, 0.27, 0.16));
	rock *= mix(0.8, 1.05, steps(n3, 2.0));
	float slope = 1.0 - wnrm.y;

	vec3 col = rough;
	float waste = edge(m2.r, 0.02);
	// ragged patches of dry grass where the rough gives out
	float dry = smoothstep(0.35, 0.55, m2.r + (n2 - 0.5) * 0.35);
	col = mix(col, vec3(0.55, 0.50, 0.24), dry * (1.0 - waste) * 0.7);
	col = mix(col, dirt, waste);
	col = mix(col, rock, max(smoothstep(0.32, 0.42, slope) * smoothstep(0.3, 0.6, m2.r), edge(m2.b, 0.02)));
	// inked edge where the grass meets the dirt
	col *= 1.0 - 0.6 * (1.0 - smoothstep(0.0, 0.025, abs(m2.r - 0.5)));
	col = mix(col, fair, edge(m.r, 0.008));
	col *= 1.0 - 0.25 * (1.0 - smoothstep(0.0, 0.012, abs(m.r - 0.5)));
	col = mix(col, fringe, edge(m.g + 0.11, 0.008));
	col = mix(col, green, edge(m.g, 0.006));
	col *= 1.0 - 0.3 * (1.0 - smoothstep(0.0, 0.01, abs(m.g - 0.5)));
	float s = edge(m.b, 0.008);
	// dark lip around the bunkers
	col *= 1.0 - 0.55 * (1.0 - smoothstep(0.0, 0.018, abs(m.b - 0.5)));
	col = mix(col, sand, s);
	col = mix(col, mud, edge(m.a + 0.13, 0.03));
	// special grounds
	vec4 m3 = texture(mask3, uv);
	vec3 ice = mix(vec3(0.55, 0.80, 0.92), vec3(0.85, 0.96, 1.0), paint) * mix(0.72, 1.0, smoothstep(0.01, 0.05, cracks(wpos.xz * 0.35)));
	vec3 bog = mix(vec3(0.17, 0.10, 0.055), vec3(0.27, 0.17, 0.09), paint);
	bog = mix(bog, vec3(0.45, 0.36, 0.26), step(0.70, n3));
	float dot_d = length(fract(wpos.xz / 1.6) - 0.5);
	vec3 rubber = mix(vec3(1.0, 0.62, 0.82), vec3(0.88, 0.16, 0.50), smoothstep(0.27, 0.30, dot_d));
	// chevrons that run toward the flag
	vec2 fr = vec2(dot(wpos.xz, vec2(flag_dir.y, -flag_dir.x)), dot(wpos.xz, flag_dir));
	float chev = fract((fr.y - abs(fract(fr.x / 3.0) - 0.5) * -3.0) / 2.4 - TIME * 1.6);
	vec3 boost = mix(vec3(0.95, 0.38, 0.03), vec3(1.0, 0.88, 0.25), step(0.55, chev));
	vec4 sp = smoothstep(vec4(0.492), vec4(0.508), m3);
	col = mix(col, ice, sp.r);
	col = mix(col, bog, sp.g);
	col = mix(col, rubber, sp.b);
	col = mix(col, boost, sp.a);
	vec4 rimv = 1.0 - smoothstep(vec4(0.0), vec4(0.014), abs(m3 - 0.5));
	col *= 1.0 - 0.6 * max(max(rimv.r, rimv.g), max(rimv.b, rimv.a));
	s = max(s, max(max(sp.r, sp.g), max(sp.b, sp.a)));
	// little inked blades drawn on the turf and grit on the dirt, close up only
	vec2 tc = wpos.xz * 9.0;
	vec2 ti = floor(tc);
	vec2 th = hash2(ti);
	vec2 tf = fract(tc) - 0.25 - th * 0.5;
	tf.x += tf.y * (th.x - 0.5);
	float tick = (1.0 - smoothstep(0.03, 0.07, abs(tf.x))) * step(abs(tf.y), 0.17) * step(th.y, 0.45);
	tick *= (1.0 - s) * smoothstep(2.0, 4.0, length(VERTEX)) * (1.0 - smoothstep(6.0, 16.0, length(VERTEX)));
	col *= 1.0 - 0.22 * tick;
	// drifting cloud shadows, hard-edged
	float cl = texture(noise_tex, wpos.xz * 0.0022 + TIME * vec2(0.004, 0.0025)).r;
	col *= mix(0.72, 1.0, smoothstep(0.47, 0.5, cl));

	// putting grid: lines over the green that ripple downhill, like a putting read
	if (putt_grid > 0.0) {
		float gm = edge(m.g, 0.006);
		vec2 g = abs(fract(wpos.xz) - 0.5);
		float line = 1.0 - smoothstep(0.46, 0.49, max(g.x, g.y));
		line = 1.0 - smoothstep(0.0, 0.03, 0.5 - max(g.x, g.y));
		vec2 down = -normalize(wnrm.xz + 1e-5);
		float flow = 0.5 + 0.5 * sin(dot(wpos.xz, down) * 4.0 - TIME * 5.0);
		float steep = clamp(length(wnrm.xz) * 25.0, 0.0, 1.0);
		vec3 gridc = mix(vec3(1.0), vec3(1.0, 0.85, 0.2), steep);
		col = mix(col, gridc, line * gm * putt_grid * (0.35 + 0.65 * flow * steep));
	}
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

#include "res://shaders/toon_light.gdshaderinc"
