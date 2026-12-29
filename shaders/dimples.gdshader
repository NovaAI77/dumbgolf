shader_type spatial;
// Back half of the screaming ball, so it can really tumble.
uniform vec3 tint = vec3(1.0);
varying vec3 lp;
void vertex() { lp = normalize(VERTEX); }
void fragment() {
	vec2 g = vec2(atan(lp.z, lp.x) * 3.2, lp.y * 7.0);
	g.x += step(1.0, mod(floor(g.y), 2.0)) * 0.5;
	float d = length(fract(g) - 0.5);
	vec3 c = mix(vec3(0.62, 0.65, 0.72), vec3(0.93, 0.94, 0.96), smoothstep(0.26, 0.31, d));
	c *= 1.0 - 0.6 * (smoothstep(0.27, 0.3, d) - smoothstep(0.32, 0.35, d));
	ALBEDO = c * tint;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
#include "res://shaders/toon_light.gdshaderinc"
