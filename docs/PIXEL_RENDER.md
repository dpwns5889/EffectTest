# 3D 픽셀 렌더 기법 정리 (Godot 4.7, Forward+)

`assets/scenes/main.tscn`에 쓴 기법을 다른 프로젝트·기기에서 다시 만들 수 있게 정리한 문서다.
3D 장면을 320×180으로 그린 뒤 6배로 키워 1920×1080에 띄우고, 툰 셰이딩과 외곽선 후처리를 입힌다. 카메라가 움직여도 픽셀이 떨리지 않게 카메라를 픽셀 격자에 맞춘다.

## 0. 준비물

- Godot 4.7, 렌더러 **Forward+**. 외곽선 셰이더가 `hint_normal_roughness_texture`를 쓰는데, 이 텍스처는 Forward+에서만 나온다(Mobile·Compatibility에서는 안 됨).
- 파일 4개를 그대로 복사하면 된다.
  - `assets/scenes/main.tscn` (노드 구성)
  - `assets/scripts/main.gd` (툰 재질 적용, 카메라 스냅, 조작)
  - `assets/shaders/toon.gdshader` (3단 명암)
  - `assets/shaders/pixel_edges.gdshader` (외곽선·모서리 빛 후처리)
- 다른 경로에 두면 `.tscn`과 `.gd` 안의 `res://` 경로를 바꾼다.

## 1. 프로젝트 설정 (`project.godot`)

```ini
[display]
window/size/viewport_width=1920
window/size/viewport_height=1080
window/stretch/mode="canvas_items"

[rendering]
rendering_device/driver.windows="d3d12"   ; 선택. vulkan도 된다
```

## 2. 노드 구성

```
Main (Node, main.gd)
└─ Container (SubViewportContainer)
   └─ SubViewport            322×182
      ├─ WorldEnvironment
      ├─ Sun (DirectionalLight3D, 그림자 켬)
      ├─ Camera3D (직교)
      │  └─ PostQuad (MeshInstance3D, 후처리 쿼드)
      ├─ 모델들 (.glb 인스턴스)
      └─ Ground (PlaneMesh)
```

## 3. 저해상도로 그려서 키우기

| 노드 | 속성 | 값 | 이유 |
|---|---|---|---|
| Container | `texture_filter` | Nearest(1) | 키울 때 픽셀이 번지지 않게 |
| Container | `stretch` / `stretch_shrink` | true / 6 | 컨테이너 크기 ÷ 6 = SubViewport 크기 |
| Container | offset | (-6, -6) ~ (1926, 1086) | 화면보다 사방 1칸(6px) 크게. 6장의 미세 이동 때 가장자리가 비지 않게 |
| SubViewport | `size` | 322×182 | 320×180 + 여백 1칸씩 |
| SubViewport | `render_target_update_mode` | Always(4) | |
| SubViewport | `handle_input_locally` | false | 입력은 `main.gd`가 받는다 |

배율을 바꾸려면 `stretch_shrink`, offset 여백(= 배율), `main.gd`의 `SCALE`을 함께 바꾼다.

### 카메라

- `projection = 1`(직교), `size = 44`, `far = 300`. 직교라야 같은 크기 물체가 거리와 상관없이 같은 픽셀 수로 나와 픽셀 격자 스냅이 맞는다.

### 환경 (WorldEnvironment)

- `background_mode = 1`(단색), `background_color = (0.45, 0.62, 0.8)`.
- `ambient_light_source = 1`, `reflected_light_source = 1`(둘 다 끔). 주변광·반사가 섞이면 툰 단계 경계가 흐려진다.

## 4. 툰 셰이딩 (`toon.gdshader`)

빛 세기를 3단계로 끊는다. `ATTENUATION`(그림자)도 곱해서 그림자도 같은 단계로 떨어진다.

```glsl
shader_type spatial;
uniform vec3 albedo : source_color = vec3(1.0);

void fragment() { ALBEDO = albedo; }

void light() {
	float l = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float band = l > 0.5 ? 1.0 : (l > 0.1 ? 0.6 : 0.3);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * band;
}
```

**적용 방법:** glb 재질을 손으로 바꾸지 않고, 시작할 때 스크립트가 모든 `MeshInstance3D`를 돌며 원래 재질의 `albedo_color`만 읽어 툰 재질로 덮어쓴다(`surface_override_material`). 새 모델은 `_ready()`에 `_apply_toon(노드)` 한 줄을 추가하면 된다.

```gdscript
func _apply_toon(n: Node) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n
		for i: int in mi.mesh.get_surface_count():
			var src: BaseMaterial3D = mi.mesh.surface_get_material(i) as BaseMaterial3D
			var mat: ShaderMaterial = ShaderMaterial.new()
			mat.shader = TOON
			mat.set_shader_parameter("albedo", src.albedo_color if src else Color.WHITE)
			mi.set_surface_override_material(i, mat)
	for c: Node in n.get_children():
		_apply_toon(c)
```

한계: 텍스처는 버리고 단색만 쓴다. 텍스처 모델이면 셰이더에 `sampler2D`를 추가해야 한다.

## 5. 외곽선·모서리 빛 후처리 (`pixel_edges.gdshader`)

### 쿼드 설정

카메라 자식으로 2×2 `QuadMesh`를 두고 셰이더가 화면 전체를 덮게 한다.

| 속성 | 값 | 이유 |
|---|---|---|
| QuadMesh `size` | (2, 2) | 클립 공간 -1~1 전체 |
| QuadMesh `flip_faces` | true | 카메라 쪽을 향하게 |
| MeshInstance3D `extra_cull_margin` | 16384 | 컬링으로 사라지지 않게 |
| MeshInstance3D `cast_shadow` | Off | |
| 재질 `render_priority` | 0 | |

정점 셰이더에서 위치를 클립 공간에 직접 박는다.

```glsl
void vertex() { POSITION = vec4(VERTEX.xy, 1.0, 1.0); }
```

`render_mode unshaded, fog_disabled;`이고 텍스처는 모두 `filter_nearest`로 읽는다(저해상도 1픽셀 단위로 판정).

### 판정 방법

현재 픽셀과 상하좌우 4이웃을 비교한다.

1. **외곽선(어둡게, ×0.45):** 이웃의 선형 깊이가 `depth_threshold`(0.4 월드 단위)보다 멀면 이 픽셀이 물체 가장자리다.
   - 비스듬히 누운 바닥처럼 깊이가 고르게 늘어나는 면을 외곽선으로 잡지 않도록, 반대쪽 이웃 차이를 더한 값(`bend = dd[i] + dd[i ^ 1]`, 2차 미분)도 임계값을 넘을 때만 외곽선으로 친다.
   - 깊이 차가 양수(이웃이 더 멂)인 쪽만 보므로 선은 물체 안쪽 1픽셀에만 그려진다.
2. **모서리 빛(밝게, ×1.4):** 깊이는 연속인데(`abs(bend) < depth_threshold`) 법선이 꺾이면(`1 - dot(n, nn) > normal_threshold`) 면이 접힌 모서리다.
   - `dot(n - nn, vec3(1.0)) > 0.0`으로 방향을 한쪽으로 치우쳐, 접힌 선의 양쪽이 아니라 한쪽만 밝혀 1픽셀 선이 되게 한다.

선형 깊이는 `INV_PROJECTION_MATRIX`로 복원한다(`-v.z / v.w`). 직교 카메라에서도 그대로 맞다.

조절 값: `depth_threshold`, `normal_threshold`, `outline_dark`, `edge_bright` (셰이더 uniform).

## 6. 픽셀 떨림 없는 카메라 이동 (`main.gd` `_process`)

카메라를 그냥 움직이면 매 프레임 물체가 픽셀 격자에 다르게 걸려 가장자리가 지글거린다. 해결은 두 단계다.

1. **카메라를 텍셀 격자에 스냅:** 목표점을 카메라 로컬 좌표로 옮겨 x·y를 텍셀 크기(`cam.size / 뷰포트 높이`)의 배수로 반올림한다. 장면은 항상 정수 픽셀만큼만 움직인다.
2. **남은 소수 부분은 화면을 밀어서 메움:** 반올림으로 버린 차이(0~±0.5 텍셀)에 `SCALE`을 곱해 `SubViewportContainer.position`을 움직인다. 화면 픽셀 단위로 부드럽게 따라가 보인다. 여백 1칸(3장 표)이 있어서 밀어도 가장자리가 비지 않는다.

```gdscript
func _process(delta: float) -> void:
	var b: Basis = cam.global_basis
	var texel: float = cam.size / float(cam.get_viewport().size.y)
	var local: Vector3 = b.inverse() * _target
	var snapped_local: Vector3 = Vector3(roundf(local.x / texel) * texel, roundf(local.y / texel) * texel, local.z)
	cam.global_position = b * snapped_local + b.z * CAM_DIST
	var diff: Vector2 = Vector2(local.x - snapped_local.x, local.y - snapped_local.y) / texel
	container.position = Vector2(-SCALE, -SCALE) + Vector2(-diff.x, diff.y) * SCALE   # 화면 y는 아래가 +
```

한계: 회전하는 동안에는 격자 자체가 돌아가므로 떨림을 막을 수 없다. 이동(팬)에만 효과가 있다.

## 7. 조작

- **좌클릭 드래그:** 화면 평면으로 이동. 마우스 1px = 저해상도 1/`SCALE` 텍셀이 되도록 `k = cam.size / 뷰포트 높이 / SCALE`을 곱해, 커서를 따라 월드가 움직인다.
- **우클릭 드래그:** yaw·pitch 회전(`ROTATE_SPEED` 0.3°/px). pitch는 -89°~0°로 제한.
- 카메라는 목표점(`_target`)에서 `CAM_DIST`(40) 뒤에 놓인다. 직교라 거리는 화면 크기에 영향이 없고, `far` 안에만 들면 된다.

## 8. 확인용 스크린샷

```
<godot> --path . --windowed --resolution 1920x1080 -- --shot=<png 경로>
```

2초 뒤 화면을 PNG로 저장하고 종료한다(`_maybe_shot`).

## 9. 다른 기기로 옮길 때 체크리스트

- [ ] 렌더러가 Forward+인가 (아니면 법선 텍스처가 비어 모서리 빛이 안 나온다)
- [ ] `window/stretch/mode = "canvas_items"`, 기본 해상도 1920×1080
- [ ] Container `texture_filter = Nearest`, `stretch_shrink`·offset 여백·`SCALE`이 같은 값
- [ ] SubViewport 크기 = (1920/배율 + 2) × (1080/배율 + 2)
- [ ] 카메라가 직교 투영
- [ ] 환경 주변광·반사 끔
- [ ] 새 모델마다 `_apply_toon()` 호출
- [ ] 후처리 쿼드가 카메라 자식이고 `extra_cull_margin`이 큼
