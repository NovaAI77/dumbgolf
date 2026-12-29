shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled, shadows_disabled;

// Full-screen ink pass: black outlines wherever depth or surface direction jumps.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float thickness = 1.5;
uniform float strength = 1.0;
uniform vec3 ink = vec3(0.012, 0.008, 0.008);

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

vec3 vpos(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(uv, d) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(uv * 2.0 - 1.0, d);
#endif
	vec4 v = inv_proj * vec4(ndc, 1.0);
	return v.xyz / v.w;
}

void fragment() {
	vec2 px = max(thickness * VIEWPORT_SIZE.y / 900.0, 1.0) / VIEWPORT_SIZE;
	vec3 c = vpos(SCREEN_UV, INV_PROJECTION_MATRIX);
	vec3 l = vpos(SCREEN_UV - vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	vec3 r = vpos(SCREEN_UV + vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	vec3 u = vpos(SCREEN_UV + vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	vec3 d = vpos(SCREEN_UV - vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	float dist = -c.z;
	// silhouettes: depth that doesn't continue smoothly
	float dd = abs(l.z + r.z - 2.0 * c.z) + abs(u.z + d.z - 2.0 * c.z);
	float e_depth = smoothstep(0.02, 0.06, dd / max(dist, 0.1));
	// creases: the two halves of the neighbourhood face different ways
	vec3 n1 = normalize(cross(c - l, u - c));
	vec3 n2 = normalize(cross(r - c, c - d));
	float e_norm = smoothstep(0.25, 0.5, 1.0 - abs(dot(n1, n2))) * (1.0 - smoothstep(25.0, 80.0, dist));
	float e = max(e_depth, e_norm * 0.8);
	// distant detail gets lighter lines so it doesn't turn to noise
	e *= mix(1.0, 0.45, smoothstep(80.0, 450.0, dist));
	vec3 col = texture(screen_tex, SCREEN_UV).rgb;
	ALBEDO = mix(col, ink, clamp(e * strength, 0.0, 1.0));
}
