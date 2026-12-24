shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
// 포털 원판(QuadMesh). 01 빛 고리 + 얇은 호, 02 안쪽 소용돌이(5단계 색), 03 테두리 불꽃 혀 30개.
// 저해상도 SubViewport에서 그려지므로 경계를 부드럽게 하지 않는다(픽셀 그대로).

const float TAU_ = 6.28318530718;
const float R = 0.55; // 고리 반지름(쿼드 중심~가장자리 = 1)
const float RING_W = 0.05; // 굵은 고리 반폭
const int TONGUES = 30;

uniform float twist = 6.0; // 02: 가장자리에서 더 돌리는 양(라디안 / 반지름)
uniform float spin = 1.2; // 02: 소용돌이 회전 속도
uniform vec3 c0 : source_color = vec3(0.07, 0.03, 0.18);
uniform vec3 c1 : source_color = vec3(0.25, 0.09, 0.50);
uniform vec3 c2 : source_color = vec3(0.50, 0.22, 0.90);
uniform vec3 c3 : source_color = vec3(0.78, 0.48, 1.00);
uniform vec3 c4 : source_color = vec3(0.96, 0.88, 1.00);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int k = 0; k < 4; k++) {
		v += amp * vnoise(p);
		p *= 2.0;
		amp *= 0.5;
	}
	return v;
}

vec3 band(int i) {
	return i <= 0 ? c0 : i == 1 ? c1 : i == 2 ? c2 : i == 3 ? c3 : c4;
}

// 01: 반지름 r0, 반폭 w, n조각 중 duty만큼 보이는 호를 speed(바퀴/초)로 돌린다
bool arc(float r, float a, float r0, float w, float n, float duty, float speed) {
	return abs(r - r0) < w && fract(a / TAU_ * n + TIME * speed) < duty;
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	p.y = -p.y;
	float r = length(p);
	float a = atan(p.y, p.x);
	vec3 col = vec3(0.0);
	float alpha = 0.0;

	// 02 소용돌이: 바깥일수록 더 돌린 좌표에 노이즈를 흘려 5단계로 끊는다. 중심이 가장 밝다.
	if (r < R) {
		float ta = a + twist * r - TIME * spin;
		vec2 q = vec2(cos(ta), sin(ta)) * r;
		float n = fbm(q * 4.0 + vec2(TIME * 0.4, -TIME * 0.7));
		float v = n * 0.9 + (1.0 - r / R) * 0.55 - 0.15;
		col = band(int(clamp(floor(v * 5.0), 0.0, 4.0)));
		alpha = 1.0;
	}

	// 03 불꽃 혀: 둘레를 30칸으로 나눠 칸마다 길이를 다른 박자로 출렁인다. 바깥으로 갈수록 가늘다(삼각형).
	float s = a / TAU_ * float(TONGUES);
	float id = mod(floor(s), float(TONGUES));
	float f = fract(s) - 0.5;
	float h = hash(vec2(id, 7.0));
	float len = 0.08 + 0.26 * (0.5 + 0.5 * sin(TIME * (2.0 + h * 3.0) + h * TAU_));
	float out_r = r - R;
	if (out_r > 0.0 && out_r < len * (1.0 - 2.0 * abs(f))) {
		col = out_r / len < 0.45 ? c3 : c2;
		alpha = 1.0;
	}

	// 01 빛 고리: 굵은 고리 위에 서로 다른 속도·방향의 얇은 호를 겹친다.
	if (abs(r - R) < RING_W) {
		col = abs(r - R) < RING_W * 0.45 ? vec3(1.0) : c4;
		alpha = 1.0;
	}
	if (arc(r, a, R + 0.10, 0.013, 3.0, 0.55, 0.25)
			|| arc(r, a, R + 0.17, 0.010, 5.0, 0.35, -0.40)
			|| arc(r, a, R - 0.09, 0.012, 4.0, 0.45, 0.60)
			|| arc(r, a, R + 0.24, 0.008, 2.0, 0.25, -0.15)) {
		col = c4;
		alpha = 1.0;
	}

	ALBEDO = col;
	ALPHA = alpha;
}
