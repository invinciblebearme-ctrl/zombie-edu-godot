class_name Player
extends CharacterBody3D
## WASD(방향키)로 움직이고, 마우스가 가리키는 쪽을 바라본다.
## 겉모습과 동작은 테마의 의상 GLB(zombie-edu SourceModels/Players), 손에는 그 테마의 원거리 아이템

var speed := 5.0
var aim_point := Vector3.FORWARD
var enabled := true
var touch_move := Vector3.ZERO  # 터치 조이스틱 (길이 0~1)
var muzzle: Node3D

var _model: Node3D
var _anim: AnimationPlayer
var _hold := "idle"
var _move := "walk"
var _use := ""
var _action_t := 0.0
var _dead := false


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.7
	shape.shape = cap
	shape.position.y = 0.85
	add_child(shape)
	muzzle = self


## 테마에 맞는 의상과 아이템으로 갈아입는다 (zombie-edu PlayerLook.Apply와 같은 일)
func setup(theme: Dictionary) -> void:
	if _model:
		_model.queue_free()
	_model = load(theme.player).instantiate()
	add_child(_model)
	_anim = _model.find_child("AnimationPlayer", true, false)
	var item: Dictionary = theme.get("ranged", {})
	_hold = item.get("hold", "idle")
	_move = item.get("move", "walk")
	_use = item.get("use", "")
	for clip in ["idle", "walk", "run", _hold, _move]:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	muzzle = self
	if item.has("file"):
		_attach_item(item.file)
	revive()


# 아이템 GLB에서 손잡이가 원점인 item 노드만 오른손 grip에 붙인다 (zombie-edu HeldItem.AttachTo)
func _attach_item(path: String) -> void:
	var grip: Node3D = _model.find_child("gripR", true, false)
	var scene: Node3D = load(path).instantiate()
	var item: Node3D = scene.find_child("item", true, false)
	if grip == null or item == null:
		scene.queue_free()
		return
	item.get_parent().remove_child(item)
	item.owner = null
	grip.add_child(item)
	item.transform = Transform3D.IDENTITY
	scene.queue_free()
	var flash: Node3D = item.find_child("flash", true, false)
	if flash:
		for m in flash.find_children("*", "MeshInstance3D", true, false):
			m.visible = false
		muzzle = flash
	else:
		muzzle = item


func _physics_process(delta: float) -> void:
	var dir := Vector3.ZERO
	if enabled:
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP): dir.z -= 1
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN): dir.z += 1
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT): dir.x -= 1
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT): dir.x += 1
		dir += touch_move
	if dir.length() > 1.0:
		dir = dir.normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	velocity.y = 0.0 if is_on_floor() else velocity.y - 20.0 * delta
	move_and_slide()
	if _dead or _anim == null:
		return
	var look := aim_point - global_position
	look.y = 0
	if look.length() > 0.2:
		look_at(global_position + look, Vector3.UP, true)
	_action_t = maxf(0, _action_t - delta)
	if _action_t <= 0:
		var want := _move if dir != Vector3.ZERO else _hold
		if not _anim.has_animation(want):
			want = "walk" if dir != Vector3.ZERO else "idle"
		if _anim.current_animation != want:
			_anim.play(want, 0.15)


func _once(clip: String, max_t: float) -> void:
	if _dead or _anim == null or not _anim.has_animation(clip):
		return
	_anim.play(clip, 0.05)
	_action_t = minf(_anim.get_animation(clip).length, max_t)


func play_shoot() -> void:
	_once(_use, 0.35)


func play_hit() -> void:
	if _action_t <= 0:
		_once("hit", 0.3)


func play_death() -> void:
	_dead = true
	if _anim and _anim.has_animation("death"):
		_anim.play("death", 0.1)


func revive() -> void:
	_dead = false
	_action_t = 0
	if _anim and _anim.has_animation(_hold):
		_anim.play(_hold, 0.0)


func facing() -> Vector3:
	return global_transform.basis.z.normalized()
