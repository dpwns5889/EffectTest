extends Node
## 굽이치는 강 테스트. 강줄기 곡선에서 칸마다 흐름 방향을 구해 셰이더에 넘기고, 같은 흐름으로 잎을 띄운다.
## 좌표 단위는 모두 화면 픽셀(1920×1080)이다.

const SIZE: Vector2 = Vector2(1920.0, 1080.0)
const GRID: Vector2i = Vector2i(192, 108)  # 흐름 칸 수(한 칸 = 10픽셀)
const SPEED: float = 120.0  # 강 한가운데 유속(픽셀/초)
const TAIL: float = 260.0  # 바위 뒤 거품 꼬리 길이
const LEAF_GAP: float = 12.0  # 물길이 바위를 비켜 가는 여유(잎이 바위에 얹히지 않게)
const LEAF_COUNT: int = 16
const LEAF_COLORS: Array[Color] = [Color(0.93, 0.45, 0.16), Color(0.96, 0.72, 0.2), Color(0.8, 0.25, 0.16)]
# 강줄기가 지나는 점. 손잡이가 가로라서 점마다 굽이의 꼭대기나 바닥이 된다.
const BENDS: Array[Vector2] = [Vector2(-220, 760), Vector2(330, 270), Vector2(790, 800),
		Vector2(1250, 270), Vector2(1690, 800), Vector2(2200, 300)]
const HANDLE: Vector2 = Vector2(265, 0)  # 짧으면 굽이가 급해져 안쪽 물가가 뾰족해진다
# 바위: x = 강줄기를 따라 잰 위치(0~1), y = 가운데에서 옆으로(-1~1, 물가가 ±1), z = 반지름
const ROCKS: Array[Vector3] = [Vector3(0.23, 0.1, 34), Vector3(0.43, -0.4, 26), Vector3(0.56, 0.3, 38), Vector3(0.79, -0.2, 30)]

var _t: float = 0.0
var _river: Curve2D = Curve2D.new()
var _rocks: Array[Vector3] = []  # xy = 화면 위치, z = 반지름
var _leaves: Array[Polygon2D] = []


func _ready() -> void:
	_river.bake_interval = 10.0
	for b: Vector2 in BENDS:
		_river.add_point(b, -HANDLE, HANDLE)
	for r: Vector3 in ROCKS:
		var pos: Vector2 = _at(r.x * _river.get_baked_length(), r.y)
		_rocks.append(Vector3(pos.x, pos.y, r.z))
	var mat: ShaderMaterial = ($Water as ColorRect).material
	mat.set_shader_parameter("flow_map", _bake_flow())
	mat.set_shader_parameter("rocks", PackedVector3Array(_rocks))
	for i: int in LEAF_COUNT:
		_add_leaf(i)


func _process(delta: float) -> void:
	_t += delta
	for leaf: Polygon2D in _leaves:
		var v: Vector2 = _flow(leaf.position, _channel(leaf.position))
		leaf.position += v * delta
		leaf.rotation = v.angle() + 0.5 * sin(_t * 1.3 + leaf.get_index() * 2.0)
		if leaf.position.x > SIZE.x + 40.0:
			leaf.position = _at(0.0, randf_range(-0.7, 0.7))
	_maybe_shot()


## 강줄기를 따라 o만큼 간 곳의 진행 방향.
func _tangent(o: float) -> Vector2:
	return (_river.sample_baked(o + 6.0) - _river.sample_baked(o - 6.0)).normalized()


## 강 폭의 절반. 일정하면 리본처럼 보여서 천천히 넓어졌다 좁아지게 한다.
func _half_width(o: float) -> float:
	return 118.0 + 20.0 * sin(o * 0.006)


## 강줄기 위치 o, 옆 위치 q(-1~1)의 화면 좌표.
func _at(o: float, q: float) -> Vector2:
	return _river.sample_baked(o) + _tangent(o).orthogonal() * q * _half_width(o)


## 화면 좌표를 강 기준으로: x = 강줄기를 따라 잰 거리, y = 옆 위치(±1이 물가), z = 폭의 절반.
func _channel(p: Vector2) -> Vector3:
	var o: float = _river.get_closest_offset(p)
	var w: float = _half_width(o)
	return Vector3(o, (p - _river.sample_baked(o)).dot(_tangent(o).orthogonal()) / w, w)


## 그 자리의 물살(픽셀/초). 셰이더에 넘기는 칸과 잎이 함께 쓴다.
func _flow(p: Vector2, ch: Vector3) -> Vector2:
	var q: float = clampf(ch.y, -1.0, 1.0)
	var t: Vector2 = _tangent(ch.x)
	# 폭이 변하는 만큼 옆으로도 흘러야 물가와 나란해진다
	var spread: float = q * (_half_width(ch.x + 5.0) - _half_width(ch.x - 5.0)) / 10.0
	var v: Vector2 = (t + t.orthogonal() * spread) * SPEED * (1.0 - 0.6 * q * q)  # 물가는 느리게
	var bank: float = clampf((1.0 - absf(q)) * ch.z / 70.0, 0.0, 1.0)  # 바위에 밀린 물이 뭍으로 가지 않게
	var out: Vector2 = v
	for r: Vector3 in _rocks:
		# 원기둥을 비켜 가는 흐름: 바위 표면에서 안쪽으로 드는 성분이 0이 된다
		var d: Vector2 = p - Vector2(r.x, r.y)
		var radius: float = r.z + LEAF_GAP
		var n: Vector2 = d.normalized()
		out -= (2.0 * v.dot(n) * n - v) * bank * radius * radius / maxf(d.length_squared(), radius * radius)
	return out


## 칸마다 흐름(RG), 물가까지 거리(B, 물이 +), 바위 뒤 꼬리 세기(A)를 구워 텍스처로 만든다.
func _bake_flow() -> ImageTexture:
	var img: Image = Image.create_empty(GRID.x, GRID.y, false, Image.FORMAT_RGBAH)
	var length: float = _river.get_baked_length()
	for y: int in GRID.y:
		for x: int in GRID.x:
			var p: Vector2 = (Vector2(x, y) + Vector2(0.5, 0.5)) * SIZE / Vector2(GRID)
			var ch: Vector3 = _channel(p)
			var v: Vector2 = _flow(p, ch)
			var tail: float = 0.0
			for r: Vector3 in ROCKS:
				var along: float = (ch.x - r.x * length) / TAIL
				if along > 0.0 and along < 1.0:
					var side: float = absf(ch.y - r.y) * ch.z / r.z
					tail = maxf(tail, (1.0 - along) * (1.0 - smoothstep(0.4, 1.2, side)))
			img.set_pixel(x, y, Color(v.x, v.y, (1.0 - absf(ch.y)) * ch.z, tail))
	return ImageTexture.create_from_image(img)


func _add_leaf(i: int) -> void:
	var leaf: Polygon2D = Polygon2D.new()
	leaf.polygon = PackedVector2Array([Vector2(-17, 0), Vector2(-9, -6), Vector2(1, -8), Vector2(10, -5),
			Vector2(18, 0), Vector2(10, 5), Vector2(1, 8), Vector2(-9, 6)])
	leaf.color = LEAF_COLORS[i % LEAF_COLORS.size()]
	leaf.scale = Vector2.ONE * randf_range(0.8, 1.2)
	leaf.position = _at((i + randf()) / LEAF_COUNT * _river.get_baked_length(), randf_range(-0.7, 0.7))
	while _on_rock(leaf.position):
		leaf.position = _at((i + randf()) / LEAF_COUNT * _river.get_baked_length(), randf_range(-0.7, 0.7))
	var vein: Line2D = Line2D.new()
	vein.points = PackedVector2Array([Vector2(-24, 0), Vector2(12, 0)])
	vein.width = 2.0
	vein.default_color = leaf.color.darkened(0.4)
	leaf.add_child(vein)
	add_child(leaf)
	_leaves.append(leaf)


func _on_rock(p: Vector2) -> bool:
	return _rocks.any(func(r: Vector3) -> bool: return p.distance_to(Vector2(r.x, r.y)) < r.z + LEAF_GAP)


## `-- --shot=<경로>`로 띄우면 2초 뒤 화면을 PNG로 저장하고 끈다(확인용).
func _maybe_shot() -> void:
	if _t < 2.0:
		return
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))
			get_tree().quit()
