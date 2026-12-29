shader_type canvas_item;
// Motion blur: camera pan (dir), speed rush away from the ball (radial), and the robot's spinning top (spin).
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear;
uniform vec2 pan = vec2(0.0);
uniform vec2 radial_center = vec2(0.5);
uniform float radial = 0.0;
uniform float sharp = 0.06; // radius around the ball that stays crisp
uniform vec2 spin_center = vec2(0.5);
uniform vec2 spin_size = vec2(0.1);
uniform vec2 spin_dir = vec2(0.0);

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 away = uv - radial_center;
	vec2 v = pan + away * radial * smoothstep(sharp, sharp + 0.35, length(away * vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0)));
	float m = 1.0 - smoothstep(0.75, 1.0, length((uv - spin_center) / max(spin_size, vec2(0.001))));
	v += spin_dir * m;
	float jitter = fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
	vec3 c = vec3(0.0);
	for (int i = 0; i < 14; i++) {
		float t = (float(i) + 0.5 + jitter) / 14.0 - 0.5;
		c += texture(screen_tex, uv + v * t).rgb;
	}
	COLOR = vec4(c / 14.0, 1.0);
}
