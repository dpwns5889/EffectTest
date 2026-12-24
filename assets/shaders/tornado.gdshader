shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
// 회오리 몸통(열린 CylinderMesh). 01 깔때기로 벌리기, 02 비스듬히 감긴 줄무늬, 03 S자로 흔들기.
// 바닥 먼지 고리(04)도 같은 셰이더를 값만 바꿔 쓴다. 흔들림 식은 tornado.gd의 sway()와 같아야 한다.

const float TAU_ = 6.28318530718;

uniform float height = 5.0; // 메시 높이(CylinderMesh.height와 같게)
uniform float r_bottom = 0.3; // 01: 바닥 반지름
uniform float r_top = 2.2; // 01: 꼭대기 반지름
uniform float flare = 1.6; // 01: 클수록 위에서 확 벌어진다
uniform float sway_amp = 0.9; // 03: 꼭대기에서 중심이 밀리는 거리
uniform float stripes = 7.0; // 02: 둘레 줄 수(정수)
uniform float twist = 2.5; // 02: 바닥→꼭대기로 감기는 바퀴 수
uniform float spin = 1.4; // 02: 도는 속도(바퀴/초)
uniform vec3 tint : source_color = vec3(0.62, 0.62, 0.66);
uniform vec3 shade : source_color = vec3(0.32, 0.32, 0.38);
uniform float now = 0.0; // 스크립트 시계(초)

varying vec3 lp; // 휘기 전 위치(x, z는 단위 원, y는 바닥에서 높이)

// 03: 높이마다 위상을 늦춰서 중심을 옮긴다 → 몸통이 S자로 휜다. 위로 갈수록 크게 흔든다.
vec2 sway(float h) {
	float k = h / height;
	return vec2(sin(now * 1.3 - h * 1.2), sin(now * 0.9 - h * 1.0 + 1.7)) * sway_amp * k;
}

void vertex() {
	float h = VERTEX.y + height * 0.5;
	lp = vec3(VERTEX.x, h, VERTEX.z);
	// 01: 위로 갈수록 반지름을 키운다
	VERTEX.xz *= mix(r_bottom, r_top, pow(h / height, flare));
	VERTEX.xz += sway(h);
}

void fragment() {
	float k = lp.y / height;
	float a = atan(lp.z, lp.x) / TAU_;
	// 02: 높이에 따라 무늬를 옆으로 밀어(k * twist) 비스듬히 감고, 시간에 따라 돌린다
	float s = a * stripes + k * twist - now * spin;
	float s2 = a * (stripes + 4.0) + k * (twist + 1.5) - now * spin * 1.6;
	float band = step(fract(s), 0.45) + step(fract(s2), 0.25) * 0.5;
	// 뒷면(안쪽)은 어둡게 해서 앞뒤 줄이 겹쳐도 깊이가 보이게 한다
	vec3 col = FRONT_FACING ? tint : shade;
	ALBEDO = col * (band > 1.0 ? 1.15 : 1.0);
	// 위·아래 끝은 짧은 계단으로 흐린다
	float edge = min(1.0, min(k, 1.0 - k) * 8.0);
	ALPHA = floor(clamp(band * 0.5 + 0.3, 0.0, 1.0) * edge * 4.0) / 4.0;
}
