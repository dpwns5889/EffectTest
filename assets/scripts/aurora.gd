extends Node
## 밤하늘에 커튼처럼 걸린 오로라. 모양과 움직임은 aurora.gdshader가 그리고, 이 스크립트는 카메라 조작만 맡는다.
## fire.tscn과 같이 320×180으로 그려 6배로 키운다(픽셀화).

const ROTATE_SPEED: float = 0.3 ## 화면 1픽셀당 도

@onready var cam: Camera3D = $Container/SubViewport/Camera3D

var _t: float = 0.0
var _target: Vector3 = Vector3(0.0, 6.0, 0.0)
var _yaw: float = 0.0
var _pitch: float = 15.0
var _dist: float = 18.0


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
		_pitch = clampf(_pitch - mm.relative.y * ROTATE_SPEED, -89.0, 40.0)


func _process(delta: float) -> void:
	_t += delta
	cam.rotation_degrees = Vector3(_pitch, _yaw, 0.0)
	cam.global_position = _target + cam.global_basis.z * _dist
	cam.global_position.y = maxf(cam.global_position.y, 0.5) # 올려다볼 때 땅 밑으로 내려가지 않게
	_maybe_shot()


## `-- --shot=<경로>`로 띄우면 2초 뒤 화면을 PNG로 저장하고 끈다(확인용).
func _maybe_shot() -> void:
	if _t < 2.0:
		return
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))
			get_tree().quit()
