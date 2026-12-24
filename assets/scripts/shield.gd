extends Node
## 모닥불을 덮은 반구 방어막. 방어막 모양은 shield.gdshader가 그리고, 이 스크립트는 포탄을 쏘아 맞히고 튕기며(03) 카메라를 조작한다.
## fire.tscn과 같이 320×180으로 그려 6배로 키운다(픽셀화).

const TOON: Shader = preload("res://assets/shaders/toon.gdshader")
const RADIUS: float = 2.5 ## 반구 반지름. Dome 메시·셰이더 radius와 같다
const MAX_HITS: int = 8 ## 셰이더 hits 배열 길이
const FIRE_EVERY: float = 0.6 ## 포탄 간격(초)
const FLIGHT: float = 1.1 ## 포탄이 목표까지 걸리는 시간(초)
const GRAVITY: Vector3 = Vector3(0.0, -6.0, 0.0)
const SHELL_R: float = 0.12
const SHELL_LIFE: float = 4.0
const ROTATE_SPEED: float = 0.3 ## 화면 1픽셀당 도

@onready var cam: Camera3D = $Container/SubViewport/Camera3D
@onready var world: Node3D = $Container/SubViewport/World
@onready var dome: MeshInstance3D = $Container/SubViewport/World/Dome

var _mat: ShaderMaterial
var _hits: PackedVector4Array = PackedVector4Array()
var _next_hit: int = 0
var _shell_mesh: SphereMesh = SphereMesh.new()
var _shells: Array[Dictionary] = [] ## {node, vel, age, bounced}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _fire_t: float = 0.0
var _t: float = 0.0
var _target: Vector3 = Vector3(0.0, 1.0, 0.0)
var _yaw: float = 0.0
var _pitch: float = -15.0
var _dist: float = 9.0


func _ready() -> void:
	_mat = dome.mesh.surface_get_material(0) as ShaderMaterial
	for i: int in MAX_HITS:
		_hits.append(Vector4(0.0, 1.0, 0.0, -100.0))
	_mat.set_shader_parameter("hits", _hits)
	_apply_toon($Container/SubViewport/World/Campfire)
	_apply_toon($Container/SubViewport/World/Ground)
	_shell_mesh.radius = SHELL_R
	_shell_mesh.height = SHELL_R * 2.0
	_shell_mesh.radial_segments = 8
	_shell_mesh.rings = 4
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.55, 0.2)
	_shell_mesh.material = m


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
		_dist = clampf(_dist * (0.9 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 3.0, 25.0)
		return
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if mm == null:
		return
	if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
		var k: float = 2.0 * _dist * tan(deg_to_rad(cam.fov) * 0.5) / get_viewport().get_visible_rect().size.y
		_target += (-cam.global_basis.x * mm.relative.x + cam.global_basis.y * mm.relative.y) * k
	elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw -= mm.relative.x * ROTATE_SPEED
		_pitch = clampf(_pitch - mm.relative.y * ROTATE_SPEED, -89.0, 0.0)


func _process(delta: float) -> void:
	_t += delta
	_fire_t -= delta
	if _fire_t <= 0.0:
		_fire_t = FIRE_EVERY
		_fire()
	_move_shells(delta)
	_mat.set_shader_parameter("now", _t)
	cam.rotation_degrees = Vector3(_pitch, _yaw, 0.0)
	cam.global_position = _target + cam.global_basis.z * _dist
	_maybe_shot()


## 둘레 바깥에서 방어막 위 아무 점을 노려 포물선으로 쏜다.
func _fire() -> void:
	var ang: float = _rng.randf() * TAU
	var start: Vector3 = Vector3(cos(ang) * 12.0, _rng.randf_range(1.0, 3.0), sin(ang) * 12.0)
	# 쏜 쪽 반구 면을 노린다(반대편을 노리면 앞면에 먼저 맞는다)
	var aim: Vector3 = Vector3(cos(ang) + _rng.randf_range(-0.6, 0.6), _rng.randf_range(0.2, 1.2), sin(ang) + _rng.randf_range(-0.6, 0.6)).normalized()
	var vel: Vector3 = (aim * RADIUS - start) / FLIGHT - GRAVITY * FLIGHT * 0.5
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = _shell_mesh
	node.position = start
	world.add_child(node)
	_shells.append({"node": node, "vel": vel, "age": 0.0, "bounced": false})


## 포탄을 움직이고, 방어막에 처음 닿으면 물결을 남기고 튕겨 낸다. 땅에 닿거나 오래되면 없앤다.
func _move_shells(delta: float) -> void:
	for s: Dictionary in _shells.duplicate():
		var node: MeshInstance3D = s.node
		var vel: Vector3 = s.vel + GRAVITY * delta
		node.position += vel * delta
		s.age += delta
		var p: Vector3 = node.position
		if not s.bounced and p.y > 0.0 and p.length() < RADIUS + SHELL_R:
			var n: Vector3 = p.normalized()
			node.position = n * (RADIUS + SHELL_R)
			vel = (vel - 2.0 * vel.dot(n) * n) * 0.6 ## 반사, 힘을 잃는다
			s.bounced = true
			_add_hit(n)
		s.vel = vel
		if p.y < SHELL_R or s.age > SHELL_LIFE:
			node.queue_free()
			_shells.erase(s)


## 맞은 방향과 시각을 셰이더 배열의 가장 오래된 칸에 덮어쓴다.
func _add_hit(n: Vector3) -> void:
	_hits[_next_hit] = Vector4(n.x, n.y, n.z, _t)
	_next_hit = (_next_hit + 1) % MAX_HITS
	_mat.set_shader_parameter("hits", _hits)


## `-- --shot=<경로>`로 띄우면 2초 뒤 화면을 PNG로 저장하고 끈다(확인용).
func _maybe_shot() -> void:
	if _t < 2.0:
		return
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))
			get_tree().quit()
