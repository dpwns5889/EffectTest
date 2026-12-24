# 2D 만화 물 씬 정리 (Godot 4.7)

`assets/scenes/water.tscn`에 쓴 기법을 다른 프로젝트·기기에서 다시 만들 수 있게 정리한 문서다.
화면 전체를 덮는 `ColorRect` 하나에 셰이더 하나(`water.gdshader`)로 섬, 4단 물 색, 물속 빛 무늬, 밀려오는 거품, 흐름을 모두 그린다. 텍스처·이미지 파일은 쓰지 않는다.

## 0. 준비물

| 파일 | 역할 |
|---|---|
| `assets/scenes/water.tscn` | `Water`(Node, 스크립트) + `Sea`(ColorRect 1920×1080, 셰이더 재질) |
| `assets/shaders/water.gdshader` | 모든 그림 |
| `assets/scripts/water.gd` | 확인용 스크린샷만 담당 |

- `canvas_item` 셰이더라 렌더러와 상관없이 동작한다(Forward+, Mobile, Compatibility 모두).
- 실행: 에디터에서 `water.tscn`을 열고 F6, 또는 `<godot> --path . res://assets/scenes/water.tscn`.
- 좌표 단위: `p = UV * aspect`, 화면 높이 = 1, 가로 = 1.78(16:9). 화면 비율이 다르면 `aspect` uniform을 바꾼다.

## 1. 섬 — 해안 거리 함수(SDF)

섬은 그림이 아니라 **해안까지의 거리**를 계산하는 함수다. 물은 양수, 육지는 음수, 해안선이 0이다.

```glsl
float circle(vec2 p, vec2 c, float r) { return length(p - c) - r; }

float shore_dist(vec2 p) {
	float d = circle(p, vec2(0.62, 0.55), 0.20);          // 왼쪽 큰 섬
	d = min(d, circle(p, vec2(1.35, 0.32), 0.12));        // 오른쪽 위
	d = min(d, circle(p, vec2(1.30, 0.80), 0.07));        // 오른쪽 아래
	d += 0.015 * sin(p.x * 23.0) * sin(p.y * 19.0);       // 해안선 물결
	return d;
}
```

- `min`으로 원을 합친다. 원을 늘리려면 `min(d, circle(...))` 줄을 추가한다.
- 물결 세기(0.015)·주파수(23, 19)를 키우면 해안선이 거칠어진다.
- 육지: `d > -0.025`는 모래 (0.93, 0.84, 0.6), 그 안은 풀 (0.42, 0.68, 0.33).

**이 거리 값 `d` 하나를 아래 모든 단계에서 다시 쓴다.**

## 2. 해안 거리로 물 색 칠하기 (4단)

```glsl
int band = int(clamp(d / max_depth, 0.0, 0.999) * 4.0);
vec3 col = band == 0 ? col0 : (band == 1 ? col1 : (band == 2 ? col2 : col3));
```

| 단 | uniform | 색 | 뜻 |
|---|---|---|---|
| 0 | `col0` | (0.45, 0.88, 0.82) | 해안 옆 옅은 청록 |
| 1 | `col1` | (0.22, 0.68, 0.78) | |
| 2 | `col2` | (0.12, 0.45, 0.70) | |
| 3 | `col3` | (0.06, 0.24, 0.50) | 먼 바다 짙은 파랑 |

`max_depth` = 0.35: 이 거리부터 가장 짙은 색이 된다. 부드럽게 섞지 않고 4단으로 끊어야 만화 같은 물이 된다.

## 3. 셀 무늬 2장 엇갈리기 — 물속 빛 무늬

### 3.1 셀(보로노이) 무늬

격자 칸마다 무작위 점 하나를 두고, 픽셀에서 가장 가까운 점(F1)과 두 번째로 가까운 점(F2)까지의 거리 차를 구한다. 이 값은 셀 경계에서 0이 된다.

```glsl
vec2 hash2(vec2 p) {                       // 칸 번호 → 0~1 점 위치(항상 같은 값)
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float cell_edge(vec2 p) {                  // F2 - F1: 경계에서 0
	vec2 i = floor(p);
	vec2 f = fract(p);
	float f1 = 8.0;
	float f2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {    // 자기 칸 + 둘레 8칸
			vec2 g = vec2(float(x), float(y));
			float d = length(g + hash2(i + g) - f);
			if (d < f1) { f2 = f1; f1 = d; } else if (d < f2) { f2 = d; }
		}
	}
	return f2 - f1;
}
```

### 3.2 두 장을 겹쳐 겹친 곳만 밝게

```glsl
float caustic(vec2 p, float t) {
	float a = 1.0 - smoothstep(0.0, 0.22, cell_edge(p * cell_scale_a + vec2( 0.35, 0.12) * t));
	float b = 1.0 - smoothstep(0.0, 0.22, cell_edge(p * cell_scale_b + vec2(-0.20, 0.30) * t));
	return step(0.45, a * b);
}
```

- `smoothstep`: 경계 근처 = 1, 셀 안쪽 = 0. 경계선이 두께 있는 띠가 된다.
- 두 장은 크기(`cell_scale_a` 9, `cell_scale_b` 11)와 흐르는 방향이 다르다.
- `a * b`: **두 장 모두 경계인 곳**만 남는다. 겹침이 움직이며 조각이 생겼다 사라지는 것이 물속 빛처럼 보인다.
- `step(0.45, …)`: 켜짐/꺼짐으로 끊어 만화처럼 또렷하게.
- 조각을 길게 이으려면 띠 두께(0.22)를 키우거나 기준값(0.45)을 낮춘다.
- 얕은 물일수록 진하게 더한다: `col += c * mix(0.35, 0.08, d / max_depth)`.

## 4. 거리 등고선을 시간에 따라 밀기 — 밀려오는 거품

```glsl
float wave = fract(d * foam_freq + TIME * foam_speed);  // 거리 등고선 + 시간
float fade = 1.0 - smoothstep(0.0, foam_reach, d);      // 해안 근처만
float foam = step(0.82, wave) * step(0.25, fade);       // 띠의 윗부분만 거품
foam = max(foam, step(d, 0.012));                       // 해안에 붙은 거품 줄
col = mix(col, vec3(0.95, 0.98, 1.0), foam * 0.9);
```

- `fract(d * 간격)`은 해안과 나란한 등고선 띠를 만든다. 여기에 시간을 **더하면** 같은 값이 더 작은 `d`(해안 쪽)로 옮겨 가서 띠가 해안으로 밀려온다. 빼면 바다 쪽으로 나간다.
- `foam_freq` 40: 거리 1당 띠 수. `foam_speed` 0.5. `foam_reach` 0.12: 거품이 보이는 거리.
- `step(0.82, wave)`의 0.82를 낮추면 띠가 굵어진다.

## 5. 흐름 방향대로 무늬 밀기 — 두 번 나눠 밀고 번갈아 섞기

### 5.1 흐름 방향

오른쪽으로 가는 기본 흐름에, 해안 근처에서는 섬을 감아 도는 흐름을 더한다. 섬 둘레 방향은 해안 거리의 기울기(바다 쪽)를 90도 돌려 얻는다.

```glsl
vec2 flow_dir(vec2 p) {
	float e = 0.004;
	vec2 g = vec2(shore_dist(p + vec2(e, 0.0)) - shore_dist(p - vec2(e, 0.0)),
			shore_dist(p + vec2(0.0, e)) - shore_dist(p - vec2(0.0, e)));   // 기울기(차분)
	vec2 tangent = vec2(-g.y, g.x) / max(length(g), 1e-5);                  // 90도 회전
	float near = 1.0 - smoothstep(0.0, 0.3, shore_dist(p));                 // 해안 근처만
	return normalize(vec2(1.0, 0.15) + tangent * near * 1.5);
}
```

### 5.2 플로우맵 섞기

무늬를 흐름 방향으로 계속 밀면 시간이 갈수록 무늬가 늘어진다. 그래서 일정 주기마다 밀기를 처음으로 되돌린다. 되돌리는 순간이 튀어 보이지 않게, **반 주기 엇갈린 두 번의 밀기**를 섞는다.

```glsl
vec2 flow = flow_dir(p) * flow_strength;
float ph0 = fract(TIME / flow_period);           // 0→1 반복
float ph1 = fract(TIME / flow_period + 0.5);     // 반 주기 늦게
float w = abs(ph0 * 2.0 - 1.0);                  // ph0이 0·1(되돌아가는 순간)이면 1
float c0 = caustic(p - flow * ph0, TIME);
float c1 = caustic(p - flow * ph1 + vec2(0.37, 0.21), TIME);  // 위치를 틀어 같은 무늬가 겹쳐 보이지 않게
float c = mix(c0, c1, w);
```

- 한쪽이 되돌아가는 순간에는 가중치가 다른 쪽에 전부 가서 되돌림이 보이지 않는다.
- `flow_strength` 0.06: 한 주기 동안 밀리는 거리. `flow_period` 2초.
- 너무 크게 밀면(세기↑, 주기↑) 무늬가 늘어지고, 너무 짧은 주기는 깜빡임처럼 보인다.

## 6. 조절 값 (uniform)

에디터에서 `Sea` 노드 → Material → Shader Parameters에서 바로 바꿀 수 있다.

| uniform | 기본값 | 뜻 |
|---|---|---|
| `aspect` | (1.778, 1) | 화면 비율 |
| `max_depth` | 0.35 | 가장 짙은 색이 되는 거리 |
| `col0`~`col3` | 위 표 | 4단 물 색 |
| `cell_scale_a` / `_b` | 9 / 11 | 셀 무늬 두 장의 크기 |
| `foam_freq` | 40 | 거품 띠 간격 |
| `foam_speed` | 0.5 | 거품 밀려오는 속도 |
| `foam_reach` | 0.12 | 거품이 보이는 해안 거리 |
| `flow_strength` | 0.06 | 흐름으로 밀리는 거리 |
| `flow_period` | 2.0 | 흐름 주기(초) |

섬 위치·크기, 모래·풀 색, 빛 무늬 띠 두께·기준값, 흐름 방향은 셰이더 코드 안에 박혀 있다.

## 7. 확인용 스크린샷

```
<godot> --path . --windowed --resolution 1920x1080 res://assets/scenes/water.tscn -- --shot=<png 경로>
```

2초 뒤 PNG로 저장하고 종료한다.

## 8. 한계와 확인하지 않은 것

- 멈춘 화면 한 장만 확인했다. 무늬 흐름, 거품 방향, 흐름 되돌림이 튀는지는 움직이는 화면으로 확인하지 않았다.
- 빛 무늬가 켜짐/꺼짐 두 값이라, 두 번 민 무늬를 섞는 순간 반투명 무늬가 잠깐 겹쳐 보일 수 있다.
- 섬 모양이 수식으로 박혀 있다. 직접 그린 지도를 쓰려면 육지 그림에서 거리 텍스처를 미리 만들어(거리 변환) `shore_dist` 대신 읽게 바꿔야 한다. 이때 거리 값의 단위(화면 높이 = 1)를 맞춘다.
- 픽셀화는 적용하지 않았다. 적용하려면 불 씬처럼 `SubViewportContainer`(stretch_shrink 6, Nearest) 안에 넣는다(`PIXEL_RENDER.md`).
- 셀 무늬가 픽셀당 9칸 × 2장 × 2번 = 36번 계산된다. 1920×1080 전체를 덮어도 데스크톱 GPU에서는 문제없지만, 저사양 기기에서는 해상도를 낮춰 그리는 편이 낫다.
