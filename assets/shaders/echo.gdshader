shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled;
// 메아리 탐지. 01 파면, 02 접촉, 03 잔광, 04 반향. 땅과 대상의 툰 재질 위에 덧씌운다(material_overlay).
// 모든 값이 now와 거리만으로 정해져서, 지난 상태를 저장하지 않는다. 탐지기는 원점에 있다.

const int MAX_TARGETS = 8;

uniform vec3 wave_col : source_color = vec3(0.25, 0.85, 1.0);
uniform vec3 echo_col : source_color = vec3(1.0, 0.55, 0.15);
uniform float now = 0.0; // 스크립트 시계(초)
uniform float period = 5.0; // 파면을 내보내는 간격(초)
uniform float speed = 5.0; // 파면의 속도(월드/초)
uniform float reach = 14.0; // 파면이 완전히 사라지는 거리
uniform float glow_fade = 1.1; // 03: 클수록 대상의 잔광이 빨리 준다
uniform float echo_size = 2.4; // 04: 반향 고리가 다 퍼졌을 때의 반지름(월드)
uniform float echo_life = 0.8; // 04: 반향이 사라지기까지(초)
uniform int target_count = 0;
uniform vec3 targets[MAX_TARGETS]; // 대상의 월드 위치
instance uniform float is_target = 0.0; // 대상 1, 땅과 탐지기 0

varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = MODEL_NORMAL_MATRIX * NORMAL;
}

// 거리 d에 파면이 닿은 뒤 지난 시간. 아직 한 번도 닿지 않았으면 -1
float since_hit(float d) {
	float t = now - d / speed;
	return t < 0.0 ? -1.0 : mod(t, period);
}

// 단계로 끊어 픽셀 화면에 맞춘다. 제곱근에서 끊어야 어두운 쪽 단계가 눈에 고르게 나뉜다
float band(float v) {
	float s = floor(sqrt(clamp(v, 0.0, 1.0)) * 6.0 + 0.5) / 6.0;
	return s * s;
}

void fragment() {
	float d = length(wp);
	float age = since_hit(d);
	float wave = 0.0;
	float glow = 0.0;
	if (age >= 0.0) {
		// 01 파면: 막 지나간 얇은 띠. 뒤로 옅은 꼬리가 따라간다.
		// 흐려짐은 이 자리가 아니라 파면의 지금 반지름으로 재서, 파면이 사라질 때 꼬리도 함께 사라진다
		float front = step(age * speed, 0.3);
		wave = (front + (1.0 - is_target) * 0.35 * exp(-age * 2.5)) * (1.0 - smoothstep(reach * 0.6, reach, d + age * speed));
		// 02 접촉 + 03 잔광: 닿는 순간 가장 밝고 시간이 갈수록 준다. 탐지기를 등진 면은 어둡다
		float facing = step(0.1, dot(normalize(wn), -normalize(wp)));
		glow = is_target * exp(-age * glow_fade) * mix(0.4, 1.0, facing);
	}

	// 04 반향: 파면이 닿은 대상 둘레의 땅에 작은 고리가 퍼졌다가 곧 사라진다
	float echo = 0.0;
	for (int i = 0; i < target_count; i++) {
		float t = since_hit(length(targets[i]));
		if (t < 0.0 || t > echo_life) {
			continue;
		}
		float r = mix(0.6, echo_size, t / echo_life); // 0.6: 대상 몸통에 가려지는 구간을 건너뛴다
		float behind = r - distance(wp.xz, targets[i].xz); // 바깥 고리에서 안쪽으로 떨어진 거리
		float ring = step(abs(behind), 0.12) + 0.5 * step(abs(behind - 0.5), 0.1);
		echo = max(echo, ring * (1.0 - t / echo_life));
	}
	echo *= 1.0 - is_target;

	ALBEDO = wave_col * band(wave) * (1.0 - 0.7 * is_target) + echo_col * band(max(glow, echo));
}
