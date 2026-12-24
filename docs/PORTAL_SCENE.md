# 픽셀 포털 씬 정리 (Godot 4.7, Forward+)

`assets/scenes/portal.tscn` + `assets/scripts/portal.gd` + `assets/shaders/portal.gdshader`에 쓴 기법을 다른 프로젝트·기기에서 다시 만들 수 있게 정리한 문서다.
박스로 만든 유적 사이에 **셰이더로 그린 포털 원판**을 세우고, 빨려드는 입자와 포털 색 빛을 더한다. 장면 전체는 320×180으로 그려 6배로 키운다(픽셀화).
픽셀화·툰·외곽선 셰이더는 `PIXEL_RENDER.md`에, 3D 위에 2D를 겹치는 방법은 `FIRE_SCENE.md`에 자세히 있다. 이 문서는 포털에만 있는 내용을 다룬다.

## 0. 준비물

| 파일 | 역할 |
|---|---|
| `assets/scenes/portal.tscn` | 노드 구성, 유적 배치, 조명 |
| `assets/scripts/portal.gd` | 빨려드는 입자(04), 빛 숨쉬기, 툰 적용, 카메라 조작 |
| `assets/shaders/portal.gdshader` | 포털 원판: 빛 고리(01), 소용돌이(02), 불꽃 혀(03) |
| `assets/shaders/toon.gdshader` | 3단 명암 |
| `assets/shaders/pixel_edges.gdshader` | 외곽선·모서리 빛 후처리 |

- 렌더러는 **Forward+**여야 한다(외곽선 셰이더가 법선 텍스처를 씀).
- 프로젝트 설정: 1920×1080, `window/stretch/mode = "canvas_items"`.
- 모델 파일(glb)은 쓰지 않는다. 유적은 전부 `BoxMesh`·`CylinderMesh`다.
- 실행: 에디터에서 `portal.tscn`을 열고 F6, 또는 `<godot> --path . res://assets/scenes/portal.tscn`.

## 1. 노드 구성

```
Portal (Node, portal.gd)
└─ Container (SubViewportContainer)  1920×1080, stretch_shrink 6, texture_filter Nearest
   └─ SubViewport                    320×180, update Always
      ├─ WorldEnvironment            밤 배경
      ├─ Camera3D (원근, fov 50)
      │  └─ PostQuad                 외곽선 후처리 쿼드
      ├─ PortalLight (OmniLight3D)   포털 빛, 그림자 켬
      ├─ Portal (MeshInstance3D)     QuadMesh 2.6×2.6 + portal.gdshader
      ├─ Ground (PlaneMesh 40×40)
      ├─ Ruins (Node3D)              바닥·기둥·상인방·돌
      └─ Fx (Node2D)                 입자를 _draw로 찍는 캔버스
```

**포털은 3D 쿼드다.** 2D로 덧그리면 카메라를 돌려도 항상 정면으로 보이고 기둥 앞에 뜬다. 3D 쿼드라서 옆에서 보면 납작해지고, 기둥 뒤로 가려진다.

## 2. 포털 원판 셰이더 — 3단계

쿼드 UV를 가운데가 (0, 0), 가장자리가 ±1인 좌표 `p`로 바꾸고 극좌표(반지름 `r`, 각도 `a`)로 그린다.

```glsl
vec2 p = (UV - 0.5) * 2.0;
p.y = -p.y;
float r = length(p);
float a = atan(p.y, p.x);
```

render_mode는 `unshaded, cull_disabled, fog_disabled`다. 빛을 받지 않고 뒷면도 보인다.
`ALPHA`는 0 아니면 1만 쓴다. 저해상도에서 경계가 픽셀 그대로 끊기게 하려고 부드럽게 하지 않는다.
그리는 순서는 02 → 03 → 01이다. 뒤에 그린 것이 덮는다.

### 2.1 (01) 빛 고리부터 그린다

굵은 고리(반지름 `R = 0.55`, 반폭 0.05)를 그린다. 안쪽 절반은 흰색, 바깥쪽은 `c4`(연보라 흰색)다.
그 위에 얇은 호 4겹을 둘러, 서로 다른 속도와 방향으로 돌린다.

```glsl
// 반지름 r0, 반폭 w, n조각 중 duty만큼 보이는 호를 speed(바퀴/초)로 돌린다
bool arc(float r, float a, float r0, float w, float n, float duty, float speed) {
	return abs(r - r0) < w && fract(a / TAU_ * n + TIME * speed) < duty;
}
```

| 반지름 | 반폭 | 조각 수 | 보이는 비율 | 속도(바퀴/초) |
|---|---|---|---|---|
| R + 0.10 | 0.013 | 3 | 0.55 | 0.25 |
| R + 0.17 | 0.010 | 5 | 0.35 | -0.40 |
| R - 0.09 | 0.012 | 4 | 0.45 | 0.60 |
| R + 0.24 | 0.008 | 2 | 0.25 | -0.15 |

조각 수 `n`이 정수라서 `atan`이 -π에서 π로 넘어가는 곳에도 이음매가 생기지 않는다.

### 2.2 (02) 안쪽은 소용돌이로 비튼다

고리 안(`r < R`)에서 각도를 **반지름에 비례해** 더 돌린다. 중심은 거의 안 돌고 가장자리는 많이 돌아서 비틀린다. 여기에 시간에 따른 회전을 더한다.

```glsl
float ta = a + twist * r - TIME * spin;          // twist 6.0, spin 1.2
vec2 q = vec2(cos(ta), sin(ta)) * r;              // 비튼 좌표
float n = fbm(q * 4.0 + vec2(TIME * 0.4, -TIME * 0.7));   // 노이즈를 흘린다
float v = n * 0.9 + (1.0 - r / R) * 0.55 - 0.15;  // 중심일수록 밝게
col = band(int(clamp(floor(v * 5.0), 0.0, 4.0))); // 5단계로 끊는다
```

- 노이즈는 셰이더 안의 값 노이즈(`hash` → `vnoise`)를 4옥타브 겹친 `fbm`이다. 노이즈 텍스처는 쓰지 않는다.
- 극좌표 각도로 노이즈를 읽으면 각도가 넘어가는 곳에 이음매가 생긴다. 그래서 비튼 각도를 다시 직교 좌표 `q`로 바꿔서 읽는다.

5단계 색(셰이더 uniform이라 인스펙터에서 바꿀 수 있다):

| 단계 | uniform | 색 |
|---|---|---|
| 0 | `c0` | (0.07, 0.03, 0.18) 남보라 |
| 1 | `c1` | (0.25, 0.09, 0.50) 짙은 보라 |
| 2 | `c2` | (0.50, 0.22, 0.90) 보라 |
| 3 | `c3` | (0.78, 0.48, 1.00) 연보라 |
| 4 | `c4` | (0.96, 0.88, 1.00) 거의 흰색 |

### 2.3 (03) 테두리에 불꽃 혀를 단다

둘레를 30칸으로 나누고, 칸마다 바깥으로 뻗는 삼각형 혀를 하나씩 세운다. 칸 번호로 만든 난수 `h`로 칸마다 출렁이는 박자와 시작 위상을 다르게 한다.

```glsl
float s = a / TAU_ * 30.0;
float id = mod(floor(s), 30.0);          // 칸 번호 0~29
float f = fract(s) - 0.5;                // 칸 안 위치 -0.5~0.5
float h = hash(vec2(id, 7.0));
float len = 0.08 + 0.26 * (0.5 + 0.5 * sin(TIME * (2.0 + h * 3.0) + h * TAU_));
float out_r = r - R;
if (out_r > 0.0 && out_r < len * (1.0 - 2.0 * abs(f))) { ... }   // 칸 가운데가 가장 길다
```

- 혀 길이: 0.08~0.34. 속도: 2~5 rad/s.
- 색: 혀 길이의 안쪽 45%는 `c3`, 바깥쪽은 `c2`.
- 가장 긴 혀 끝은 R + 0.34 = 0.89라서 쿼드 가장자리(1.0) 안에 들어간다. 혀를 더 길게 하면 쿼드에 잘린다.

## 3. (04) 빨려드는 입자

### 3.1 CPUParticles 대신 직접 움직인다

입자 180개를 **포털 평면 위의 극좌표**(반지름 `_r`, 각도 `_a`)로 들고, 매 프레임 직접 움직인다.
`CPUParticles2D`의 `radial_accel`로는 입자가 고리에 닿는 순간 사라지게 하기 어렵다. 직접 움직이면 고리에 닿으면 바로 다시 태어나게 할 수 있다.

```gdscript
const RING_R: float = 0.55 * 1.3   # 셰이더 고리 반지름 × 쿼드 반폭 = 월드 반지름
const SPIN: float = 2.2            # 각속도 = SPIN / r
const PULL: float = 0.5            # 안으로 끄는 속도 = PULL × (1 + 2 / r)

_a[i] += SPIN / r * delta
r -= PULL * (1.0 + 2.0 / r) * delta
if r < RING_R:
	_spawn(i, randf_range(SPAWN_MIN, SPAWN_MAX))   # 1.6~4.5에서 다시 태어남
```

두 속도 모두 `1 / r`에 비례해서, 고리에 가까울수록 빨리 돌고 빨리 빨려 들어간다. 그래서 소용돌이처럼 보인다.

- 앞뒤 흩어짐 `_z`(-1.2~1.2)를 하나씩 준다. 진행도 `k`(1 = 막 태어남, 0 = 고리)를 곱해서 고리에 가까울수록 포털 평면으로 모인다.
- 시작할 때 모든 입자가 바깥에서 한꺼번에 출발하지 않도록, 처음 반지름을 고리와 태어난 반지름 사이에 고르게 흩는다.

### 3.2 3D 위치를 화면에 점으로 찍는다

입자 위치는 3D(`CENTER + (cos a · r, sin a · r, z · k)`)로 계산하고, `cam.unproject_position`으로 SubViewport 화면 좌표로 바꿔 `Fx`의 `_draw`에서 점을 찍는다.

```gdscript
fx.draw.connect(_draw_particles)   # _ready
fx.queue_redraw()                  # _process마다

var p: Vector2 = cam.unproject_position(p3).floor()
fx.draw_rect(Rect2(p, Vector2.ONE * (2.0 if i % 5 == 0 else 1.0)), c)
```

- `Fx`는 저해상도 SubViewport 안에 있으므로 1 = 저해상도 1픽셀(화면 6픽셀)이다. 5개 중 1개는 2×2로 찍는다.
- 3D로 계산하므로 카메라를 돌리면 입자 고리도 포털과 함께 기운다.
- 카메라 뒤에 있는 점은 `is_position_behind`로 거른다.
- 색: 고리에 가까울수록 `COL_FAR`(0.45, 0.2, 0.8, 알파 0.6)에서 `COL_NEAR`(0.95, 0.85, 1.0, 알파 1.0)로 바뀐다. 막 태어난 입자는 알파를 `(1 - k) × 4`로 서서히 올린다.

### 3.3 포털 색 빛으로 유적을 물들인다

`PortalLight`(OmniLight3D)를 포털 중심보다 조금 앞(0, 1.75, 0.5)에 둔다. 보라 (0.7, 0.35, 1.0), range 9, 그림자 켬.
밝기는 두 사인파를 겹쳐 숨 쉬듯 바꾼다.

```gdscript
light.light_energy = 3.0 + sin(_t * 2.3) * 0.6 + sin(_t * 5.1) * 0.3   # 2.1~3.9
```

유적은 툰 셰이더라서 감쇠가 3단계로 끊겨, 바닥에 보라 빛 동심원이 생긴다.

## 4. 그리는 순서

- `PostQuad`(외곽선)는 화면 텍스처를 읽어서 투명 단계에서 그려진다.
- 포털 재질은 `render_priority = 1`로 두어 `PostQuad`(0)보다 뒤에 그린다. 그래서 포털 원판에는 외곽선이 생기지 않는다.
- `Fx`(2D)는 3D 뒤에 그려져 항상 맨 위에 보인다.

## 5. 유적 배치

| 노드 | 메시 | 위치 | 비고 |
|---|---|---|---|
| Floor | Box 5×0.3×2.6 | (0, 0.15, 0) | 어두운 돌 |
| PillarL | Box 0.6×3.4×0.6 | (-1.6, 2, 0) | |
| PillarR | Box 0.6×2.3×0.6 | (1.6, 1.45, 0) | 부서져 짧음 |
| Lintel | Box 3.9×0.45×0.7 | (0.05, 3.3, 0) | z축 12° 기울어 오른쪽 기둥에 얹힘 |
| Block1, Block2 | Box 0.6×0.5×0.6 | 바닥 앞 양옆 | 굴러떨어진 돌 |
| ColumnBackL | Cylinder r 0.3~0.35, h 2.8 | (-3.4, 1.4, -2.6) | 뒤쪽 기둥 |
| ColumnBackR | Cylinder h 1.1 | (3.6, 0.55, -2.2) | 부러진 기둥 밑동 |
| ColumnFallen | Cylinder h 2.8 | (1.2, 0.35, -2.8) | 눕힌 기둥 |

포털은 (0, 1.75, 0)의 2.6×2.6 쿼드다. 혀 끝까지 반지름이 약 1.16이라 기둥 안쪽 면(±1.3) 사이에 들어간다.
돌 색은 밝은 돌 (0.58, 0.56, 0.52), 어두운 돌 (0.42, 0.42, 0.4)이다. `_apply_toon`이 `StandardMaterial3D`의 `albedo_color`만 읽어 툰 셰이더로 바꾼다(`Ruins` 자식 전부와 `Ground`).

## 6. 장면·조명 값

| 항목 | 값 |
|---|---|
| 배경 | 단색 (0.02, 0.02, 0.05) |
| 주변광 | 색 (0.22, 0.24, 0.38), 세기 0.25 |
| 땅 | PlaneMesh 40×40, 색 (0.16, 0.18, 0.15) |
| 포털 빛 | OmniLight3D, (0, 1.75, 0.5), range 9, 세기 2.1~3.9 |
| 외곽선 | `depth_threshold = 0.1` |
| 카메라 | 원근 fov 50, 중심점 (0, 1.8, 0), 거리 7, pitch -8° |

## 7. 카메라 조작

`fire.gd`와 같다. 범위만 다르다.

| 입력 | 동작 |
|---|---|
| 좌클릭 드래그 | 화면 평면 이동 |
| 우클릭 드래그 | 중심점 기준 회전, 0.3°/px, pitch -89°~10° |
| 휠 | 거리 ×0.9 / ×1.1, 2~20 |

## 8. 확인용 스크린샷

```
<godot> --path . --windowed --resolution 1920x1080 res://assets/scenes/portal.tscn -- --shot=<png 경로>
```

2초 뒤 PNG로 저장하고 종료한다.

## 9. 알려진 한계

- 입자는 2D로 덧그려서 기둥에 가려지지 않는다.
- 상인방의 왼쪽 끝이 왼쪽 기둥 꼭대기와 조금 겹친다.
- 포털을 옆에서 보면 원판이 납작한 판으로 보인다(두께 없음).
- 원근 카메라라서 픽셀 떨림 방지 스냅이 없다. 움직이는 동안 가장자리가 지글거릴 수 있다.
