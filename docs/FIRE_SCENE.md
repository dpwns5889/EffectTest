# 픽셀 모닥불 씬 정리 (Godot 4.7, Forward+)

`assets/scenes/fire.tscn` + `assets/scripts/fire.gd`에 쓴 기법을 다른 프로젝트·기기에서 다시 만들 수 있게 정리한 문서다.
3D 모닥불 모델 위에 **원 스프라이트 입자로 만든 2D 불**을 겹치고, 장면 전체를 320×180으로 그려 6배로 키운다(픽셀화). 모델에는 툰 셰이딩과 외곽선을 입힌다.
픽셀화·툰·외곽선 셰이더 자체는 `PIXEL_RENDER.md`에 자세히 있다. 이 문서는 불과 이 씬에만 있는 내용을 다룬다.

## 0. 준비물

| 파일 | 역할 |
|---|---|
| `assets/scenes/fire.tscn` | 노드 구성, 입자 설정 |
| `assets/scripts/fire.gd` | 사다리꼴 생성 점, 불빛 깜빡임, 2D 불 위치·크기 맞추기, 툰 적용, 카메라 조작 |
| `assets/models/campfire.glb` | 모닥불 모델(장작 + 돌, 단색 재질 3개, 지름 약 1.4) |
| `assets/sprites/circle.png` | 64×64 흰 원. 불·불똥 입자 모양 |
| `assets/shaders/toon.gdshader` | 3단 명암 |
| `assets/shaders/pixel_edges.gdshader` | 외곽선·모서리 빛 후처리 |

- 렌더러는 **Forward+**여야 한다(외곽선 셰이더가 법선 텍스처를 씀).
- 프로젝트 설정: 1920×1080, `window/stretch/mode = "canvas_items"`.
- 실행: 에디터에서 `fire.tscn`을 열고 F6, 또는 `<godot> --path . res://assets/scenes/fire.tscn`.

## 1. 노드 구성

```
Fire (Node, fire.gd)
└─ Container (SubViewportContainer)  1920×1080, stretch_shrink 6, texture_filter Nearest
   └─ SubViewport                    320×180, update Always
      ├─ WorldEnvironment            밤 배경
      ├─ Camera3D (원근, fov 50)
      │  └─ PostQuad                 외곽선 후처리 쿼드
      ├─ FireLight (OmniLight3D)     불빛, 그림자 켬
      ├─ Campfire (campfire.glb)
      ├─ Ground (PlaneMesh 40×40)
      └─ Fx (Node2D, scale 1/6)      2D 불 묶음
         ├─ Flame (CPUParticles2D)
         └─ Sparks (CPUParticles2D)
```

**핵심:** 2D 입자(`Fx`)를 3D와 **같은 SubViewport 안**에 둔다. 그래야 불도 함께 저해상도로 그려져 픽셀이 된다. 2D는 3D 위에 그려지므로 불이 항상 모델 앞에 보인다.

## 2. 원으로 만드는 불 — 4단계

### 2.1 작은 원을 위로 띄운다

`Flame` 입자 설정:

| 속성 | 값 | 뜻 |
|---|---|---|
| `texture` | `circle.png` | 원 하나가 입자 하나 |
| `amount` | 500 | 동시에 떠 있는 원 수 |
| `lifetime` | 2.0초 | 원 하나의 수명 |
| `randomness` | 0.5 | 수명 편차. 원들이 엇갈려 뜬다 |
| `direction` / `spread` | (0, -1) / 20° | 위쪽으로, 약간 퍼지게 |
| `gravity` | (0, -320) | 위로 끄는 힘(화면 y는 아래가 +) |
| `initial_velocity` | 40~120 | 처음 속도 |
| `damping` | 20~40 | 감속. 흔들리며 오르게 |
| `scale_amount` | 0.2~1.0 | 원 크기 편차(작은 원과 큰 원이 섞임) |
| `scale_amount_curve` | 1 → 0.15 | 수명 동안 줄어든다 |
| `local_coords` | true | `Fx`의 배율·위치를 입자 전체에 적용하기 위해 필요 |

### 2.2 오래될수록 색을 바꾼다

`color_ramp`(Gradient), 수명 0→1:

| 위치 | 색 | 알파 |
|---|---|---|
| 0.00 | 흰색 (1, 1, 1) | 0.9 |
| 0.12 | 노랑 (1, 0.9, 0.3) | 0.8 |
| 0.30 | 주황 (1, 0.5, 0.1) | 0.6 |
| 0.50 | 빨강 (0.85, 0.15, 0.05) | 0.4 |
| 0.70 | 연기 (0.3, 0.27, 0.27) | 0.15 |
| 1.00 | 연기 (0.2, 0.2, 0.2) | 0 |

### 2.3 겹치면 더해서 밝힌다

입자 재질을 `CanvasItemMaterial`, `blend_mode = Add`로 둔다. 원이 몰린 아래쪽 심지는 색이 더해져 저절로 하얗게 탄다.
한계: 연기도 더해지므로 어두운 연기가 아니라 옅게 빛나는 연기가 된다.

### 2.4 불빛으로 주변을 흔든다

`FastNoiseLite`(frequency 0.02)를 `_t * 300`으로 읽은 값 `n`(0~1)을 불 세기로 쓴다. 매 프레임:

```gdscript
light.light_energy = 1.0 + n * 2.0                     # 밝기 깜빡임
light.position = _base + Vector3(노이즈, 0, 노이즈) * 0.08   # 빛 위치 흔들기 → 그림자가 움직임
sparks.speed_scale = 0.6 + n                            # 불이 셀 때 불똥이 빨라짐
```

불빛은 2D 조명이 아니라 **3D `OmniLight3D`**(주황 (1, 0.55, 0.2), range 6, 그림자 켬)라 모델과 땅에 그림자가 생긴다.

**불똥(`Sparks`):** 같은 원 스프라이트를 아주 작게(0.1~0.16) 40개, 빠르게(150~350) 넓게(35°) 쏜다. 색은 밝은 노랑 → 주황 → 투명.
불똥 크기는 1/6로 줄인 뒤에도 1픽셀 이상이 되게 정했다(64 × 0.1 / 6 ≈ 1px). 더 작으면 깜빡이다 사라진다.

## 3. 불 모양 — 사다리꼴에서 생겨 꼭짓점으로 모인다

### 3.1 사다리꼴 생성 영역

Godot 입자에는 사다리꼴 모양이 없다. 그래서 시작할 때 사다리꼴 안에 고르게 점 600개를 뽑아 `emission_points`로 넣고, `emission_shape = EMISSION_SHAPE_POINTS`로 바꾼다.

```gdscript
const TRAP_BOTTOM_W: float = 160.0   # 아래 변 너비
const TRAP_TOP_W: float = 70.0       # 위 변 너비
const TRAP_TOP_Y: float = -10.0      # 위 변 높이 (Fx 좌표, 아래가 +)
const TRAP_BOTTOM_Y: float = 30.0    # 아래 변 높이

func _trapezoid_points(count: int, rng: RandomNumberGenerator) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	while pts.size() < count:
		var t: float = rng.randf()                    # 0=위 변, 1=아래 변
		var w: float = lerpf(TRAP_TOP_W, TRAP_BOTTOM_W, t)
		if rng.randf() * TRAP_BOTTOM_W > w:            # 너비에 비례해 남겨 넓이당 밀도를 고르게
			continue
		pts.append(Vector2(rng.randf_range(-0.5, 0.5) * w, lerpf(TRAP_TOP_Y, TRAP_BOTTOM_Y, t)))
	return pts
```

원 모양 생성 영역은 넓히면 시작점 아래(장작 쪽)로도 퍼져 장작을 가렸다. 사다리꼴은 아래가 납작하게 끊겨서 장작이 보인다.
씬 파일의 `emission_sphere_radius = 80`은 실행할 때 덮어써져 쓰이지 않는다(에디터 미리보기용).

### 3.2 꼭짓점으로 끌어당겨 삼각형 만들기

`radial_accel`을 음수(-220 ~ -160)로 두면 입자가 **노드 위치**로 끌려간다. 그래서 `Flame` 노드를 꼭짓점 높이로 올리고, 생성 점은 그만큼 내린다.

```gdscript
const APEX_Y: float = -110.0   # 꼭짓점

flame.position.y = APEX_Y
for i: int in pts.size():
	pts[i].y -= APEX_Y          # 생성 위치는 원래 자리 그대로
```

바깥쪽 원이 오르면서 가운데로 모여 아래가 넓고 위가 좁은 불꽃이 된다. 꼭짓점을 지난 원은 아래로 당겨지지만, 위로 끄는 힘(320)이 더 세서 가늘어지며 계속 오른다.
- 더 뾰족하게: `radial_accel`을 더 큰 음수로.
- 더 높게/낮게: `APEX_Y`.

## 4. 3D 위에 2D 불을 붙이기

2D 노드는 3D 카메라를 따라가지 않는다. 매 프레임 직접 맞춘다.

```gdscript
const FIRE_POINT: Vector3 = Vector3(0.0, 0.35, 0.0)   # 장작 위 불이 피어나는 3D 지점
const CAM_DIST: float = 3.8                            # 이 거리에서 불이 원래 크기
const FX_SCALE: float = 1.0 / 6.0                      # 저해상도 배율

# 위치: 3D 지점을 SubViewport 화면 좌표로
fx.position = cam.unproject_position(FIRE_POINT)
# 크기: 2D에는 원근이 없으니 카메라→불 깊이에 반비례
var depth: float = -(cam.global_transform.affine_inverse() * FIRE_POINT).z
fx.scale = Vector2.ONE * FX_SCALE * CAM_DIST / maxf(depth, 0.1)
```

- `Fx` 배율 하나로 불 전체 크기가 바뀌려면 두 입자 모두 `local_coords = true`여야 한다.
- 입자 수치(속도, 반지름, 사다리꼴 크기)는 1920×1080 기준 화면 픽셀 단위다. `FX_SCALE`이 저해상도에 맞춰 준다.

## 5. 픽셀화·툰·외곽선 (요약)

자세한 내용은 `PIXEL_RENDER.md` 참고.

- **픽셀화:** `SubViewportContainer`(stretch_shrink 6, Nearest) 안의 320×180 `SubViewport`에 그린다.
- **툰:** `_ready()`에서 `_apply_toon(Campfire)`, `_apply_toon(Ground)`. glb 재질의 `albedo_color`만 읽어 `toon.gdshader`로 덮어쓴다. 점광원 감쇠도 3단계로 끊겨 땅에 불빛 동심원이 생긴다.
- **외곽선:** 카메라 자식 `PostQuad`(2×2 QuadMesh, flip_faces, extra_cull_margin 16384)에 `pixel_edges.gdshader`를 쓴다. 모닥불이 작아서 `depth_threshold = 0.1`로 낮췄다(등대 씬은 0.4).
- 픽셀 떨림 방지 스냅은 **넣지 않았다.** 직교 카메라에서만 맞는 기법인데 이 씬은 원근 카메라라서, 움직이는 동안 가장자리가 지글거릴 수 있다.

## 6. 장면·조명 값

| 항목 | 값 |
|---|---|
| 배경 | 단색 (0.03, 0.03, 0.06) |
| 주변광 | 색 (0.25, 0.28, 0.4), 세기 0.3 |
| 땅 | PlaneMesh 40×40, 색 (0.2, 0.16, 0.12) |
| 불빛 | OmniLight3D, 위치 (0, 0.6, 0), range 6, 기본 세기 2 |
| 카메라 | 원근 fov 50, 중심점 (0, 0.3, 0), 거리 3.8, pitch -20° |

## 7. 카메라 조작

| 입력 | 동작 |
|---|---|
| 좌클릭 드래그 | 화면 평면 이동. 이동량 `k = 2 · 거리 · tan(fov/2) / 화면 높이`로 커서를 따라간다 |
| 우클릭 드래그 | 중심점 기준 회전, 0.3°/px, pitch -89°~0° |
| 휠 | 거리 ×0.9 / ×1.1, 1.5~15 |

카메라 위치는 매 프레임 `_target + basis.z * _dist`로 다시 계산한다.

## 8. 확인용 스크린샷

```
<godot> --path . --windowed --resolution 1920x1080 res://assets/scenes/fire.tscn -- --shot=<png 경로>
```

2초 뒤 PNG로 저장하고 종료한다.

## 9. 알려진 문제

- **가끔 시작할 때 멈춤:** 한동안 쉬었다가 처음 실행할 때 가끔 멈춘다(창이 뜬 뒤 진행 없음). 연달아 실행하면 재현되지 않는다(22회 연속 정상). 원인은 확인되지 않았다.
  - 의심: D3D12 드라이버(`rendering_device/driver.windows="d3d12"`)와, 노트북 그래픽카드가 절전 상태에서 깨어나는 시점이 겹치는 경우.
  - 시험해 볼 것: 그 줄을 지워 Vulkan으로 실행해 보기.
  - 로그: `%APPDATA%\Godot\app_userdata\EffectTest\logs\` (최근 5개만 남음).
- 아주 멀리서 보면 원과 불똥이 1픽셀보다 작아져 깜빡이거나 사라질 수 있다.
- 2D 불은 항상 3D 위에 그려져서, 모델 뒤로 가려지지 않는다.

## 10. 다른 기기로 옮길 때 체크리스트

- [ ] 렌더러 Forward+, 1920×1080, `canvas_items` 스트레치
- [ ] 위 6개 파일을 같은 경로에 복사(경로가 다르면 `.tscn`·`.gd`의 `res://` 수정)
- [ ] `circle.png` 임포트 후 실행(처음 한 번 `--headless --import`)
- [ ] `Fx`가 SubViewport 안에 있고, 두 입자 모두 `local_coords = true`
- [ ] 입자 재질 `blend_mode = Add`
- [ ] 모델을 바꾸면 `FIRE_POINT`(불 시작점)와 `_apply_toon()` 호출 대상을 고친다
