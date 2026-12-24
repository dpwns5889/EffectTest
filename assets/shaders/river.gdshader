shader_type canvas_item;
// 2D 만화 강: 칸마다 구운 흐름(river.gd)대로 무늬를 밀고, 물가·바위·바위 뒤에 거품을 두른다.
// 좌표 단위: 화면 픽셀(1920×1080).

const vec2 SIZE = vec2(1920.0, 1080.0);

uniform sampler2D flow_map : filter_linear, repeat_disable; // RG 흐름(픽셀/초), B 물가 거리(물이 +), A 바위 뒤 꼬리
uniform vec3 rocks[4];                    // xy 위치, z 반지름(river.gd의 ROCKS와 개수를 맞춘다)
uniform float flow_period = 1.6;          // 흐름 주기(초)
uniform float max_depth = 105.0;          // 이 거리에서 가장 짙은 색
uniform vec3 col0 : source_color = vec3(0.45, 0.88, 0.82);  // 물가 옅은 청록
uniform vec3 col1 : source_color = vec3(0.25, 0.72, 0.80);
uniform vec3 col2 : source_color = vec3(0.16, 0.56, 0.75);
uniform vec3 col3 : source_color = vec3(0.11, 0.43, 0.67);  // 한가운데 짙은 파랑
uniform vec3 foam_col : source_color = vec3(0.95, 0.98, 1.0);

// 정수 해시. sin 해시는 좌표가 크면 옆 칸과 값이 어긋나 무늬가 네모나게 깨진다.
float hash(vec2 p) {
	uvec2 u = uvec2(ivec2(p)) * uvec2(1597334677u, 3812015801u);
	uint h = (u.x ^ u.y) * 1597334677u;
	h = (h ^ (h >> 15u)) * 2246822519u;
	return float(h ^ (h >> 13u)) / 4294967295.0;
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// 바위 표면까지의 거리. 원에 각도별 굴곡을 준다.
float rock_dist(vec2 p) {
	float d = 1e5;
	for (int i = 0; i < rocks.length(); i++) {
		vec2 v = p - rocks[i].xy;
		float a = atan(v.y, v.x) + float(i) * 2.0;
		d = min(d, length(v) - rocks[i].z * (0.95 + 0.07 * sin(a * 3.0) + 0.04 * sin(a * 5.0)));
	}
	return d;
}

// 한 겹: x = 물결 줄무늬, y = 거품. t는 주기로 센 시간이고, 소수부만큼 흐름을 따라 밀린다.
vec2 layer(vec2 p, vec2 flow, float t, float d, float rd, float tail) {
	// 가운데(0.5)를 기준으로 밀어 늘어짐을 절반으로 줄이고, 주기마다 다른 자리의 무늬를 쓴다
	vec2 q = p - flow * (fract(t) - 0.5) * flow_period + vec2(370.0, 210.0) * floor(t);
	// 흐름 방향으로 노이즈를 문질러 물살 모양의 줄로 만든다
	vec2 dir = normalize(flow + vec2(1e-4));
	float s = 0.0;
	for (int i = -3; i <= 3; i++) {
		s += noise((q + dir * float(i) * 9.0) * 0.06);
	}
	float n = 0.6 * noise(q * 0.05) + 0.4 * noise(q * 0.12);
	float foam = step(d, 4.0 + 16.0 * n);                          // 물가 선
	foam = max(foam, step(abs(d - 30.0), 2.0) * step(0.52, n));    // 그 안쪽의 끊긴 선
	foam = max(foam, step(rd, 3.0 + 16.0 * n));                    // 바위 둘레
	foam = max(foam, step(1.0 - 0.75 * tail, n) * step(0.01, tail)); // 바위 뒤 꼬리
	return vec2(step(0.61, s / 7.0), foam);
}

void fragment() {
	vec2 p = UV * SIZE;
	vec4 cell = texture(flow_map, UV);
	float d = cell.b + 5.0 * sin(p.x * 0.05) * sin(p.y * 0.043); // 물가 굴곡
	float rd = rock_dist(p);
	vec3 col;

	if (rd < 0.0) {
		// 바위: 왼쪽 위에서 빛을 받는 3단 회색
		float l = rock_dist(p - vec2(9.0, 11.0)) - rd;
		col = l > 6.0 ? vec3(0.72, 0.73, 0.74) : (l > -7.0 ? vec3(0.55, 0.57, 0.60) : vec3(0.40, 0.42, 0.47));
	} else if (d < 0.0) {
		// 뭍: 물가 모래, 안쪽 풀(두 색)
		vec3 grass = sin(p.x * 0.012 + 2.0 * sin(p.y * 0.009)) * sin(p.y * 0.014 + 2.0 * sin(p.x * 0.008)) > 0.25 ? vec3(0.37, 0.62, 0.30) : vec3(0.42, 0.68, 0.33);
		col = d > -20.0 ? vec3(0.93, 0.84, 0.6) : grass;
	} else {
		int band = int(clamp(d / max_depth, 0.0, 0.999) * 4.0);
		col = band == 0 ? col0 : (band == 1 ? col1 : (band == 2 ? col2 : col3));
		// 반 주기 어긋난 두 겹. 한 겹이 처음으로 되돌아가는 순간에는 다른 겹만 보인다
		float t = TIME / flow_period;
		vec2 a = layer(p, cell.rg, t, d, rd, cell.a);
		vec2 b = layer(p + vec2(710.0, 430.0), cell.rg, t + 0.5, d, rd, cell.a);
		vec2 m = mix(a, b, abs(fract(t) * 2.0 - 1.0));
		col += m.x * 0.2;
		col = mix(col, foam_col, m.y * 0.92);
	}
	COLOR = vec4(col, 1.0);
}
