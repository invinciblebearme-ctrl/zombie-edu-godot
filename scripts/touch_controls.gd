class_name TouchControls
extends Control
## 휴대폰·태블릿용 터치 조작
## - 화면 왼쪽을 누르고 끌면 그 자리에 나타나는 조이스틱으로 이동
## - 나머지 화면을 톡 누르면 그곳(좀비)을 향해 발사
## - 오른쪽 아래 '장전', 오른쪽 위 '멈춤' 버튼

signal shoot(pos: Vector2)
signal reload_pressed
signal pause_pressed

const STICK_RADIUS := 90.0
const LEFT_ZONE := 0.42   # 화면 너비 중 조이스틱을 쓰는 왼쪽 비율

var active := false:
	set(v):
		if active != v and not v:
			_release_stick()
		active = v
		queue_redraw()
var move := Vector2.ZERO
var font: Font

var _stick_id := -1
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _reload_flash := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _reload_center() -> Vector2:
	return Vector2(size.x - 92, size.y - 170)


func _pause_center() -> Vector2:
	return Vector2(size.x - 56, 56)


func _input(event: InputEvent) -> void:
	if not visible or not active:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			var p: Vector2 = event.position
			if p.distance_to(_pause_center()) < 48:
				pause_pressed.emit()
			elif p.distance_to(_reload_center()) < 62:
				_reload_flash = 0.25
				reload_pressed.emit()
			elif p.x < size.x * LEFT_ZONE and _stick_id == -1:
				_stick_id = event.index
				_stick_origin = p
				_stick_pos = p
				move = Vector2.ZERO
			else:
				shoot.emit(p)
			get_viewport().set_input_as_handled()
			queue_redraw()
		elif event.index == _stick_id:
			_release_stick()
	elif event is InputEventScreenDrag and event.index == _stick_id:
		_stick_pos = event.position
		var d: Vector2 = _stick_pos - _stick_origin
		if d.length() > STICK_RADIUS:
			# 손가락이 멀리 가면 조이스틱 중심이 따라온다
			_stick_origin = _stick_pos - d.normalized() * STICK_RADIUS
			d = _stick_pos - _stick_origin
		move = d / STICK_RADIUS
		if move.length() < 0.15:
			move = Vector2.ZERO
		get_viewport().set_input_as_handled()
		queue_redraw()


func _release_stick() -> void:
	_stick_id = -1
	move = Vector2.ZERO
	queue_redraw()


func _process(delta: float) -> void:
	if _reload_flash > 0:
		_reload_flash = maxf(0, _reload_flash - delta)
		queue_redraw()


func _draw() -> void:
	if not active:
		return
	var white := Color(1, 1, 1, 0.85)
	# 조이스틱: 누르고 있지 않을 때는 자리 안내만 흐리게
	var base := _stick_origin if _stick_id != -1 else Vector2(150, size.y - 190)
	var knob := _stick_pos if _stick_id != -1 else base
	var a := 0.35 if _stick_id != -1 else 0.15
	draw_circle(base, STICK_RADIUS, Color(0, 0, 0, a))
	draw_arc(base, STICK_RADIUS, 0, TAU, 48, Color(1, 1, 1, a + 0.15), 3, true)
	draw_circle(knob, 38, Color(1, 1, 1, 0.55 if _stick_id != -1 else 0.25))
	if _stick_id == -1 and font:
		_text("이동", base + Vector2(0, 8), 24, Color(1, 1, 1, 0.6))

	var rc := _reload_center()
	draw_circle(rc, 58, Color(0.95, 0.65, 0.2, 0.75 if _reload_flash > 0 else 0.45))
	draw_arc(rc, 58, 0, TAU, 48, white, 3, true)
	if font:
		_text("장전", rc + Vector2(0, 9), 28, Color.WHITE)

	var pc := _pause_center()
	draw_circle(pc, 34, Color(0, 0, 0, 0.45))
	draw_arc(pc, 34, 0, TAU, 40, white, 2.5, true)
	draw_rect(Rect2(pc + Vector2(-11, -12), Vector2(7, 24)), Color.WHITE)
	draw_rect(Rect2(pc + Vector2(4, -12), Vector2(7, 24)), Color.WHITE)


func _text(t: String, center: Vector2, fs: int, c: Color) -> void:
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string_outline(font, center - Vector2(w / 2, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.6))
	draw_string(font, center - Vector2(w / 2, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)
