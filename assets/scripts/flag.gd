extends Node
## 기둥에 매달려 바람에 흔들리는 깃발. 천을 점 격자로 나누고(01), 기둥 쪽 한 줄을 고정하고(02),
## 점마다 시점이 다른 바람으로 밀고(03), 이웃 점 사이 간격을 처음 길이로 맞춘다(04).
## fire.tscn과 같이 320×180으로 그려 6배로 키운다(픽셀화).

const COLS: int = 25 ## 가로 점 수
const ROWS: int = 15 ## 세로 점 수
const GAP: float = 0.125 ## 이웃 점 사이의 처음 길이. 깃발은 3.0×1.75
const GRAVITY: float = 3.0
const WIND: float = 12.0 ## 기둥에서 바깥(+x)으로 미는 세기
const GUST: float = 30.0 ## 앞뒤(z)로 흔드는 세기
const WAVE_SPEED: float = 7.0 ## 흔들림 빠르기(rad/초)
const WAVE_DELAY: float = 3.6 ## 기둥에서 1만큼 멀어질 때 늦어지는 위상(rad)
const WAVE_SLANT: float = 0.9 ## 아래로 1만큼 내려갈 때 늦어지는 위상(rad)
const DAMP: float = 0.98 ## 한 단계마다 남는 속도
const SOLVE: int = 8 ## 간격 맞추기 반복 수
const ROTATE_SPEED: float = 0.3 ## 화면 1픽셀당 도

@onready var cam: Camera3D = $Container/SubViewport/Camera3D
@onready var flag: MeshInstance3D = $Container/SubViewport/World/Flag

var _pos: PackedVector3Array = PackedVector3Array()
var _prev: PackedVector3Array = PackedVector3Array()
var _links: Array[Vector2i] = [] ## 이어진 두 점의 번호
var _rest: PackedFloat32Array = PackedFloat32Array() ## 이어진 두 점의 처음 길이
var _index: PackedInt32Array = PackedInt32Array()
var _mesh: ArrayMesh = ArrayMesh.new()
var _wind_t: float = 0.0
var _t: float = 0.0
var _target: Vector3 = Vector3(0.0, 2.35, 0.0)
var _yaw: float = 0.0
var _pitch: float = -6.0
var _dist: float = 5.6


func _ready() -> void:
	_build_cloth()
	flag.mesh = _mesh
	_update_mesh()


## 01 천을 점 격자로 나누고 오른쪽·아래·대각선 이웃과 잇는다. 삼각형은 앞면과 뒷면을 따로 만든다.
func _build_cloth() -> void:
	var back: int = COLS * ROWS ## 뒷면 정점은 앞면 정점 뒤에 이어 붙인다
	for y: int in ROWS:
		for x: int in COLS:
			var i: int = y * COLS + x
			_pos.append(Vector3(x, -y, 0.0) * GAP)
			if x + 1 < COLS:
				_links.append(Vector2i(i, i + 1))
			if y + 1 < ROWS:
				_links.append(Vector2i(i, i + COLS))
			if x + 1 < COLS and y + 1 < ROWS:
				_links.append(Vector2i(i, i + COLS + 1)) ## 대각선이 없으면 격자가 기울어 깃발이 처진다
				_links.append(Vector2i(i + 1, i + COLS))
				for tri: Vector3i in [Vector3i(i, i + 1, i + COLS), Vector3i(i + 1, i + COLS + 1, i + COLS)]:
					_index.append_array([tri.x, tri.y, tri.z, back + tri.x, back + tri.z, back + tri.y])
	for l: Vector2i in _links:
		_rest.append(_pos[l.x].distance_to(_pos[l.y]))
	_prev = _pos.duplicate()


func _physics_process(delta: float) -> void:
	_wind_t += delta
	_push(delta)
	for n: int in SOLVE:
		_keep_gaps()
	_update_mesh()


## 02·03 기둥 쪽 줄(x = 0)은 두고, 나머지 점을 바람과 중력으로 민다. 기둥에서 멀수록 바람이 늦게 닿아 파동이 지나간다.
func _push(delta: float) -> void:
	for y: int in ROWS:
		for x: int in range(1, COLS):
			var i: int = y * COLS + x
			var phase: float = _wind_t * WAVE_SPEED - (x * WAVE_DELAY + y * WAVE_SLANT) * GAP
			var acc: Vector3 = Vector3(WIND, -GRAVITY, sin(phase) * GUST)
			var p: Vector3 = _pos[i]
			_pos[i] = p + (p - _prev[i]) * DAMP + acc * delta * delta
			_prev[i] = p


## 04 이어진 두 점을 당기거나 벌려 처음 길이로 되돌린다. 고정된 점은 두고 상대만 옮긴다.
func _keep_gaps() -> void:
	for k: int in _links.size():
		var l: Vector2i = _links[k]
		var d: Vector3 = _pos[l.y] - _pos[l.x]
		var fix: Vector3 = d * (1.0 - _rest[k] / maxf(d.length(), 0.0001))
		var a_pinned: bool = l.x % COLS == 0
		var b_pinned: bool = l.y % COLS == 0
		if not a_pinned:
			_pos[l.x] += fix if b_pinned else fix * 0.5
		if not b_pinned:
			_pos[l.y] -= fix if a_pinned else fix * 0.5


func _update_mesh() -> void:
	var front: PackedVector3Array = PackedVector3Array()
	var back: PackedVector3Array = PackedVector3Array()
	for y: int in ROWS:
		for x: int in COLS:
			var across: Vector3 = _pos[y * COLS + mini(x + 1, COLS - 1)] - _pos[y * COLS + maxi(x - 1, 0)]
			var down: Vector3 = _pos[mini(y + 1, ROWS - 1) * COLS + x] - _pos[maxi(y - 1, 0) * COLS + x]
			var n: Vector3 = down.cross(across).normalized()
			front.append(n)
			back.append(-n)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _pos + _pos
	arrays[Mesh.ARRAY_NORMAL] = front + back
	arrays[Mesh.ARRAY_INDEX] = _index
	_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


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
		_pitch = clampf(_pitch - mm.relative.y * ROTATE_SPEED, -89.0, 10.0)


func _process(delta: float) -> void:
	_t += delta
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
