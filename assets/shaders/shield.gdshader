shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, fog_disabled;
// 반구 방어막. 01 가장자리 빛(프레넬), 02 육각 무늬 선, 03 맞은 곳 물결, 04 땅과 닿는 선.
// 더하기 혼합이라 색 × ALPHA가 뒤에 더해진다. 세기는 단계로 끊어 픽셀 화면에 맞춘다.

const float TAU_ = 6.28318530718;
const vec2 HEX = vec2(1.0, 1.7320508); // 육각 격자 한 칸(가로 1, 세로 √3)
const int MAX_HITS = 8;

uniform vec3 tint : source_color = vec3(0.35, 0.85, 1.0);
uniform float radius = 2.5; // 반구 반지름(월드). 물결 거리 계산용
uniform float hex_columns = 14.0; // 02: 둘레를 도는 육각 칸 수(정수여야 이음매가 없다)
uniform float now = 0.0; // 스크립트 시계(초). hits.w와 같은 시계다
uniform vec4 hits[MAX_HITS]; // 03: xyz = 맞은 방향(반구 중심 기준 단위 벡터), w = 맞은 시각
uniform float ripple_speed = 3.0; // 03: 고리가 넓어지는 속도(월드/초)
uniform float ripple_life = 0.9; // 03: 고리가 사라지기까지(초)

varying vec3 lp; // 반구 중심 기준 로컬 위치

void vertex() {
	lp = VERTEX;
}

// 가장 가까운 육각 칸 중심에서 본 위치. 두 겹 사각 격자 중 가까운 쪽을 고른다.
vec2 hex_local(vec2 p) {
	vec4 c = floor(vec4(p, p - vec2(0.5, 1.0)) / HEX.xyxy) + 0.5;
	vec4 h = vec4(p - c.xy * HEX, p - (c.zw + 0.5) * HEX);
	return dot(h.xy, h.xy) < dot(h.zw, h.zw) ? h.xy : h.zw;
}

// 칸 중심 0, 육각 변 0.5
float hex_dist(vec2 h) {
	h = abs(h);
	return max(dot(h, HEX * 0.5), h.x);
}

void fragment() {
	vec3 dir = normalize(lp);

	// 01 가장자리: 정면(법선이 나를 향함)은 0, 비스듬할수록 짙다
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);

	// 02 육각 무늬: 경도·위도를 같은 배율로 펼쳐 육각 칸을 깔고 선만 남긴다
	float lon = atan(dir.z, dir.x) / TAU_ * hex_columns;
	float lat = asin(clamp(dir.y, -1.0, 1.0)) / TAU_ * hex_columns;
	float line = step(0.44, hex_dist(hex_local(vec2(lon, lat))));

	// 03 물결: 맞은 방향과의 구면 거리가 고리 반지름에 가까운 곳을 밝히고, 나이에 따라 흐린다
	float wave = 0.0;
	for (int i = 0; i < MAX_HITS; i++) {
		float age = now - hits[i].w;
		if (age < 0.0 || age > ripple_life) {
			continue;
		}
		float d = acos(clamp(dot(dir, hits[i].xyz), -1.0, 1.0)) * radius;
		float ring = 1.0 - step(0.12, abs(d - age * ripple_speed));
		float flash = 1.0 - step(0.35, d); // 맞은 점 자체는 처음 잠깐 번쩍인다
		float fade = 1.0 - age / ripple_life;
		wave = max(wave, max(ring, flash * step(age, 0.12)) * fade);
	}

	// 04 땅과 닿는 선: 바닥 높이 근처만 환하게
	float contact = 1.0 - step(0.08, lp.y) * 0.6 - step(0.2, lp.y) * 0.4;

	float i = rim * 0.8 + line * (0.25 + rim * 0.5) + wave * (0.5 + line * 0.5) + contact * 0.9;
	i = floor(clamp(i, 0.0, 1.0) * 5.0) / 5.0; // 5단계로 끊는다
	ALBEDO = mix(tint, vec3(1.0), wave * 0.5 + contact * 0.4);
	ALPHA = i;
}
