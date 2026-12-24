shader_type spatial;
// 빛을 세 단계로 끊는 셰이더. 그림자(ATTENUATION)도 같은 단계에 넣는다.

uniform vec3 albedo : source_color = vec3(1.0);

void fragment() {
	ALBEDO = albedo;
}

void light() {
	float l = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float band = l > 0.5 ? 1.0 : (l > 0.1 ? 0.6 : 0.3);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * band;
}
