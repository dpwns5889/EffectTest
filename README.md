# EffectTest

Claude Code 활용을 공부하며 만든 Godot 4.7 이펙트 모음입니다.
모닥불, 물, 회오리, 포털, 방어막을 셰이더와 GDScript로 구현하고, 각 기법을 다시 만들 수 있게 문서로 정리했습니다.

| 픽셀 렌더 | 모닥불 |
|---|---|
| ![픽셀화한 등대 두 채](docs/screenshots/main.png) | ![원 입자로 만든 모닥불](docs/screenshots/fire.png) |
| **물** | **회오리** |
| ![섬 주변의 만화풍 물](docs/screenshots/water.png) | ![들판의 회오리와 파편](docs/screenshots/tornado.png) |
| **포털** | **방어막** |
| ![유적 사이의 보라색 포털](docs/screenshots/portal.png) | ![포탄을 튕겨 내는 육각 무늬 방어막](docs/screenshots/shield.png) |

## 구현한 이펙트

| 씬 | 핵심 기법 | 정리 문서 |
|---|---|---|
| `main.tscn` | 저해상도로 그려 6배 확대, 3단 툰 셰이딩, 깊이·법선 외곽선, 픽셀 떨림 없는 카메라 이동 | [PIXEL_RENDER](docs/PIXEL_RENDER.md) |
| `fire.tscn` | 원 스프라이트 입자를 더해서 만든 2D 불을 3D 모델 위에 합성 | [FIRE_SCENE](docs/FIRE_SCENE.md) |
| `water.tscn` | 텍스처 없이 셰이더 하나로 그린 섬, 4단 물 색, 거품, 흐름(SDF·보로노이·플로우맵) | [WATER_SCENE](docs/WATER_SCENE.md) |
| `tornado.tscn` | 원기둥 메시를 셰이더로 벌리고 휘어 만든 회오리, 궤도를 도는 파편 | [TORNADO_SCENE](docs/TORNADO_SCENE.md) |
| `portal.tscn` | 빛 고리·소용돌이·불꽃 혀를 겹친 원판, 빨려드는 입자 | [PORTAL_SCENE](docs/PORTAL_SCENE.md) |
| `shield.tscn` | 가장자리 빛, 육각 무늬, 맞은 자리에서 퍼지는 구면 물결 | [SHIELD_SCENE](docs/SHIELD_SCENE.md) |

## Claude Code를 활용한 방식

**1. 결과를 눈으로 확인할 수 있게 만들기**
이펙트는 코드만 봐서는 맞는지 알기 어렵습니다. 그래서 모든 씬에 `--shot` 옵션을 넣어, 명령 한 줄로 실행 화면을 PNG로 저장하게 했습니다. Claude Code가 씬을 직접 실행하고 화면을 볼 수 있습니다. 위 스크린샷도 이 방법으로 찍었습니다.

**2. 결과물을 재현 가능한 문서로 남기기**
씬마다 노드 구성, 셰이더 단계, 조절 값과 그 이유를 문서로 정리했습니다. 다음 작업에서 사람과 Claude가 함께 참고할 수 있습니다.

**3. 실패와 한계도 기록하기**
잘된 것만 남기지 않고 원인과 미확인 사항을 함께 적었습니다.
- 방어막: 땅에 네모난 밝은 영역이 생긴 원인을 툰 셰이더의 조명 계산과 Forward+의 클러스터 조명에서 찾았습니다. ([5장](docs/SHIELD_SCENE.md))
- 모닥불: 가끔 시작할 때 멈추는 문제는 원인을 확정하지 못해, 의심 지점과 시험해 볼 방법을 남겼습니다. ([9장](docs/FIRE_SCENE.md))
- 물: 멈춘 화면만 확인했고 움직임은 확인하지 않았다고 적었습니다. ([8장](docs/WATER_SCENE.md))

**4. 프로젝트 지침 파일 쓰기**
작업 규칙을 `CLAUDE.md`에 두고, 개인 경로와 이 폴더에만 해당하는 예외는 git에 올리지 않는 `CLAUDE.local.md`로 나눴습니다. `CLAUDE.md`는 다른 Godot 프로젝트에서 쓰던 규칙을 가져온 것이라, 기획서나 gdUnit4 테스트처럼 이 저장소에 없는 항목도 들어 있습니다.

## 실행

Godot 4.7이 필요합니다. 렌더러는 Forward+이고, Windows에서는 D3D12를 씁니다.

```bash
# 기본 씬(픽셀 렌더)
godot --path .

# 특정 씬
godot --path . res://assets/scenes/fire.tscn

# 2초 뒤 화면을 PNG로 저장하고 종료
godot --path . --windowed --resolution 1920x1080 res://assets/scenes/fire.tscn -- --shot=<저장할 png 경로>
```

기본 씬은 전체 화면으로 열립니다.

**조작** (물 씬 제외): 좌클릭 드래그로 이동, 우클릭 드래그로 회전, 휠로 확대·축소(픽셀 렌더 씬 제외)

## 폴더

```
assets/
  scenes/    이펙트별 씬
  scripts/   씬 스크립트(GDScript)
  shaders/   셰이더
  models/    모닥불·등대 모델(glb)
  sprites/   입자용 원 이미지
docs/        기법 정리 문서와 스크린샷
```
