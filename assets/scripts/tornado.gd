extends Node
## 들판의 회오리. 몸통과 먼지 고리는 tornado.gdshader가 그리고, 이 스크립트는 셰이더 시계와 건초·판자 파편(04), 카메라 조작을 맡는다.
## fire.tscn과 같이 320×180으로 그려 6배로 키운다(픽셀화).

const TOON: Shader = preload("res://assets/shaders/toon.gdshader")
const HEIGHT: float = 5.0 ## 몸통 높이. 셰이더 height와 같다
const R_BOTTOM: float = 0.3
const R_TOP: float = 2.2
const FLARE: float = 1.6
const SWAY_AMP: float = 0.9
const DEBRIS: int = 36
const RISE_TOP: float = 3.6 ## 파편이 이 높이까지 오르면 바닥에서 다시 시작한다
const ROTATE_SPEED: float = 0.3 ## 화면 1픽셀당 도

@onready var cam: Camera3D = $Container/SubViewport/Camera3D
@onready var body: MeshInstance3D = $Container/SubViewport/Tornado/Body
@onready var dust: MeshInstance3D = $Container/SubViewport/Tornado/Dust
@onready var tornado: Node3D = $Container/SubViewport/Tornado

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _debris: Array[Dictionary] = [] ## {node, h, a, w, rise, off, tumble}
var _t: float = 0.0
var _target: Vector3 = Vector3(0.0, 2.2, 0.0)
var _yaw: float = 0.0
var _pitch: float = -8.0
var _dist: float = 11.0


func _ready() -> void:
	_apply_toon($Container/SubViewport/Ground)
	for n: Node in $Container/SubViewport/Props.get_children():
		_apply_toon(n)
	var hay: BoxMesh = BoxMesh.new()
	hay.size = Vector3(0.16, 0.1, 0.12)
	var plank: BoxMesh = BoxMesh.new()
	plank.size = Vector3(0.55, 0.05, 0.14)
	for i: int in DEBRIS:
		var is_plank: bool = i % 3 == 0
		var node: MeshInstance3D = MeshInstance3D.new()
		node.mesh = plank if is_plank else hay
		node.material_override = _toon(Color(0.55, 0.38, 0.22) if is_plank else Color(0.9, 0.78, 0.35))
		tornado.add_child(node)
		_debris.append({
			"node": node, "h": _rng.randf() * RISE_TOP, "a": _rng.randf() * TAU,
			"w": _rng.randf_range(2.5, 4.0), "rise": _rng.randf_range(0.5, 1.0),
			"off": _rng.randf_range(0.2, 0.6), "tumble": Vector3(_rng.randf(), _rng.randf(), _rng.randf()) * 6.0,
		})


func _toon(c: Color) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = TOON
	mat.set_shader_parameter("albedo", c)
	return mat


## 원래 재질의 색만 가져와 3단계 셰이더로 바꾼다(main.gd와 같음).
func _apply_toon(n: Node) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n
		for i: int in mi.mesh.get_surface_count():
			var src: BaseMaterial3D = mi.mesh.surface_get_material(i) as BaseMaterial3D
			mi.set_surface_override_material(i, _toon(src.albedo_color if src else Color.WHITE))
	for c: Node in n.get_children():
		_apply_toon(c)


## 셰이더 sway()와 같은 식. 높이 h에서 몸통 중심이 밀린 거리(03).
func _sway(h: float) -> Vector2:
	return Vector2(sin(_t * 1.3 - h * 1.2), sin(_t * 0.9 - h * 1.0 + 1.7)) * SWAY_AMP * (h / HEIGHT)


## 셰이더 vertex()와 같은 식. 높이 h에서 몸통 반지름(01).
func _radius(h: float) -> float:
	return lerpf(R_BOTTOM, R_TOP, pow(h / HEIGHT, FLARE))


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
		_pitch = clampf(_pitch - mm.relative.y * ROTATE_SPEED, -89.0, 10.0)


func _process(delta: float) -> void:
	_t += delta
	for m: MeshInstance3D in [body, dust]:
		(m.mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter("now", _t)
	# 04 파편: 몸통 바깥을 돌며 감아 오른다. 높이마다 몸통과 같이 휘고, 위로 갈수록 멀리 돈다.
	for d: Dictionary in _debris:
		d.h += d.rise * delta
		if d.h > RISE_TOP:
			d.h = 0.0
		var h: float = d.h
		d.a += d.w * delta / (0.6 + h * 0.3) ## 아래(좁은 곳)일수록 빨리 돈다
		var r: float = _radius(h) + d.off
		var c: Vector2 = _sway(h)
		var node: MeshInstance3D = d.node
		node.position = Vector3(c.x + cos(d.a) * r, h, c.y + sin(d.a) * r)
		node.rotation += (d.tumble as Vector3) * delta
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
