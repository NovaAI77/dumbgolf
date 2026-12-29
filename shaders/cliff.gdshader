shader_type spatial;
render_mode cull_disabled;

// Distant buttes: layered sandstone strata, flat comic shading.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 base : source_color = vec3(0.78, 0.42, 0.24);
uniform float band_scale = 9.0;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = texture(noise_tex, wpos.xz * 0.004).r;
	float b = fract((wpos.y + n * 12.0) / band_scale);
	vec3 c = base * (b < 0.22 ? 0.72 : (b < 0.6 ? 1.0 : 1.12));
	// flat caps on top of the mesas
	float top = smoothstep(0.85, 0.9, abs(NORMAL.y) * step(0.0, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y));
	c = mix(c, base * 1.2 + vec3(0.05, 0.03, 0.0), top);
	ALBEDO = c;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

#include "res://shaders/toon_light.gdshaderinc"
