extends Node
## 픽셀 렌더 테스트: 320×180으로 그려 6배로 키우고, 카메라를 픽셀 격자에 맞춘다.

const SCALE: int = 6
const CAM_DIST: float = 40.0
const TOON: Shader = preload("res://assets/shaders/toon.gdshader")

@onready var container: SubViewportContainer = $Container
@onready var cam: Camera3D = $Container/SubViewport/Camera3D

const ROTATE_SPEED: float = 0.3 ## 화면 1픽셀당 도

var _t: float = 0.0
var _target: Vector3 = Vector3(0.0, 17.0, 0.0) ## 카메라가 바라보는 중심점
var _yaw: float = 0.0
var _pitch: float = -10.0


func _ready() -> void:
	cam.rotation_degrees = Vector3(_pitch, _yaw, 0.0)
	_apply_toon($Container/SubViewport/Lighthouse)
	_apply_toon($Container/SubViewport/LighthouseDamaged)
	_apply_toon($Container/SubViewport/Ground)


## 원래 재질의 색만 가져와 3단계 셰이더로 바꾼다.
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


## 좌클릭 드래그: 화면 평면으로 이동. 우클릭 드래그: 중심점을 기준으로 회전.
func _input(event: InputEvent) -> void:
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if mm == null:
		return
	if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
		# 화면 1픽셀 = 저해상도 1/SCALE 칸. 커서를 따라 월드가 움직이도록 반대로 옮긴다.
		var k: float = cam.size / float(cam.get_viewport().size.y) / SCALE
		_target += (-cam.global_basis.x * mm.relative.x + cam.global_basis.y * mm.relative.y) * k
	elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw -= mm.relative.x * ROTATE_SPEED
		_pitch = clampf(_pitch - mm.relative.y * ROTATE_SPEED, -89.0, 0.0)
		cam.rotation_degrees = Vector3(_pitch, _yaw, 0.0)


func _process(delta: float) -> void:
	_t += delta
	var b: Basis = cam.global_basis
	var texel: float = cam.size / float(cam.get_viewport().size.y)
	var local: Vector3 = b.inverse() * _target
	var snapped_local: Vector3 = Vector3(roundf(local.x / texel) * texel, roundf(local.y / texel) * texel, local.z)
	cam.global_position = b * snapped_local + b.z * CAM_DIST
	# 남은 차이(픽셀 단위)는 화면을 밀어서 메운다. 화면 y는 아래가 +다.
	var diff: Vector2 = Vector2(local.x - snapped_local.x, local.y - snapped_local.y) / texel
	container.position = Vector2(-SCALE, -SCALE) + Vector2(-diff.x, diff.y) * SCALE
	_maybe_shot()


## `-- --shot=<경로>`로 띄우면 2초 뒤 화면을 PNG로 저장하고 끈다(확인용).
func _maybe_shot() -> void:
	if _t < 2.0:
		return
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))
			get_tree().quit()
