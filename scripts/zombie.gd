class_name Zombie
extends CharacterBody3D
## 답을 머리 위에 달고 플레이어에게 걸어오는 좀비.
## 정답 좀비를 맞히면 치료되고, 오답 좀비를 맞히면 잠깐 밀려날 뿐이다.
## 겉모습과 동작은 테마의 괴물 GLB, 속도·맞힐 횟수·피해·글자 높이는 zombie-edu 프리팹(ZombieLook) 값 (data/themes.json)

signal touched_player(zombie: Zombie)

const MAX_PLAYBACK := 2.2
const BASE_SPEED := 0.9

var answer := ""
var correct := false
var kind: Dictionary
var hits_left := 1
var speed_bonus := 0.0
var target: Node3D
var font: Font

var state := "walk" # walk | cured | gone
var speed := 1.5
var _label: Label3D
var _anim: AnimationPlayer
var _model: Node3D
var _knock := Vector3.ZERO
var _attack_cd := 0.0
var _action_t := 0.0
var _flash_mats: Array[StandardMaterial3D] = []
var _flash := 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 2 | 4
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 1.7
	shape.shape = cap
	shape.position.y = 0.85
	add_child(shape)

	_model = load(kind.file).instantiate()
	hits_left = int(kind.hits)
	add_child(_model)
	# 맞았을 때 붉게 번쩍이도록 재질을 이 좀비만의 복사본으로 바꾼다
	for m in _model.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		for i in mi.get_surface_override_material_count():
			var src := mi.get_active_material(i) as StandardMaterial3D
			if src:
				var copy: StandardMaterial3D = src.duplicate()
				mi.set_surface_override_material(i, copy)
				_flash_mats.append(copy)
	_anim = _model.find_child("AnimationPlayer", true, false)
	for clip in [kind.idle, kind.move]:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	# 동작이 빨리 돌아 어색해지지 않게 이동 속도를 발 속도에 맞춘다 (ZombieLook.MaxMoveSpeed)
	speed = minf((BASE_SPEED + speed_bonus) * kind.speed, kind.anim * MAX_PLAYBACK)
	speed = maxf(speed, 0.3)
	_anim.play(kind.move)
	_anim.speed_scale = speed / kind.anim
	_anim.seek(randf() * _anim.current_animation_length, true)

	_label = Label3D.new()
	_label.text = answer + ("  " + "●".repeat(hits_left) if hits_left > 1 else "")
	_label.font = font
	_label.font_size = 64
	_label.pixel_size = 0.012
	_label.outline_size = 18
	_label.outline_modulate = Color(0.05, 0.05, 0.08)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.position.y = kind.label + 0.25
	add_child(_label)


func _physics_process(delta: float) -> void:
	_attack_cd = maxf(0.0, _attack_cd - delta)
	_action_t = maxf(0.0, _action_t - delta)
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		var k := _flash / 0.25
		for m in _flash_mats:
			m.emission_enabled = k > 0.0
			m.emission = Color(1, 0.25, 0.2) * k
	if state != "walk" or target == null:
		return
	var to := target.global_position - global_position
	to.y = 0
	var dist := to.length()
	var dir := to / maxf(dist, 0.001)
	if dist > 0.01:
		look_at(global_position + dir, Vector3.UP, true)
	var v := dir * speed if dist > 0.95 and _action_t <= 0 else Vector3.ZERO
	v += _knock
	_knock = _knock.move_toward(Vector3.ZERO, 14.0 * delta)
	velocity = Vector3(v.x, velocity.y - 20.0 * delta, v.z)
	move_and_slide()
	if is_on_floor():
		velocity.y = 0
	if _action_t <= 0 and _anim.current_animation != kind.move:
		_anim.play(kind.move, 0.15)
		_anim.speed_scale = speed / kind.anim
	if dist < 1.1 and _attack_cd <= 0.0:
		_attack_cd = 1.0
		_play_once(kind.attack)
		touched_player.emit(self)


func _play_once(clip: String, rate := 1.0) -> void:
	if not _anim.has_animation(clip):
		return
	_anim.play(clip, 0.08)
	_anim.speed_scale = rate
	_action_t = _anim.get_animation(clip).length / rate


## 오답 좀비를 맞혔을 때: 뒤로 밀리고 붉게 번쩍이며 움찔한다
func hit_wrong(from_dir: Vector3) -> void:
	_knock = from_dir.normalized() * 5.0
	_flash = 0.25
	_play_once(kind.hit, 1.3)


## 여러 번 맞혀야 하는 정답 좀비(덩치·뒤뚱뒤뚱 등): 다 맞혔으면 true
func hit_correct(from_dir: Vector3) -> bool:
	hits_left -= 1
	if hits_left > 0:
		_knock = from_dir.normalized() * 3.0
		_flash = 0.25
		_play_once(kind.hit, 1.3)
		_label.text = answer + "  " + "●".repeat(hits_left)
		return false
	return true


## 정답 좀비를 맞혔을 때: 쓰러진 뒤 빛나며 사라진다
func cure() -> void:
	state = "cured"
	collision_layer = 0
	collision_mask = 1
	velocity = Vector3.ZERO
	_label.modulate = Color(0.55, 1, 0.6)
	_label.text = "치료! " + answer
	_play_once(kind.death)
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.5, 1, 0.6)
	glow.light_energy = 0.0
	glow.omni_range = 3.5
	glow.position.y = 1.0
	add_child(glow)
	var tw := create_tween()
	tw.tween_property(glow, "light_energy", 4.0, 0.3)
	tw.tween_interval(clampf(_action_t - 0.3, 0.6, 1.1))
	tw.tween_property(_model, "scale", Vector3(0.01, 0.01, 0.01), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(_label, "modulate:a", 0.0, 0.35)
	tw.tween_callback(queue_free)


## 문제가 넘어갈 때 남은 오답 좀비는 쓰러져 땅으로 꺼진다
func sink() -> void:
	if state != "walk":
		return
	state = "gone"
	collision_layer = 0
	collision_mask = 0
	_label.visible = false
	_play_once(kind.death, 1.6)
	var tw := create_tween()
	tw.tween_interval(0.5)
	tw.tween_property(self, "position:y", -2.0, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(queue_free)


func alive() -> bool:
	return state == "walk"
