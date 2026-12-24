# 픽셀 방어막 씬 정리 (Godot 4.7, Forward+)

`assets/scenes/shield.tscn` + `assets/scripts/shield.gd` + `assets/shaders/shield.gdshader`에 쓴 기법을 다른 프로젝트·기기에서 다시 만들 수 있게 정리한 문서다.
모닥불을 **반구 방어막**이 덮고 있고, 바깥에서 날아온 포탄이 막에 맞으면 물결을 남기고 튕겨 나간다. 장면 전체는 320×180으로 그려 6배로 키운다(픽셀화).
픽셀화·툰·외곽선 셰이더는 `PIXEL_RENDER.md`에 자세히 있다. 이 문서는 방어막에만 있는 내용을 다룬다.

## 0. 준비물

| 파일 | 역할 |
|---|---|
| `assets/scenes/shield.tscn` | 노드 구성, 반구 메시, 조명 |
| `assets/scripts/shield.gd` | 포탄 발사·충돌·반사, 맞은 기록을 셰이더에 넘기기, 툰 적용, 카메라 조작 |
| `assets/shaders/shield.gdshader` | 방어막: 가장자리 빛(01), 육각 무늬(02), 물결(03), 땅과 닿는 선(04) |
| `assets/models/campfire.glb` | 막 안의 모닥불(장식) |
| `assets/shaders/toon.gdshader` | 3단 명암 |
| `assets/shaders/pixel_edges.gdshader` | 외곽선·모서리 빛 후처리 |

- 렌더러는 **Forward+**여야 한다(외곽선 셰이더가 법선 텍스처를 씀).
- 프로젝트 설정: 1920×1080, `window/stretch/mode = "canvas_items"`.
- 실행: 에디터에서 `shield.tscn`을 열고 F6, 또는 `<godot> --path . res://assets/scenes/shield.tscn`.

## 1. 노드 구성

```
Shield (Node, shield.gd)
└─ Container (SubViewportContainer)  1920×1080, stretch_shrink 6, texture_filter Nearest
   └─ SubViewport                    320×180, update Always
      ├─ WorldEnvironment            밤 배경
      ├─ Camera3D (원근, fov 50)
      │  └─ PostQuad                 외곽선 후처리 쿼드
      ├─ Moon (DirectionalLight3D)   그림자 끔
      └─ World (Node3D)              원점 = 반구 중심. 포탄도 여기 붙는다
         ├─ Ground (PlaneMesh 60×60)
         ├─ Campfire (campfire.glb)
         └─ Dome (MeshInstance3D)    SphereMesh 반구 + shield.gdshader
```

반구는 `SphereMesh`에 `is_hemisphere = true`, `radius = height = 2.5`로 만든다. 반지름과 높이가 같아야 둥근 반구가 된다. 바닥(y = 0)에서 위로 솟고 아래는 뚫려 있다.
`World`와 `Dome`을 원점에 두어서, 포탄의 위치가 그대로 반구 중심 기준 좌표가 된다(충돌 계산이 단순해진다).

## 2. 방어막 셰이더 — 4단계

```glsl
render_mode unshaded, blend_add, depth_draw_never, cull_back, fog_disabled;
```

- **더하기 혼합**: `ALBEDO × ALPHA`가 뒤 화면에 더해진다. 어두운 곳은 비치고 선만 빛난다.
- `depth_draw_never`: 막이 깊이를 쓰지 않아 안쪽 모닥불이 가려지지 않는다.
- `cull_back`: 앞면만 그린다(→ 9장 한계).
- 정점 셰이더에서 로컬 위치 `lp`를 넘기고, 조각 셰이더는 방향 `dir = normalize(lp)`로 계산한다.

네 값을 더한 뒤 **5단계로 끊는다**. 그래서 부드러운 그러데이션 대신 픽셀 화면에 맞는 띠가 생긴다.

```glsl
float i = rim * 0.8 + line * (0.25 + rim * 0.5) + wave * (0.5 + line * 0.5) + contact * 0.9;
i = floor(clamp(i, 0.0, 1.0) * 5.0) / 5.0;
ALBEDO = mix(tint, vec3(1.0), wave * 0.5 + contact * 0.4);   // 물결·닿는 선은 흰색 쪽으로
ALPHA = i;
```

색 `tint`는 (0.35, 0.85, 1.0) 하늘색이다.

### 2.1 (01) 가장자리만 밝게 칠한다

```glsl
float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
```

법선이 카메라를 향하는 정면은 0, 비스듬해질수록 1에 가까워진다(프레넬). 고르게 칠하면 플라스틱 그릇처럼 보여서, 정면은 비우고 윤곽만 짙게 한다.
지수 2.5를 올리면 빛이 가장자리로 더 좁게 몰린다.

### 2.2 (02) 육각 무늬를 얇게 깐다

구 표면을 경도·위도로 펼쳐 육각 격자를 깐다. 두 축에 **같은 배율**(`hex_columns / TAU`)을 곱해서, 적도에서 육각 칸이 찌그러지지 않는다.

```glsl
float lon = atan(dir.z, dir.x) / TAU_ * hex_columns;           // hex_columns = 14
float lat = asin(clamp(dir.y, -1.0, 1.0)) / TAU_ * hex_columns;
float line = step(0.44, hex_dist(hex_local(vec2(lon, lat))));   // 변 0.5 근처만 선
```

육각 격자는 사각 격자 두 겹(가로 1, 세로 √3, 두 번째는 반 칸 어긋남) 중 가까운 칸 중심을 고르는 방식이다.

```glsl
const vec2 HEX = vec2(1.0, 1.7320508);
vec2 hex_local(vec2 p) {              // 가장 가까운 칸 중심에서 본 위치
	vec4 c = floor(vec4(p, p - vec2(0.5, 1.0)) / HEX.xyxy) + 0.5;
	vec4 h = vec4(p - c.xy * HEX, p - (c.zw + 0.5) * HEX);
	return dot(h.xy, h.xy) < dot(h.zw, h.zw) ? h.xy : h.zw;
}
float hex_dist(vec2 h) {              // 칸 중심 0, 변 0.5
	h = abs(h);
	return max(dot(h, HEX * 0.5), h.x);
}
```

- 격자는 가로로 1마다 반복된다. `hex_columns`가 **정수**면 경도가 한 바퀴 돌아 만나는 곳에 이음매가 없다.
- 선 밝기는 기본 0.25에 가장자리 빛을 더한다. 기본값을 0.2보다 작게 하면 5단계로 끊을 때 0이 되어, 정면의 무늬가 사라진다.
- 처음 28칸으로 했을 때는 320×180 화면에서 칸이 3~4픽셀밖에 안 되어 선이 뭉개졌다. 14칸이면 칸이 약 7픽셀이다.

### 2.3 (03) 맞은 곳에서 물결을 퍼뜨린다

스크립트가 맞은 방향과 시각을 `uniform vec4 hits[8]`(xyz = 단위 방향, w = 시각)에 넣는다. 셰이더는 각 기록에 대해 **구면 거리**(호의 길이)를 재고, 고리 반지름 `age × ripple_speed`에 가까운 곳을 밝힌다.

```glsl
float age = now - hits[i].w;
if (age < 0.0 || age > ripple_life) continue;                     // ripple_life 0.9초
float d = acos(clamp(dot(dir, hits[i].xyz), -1.0, 1.0)) * radius; // 구면 거리(월드)
float ring = 1.0 - step(0.12, abs(d - age * ripple_speed));       // ripple_speed 3.0
float flash = 1.0 - step(0.35, d);                                // 맞은 점 자체
float fade = 1.0 - age / ripple_life;
wave = max(wave, max(ring, flash * step(age, 0.12)) * fade);
```

- 고리는 반지름이 넓어지며 `fade`로 흐려진다. 맞은 점은 처음 0.12초만 반지름 0.35로 번쩍인다.
- 물결이 지나는 곳의 육각 선은 더 밝아진다(`wave × (0.5 + line × 0.5)`).
- 시각은 셰이더의 `TIME`이 아니라 **스크립트가 넘기는 `now`**를 쓴다. 두 시계가 같다는 보장이 없어서, 기록 시각과 같은 시계(`_t`)를 매 프레임 넘긴다.
- 빈 칸은 시각을 -100으로 채워 둔다(나이가 수명보다 커서 그려지지 않음).

### 2.4 (04) 땅과 닿는 선을 밝힌다

```glsl
float contact = 1.0 - step(0.08, lp.y) * 0.6 - step(0.2, lp.y) * 0.4;
```

| 높이 | contact |
|---|---|
| 0 ~ 0.08 | 1.0 (가장 밝음) |
| 0.08 ~ 0.2 | 0.4 |
| 0.2 이상 | 0 |

닿는 선이 없으면 그릇을 엎어 둔 것처럼 땅 위에 얹혀 보인다. 바닥 둘레가 밝으면 땅에 박혀 있는 막처럼 보인다.

## 3. 포탄 — 쏘고, 맞고, 튕긴다

### 3.1 쏘기

`FIRE_EVERY`(0.6초)마다 하나씩 쏜다.

- 출발: 반지름 12인 원 위 아무 각도, 높이 1~3.
- 목표: **쏜 쪽** 반구 면 위의 점. 반대편을 노리면 앞면에 먼저 맞으므로 출발 각도 근처 방향에 흔들림을 더한다.
- 속도: `FLIGHT`(1.1초) 뒤에 목표에 닿는 포물선이다.

```gdscript
var vel: Vector3 = (aim * RADIUS - start) / FLIGHT - GRAVITY * FLIGHT * 0.5   # GRAVITY (0, -6, 0)
```

포탄은 반지름 0.12의 `SphereMesh`(빛을 받지 않는 주황)다. 메시 하나를 모든 포탄이 같이 쓴다.

### 3.2 맞고 튕기기

매 프레임 포탄을 움직이고, 아직 튕기지 않은 포탄이 반구 안에 들어오면:

```gdscript
if not s.bounced and p.y > 0.0 and p.length() < RADIUS + SHELL_R:
	var n: Vector3 = p.normalized()
	node.position = n * (RADIUS + SHELL_R)              # 표면 밖으로 밀어낸다
	vel = (vel - 2.0 * vel.dot(n) * n) * 0.6            # 반사, 힘을 40% 잃는다
	s.bounced = true
	_add_hit(n)
```

- 반구 중심이 원점이라 `p.length()`가 곧 중심까지 거리고, `p.normalized()`가 곧 맞은 방향이다.
- 포탄은 한 번만 튕긴다. 튕긴 뒤 다시 막에 닿아도 무시한다.
- 땅(y < 0.12)에 닿거나 4초가 지나면 없앤다.

### 3.3 맞은 기록 넘기기

```gdscript
func _add_hit(n: Vector3) -> void:
	_hits[_next_hit] = Vector4(n.x, n.y, n.z, _t)
	_next_hit = (_next_hit + 1) % MAX_HITS                 # 가장 오래된 칸을 덮어쓴다
	_mat.set_shader_parameter("hits", _hits)
```

`hits`는 `PackedVector4Array`로 넘긴다. 셰이더 재질은 `Dome` 메시의 재질 하나를 쓰므로 `dome.mesh.surface_get_material(0)`으로 가져온다.

## 4. 그리는 순서

- 방어막 재질은 `render_priority = 1`로 두어 `PostQuad`(0)보다 뒤에 그린다. 그래서 막에는 외곽선이 생기지 않는다.
- 막 안의 모닥불과 땅은 불투명이라 먼저 그려지고 외곽선을 받는다. 막은 그 위에 더해진다.

## 5. 툰 셰이더와 OmniLight 문제

처음에는 막 안에 모닥불 빛(OmniLight3D, range 4)을 두었다. 그러자 땅에 **십자 모양의 네모난 밝은 영역**이 생겼다.

- 원인: `toon.gdshader`의 `light()`는 빛 세기가 0이어도 가장 어두운 단계 0.3을 더한다. Forward+는 화면을 칸(클러스터)으로 나눠 조명이 닿을 수 있는 칸에서만 `light()`를 부른다. 그래서 그 칸들만 0.3만큼 밝아졌다.
- 이 씬에서는 모닥불 빛을 빼서 피했다. `toon.gdshader`는 다른 씬도 쓰므로 고치지 않았다.
- 고치려면 `light()`에서 `ATTENUATION`이 0일 때 아무것도 더하지 않게 하면 된다. 다른 씬의 밝기가 달라지니 함께 확인해야 한다.

달빛 그림자도 처음에는 켰다가 껐다(`shadow_enabled` 없음). 모닥불 그림자는 작아서 거의 보이지 않았다.

## 6. 장면·조명 값

| 항목 | 값 |
|---|---|
| 배경 | 단색 (0.03, 0.04, 0.08) |
| 주변광 | 색 (0.25, 0.28, 0.4), 세기 0.4 |
| 땅 | PlaneMesh 60×60, 색 (0.22, 0.3, 0.2) |
| 달빛 | DirectionalLight3D, 색 (0.7, 0.75, 1.0), 세기 0.6, 그림자 끔 |
| 반구 | 반지름 2.5, radial_segments 48, rings 16 |
| 외곽선 | `depth_threshold = 0.2` |
| 카메라 | 원근 fov 50, 중심점 (0, 1, 0), 거리 9, pitch -15° |

## 7. 카메라 조작

`fire.gd`와 같다. 범위만 다르다.

| 입력 | 동작 |
|---|---|
| 좌클릭 드래그 | 화면 평면 이동 |
| 우클릭 드래그 | 중심점 기준 회전, 0.3°/px, pitch -89°~0° |
| 휠 | 거리 ×0.9 / ×1.1, 3~25 |

## 8. 확인용 스크린샷

```
<godot> --path . --windowed --resolution 1920x1080 res://assets/scenes/shield.tscn -- --shot=<png 경로>
```

2초 뒤 PNG로 저장하고 종료한다. 포탄 방향이 실행마다 달라서, 물결이 찍히는지는 몇 번 찍어 봐야 안다.

## 9. 알려진 한계

- 육각 무늬는 경도·위도로 펼쳐서, 반구 꼭대기(극)로 갈수록 칸이 좁아져 한 점으로 모인다.
- 앞면만 그려서, 카메라 반대편에 맞은 물결은 보이지 않는다. `cull_disabled`로 바꾸면 뒷면도 보이지만, 뒷면은 법선이 반대라 가장자리 빛 계산을 고쳐야 한다.
- 포탄은 3D 물리 없이 스크립트로 움직인다. 포탄끼리는 부딪히지 않는다.
- 막 안의 모닥불은 장식이라 불이 타지 않는다.
- 원근 카메라라서 픽셀 떨림 방지 스냅이 없다. 움직이는 동안 가장자리가 지글거릴 수 있다.
