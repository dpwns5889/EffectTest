shader_type canvas_item;
// 2D 만화 물: 해안 거리로 4단 색, 셀 무늬 2장 겹침(빛 무늬), 밀려오는 거품 띠, 흐름 방향 무늬 이동.
// 좌표 단위: 화면 높이 = 1.

uniform vec2 aspect = vec2(1.7777778, 1.0);
uniform float max_depth = 0.35;          // 이 거리에서 가장 짙은 색
uniform vec3 col0 : source_color = vec3(0.45, 0.88, 0.82);  // 해안 옆 옅은 청록
uniform vec3 col1 : source_color = vec3(0.22, 0.68, 0.78);
uniform vec3 col2 : source_color = vec3(0.12, 0.45, 0.70);
uniform vec3 col3 : source_color = vec3(0.06, 0.24, 0.50);  // 먼 바다 짙은 파랑
uniform float cell_scale_a = 9.0;
uniform float cell_scale_b = 11.0;
uniform float foam_freq = 40.0;           // 거품 띠 간격(거리 1당 띠 수)
uniform float foam_speed = 0.5;
uniform float foam_reach = 0.12;          // 거품이 보이는 해안 거리
uniform float flow_strength = 0.06;       // 한 주기 동안 무늬가 밀리는 거리
uniform float flow_period = 2.0;          // 흐름 주기(초)

// ── 해안 ─────────────────────────────────────────────
float circle(vec2 p, vec2 c, float r) { return length(p - c) - r; }

// 육지까지의 거리(물 > 0, 육지 < 0). 원 세 개에 물결을 얹어 섬 모양을 만든다.
float shore_dist(vec2 p) {
	float d = circle(p, vec2(0.62, 0.55), 0.20);
	d = min(d, circle(p, vec2(1.35, 0.32), 0.12));
	d = min(d, circle(p, vec2(1.30, 0.80), 0.07));
	d += 0.015 * sin(p.x * 23.0) * sin(p.y * 19.0);
	return d;
}

// ── 셀(보로노이) 무늬 ────────────────────────────────
vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

// 가장 가까운 두 점 거리의 차(F2 - F1): 셀 경계에서 0
float cell_edge(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float f1 = 8.0;
	float f2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			float d = length(g + hash2(i + g) - f);
			if (d < f1) { f2 = f1; f1 = d; } else if (d < f2) { f2 = d; }
		}
	}
	return f2 - f1;
}

// 서로 다른 방향으로 흐르는 무늬 두 장. 둘 다 경계 근처인 곳만 1
float caustic(vec2 p, float t) {
	float a = 1.0 - smoothstep(0.0, 0.22, cell_edge(p * cell_scale_a + vec2(0.35, 0.12) * t));
	float b = 1.0 - smoothstep(0.0, 0.22, cell_edge(p * cell_scale_b + vec2(-0.20, 0.30) * t));
	return step(0.45, a * b);
}

// ── 흐름 ─────────────────────────────────────────────
// 섬을 감아 도는 흐름 + 오른쪽으로 가는 기본 흐름. 해안 거리의 기울기를 90도 돌려 섬 둘레 방향을 얻는다.
vec2 flow_dir(vec2 p) {
	float e = 0.004;
	vec2 g = vec2(shore_dist(p + vec2(e, 0.0)) - shore_dist(p - vec2(e, 0.0)),
			shore_dist(p + vec2(0.0, e)) - shore_dist(p - vec2(0.0, e)));
	vec2 tangent = vec2(-g.y, g.x) / max(length(g), 1e-5);
	float near = 1.0 - smoothstep(0.0, 0.3, shore_dist(p));
	return normalize(vec2(1.0, 0.15) + tangent * near * 1.5);
}

void fragment() {
	vec2 p = UV * aspect;
	float d = shore_dist(p);

	if (d < 0.0) {
		// 육지: 해안 쪽 모래, 안쪽 풀
		COLOR = vec4(d > -0.025 ? vec3(0.93, 0.84, 0.6) : vec3(0.42, 0.68, 0.33), 1.0);
	} else {
		// 1) 거리로 4단 색
		int band = int(clamp(d / max_depth, 0.0, 0.999) * 4.0);
		vec3 col = band == 0 ? col0 : (band == 1 ? col1 : (band == 2 ? col2 : col3));

		// 4) 흐름 방향대로 무늬를 민다. 반 주기 엇갈린 두 번의 밀기를 삼각 가중치로 섞어,
		//    한쪽이 0으로 되돌아가는 순간에는 다른 쪽만 보이게 한다(무늬가 끝없이 늘어지지 않음).
		vec2 flow = flow_dir(p) * flow_strength;
		float ph0 = fract(TIME / flow_period);
		float ph1 = fract(TIME / flow_period + 0.5);
		float w = abs(ph0 * 2.0 - 1.0); // ph0이 0이나 1(되돌아가는 순간)이면 1 → ph1 쪽만 사용
		float c0 = caustic(p - flow * ph0, TIME);
		float c1 = caustic(p - flow * ph1 + vec2(0.37, 0.21), TIME); // 두 번째는 위치를 틀어 같은 무늬가 겹쳐 보이지 않게
		float c = mix(c0, c1, w);
		// 2) 빛 무늬: 얕을수록 진하게
		col += c * mix(0.35, 0.08, clamp(d / max_depth, 0.0, 1.0));

		// 3) 거리 등고선에 시간을 더해 띠를 해안 쪽으로 민다 = 밀려오는 거품
		float wave = fract(d * foam_freq + TIME * foam_speed);
		float fade = 1.0 - smoothstep(0.0, foam_reach, d);
		float foam = step(0.82, wave) * step(0.25, fade);
		foam = max(foam, step(d, 0.012)); // 해안에 붙은 거품 줄
		col = mix(col, vec3(0.95, 0.98, 1.0), foam * 0.9);

		COLOR = vec4(col, 1.0);
	}
}
