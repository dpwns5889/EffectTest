# 픽셀 회오리 씬 정리 (Godot 4.7, Forward+)

`assets/scenes/tornado.tscn` + `assets/scripts/tornado.gd` + `assets/shaders/tornado.gdshader`에 쓴 기법을 다른 프로젝트·기기에서 다시 만들 수 있게 정리한 문서다.
들판 한가운데에 **원기둥 메시를 셰이더로 벌리고 휘어 만든 회오리**를 세우고, 바닥에 먼지 고리를 두르고, 건초와 판자를 감아 올린다. 장면 전체는 320×180으로 그려 6배로 키운다(픽셀화).
픽셀화·툰·외곽선 셰이더는 `PIXEL_RENDER.md`에 자세히 있다. 이 문서는 회오리에만 있는 내용을 다룬다.

## 0. 준비물

| 파일 | 역할 |
|---|---|
| `assets/scenes/tornado.tscn` | 노드 구성, 몸통·먼지 메시와 재질 값, 소품, 조명 |
| `assets/scripts/tornado.gd` | 셰이더 시계, 건초·판자 파편(04), 툰 적용, 카메라 조작 |
| `assets/shaders/tornado.gdshader` | 깔때기(01), 비스듬한 줄무늬(02), S자 흔들림(03). 먼지 고리도 같은 셰이더 |
| `assets/shaders/toon.gdshader` | 3단 명암 |
| `assets/shaders/pixel_edges.gdshader` | 외곽선·모서리 빛 후처리 |

- 렌더러는 **Forward+**여야 한다(외곽선 셰이더가 법선 텍스처를 씀).
- 프로젝트 설정: 1920×1080, `window/stretch/mode = "canvas_items"`.
- 모델 파일(glb)은 쓰지 않는다. 소품은 전부 `BoxMesh`·`CylinderMesh`다.
- 실행: 에디터에서 `tornado.tscn`을 열고 F6, 또는 `<godot> --path . res://assets/scenes/tornado.tscn`.

## 1. 노드 구성

```
TornadoScene (Node, tornado.gd)
└─ Container (SubViewportContainer)  1920×1080, stretch_shrink 6, texture_filter Nearest
   └─ SubViewport                    320×180, update Always
      ├─ WorldEnvironment            흐린 낮 배경
      ├─ Camera3D (원근, fov 50)
      │  └─ PostQuad                 외곽선 후처리 쿼드
      ├─ Sun (DirectionalLight3D)    그림자 켬
      ├─ Ground (PlaneMesh 80×80)
      ├─ Props                       건초더미 2개, 울타리
      └─ Tornado (Node3D)            원점 = 회오리 바닥 중심
         ├─ Body (MeshInstance3D)    열린 CylinderMesh, y = 2.5
         ├─ Dust (MeshInstance3D)    열린 CylinderMesh, y = 0.3
         └─ (파편 36개)              스크립트가 시작할 때 붙인다
```

몸통과 먼지는 **반지름 1인 곧은 원기둥**이다(`cap_top`, `cap_bottom` 끔). 모양은 전부 정점 셰이더가 만든다.
몸통 메시는 `rings = 24`로 세로를 잘게 나눈다. 나눔이 적으면 S자로 휠 때 꺾인 선이 보인다.

## 2. 회오리 셰이더

```glsl
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
```

- `cull_disabled`: 안쪽 면도 그린다. 줄 사이로 뒤쪽 줄이 보여 속이 빈 깔때기처럼 보인다.
- `depth_draw_never`: 반투명이라 깊이를 쓰지 않는다.
- 정점 셰이더에서 **휘기 전 위치**를 `lp`(x, z는 단위 원, y는 바닥에서의 높이)로 넘긴다. 줄무늬는 이 값으로 계산하므로, 몸통이 휘어도 무늬가 몸통에 붙어 있다.

### 2.1 (01) 원기둥을 깔때기로 벌리기

```glsl
float h = VERTEX.y + height * 0.5;                              // 메시 중심 기준 → 바닥 기준 높이
VERTEX.xz *= mix(r_bottom, r_top, pow(h / height, flare));     // 0.3 → 2.2, flare 1.6
```

`flare`가 1이면 곧은 원뿔이고, 클수록 아래는 가늘게 버티다가 위에서 확 벌어진다. 굵기가 같으면 그냥 기둥처럼 보인다.

### 2.2 (02) 줄무늬를 비스듬히 감아 돌린다

```glsl
float k = lp.y / height;                                         // 0 = 바닥, 1 = 꼭대기
float a = atan(lp.z, lp.x) / TAU_;                               // 둘레 위치 -0.5~0.5
float s  = a * stripes + k * twist - now * spin;                 // 굵은 줄 7개
float s2 = a * (stripes + 4.0) + k * (twist + 1.5) - now * spin * 1.6;   // 얇은 줄 11개
float band = step(fract(s), 0.45) + step(fract(s2), 0.25) * 0.5;
```

- `k * twist`가 높이에 따라 무늬를 옆으로 민다. 그래서 세로줄이 비스듬히 감긴다. 이게 없으면 세로 줄만 남아 전등갓처럼 보인다.
- 두 겹의 줄 수·감김·속도를 다르게 해서, 겹치는 자리가 계속 바뀐다.
- 줄 수가 정수라서 `atan`이 넘어가는 곳에 이음매가 없다.

색과 투명도:

```glsl
vec3 col = FRONT_FACING ? tint : shade;          // 안쪽 면은 어둡게
ALBEDO = col * (band > 1.0 ? 1.15 : 1.0);        // 두 줄이 겹친 곳은 조금 밝게
float edge = min(1.0, min(k, 1.0 - k) * 8.0);    // 위·아래 끝 1/8은 흐리게
ALPHA = floor(clamp(band * 0.5 + 0.3, 0.0, 1.0) * edge * 4.0) / 4.0;   // 4단계로 끊는다
```

| band | 뜻 | ALPHA |
|---|---|---|
| 0 | 줄 사이 | 0.25 |
| 0.5 | 얇은 줄만 | 0.5 |
| 1 | 굵은 줄만 | 0.75 |
| 1.5 | 겹침 | 1.0 |

처음에는 `band × 0.55 + 0.1`로 해서 줄 사이가 완전히 비었다. 몸통이 너무 투명해 깔때기 모양이 잘 안 읽혀서 바닥값을 0.3으로 올렸다.

### 2.3 (03) 몸통을 S자로 휘게 흔든다

```glsl
vec2 sway(float h) {
	float k = h / height;
	return vec2(sin(now * 1.3 - h * 1.2), sin(now * 0.9 - h * 1.0 + 1.7)) * sway_amp * k;
}
VERTEX.xz += sway(h);
```

- `- h * 1.2`: 높이가 올라갈수록 같은 흔들림이 **늦게** 도착한다. 높이 5 동안 위상이 약 6 rad(한 바퀴) 밀려서, 한 순간의 몸통이 S자가 된다.
- x와 z를 다른 속도(1.3, 0.9)로 흔들어 한 평면에서만 흔들리지 않게 한다.
- `× k`: 바닥은 땅에 붙어 있고 위로 갈수록 크게 흔들린다(꼭대기 0.9).
- 꼿꼿하면 바람이 아니라 막대처럼 보인다.

정점이 메시 원래 범위(반지름 1) 밖으로 나가므로, 화면 밖으로 잘려 사라지지 않게 `Body`에 `extra_cull_margin = 4`를 준다(`Dust`는 2).

### 2.4 uniform 값

| uniform | 몸통(Body) | 먼지(Dust) |
|---|---|---|
| `height` | 5.0 | 0.6 |
| `r_bottom` | 0.3 | 1.7 |
| `r_top` | 2.2 | 1.1 |
| `flare` | 1.6 | 1.0 |
| `sway_amp` | 0.9 | 0 |
| `stripes` | 7 | 11 |
| `twist` | 2.5 | 0.4 |
| `spin` | 1.4 | 2.2 |
| `tint` | (0.62, 0.62, 0.66) 회색 | (0.62, 0.5, 0.36) 흙색 |
| `shade` | (0.32, 0.32, 0.38) | (0.36, 0.28, 0.2) |

`height`는 각 `CylinderMesh.height`와 같아야 한다. 다르면 바닥 높이 계산이 어긋난다.

## 3. (04) 바닥의 먼지와 파편

### 3.1 먼지 고리

같은 셰이더를 값만 바꿔 쓴다(2.4 표). 아래가 넓고(1.7) 위가 좁은(1.1) 낮은 띠다. 흔들림 없이 빠르게 돌며 땅에 닿는 곳을 감싼다.
먼지 재질은 `render_priority = 2`로 몸통(1)보다 뒤에 그려, 몸통 아래 끝을 덮는다.

### 3.2 건초와 판자

시작할 때 파편 36개를 `Tornado` 아래에 만든다. 3개 중 1개는 판자(0.55×0.05×0.14, 갈색), 나머지는 건초(0.16×0.1×0.12, 노랑)다. 재질은 툰 셰이더다.

매 프레임:

```gdscript
d.h += d.rise * delta                                   # 0.5~1.0/초로 오른다
if d.h > RISE_TOP: d.h = 0.0                            # 3.6까지 오르면 바닥에서 다시
d.a += d.w * delta / (0.6 + h * 0.3)                    # 아래(좁은 곳)일수록 빨리 돈다
var r: float = _radius(h) + d.off                       # 몸통 바깥 0.2~0.6
var c: Vector2 = _sway(h)                               # 몸통과 같이 휜다
node.position = Vector3(c.x + cos(d.a) * r, h, c.y + sin(d.a) * r)
node.rotation += d.tumble * delta                       # 제멋대로 구른다
```

`_radius()`와 `_sway()`는 **셰이더 식을 GDScript로 옮긴 것**이다. 그래서 파편이 휘는 몸통 바깥을 그대로 따라 돈다.

```gdscript
func _sway(h: float) -> Vector2:
	return Vector2(sin(_t * 1.3 - h * 1.2), sin(_t * 0.9 - h * 1.0 + 1.7)) * SWAY_AMP * (h / HEIGHT)

func _radius(h: float) -> float:
	return lerpf(R_BOTTOM, R_TOP, pow(h / HEIGHT, FLARE))
```

**식을 두 곳에서 맞춰야 한다.** 셰이더의 `sway()`와 값(`height`, `r_bottom`, `r_top`, `flare`, `sway_amp`)을 바꾸면 `tornado.gd`의 같은 식과 상수도 함께 바꾼다. 한쪽만 고치면 파편이 몸통에서 어긋난다.

### 3.3 시계

셰이더는 `TIME` 대신 스크립트가 매 프레임 넘기는 `now`(`_t`)를 쓴다. 파편 계산과 같은 시계라서 몸통과 파편의 흔들림이 맞는다.

```gdscript
for m: MeshInstance3D in [body, dust]:
	(m.mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter("now", _t)
```

## 4. 그리는 순서

| 대상 | 단계 | render_priority |
|---|---|---|
| 땅, 소품, 파편 | 불투명 | - |
| `PostQuad`(외곽선) | 투명(화면 텍스처를 읽음) | 0 |
| 몸통 | 투명 | 1 |
| 먼지 | 투명 | 2 |

몸통과 먼지는 외곽선보다 뒤에 그려져 외곽선이 생기지 않는다. 파편은 불투명이라 외곽선과 툰 명암을 받는다.

## 5. 장면·조명 값

| 항목 | 값 |
|---|---|
| 배경 | 단색 (0.42, 0.45, 0.48) 흐린 하늘 |
| 주변광 | 색 (0.55, 0.58, 0.62), 세기 0.5 |
| 땅 | PlaneMesh 80×80, 색 (0.45, 0.55, 0.3) |
| 해 | DirectionalLight3D, 색 (1, 0.95, 0.85), 세기 0.9, 그림자 켬 |
| 소품 | 건초더미(Cylinder r 0.5, h 0.8, 눕힘) 2개, 울타리(기둥 2 + 가로대 2) |
| 외곽선 | `depth_threshold = 0.2` |
| 카메라 | 원근 fov 50, 중심점 (0, 2.2, 0), 거리 11, pitch -8° |

몸통과 먼지는 `cast_shadow = 0`이다. 반투명 줄무늬가 통째로 그림자를 드리우면 어색하다. 파편은 그림자를 드리운다.

## 6. 카메라 조작

`fire.gd`와 같다. 범위만 다르다.

| 입력 | 동작 |
|---|---|
| 좌클릭 드래그 | 화면 평면 이동 |
| 우클릭 드래그 | 중심점 기준 회전, 0.3°/px, pitch -89°~10° |
| 휠 | 거리 ×0.9 / ×1.1, 3~30 |

## 7. 확인용 스크린샷

```
<godot> --path . --windowed --resolution 1920x1080 res://assets/scenes/tornado.tscn -- --shot=<png 경로>
```

2초 뒤 PNG로 저장하고 종료한다.

## 8. 알려진 한계

- 흔들림·반지름 식이 셰이더와 스크립트 두 곳에 있다(3.2).
- 꼭대기(3.6)까지 오른 파편은 바닥에서 갑자기 다시 나타난다. 먼지 고리에 가려 잘 안 보이지만, 가까이서 보면 보인다.
- 회오리는 제자리에 서 있다. 들판을 가로지르게 하려면 `Tornado` 노드 위치를 옮기면 된다(몸통·먼지·파편이 모두 그 아래에 있다).
- 파편은 물리 없이 궤도만 따라 돈다. 소품(건초더미, 울타리)은 빨려 들어가지 않는다.
- 원근 카메라라서 픽셀 떨림 방지 스냅이 없다. 움직이는 동안 가장자리가 지글거릴 수 있다.
