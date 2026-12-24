extends Node
## 메아리 탐지. 탐지기의 파면이 대상을 밝히고, 대상 둘레에 작은 파문이 잠깐 퍼진다.
## 빛은 모두 echo.gdshader가 그리고, 이 스크립트는 시계와 대상 위치를 넘기고 카메라를 조작한다.
## fire.tscn과 같이 320×180으로 그려 6배로 키운다(픽셀화).

const MAX_TARGETS: int = 8 ## 셰이더 targets 배열 길이
const ROTATE_SPEED: float = 0.3 ## 화면 1픽셀당 도

@onready var cam: Camera3D = $Container/SubViewport/Camera3D
@onready var targets: Node3D = $Container/SubViewport/World/Targets
@onready var ground: MeshInstance3D = $Container/SubViewport/World/Ground

var _mat: ShaderMaterial
var _t: float = 0.0
var _target: Vector3 = Vector3(0.0, 0.0, -1.0)
var _yaw: float = 0.0
var _pitch: float = -35.0
var _dist: float = 19.0


func _ready() -> void:
	assert(targets.get_child_count() <= MAX_TARGETS, "대상이 셰이더 배열보다 많다")
	_mat = ground.material_overlay as ShaderMaterial # 땅과 모든 대상이 함께 쓰는 재질
	var points: PackedVector3Array = PackedVector3Array()
	for n: Node3D in targets.get_children():
		points.append(n.global_position)
	_mat.set_shader_parameter("targets", points)
	_mat.set_shader_parameter("target_count", points.size())


## 좌클릭 드래그: 화면 평면으로 이동. 우클릭 드래그: 중심점을 기준으로 회전. 휠: 거리 조절(fire.gd와 같음).
func _input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_dist = clampf(_dist * (0.9 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 3.0, 30.0)
		return
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if mm == null:
		return
	if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
		var k: float = 2.0 * _dist * tan(deg_to_rad(cam.fov) * 0.5) / get_viewport().get_visible_rect().size.y
		_target += (-cam.global_basis.x * mm.relative.x + cam.global_basis.y * mm.relative.y) * k
	elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw -= mm.relative.x * ROTATE_SPEED
		_pitch = clampf(_pitch - mm.relative.y * ROTATE_SPEED, -89.0, -5.0)


func _process(delta: float) -> void:
	_t += delta
	_mat.set_shader_parameter("now", _t)
	cam.rotation_degrees = Vector3(_pitch, _yaw, 0.0)
	cam.global_position = _target + cam.global_basis.z * _dist
	_maybe_shot()


## `-- --shot=<경로>`로 띄우면 2초 뒤 화면을 PNG로 저장하고 끈다(확인용).
func _maybe_shot() -> void:
	if _t < 2.0:
		return
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))
			get_tree().quit()
