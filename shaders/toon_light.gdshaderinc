// Comic lighting: two hard light bands and hard-edged shadows.
void light() {
	float ndl = dot(NORMAL, LIGHT);
	float band = smoothstep(-0.02, 0.06, ndl) * 0.72 + smoothstep(0.42, 0.5, ndl) * 0.28;
	float shadow = smoothstep(0.35, 0.65, ATTENUATION);
	DIFFUSE_LIGHT += LIGHT_COLOR * band * shadow / PI;
}
