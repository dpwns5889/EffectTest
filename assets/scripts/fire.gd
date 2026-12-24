extends Node
## 3D 모닥불 위에 2D 원 입자 불을 겹치고, 320×180으로 그려 6배로 키운다(픽셀화). 불 세기(노이즈)를 따라 3D 불빛을 깜빡이고 불똥 속도를 바꾼다.

const TOON: Shader = preload("res://assets/shaders/toon.gdshader")
const FIRE_POINT: Vector3 = Vector3(0.0, 0.35, 0.0) ## 장작 위 불이 피어나는 지점

@onready var cam: Camera3D = $Container/SubViewport/Camera3D
@onready var light: OmniLight3D = $Container/SubViewport/FireLight
@onready var fx: Node2D = $Container/SubViewport/Fx
@onready var flame: CPUParticles2D = $Container/SubViewport/Fx/Flame
@onready var sparks: CPUParticles2D = $Container/SubViewport/Fx/Sparks

var _noise: FastNoiseLite = FastNoiseLite.new()
var _t: float = 0.0
var _base: Vector3

const CAM_DIST: float = 3.8 ## 시작 거리. 이 거리에서 2D 불이 원래 크기다
const FX_SCALE: float = 1.0 / 6.0 ## 2D 불을 저해상도 화면에 맞춘 배율
## 불이 생기는 사다리꼴(Fx 좌표, 화면 아래가 +y): 아래 변이 넓고 위 변이 좁다
const TRAP_BOTTOM_W: float = 160.0
const TRAP_TOP_W: float = 70.0
const TRAP_TOP_Y: float = -10.0
const TRAP_BOTTOM_Y: float = 30.0
const APEX_Y: float = -110.0 ## 불길이 모이는 꼭짓점. 입자는 여기로 끌려가며(radial_accel < 0) 삼각형이 된다
const ROTATE_SPEED: float = 0.3 ## 화면 1픽셀당 도
var _target: Vector3 = Vector3(0.0, 0.3, 0.0) ## 카메라가 바라보는 중심점
var _yaw: float = 0.0
var _pitch: float = -20.0
var _dist: float = CAM_DIST


## 좌클릭 드래그: 화면 평면으로 이동. 우클릭 드래그: 중심점을 기준으로 회전. 휠: 거리 조절.
func _input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_dist = clampf(_dist * (0.9 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 1.5, 15.0)
		return
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if mm == null:
		return
	if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
		# 원근 카메라: 중심점 거리에서 화면 1픽셀이 차지하는 월드 길이. 커서를 따라 월드가 움직이도록 반대로 옮긴다.
		var k: float = 2.0 * _dist * tan(deg_to_rad(cam.fov) * 0.5) / get_viewport().get_visible_rect().size.y
		_target += (-cam.global_basis.x * mm.relative.x + cam.global_basis.y * mm.relative.y) * k
	elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw -= mm.relative.x * ROTATE_SPEED
		_pitch = clampf(_pitch - mm.relative.y * ROTATE_SPEED, -89.0, 0.0)


func _ready() -> void:
	_noise.frequency = 0.02
	_base = light.position
	# 끌어당기는 중심은 Flame 노드 위치라, 노드를 꼭짓점으로 올리고 생성 점은 그만큼 내린다
	flame.position.y = APEX_Y
	var pts: PackedVector2Array = _trapezoid_points(600, RandomNumberGenerator.new())
	for i: int in pts.size():
		pts[i].y -= APEX_Y
	flame.emission_points = pts
	flame.emission_shape = CPUParticles2D.EMISSION_SHAPE_POINTS
	_apply_toon($Container/SubViewport/Campfire)
	_apply_toon($Container/SubViewport/Ground)


## 사다리꼴 안에 고르게 점을 뿌린다(위아래 비율을 너비에 맞춰 뽑아 아래쪽이 더 촘촘하지 않게 한다).
func _trapezoid_points(count: int, rng: RandomNumberGenerator) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	while pts.size() < count:
		var t: float = rng.randf() ## 0=위 변, 1=아래 변
		var w: float = lerpf(TRAP_TOP_W, TRAP_BOTTOM_W, t)
		if rng.randf() * TRAP_BOTTOM_W > w:
			continue
		pts.append(Vector2(rng.randf_range(-0.5, 0.5) * w, lerpf(TRAP_TOP_Y, TRAP_BOTTOM_Y, t)))
	assert(pts.size() == count)
	return pts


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


func _process(delta: float) -> void:
	_t += delta
	var n: float = (_noise.get_noise_1d(_t * 300.0) + 1.0) * 0.5 ## 불 세기 0~1
	light.light_energy = 1.0 + n * 2.0
	light.position = _base + Vector3(_noise.get_noise_1d(_t * 300.0 + 99.0), 0.0, _noise.get_noise_1d(_t * 300.0 + 199.0)) * 0.08
	sparks.speed_scale = 0.6 + n
	cam.rotation_degrees = Vector3(_pitch, _yaw, 0.0)
	cam.global_position = _target + cam.global_basis.z * _dist
	# 2D 불은 원근이 없으니 카메라에서 불까지의 깊이에 반비례해 키우고 줄인다
	var depth: float = -(cam.global_transform.affine_inverse() * FIRE_POINT).z
	fx.scale = Vector2.ONE * FX_SCALE * CAM_DIST / maxf(depth, 0.1)
	fx.position = cam.unproject_position(FIRE_POINT)
	_maybe_shot()


## `-- --shot=<경로>`로 띄우면 2초 뒤 화면을 PNG로 저장하고 끈다(확인용).
func _maybe_shot() -> void:
	if _t < 2.0:
		return
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))
			get_tree().quit()
