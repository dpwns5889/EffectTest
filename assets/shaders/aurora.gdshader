shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
// 오로라 커튼(세로로 세운 PlaneMesh). 01 아래가 진한 세로 띠, 02 여러 물결로 접기, 03 높이별 색과 밝은 밑단, 04 가는 세로줄.
// 빛을 더하는 합성이라 접혀서 겹친 곳이 저절로 밝아진다.

uniform float fold = 1.0;      // 02: 접히는 크기
uniform float speed = 1.0;     // 02·04: 전체 빠르기
uniform float fade = 3.0;      // 01: 클수록 위가 빨리 옅어진다
uniform float ray_density = 2.2; // 04: 길이 1에 들어가는 세로줄 수
uniform float strength = 0.6;  // 전체 밝기
uniform vec3 low_col : source_color = vec3(0.10, 0.95, 0.45);  // 아래 초록
uniform vec3 high_col : source_color = vec3(0.50, 0.18, 0.95); // 위 보라
uniform vec3 hem_col : source_color = vec3(0.75, 1.0, 0.80);   // 맨 아래 가장자리

varying float along; // 접기 전 가로 위치. 줄무늬가 주름을 따라간다

float hash(float n) {
	return fract(sin(n * 127.1) * 43758.5453);
}

float noise(float x) {
	float f = fract(x);
	return mix(hash(floor(x)), hash(floor(x) + 1.0), f * f * (3.0 - 2.0 * f));
}

void vertex() {
	float x = VERTEX.x;
	float t = TIME * speed;
	along = x;
	// 02: 폭과 속도가 다른 물결을 겹친다. 옆으로도 밀어야 띠가 되돌아와 S자로 접힌다
	VERTEX.x += fold * (5.0 * sin(x * 0.23 + t * 0.21) + 1.6 * sin(x * 0.61 - t * 0.37));
	VERTEX.z += fold * (6.0 * sin(x * 0.11 - t * 0.17) + 7.0 * sin(x * 0.29 + t * 0.31) + 1.0 * sin(x * 0.83 - t * 0.6));
	VERTEX.y += fold * 1.5 * sin(x * 0.07 + t * 0.13);
}

void fragment() {
	float h = 1.0 - UV.y; // 0 = 밑단, 1 = 꼭대기
	float t = TIME * speed;
	// 04: 굵기와 흐르는 방향이 다른 세로줄 두 겹
	// 주름이 눌려 한 픽셀에 줄이 여럿 들어가면 물결무늬(모아레)가 생기므로, 그만큼 평균값(0.5)으로 되돌린다
	float px = fwidth(along) * ray_density;
	float ray = 0.6 * mix(noise(along * ray_density + t * 0.7), 0.5, smoothstep(0.3, 0.9, px))
			+ 0.4 * mix(noise(along * ray_density * 2.3 - t * 1.1), 0.5, smoothstep(0.3, 0.9, px * 2.3));
	// 줄마다 높이가 달라야 위쪽 끝이 일직선으로 보이지 않는다
	float reach = mix(0.6, 1.5, noise(along * 0.35 - t * 0.25));
	// 01: 밑단에서 바로 진해지고 위로 갈수록 옅어진다. 꼭대기와 양 끝은 0
	float body = exp(-h * fade / reach) * smoothstep(0.0, 0.03, h) * smoothstep(1.0, 0.6, h);
	body *= mix(0.25, 1.3, ray * ray * 1.6);
	float hem = exp(-pow((h - 0.03) / 0.022, 2.0)) * mix(0.3, 1.0, ray);
	float ends = smoothstep(0.0, 0.1, UV.x) * smoothstep(1.0, 0.9, UV.x);
	// 03: 높이에 따라 초록 → 보라, 밑단만 밝게
	vec3 col = mix(low_col, high_col, smoothstep(0.12, 0.55, h));
	ALBEDO = (col * body + hem_col * hem * 0.6) * ends * strength;
}
