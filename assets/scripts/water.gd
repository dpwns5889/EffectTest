extends Node
## 2D 물 셰이더 테스트. 화면 전체 ColorRect에 water.gdshader를 그린다.

var _t: float = 0.0


func _process(delta: float) -> void:
	_t += delta
	_maybe_shot()


## `-- --shot=<경로>`로 띄우면 2초 뒤 화면을 PNG로 저장하고 끈다(확인용).
func _maybe_shot() -> void:
	if _t < 2.0:
		return
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))
			get_tree().quit()
