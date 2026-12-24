extends Node
## 유적 사이의 포털. 포털 원판은 portal.gdshader가 그리고, 이 스크립트는 빨려드는 입자(04)와 포털 빛, 카메라 조작을 맡는다.
## fire.tscn과 같이 320×180으로 그려 6배로 키운다(픽셀화).

const TOON: Shader = preload("res://assets/shaders/toon.gdshader")
const CENTER: Vector3 = Vector3(0.0, 1.75, 0.0) ## 포털 중심(Portal 노드 위치와 같다)
const RING_R: float = 0.55 * 1.3 ## 셰이더 고리 반지름 × 쿼드 반폭 = 월드 반지름. 입자는 여기서 사라진다
const COUNT: int = 180
const SPAWN_MIN: float = 1.6
const SPAWN_MAX: float = 4.5
const SPIN: float = 2.2 ## 각속도 = SPIN / r. 가까울수록 빨리 돈다
const PULL: float = 0.5 ## 안으로 끄는 속도 = PULL × (1 + 2 / r)
const COL_FAR: Color = Color(0.45, 0.2, 0.8, 0.6)
const COL_NEAR: Color = Color(0.95, 0.85, 1.0, 1.0)
const ROTATE_SPEED: float = 0.3 ## 화면 1픽셀당 도

@onready var cam: Camera3D = $Container/SubViewport/Camera3D
@onready var light: OmniLight3D = $Container/SubViewport/PortalLight
@onready var fx: Node2D = $Container/SubViewport/Fx

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _r: PackedFloat32Array = PackedFloat32Array() ## 포털 평면 위 반지름
var _a: PackedFloat32Array = PackedFloat32Array() ## 각도
var _z: PackedFloat32Array = PackedFloat32Array() ## 처음 앞뒤 흩어짐. r이 줄면 함께 줄어 평면으로 모인다
var _r0: PackedFloat32Array = PackedFloat32Array()
var _t: float = 0.0
var _target: Vector3 = Vector3(0.0, 1.8, 0.0)
var _yaw: float = 0.0
var _pitch: float = -8.0
var _dist: float = 7.0


func _ready() -> void:
	for n: Node in $Container/SubViewport/Ruins.get_children():
		_apply_toon(n)
	_apply_toon($Container/SubViewport/Ground)
	for i: int in COUNT:
		_r.append(0.0)
		_a.append(0.0)
		_z.append(0.0)
		_r0.append(1.0)
		_spawn(i, _rng.randf_range(SPAWN_MIN, SPAWN_MAX))
		_r[i] = _rng.randf_range(RING_R + 0.05, _r0[i]) ## 시작부터 고르게 흩어 놓는다
	fx.draw.connect(_draw_particles)


func _spawn(i: int, r: float) -> void:
	_r[i] = r
	_r0[i] = r
	_a[i] = _rng.randf() * TAU
	_z[i] = _rng.randf_range(-1.2, 1.2)


## 원래 재질의 색만 가져와 3단계 셰이더로 바꾼다(main.gd와 같음).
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


## 좌클릭 드래그: 화면 평면으로 이동. 우클릭 드래그: 중심점을 기준으로 회전. 휠: 거리 조절(fire.gd와 같음).
func _input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_dist = clampf(_dist * (0.9 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 2.0, 20.0)
		return
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if mm == null:
		return
	if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
		var k: float = 2.0 * _dist * tan(deg_to_rad(cam.fov) * 0.5) / get_viewport().get_visible_rect().size.y
		_target += (-cam.global_basis.x * mm.relative.x + cam.global_basis.y * mm.relative.y) * k
	elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw -= mm.relative.x * ROTATE_SPEED
		_pitch = clampf(_pitch - mm.relative.y * ROTATE_SPEED, -89.0, 10.0)


func _process(delta: float) -> void:
	_t += delta
	# 04 입자: 포털 평면에서 돌며(가까울수록 빠르게) 안으로 끌려가고, 고리에 닿으면 바깥에서 다시 태어난다
	for i: int in COUNT:
		var r: float = _r[i]
		_a[i] += SPIN / r * delta
		r -= PULL * (1.0 + 2.0 / r) * delta
		if r < RING_R:
			_spawn(i, _rng.randf_range(SPAWN_MIN, SPAWN_MAX))
		else:
			_r[i] = r
	# 포털 빛은 천천히 숨 쉬듯 밝아졌다 어두워진다
	light.light_energy = 3.0 + sin(_t * 2.3) * 0.6 + sin(_t * 5.1) * 0.3
	cam.rotation_degrees = Vector3(_pitch, _yaw, 0.0)
	cam.global_position = _target + cam.global_basis.z * _dist
	fx.queue_redraw()
	_maybe_shot()


## 입자를 3D 위치에서 화면으로 옮겨 1~2픽셀 점으로 찍는다. 고리에 가까울수록 밝다.
func _draw_particles() -> void:
	for i: int in COUNT:
		var k: float = (_r[i] - RING_R) / (_r0[i] - RING_R) ## 1=막 태어남, 0=고리
		var p3: Vector3 = CENTER + Vector3(cos(_a[i]) * _r[i], sin(_a[i]) * _r[i], _z[i] * k)
		if cam.is_position_behind(p3):
			continue
		var p: Vector2 = cam.unproject_position(p3).floor()
		var c: Color = COL_NEAR.lerp(COL_FAR, k)
		c.a *= minf(1.0, (1.0 - k) * 4.0) ## 막 태어난 입자는 서서히 나타난다
		fx.draw_rect(Rect2(p, Vector2.ONE * (2.0 if i % 5 == 0 else 1.0)), c)


## `-- --shot=<경로>`로 띄우면 2초 뒤 화면을 PNG로 저장하고 끈다(확인용).
func _maybe_shot() -> void:
	if _t < 2.0:
		return
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))
			get_tree().quit()
