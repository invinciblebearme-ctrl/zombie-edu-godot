extends Node3D
## 좀비 교실 — zombie-edu와 같은 방식의 예시 스테이지 (Godot 판)
## 1) 정답 좀비: 화면 위 문제의 정답을 단 좀비를 맞혀야 치료된다. 오답 좀비를 맞히면 감점, 총이 잠깐 멈춘다
## 2) 보급 퀴즈: 문제 3개(한 웨이브)를 풀 때마다 퀴즈를 맞히고 탄약·체력을 받는다
## 3) 재장전 퀴즈: 탄창이 비면 퀴즈를 맞혀야 재장전된다
## 문제 파일: res://data/questions.txt (zombie-edu의 questions.csv와 같은 형식)

const QUESTION_FILE := "res://data/questions.txt"
const THEME_FILE := "res://data/themes.json"
const THEME_ORDER := ["graveyard", "campground", "snow", "desert", "space", "neighborhood"]
const WAVE_SIZE := 3
const MAG_SIZE := 12
const START_RESERVE := 36
const WRONG_PENALTY := 10
const FIRE_LOCK := 1.2
const ASSIST_PX := 90.0

var font: Font
var bold: Font
var world: Node3D
var env_root: Node3D
var arena := 17.0
var themes: Dictionary
var theme_key := "graveyard"
var theme: Dictionary
var built_theme := ""
var spawn_points: Array = []
var theme_buttons := {}
var chosen_theme := "graveyard"
var player: Player
var camera: Camera3D
var zoom := 1.15
var shake := 0.0

var bank: Array[Dictionary] = []
var order: Array[Dictionary] = []
var current := -1
var zombies: Array[Zombie] = []
var solved := 0
var score := 0
var health := 100
var mag := MAG_SIZE
var reserve := START_RESERVE
var fire_lock := 0.0
var correct_hits := 0
var wrong_hits := 0
var missed: Array[Dictionary] = []
var run_time := 0.0
var playing := false
var quiz_kind := ""
var quiz_q: Dictionary
var demo := false
var _demo_t := 0.0

# UI
var ui: CanvasLayer
var question_label: Label
var progress_label: Label
var score_label: Label
var health_bar: ProgressBar
var health_label: Label
var ammo_label: Label
var banner: Label
var banner_t := 0.0
var damage_rect: ColorRect
var crosshair: Control
var touch: TouchControls
var touch_mode := false
var keys_label: Label
var rotate_hint: Control
var _touch_aim_t := 0.0
var start_panel: Control
var quiz_panel: Control
var quiz_title: Label
var quiz_hint: Label
var quiz_question: Label
var quiz_feedback: Label
var quiz_buttons: Array[Button] = []
var quiz_continue: Button
var result_panel: Control
var result_title: Label
var result_body: Label
var pause_panel: Control


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	demo = "--demo" in OS.get_cmdline_user_args()
	randomize()
	# 웹에는 시스템 글꼴이 없으니 한글 글꼴(Noto Sans KR, 굵기 가변)을 함께 넣는다
	var base: FontFile = load("res://assets/fonts/NotoSansKR.ttf")
	var regular := FontVariation.new()
	regular.base_font = base
	regular.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 500}
	font = regular
	var heavy := FontVariation.new()
	heavy.base_font = base
	heavy.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 800}
	bold = heavy
	bank = Questions.load_file(QUESTION_FILE)
	themes = JSON.parse_string(FileAccess.get_file_as_string(THEME_FILE))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--theme="):
			theme_key = arg.substr(8)
			chosen_theme = theme_key
	_build_world()
	_apply_theme(theme_key)
	_build_ui()
	_show_start()
	if demo:
		_start_stage.call_deferred()


# ---------- 세계 ----------

func _build_world() -> void:
	world = Node3D.new()
	world.name = "World"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	env_root = Node3D.new()
	env_root.name = "Env"
	world.add_child(env_root)

	player = Player.new()
	player.name = "Player"
	world.add_child(player)

	camera = Camera3D.new()
	camera.fov = 50
	world.add_child(camera)
	_update_camera(1.0)


# ---------- 테마 ----------

## 테마(배경·괴물·의상·아이템)를 바꾼다. random이면 바로 앞과 다른 테마 하나
func _apply_theme(key: String) -> void:
	if key == "random":
		var others := THEME_ORDER.filter(func(k): return k != built_theme)
		key = others[randi() % others.size()]
	if not themes.has(key):
		key = "graveyard"
	theme_key = key
	theme = themes[key]
	if built_theme == key:
		return
	built_theme = key
	for c in env_root.get_children():
		c.queue_free()
	if key == "graveyard":
		arena = 17.0
		spawn_points = []
		_build_graveyard()
	else:
		_build_converted(key)
	player.setup(theme)


func _col(a: Array, alpha := 1.0) -> Color:
	return Color(a[0], a[1], a[2], alpha)


## zombie-edu의 Unity 배경 장면을 바꾼 것(tools/unity_env_to_glb.py가 만든 env.glb + env.json)
func _build_converted(key: String) -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/themes/%s/env.json" % key))
	var r: Dictionary = info.render
	arena = 13.5
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = _col(r.fog)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = _col(r.ambient_sky).lerp(_col(r.ambient_equator), 0.4)
	env.ambient_light_energy = 1.2
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = _col(r.fog)
	env.fog_density = 1.0
	env.fog_depth_begin = r.fog_start
	env.fog_depth_end = r.fog_end
	env.glow_enabled = true
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	env_root.add_child(we)

	var scene: Node3D = load("res://assets/themes/%s/env.glb" % key).instantiate()
	env_root.add_child(scene)
	for m in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(i) as StandardMaterial3D
			if mat:
				mat.vertex_color_use_as_albedo = true
				mat.vertex_color_is_srgb = true

	for l in info.lights:
		var c := _col(l.color)
		if int(l.type) == 1:
			var sun := DirectionalLight3D.new()
			sun.light_color = c
			sun.light_energy = l.intensity * 1.6
			sun.shadow_enabled = true
			sun.directional_shadow_max_distance = 60
			env_root.add_child(sun)
			var d := Vector3(l.dir[0], l.dir[1], l.dir[2]).normalized()
			sun.look_at_from_position(Vector3.ZERO, d, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD)
		else:
			var o := OmniLight3D.new()
			o.light_color = c
			o.light_energy = l.intensity
			o.omni_range = l.range
			o.position = Vector3(l.pos[0], l.pos[1], l.pos[2])
			env_root.add_child(o)

	for b in info.colliders:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(b.size[0], b.size[1], b.size[2])
		cs.shape = bs
		body.add_child(cs)
		body.transform = Transform3D(Basis(Quaternion(b.quat[0], b.quat[1], b.quat[2], b.quat[3]).normalized()), Vector3(b.pos[0], b.pos[1], b.pos[2]))
		env_root.add_child(body)
	for s in [-1, 1]:
		_wall(Vector3(arena * 2 + 2, 3, 0.5), Vector3(0, 1.5, s * (arena + 0.6)))
		_wall(Vector3(0.5, 3, arena * 2 + 2), Vector3(s * (arena + 0.6), 1.5, 0))

	# 조명 아래 바닥 빛 웅덩이 (zombie-edu LampPool)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(0, 0, 0, 1))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	for pl in info.pools:
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(pl.size[0], pl.size[1])
		mi.mesh = pm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_texture = tex
		mat.albedo_color = Color(pl.color[0], pl.color[1], pl.color[2]) * clampf(pl.color[3] * 4.0, 0.3, 1.5)
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(pl.pos[0], pl.pos[1] + 0.03, pl.pos[2])
		env_root.add_child(mi)

	spawn_points = []
	for sp in info.spawns:
		spawn_points.append(Vector3(sp[0], 0.1, sp[2]))


# 해 질 녘 묘지: zombie-edu Main 장면의 Level Art(묘지 FBX 소품)로 꾸민다
func _build_graveyard() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.12, 0.12, 0.28)
	sm.sky_horizon_color = Color(0.62, 0.42, 0.5)
	sm.ground_horizon_color = Color(0.5, 0.35, 0.3)
	sm.ground_bottom_color = Color(0.1, 0.08, 0.1)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.4, 0.38, 0.5)
	env.fog_density = 0.012
	env.glow_enabled = true
	env.ssao_enabled = true
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		# 웹(호환 렌더러)에서는 하늘 주변광·안개가 훨씬 밝게 나와서 직접 어둡게 맞춘다
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.3, 0.28, 0.42)
		env.ambient_light_energy = 0.8
		env.fog_enabled = false
	var we := WorldEnvironment.new()
	we.environment = env
	env_root.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_color = Color(0.8, 0.8, 1.0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60
	env_root.add_child(sun)

	# 묘지 바닥과 돌길
	_static_box(Vector3(arena * 2 + 30, 1, arena * 2 + 30), Vector3(0, -0.5, 0), Color(0.3, 0.36, 0.27))
	_mesh_box(Vector3(3, 0.03, arena * 2 + 4), Vector3(0, 0.015, 0), Color(0.48, 0.45, 0.42))
	_mesh_box(Vector3(arena * 2 - 6, 0.03, 2.4), Vector3(0, 0.016, 2), Color(0.48, 0.45, 0.42))

	# 경계: 보이지 않는 벽 + 철제 울타리 (zombie-edu Level Art의 묘지 소품)
	for s in [-1, 1]:
		_wall(Vector3(arena * 2 + 2, 3, 0.5), Vector3(0, 1.5, s * (arena + 0.6)))
		_wall(Vector3(0.5, 3, arena * 2 + 2), Vector3(s * (arena + 0.6), 1.5, 0))
	var f := -arena
	while f < arena:
		for s in [-1, 1]:
			_prop("fenceIron", Vector3(f + 1, 0, s * (arena + 0.6)), 1.6, 0.0, false, 2.0)
			_prop("fenceIron", Vector3(s * (arena + 0.6), 0, f + 1), 1.6, PI / 2, false, 2.0)
		f += 2.0

	# 뒤쪽 납골당과 오벨리스크
	_prop("crypt", Vector3(0, 0, -arena - 5), 6.0, 0.0, false)
	_prop("pillarObelisk", Vector3(-6, 0, -arena - 3), 3.5, 0.0, false)
	_prop("pillarObelisk", Vector3(6, 0, -arena - 3), 3.5, 0.0, false)

	# 장애물: 묘비, 관, 그루터기, 잔해
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var stones := ["gravestoneCross", "gravestoneRound", "gravestoneBroken"]
	var placed := 0
	while placed < 18:
		var p := Vector3(rng.randf_range(-arena + 2, arena - 2), 0, rng.randf_range(-arena + 2, arena - 2))
		if p.length() < 5.0 or absf(p.x) < 2.2 or absf(p.z - 2) < 1.8:
			continue
		_prop(stones[placed % 3], p, rng.randf_range(1.0, 1.4), rng.randf_range(-0.25, 0.25) + (PI if rng.randf() < 0.5 else 0.0), true)
		placed += 1
	_prop("coffin", Vector3(-11, 0, 9), 0.6, 0.4, true, 2.2)
	_prop("trunk", Vector3(12, 0, -10), 1.0, 0.0, true)
	_prop("trunk", Vector3(-13, 0, -12), 1.2, 1.0, true)
	_prop("debris", Vector3(9, 0, 11), 0.5, 0.0, false)
	_prop("bench", Vector3(5, 0, 2), 0.8, 0.0, true, 2.2)

	# 랜턴 불빛
	for p in [Vector3(-2.2, 0, -8), Vector3(2.2, 0, 8), Vector3(-12, 0, 4), Vector3(12, 0, -3)]:
		_prop("lanternDouble", p, 2.4, 0.0, true)
		var l := OmniLight3D.new()
		l.position = p + Vector3(0, 2.2, 0)
		l.light_color = Color(1, 0.75, 0.4)
		l.light_energy = 2.5
		l.omni_range = 8
		l.shadow_enabled = false
		env_root.add_child(l)


func _wall(size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	env_root.add_child(body)


## zombie-edu의 FBX 소품을 바닥 가운데 기준으로 맞추고 높이(또는 너비)를 정해 놓는다. collide면 바닥 면적만큼 막는다
func _prop(file: String, pos: Vector3, height: float, rot_y := 0.0, collide := true, width := 0.0) -> Node3D:
	var holder := Node3D.new()
	env_root.add_child(holder)
	var inst: Node3D = load("res://assets/props/%s.fbx" % file).instantiate()
	holder.add_child(inst)
	var box := AABB()
	var first := true
	for m in inst.find_children("*", "MeshInstance3D", true, false):
		var mb: AABB = m.global_transform * m.get_aabb()
		box = mb if first else box.merge(mb)
		first = false
	var k := height / maxf(box.size.y, 0.001)
	if width > 0.0:
		k = width / maxf(maxf(box.size.x, box.size.z), 0.001)
	inst.scale = Vector3.ONE * k
	_tone_props(inst)
	var bottom := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	inst.position = -bottom * k
	holder.position = pos
	holder.rotation.y = rot_y
	if collide:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(box.size.x * k * 0.85, box.size.y * k, box.size.z * k * 0.85)
		cs.shape = bs
		cs.position.y = bs.size.y / 2
		body.add_child(cs)
		holder.add_child(body)
	return holder


# 묘지 소품의 밝은 기본색을 밤 분위기에 맞게 어둡게 (재질은 소품끼리 공유되므로 한 번만)
var _toned := {}
func _tone_props(inst: Node3D) -> void:
	for m in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(i) as StandardMaterial3D
			if mat == null or _toned.has(mat):
				continue
			_toned[mat] = true
			mat.albedo_color = mat.albedo_color * Color(0.62, 0.64, 0.7)
			mat.roughness = 0.95


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


func _mesh_box(size: Vector3, pos: Vector3, c: Color, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = _mat(c)
	mi.position = pos
	(parent if parent else env_root).add_child(mi)
	return mi


func _mesh_cyl(r: float, h: float, pos: Vector3, c: Color, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	mi.mesh = m
	mi.material_override = _mat(c)
	mi.position = pos
	(parent if parent else env_root).add_child(mi)
	return mi


func _static_box(size: Vector3, pos: Vector3, c: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	env_root.add_child(body)
	_mesh_box(size, Vector3.ZERO, c, body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	return body


func _static_cyl(r: float, h: float, pos: Vector3, c: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	env_root.add_child(body)
	_mesh_cyl(r, h, Vector3.ZERO, c, body)
	var cs := CollisionShape3D.new()
	var s := CylinderShape3D.new()
	s.radius = r
	s.height = h
	cs.shape = s
	body.add_child(cs)
	return body


func _update_camera(delta: float) -> void:
	var off := Vector3(0, 13, 8.5) * zoom
	var target := player.global_position + off
	camera.global_position = camera.global_position.lerp(target, clampf(8 * delta, 0, 1)) if delta < 1.0 else target
	if shake > 0:
		camera.global_position += Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * shake * 0.25
	camera.look_at(player.global_position + Vector3(0, 0.8, 0))


# ---------- UI ----------

func _theme() -> Theme:
	var t := Theme.new()
	t.default_font = font
	t.default_font_size = 22
	var btn := StyleBoxFlat.new()
	btn.bg_color = Color(0.17, 0.2, 0.3)
	btn.set_corner_radius_all(14)
	btn.set_content_margin_all(14)
	btn.border_color = Color(1, 1, 1, 0.15)
	btn.set_border_width_all(2)
	var hov := btn.duplicate()
	hov.bg_color = Color(0.24, 0.3, 0.46)
	var press := btn.duplicate()
	press.bg_color = Color(0.13, 0.15, 0.22)
	var dis := btn.duplicate()
	dis.bg_color = Color(0.17, 0.2, 0.3, 0.6)
	t.set_stylebox("normal", "Button", btn)
	t.set_stylebox("hover", "Button", hov)
	t.set_stylebox("pressed", "Button", press)
	t.set_stylebox("disabled", "Button", dis)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_font_size("font_size", "Button", 26)
	t.set_font("font", "Button", bold)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.85))
	return t


func _panel_style(c: Color, radius := 22) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(24)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 12
	return s


func _label(text: String, size: int, parent: Node, color := Color.WHITE, use_bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if use_bold:
		l.add_theme_font_override("font", bold)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _overlay() -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.theme = _theme()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(dim)
	ui.add_child(c)
	return c


func _card(parent: Control, width: float, color := Color(0.1, 0.12, 0.2, 0.96)) -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(center)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _panel_style(color))
	pc.custom_minimum_size.x = width
	center.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	pc.add_child(v)
	return v


func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui)

	damage_rect = ColorRect.new()
	damage_rect.color = Color(0.8, 0, 0, 0)
	damage_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	damage_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(damage_rect)

	var hud := Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.theme = _theme()
	ui.add_child(hud)

	# 위: 문제 띠
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _panel_style(Color(0.08, 0.1, 0.18, 0.85), 18))
	bar.anchor_left = 0.5
	bar.anchor_right = 0.5
	bar.offset_left = -360
	bar.offset_right = 360
	bar.offset_top = 14
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(bar)
	var bv := VBoxContainer.new()
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(bv)
	var small := _label("정답 좀비를 맞혀 치료하세요", 18, bv, Color(1, 0.85, 0.45))
	small.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	question_label = _label("", 36, bv, Color.WHITE, true)
	question_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	question_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	progress_label = _label("", 22, hud)
	progress_label.position = Vector2(22, 18)
	score_label = _label("", 22, hud, Color(1, 0.9, 0.5))
	score_label.position = Vector2(22, 50)

	# 아래 왼쪽: 체력
	health_bar = ProgressBar.new()
	health_bar.max_value = 100
	health_bar.show_percentage = false
	health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	health_bar.anchor_top = 1
	health_bar.anchor_bottom = 1
	health_bar.offset_left = 22
	health_bar.offset_right = 302
	health_bar.offset_top = -50
	health_bar.offset_bottom = -22
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	bg.set_corner_radius_all(10)
	var fg := StyleBoxFlat.new()
	fg.bg_color = Color(0.2, 0.8, 0.35)
	fg.set_corner_radius_all(10)
	health_bar.add_theme_stylebox_override("background", bg)
	health_bar.add_theme_stylebox_override("fill", fg)
	hud.add_child(health_bar)
	health_label = _label("", 20, hud)
	health_label.anchor_top = 1
	health_label.anchor_bottom = 1
	health_label.offset_left = 32
	health_label.offset_top = -82

	# 아래 오른쪽: 탄약
	ammo_label = _label("", 34, hud, Color.WHITE, true)
	ammo_label.anchor_left = 1
	ammo_label.anchor_right = 1
	ammo_label.anchor_top = 1
	ammo_label.anchor_bottom = 1
	ammo_label.offset_left = -300
	ammo_label.offset_right = -24
	ammo_label.offset_top = -64
	ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var keys := _label("이동 WASD · 조준 마우스 · 발사 클릭 · 재장전 R · 멈춤 Esc · 확대 휠", 16, hud, Color(1, 1, 1, 0.7))
	keys_label = keys
	keys.anchor_left = 1
	keys.anchor_right = 1
	keys.anchor_top = 1
	keys.anchor_bottom = 1
	keys.offset_left = -640
	keys.offset_right = -24
	keys.offset_top = -92
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	banner = _label("", 30, hud, Color.WHITE, true)
	banner.set_anchors_preset(Control.PRESET_CENTER)
	banner.anchor_top = 0.3
	banner.anchor_bottom = 0.3
	banner.offset_left = -500
	banner.offset_right = 500
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner.visible = false

	crosshair = Control.new()
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair.draw.connect(func():
		var c := Color(1, 0.3, 0.3) if fire_lock > 0 else Color(1, 1, 1)
		crosshair.draw_arc(Vector2.ZERO, 14, 0, TAU, 32, c, 2.5, true)
		for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			crosshair.draw_line(d * 6, d * 20, c, 2.5, true))
	hud.add_child(crosshair)

	# 휴대폰·태블릿 터치 조작 (터치가 감지되면 켜진다)
	touch = TouchControls.new()
	touch.font = bold
	touch.visible = false
	hud.add_child(touch)
	touch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	touch.shoot.connect(func(p: Vector2):
		if _can_act():
			player.aim_point = _ground_point(p)
			_touch_aim_t = 0.8
			_shoot(p))
	touch.reload_pressed.connect(func():
		if _can_act() and mag < MAG_SIZE:
			_open_quiz("reload"))
	touch.pause_pressed.connect(_toggle_pause)

	# 세로 화면이면 가로로 돌려 달라는 안내
	var rh := ColorRect.new()
	rh.color = Color(0.06, 0.07, 0.12, 0.96)
	rh.set_anchors_preset(Control.PRESET_FULL_RECT)
	rh.visible = false
	var rl := _label("휴대폰을 가로로 돌려 주세요", 40, rh, Color.WHITE, true)
	rl.set_anchors_preset(Control.PRESET_FULL_RECT)
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rotate_hint = rh
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios") or "--touch" in OS.get_cmdline_user_args():
		_enable_touch.call_deferred()

	_build_quiz()
	_build_start()
	_build_result()
	_build_pause()


func _build_start() -> void:
	start_panel = _overlay()
	var v := _card(start_panel, 640)
	var t := _label("좀비 교실", 54, v, Color(0.55, 1, 0.6), true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var s := _label("예시 스테이지 · 아래에서 배경을 골라요", 22, v, Color(1, 0.85, 0.6))
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var how := _label(
		"• 화면 위 문제의 정답을 단 좀비를 맞히면 치료돼요.\n"
		+ "• 오답 좀비를 맞히면 %d점 깎이고 총이 잠깐 멈춰요.\n" % WRONG_PENALTY
		+ "• 문제 %d개를 풀 때마다 보급 퀴즈로 탄약·체력을 받아요.\n" % WAVE_SIZE
		+ "• 탄창이 비면 재장전 퀴즈를 맞혀야 장전돼요.\n"
		+ "• 문제 %d개를 모두 풀면 스테이지 클리어!" % bank.size(), 22, v)
	how.add_theme_constant_override("line_spacing", 6)
	_label("배경", 20, v, Color(1, 1, 1, 0.7))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	var group := ButtonGroup.new()
	var sel := StyleBoxFlat.new()
	sel.bg_color = Color(0.2, 0.55, 0.32)
	sel.set_corner_radius_all(14)
	sel.set_content_margin_all(10)
	for key in THEME_ORDER + ["random"]:
		var tb := Button.new()
		tb.text = "무작위" if key == "random" else themes[key].name
		tb.toggle_mode = true
		tb.button_group = group
		tb.add_theme_font_size_override("font_size", 20)
		tb.add_theme_stylebox_override("pressed", sel)
		tb.add_theme_stylebox_override("hover_pressed", sel)
		tb.custom_minimum_size = Vector2(140, 48)
		tb.button_pressed = key == chosen_theme
		tb.pressed.connect(func(): chosen_theme = key)
		grid.add_child(tb)
		theme_buttons[key] = tb
	var b := Button.new()
	b.text = "시작하기"
	b.custom_minimum_size.y = 64
	b.pressed.connect(_start_stage)
	v.add_child(b)


func _build_quiz() -> void:
	quiz_panel = _overlay()
	var v := _card(quiz_panel, 720)
	quiz_title = _label("", 40, v, Color(0.5, 0.8, 1), true)
	quiz_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quiz_hint = _label("", 20, v, Color(1, 1, 1, 0.75))
	quiz_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quiz_question = _label("", 34, v, Color.WHITE, true)
	quiz_question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quiz_question.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quiz_question.custom_minimum_size.y = 70
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	v.add_child(grid)
	for i in 4:
		var b := Button.new()
		b.custom_minimum_size = Vector2(320, 70)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_on_quiz_answer.bind(i))
		grid.add_child(b)
		quiz_buttons.append(b)
	quiz_feedback = _label("", 22, v)
	quiz_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quiz_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quiz_continue = Button.new()
	quiz_continue.text = "계속하기"
	quiz_continue.custom_minimum_size.y = 60
	quiz_continue.pressed.connect(_on_quiz_continue)
	v.add_child(quiz_continue)
	quiz_panel.visible = false


func _build_result() -> void:
	result_panel = _overlay()
	var v := _card(result_panel, 680)
	result_title = _label("", 50, v, Color(1, 0.9, 0.4), true)
	result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_body = _label("", 22, v)
	result_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_body.add_theme_constant_override("line_spacing", 6)
	var b := Button.new()
	b.text = "다시 하기"
	b.custom_minimum_size.y = 62
	b.pressed.connect(_start_stage)
	v.add_child(b)
	result_panel.visible = false


func _build_pause() -> void:
	pause_panel = _overlay()
	var v := _card(pause_panel, 420)
	var t := _label("잠깐 멈춤", 44, v, Color.WHITE, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var b := Button.new()
	b.text = "계속하기"
	b.custom_minimum_size.y = 60
	b.pressed.connect(_toggle_pause)
	v.add_child(b)
	var r := Button.new()
	r.text = "처음부터"
	r.custom_minimum_size.y = 60
	r.pressed.connect(_start_stage)
	v.add_child(r)
	pause_panel.visible = false


func _show_start() -> void:
	start_panel.visible = true
	get_tree().paused = true
	_refresh_hud()


func show_banner(text: String, color: Color, seconds := 2.0) -> void:
	banner.text = text
	banner.add_theme_color_override("font_color", color)
	banner.visible = true
	banner_t = seconds


func _refresh_hud() -> void:
	progress_label.text = "맞힌 문제 %d / %d" % [solved, order.size() if not order.is_empty() else bank.size()]
	score_label.text = "점수 %d" % score
	health_bar.value = health
	var fill: StyleBoxFlat = health_bar.get_theme_stylebox("fill")
	fill.bg_color = Color(0.2, 0.8, 0.35) if health > 50 else (Color(0.98, 0.7, 0.1) if health > 25 else Color(0.86, 0.24, 0.24))
	health_label.text = "체력 %d" % health
	ammo_label.text = "%d / %d" % [mag, reserve]
	ammo_label.add_theme_color_override("font_color", Color(1, 0.6, 0.25) if mag + reserve < MAG_SIZE else Color.WHITE)


# ---------- 진행 ----------

func _start_stage() -> void:
	_apply_theme(chosen_theme)
	_seen.clear()
	for z in zombies:
		if is_instance_valid(z):
			z.queue_free()
	zombies.clear()
	order = bank.duplicate()
	order.shuffle()
	current = -1
	solved = 0
	score = 0
	health = 100
	mag = MAG_SIZE
	reserve = START_RESERVE
	correct_hits = 0
	wrong_hits = 0
	missed.clear()
	run_time = 0.0
	fire_lock = 0.0
	player.global_position = Vector3(0, 0.1, 0)
	player.enabled = true
	player.revive()
	start_panel.visible = false
	result_panel.visible = false
	pause_panel.visible = false
	quiz_panel.visible = false
	get_tree().paused = false
	playing = true
	_next_question()
	show_banner("%s — 정답 좀비를 찾아요" % theme.name, Color(0.6, 1, 0.65), 2.2)


func _next_question() -> void:
	current += 1
	if current >= order.size():
		_clear_stage()
		return
	var q: Dictionary = order[current]
	question_label.text = q.text
	var answers: Array[String] = [q.answer]
	answers.append_array(q.wrongs)
	var base := randf() * TAU
	var spawn_offset := randi() % 4
	for i in answers.size():
		var ang := base + TAU * i / answers.size() + randf_range(-0.3, 0.3)
		var p := player.global_position + Vector3(cos(ang), 0, sin(ang)) * randf_range(7.0, 9.5)
		if not spawn_points.is_empty():
			# 배경의 네 입구에서 나온다 (zombie-edu와 같다)
			var sp: Vector3 = spawn_points[(i + spawn_offset) % spawn_points.size()]
			p = sp + Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5))
		# 화면 안(카메라가 아래쪽에서 비스듬히 보므로 아래쪽은 좁다)에서 나타나게 한다
		if spawn_points.is_empty():
			p.z = clampf(p.z, player.global_position.z - 9.0, player.global_position.z + 4.5)
			p.x = clampf(p.x, player.global_position.x - 11.0, player.global_position.x + 11.0)
		p.x = clampf(p.x, -arena + 1, arena - 1)
		p.z = clampf(p.z, -arena + 1, arena - 1)
		var z := Zombie.new()
		z.answer = answers[i]
		z.correct = i == 0
		z.font = bold
		z.target = player
		z.kind = _zombie_kind()
		_announce(z.kind)
		z.speed_bonus = current * 0.03
		z.touched_player.connect(_on_zombie_touch)
		world.add_child(z)
		z.global_position = p + Vector3(0, 0.1, 0)
		zombies.append(z)
	_refresh_hud()


# 웨이브가 지날수록 새 괴물이 섞인다 (zombie-edu ZombieLook.firstWave)
func _zombie_kind() -> Dictionary:
	var wave := current / WAVE_SIZE + 1
	var pool: Array = (theme.monsters as Array).filter(func(m): return int(m.wave) <= wave)
	if pool.is_empty():
		pool = theme.monsters
	return pool[randi() % pool.size()]


var _seen := {}
## 처음 나오는 괴물은 이름과 특징을 알려 준다
func _announce(kind: Dictionary) -> void:
	if _seen.has(kind.file):
		return
	_seen[kind.file] = true
	if current > 0:
		show_banner("새 괴물: %s%s" % [kind.name, (" — " + kind.hint) if kind.hint != "" else ""], Color(1, 0.8, 0.45), 2.4)


func _on_wounded(z: Zombie) -> void:
	correct_hits += 1
	score += 20
	_float_text(z.global_position + Vector3(0, z.kind.label + 0.6, 0), "+20", Color(0.6, 1, 0.6))
	show_banner("맞았어요! %d번 더 맞혀요" % z.hits_left, Color(0.7, 1, 0.6), 1.2)
	_refresh_hud()


func _on_correct(z: Zombie) -> void:
	correct_hits += 1
	var q: Dictionary = order[current]
	var clean := not missed.has(q)
	var gain := 100 + (50 if clean else 0)
	score += gain
	solved += 1
	z.cure()
	_float_text(z.global_position + Vector3(0, 2.8, 0), "+%d" % gain, Color(0.5, 1, 0.55))
	for other in zombies:
		if other != z and is_instance_valid(other):
			other.sink()
	zombies.clear()
	show_banner("정답! " + q.answer + ("  (한 번에 맞혀서 +50)" if clean else ""), Color(0.55, 1, 0.6), 1.6)
	_refresh_hud()
	await get_tree().create_timer(1.4, false).timeout
	if not playing:
		return
	if solved < order.size() and solved % WAVE_SIZE == 0:
		_open_quiz("supply")
	else:
		_next_question()


func _on_wrong(z: Zombie, dir: Vector3) -> void:
	wrong_hits += 1
	score = maxi(0, score - WRONG_PENALTY)
	fire_lock = FIRE_LOCK
	z.hit_wrong(dir)
	var q: Dictionary = order[current]
	if not missed.has(q):
		missed.append(q)
	_float_text(z.global_position + Vector3(0, 2.8, 0), "-%d" % WRONG_PENALTY, Color(1, 0.45, 0.4))
	show_banner("‘%s’는 답이 아니에요! 총이 잠깐 멈춰요" % z.answer, Color(1, 0.55, 0.45), 1.6)
	_refresh_hud()


func _on_zombie_touch(z: Zombie) -> void:
	if not playing:
		return
	health = maxi(0, health - int(round(float(z.kind.damage) * 1.5)))
	player.play_hit()
	damage_rect.color.a = 0.35
	shake = 0.5
	_refresh_hud()
	if health <= 0:
		_game_over()


func _game_over() -> void:
	playing = false
	player.enabled = false
	player.play_death()
	await get_tree().create_timer(1.6).timeout
	get_tree().paused = true
	result_title.text = "좀비에게 잡혔어요"
	result_title.add_theme_color_override("font_color", Color(1, 0.5, 0.45))
	result_body.text = "맞힌 문제 %d / %d · 점수 %d\n\n좀비가 다가오기 전에 정답 좀비를 먼저 찾아 보세요.\n보급 퀴즈를 맞히면 체력을 채울 수 있어요." % [solved, order.size(), score]
	result_panel.visible = true


func _clear_stage() -> void:
	playing = false
	player.enabled = false
	get_tree().paused = true
	var total := correct_hits + wrong_hits
	var acc := float(correct_hits) / maxf(1, total)
	var stars := 3 if acc >= 0.9 else (2 if acc >= 0.7 else 1)
	result_title.text = "스테이지 클리어!  " + "★".repeat(stars) + "☆".repeat(3 - stars)
	result_title.add_theme_color_override("font_color", Color(1, 0.88, 0.35))
	var lines := "걸린 시간 %d초 · 점수 %d · 정확도 %d%%\n" % [int(run_time), score, int(round(acc * 100))]
	if missed.is_empty():
		lines += "\n한 번도 틀리지 않았어요! 완벽해요."
	else:
		lines += "\n다시 볼 문제"
		for q in missed:
			lines += "\n• %s → %s" % [q.text, q.answer]
			if q.explanation != "":
				lines += "\n   " + q.explanation
	result_body.text = lines
	result_panel.visible = true


# ---------- 퀴즈 (보급 · 재장전) ----------

func _open_quiz(kind: String) -> void:
	quiz_kind = kind
	var pool: Array[Dictionary] = missed.duplicate() if not missed.is_empty() and randf() < 0.6 else bank
	quiz_q = pool[randi() % pool.size()]
	if kind == "supply":
		quiz_title.text = "보급 퀴즈"
		quiz_title.add_theme_color_override("font_color", Color(0.45, 0.75, 1))
		quiz_hint.text = "맞히면 탄약 24발과 %s(체력 +25)을 받아요" % theme.get("heal", {}).get("label", "구급상자")
	else:
		quiz_title.text = "재장전 퀴즈"
		quiz_title.add_theme_color_override("font_color", Color(1, 0.65, 0.3))
		quiz_hint.text = "맞혀야 장전돼요"
	quiz_question.text = quiz_q.text
	var choices: Array[String] = [quiz_q.answer]
	choices.append_array(quiz_q.wrongs)
	choices.shuffle()
	for i in quiz_buttons.size():
		var b := quiz_buttons[i]
		b.visible = i < choices.size()
		if b.visible:
			b.text = choices[i]
			b.disabled = false
			b.remove_theme_stylebox_override("disabled")
	quiz_feedback.text = ""
	quiz_continue.visible = false
	quiz_panel.visible = true
	get_tree().paused = true


func _on_quiz_answer(i: int) -> void:
	var picked := quiz_buttons[i].text
	var ok: bool = picked == quiz_q.answer
	for b in quiz_buttons:
		b.disabled = true
		var s: StyleBoxFlat = (b.get_theme_stylebox("normal") as StyleBoxFlat).duplicate()
		if b.text == quiz_q.answer:
			s.bg_color = Color(0.16, 0.55, 0.28)
		elif b == quiz_buttons[i]:
			s.bg_color = Color(0.65, 0.2, 0.2)
		b.add_theme_stylebox_override("disabled", s)
	var expl: String = ("\n" + quiz_q.explanation) if quiz_q.explanation != "" else ""
	if quiz_kind == "supply":
		if ok:
			reserve += 24
			health = mini(100, health + 25)
			quiz_feedback.text = "정답! 탄약 +24, 체력 +25" + expl
		else:
			reserve += 8
			quiz_feedback.text = "아쉬워요. 정답은 ‘%s’ · 탄약 +8만 받아요%s" % [quiz_q.answer, expl]
	else:
		if ok:
			var need := MAG_SIZE - mag
			if reserve <= 0:
				mag = MAG_SIZE
				quiz_feedback.text = "정답! 비상 탄창으로 장전했어요" + expl
			else:
				var take := mini(need, reserve)
				reserve -= take
				mag += take
				quiz_feedback.text = "정답! 장전 완료" + expl
		else:
			quiz_feedback.text = "아쉬워요. 정답은 ‘%s’ · 한 문제 더 풀어요%s" % [quiz_q.answer, expl]
	quiz_feedback.add_theme_color_override("font_color", Color(0.6, 1, 0.65) if ok else Color(1, 0.6, 0.5))
	quiz_continue.text = "계속하기" if ok or quiz_kind == "supply" else "다른 문제 풀기"
	quiz_continue.visible = true
	quiz_continue.set_meta("ok", ok)
	_refresh_hud()


func _on_quiz_continue() -> void:
	var ok: bool = quiz_continue.get_meta("ok", false)
	if quiz_kind == "reload" and not ok:
		_open_quiz("reload")
		return
	quiz_panel.visible = false
	get_tree().paused = false
	if quiz_kind == "supply":
		show_banner("다음 웨이브!", Color(1, 0.85, 0.45), 1.5)
		_next_question()


# ---------- 입력 · 사격 ----------

func _input(event: InputEvent) -> void:
	if not touch_mode and (event is InputEventScreenTouch or event is InputEventScreenDrag):
		_enable_touch()


func _enable_touch() -> void:
	touch_mode = true
	touch.visible = true
	crosshair.visible = false
	keys_label.text = "이동: 왼쪽을 누르고 끌기 · 발사: 좀비를 톡 · 장전 버튼"
	if rotate_hint.get_parent() == null:
		ui.add_child(rotate_hint)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE and playing and not quiz_panel.visible:
			_toggle_pause()
		elif event.physical_keycode == KEY_R and _can_act() and mag < MAG_SIZE:
			_open_quiz("reload")
	# 터치로 만들어진 가짜 마우스 클릭은 쏘지 않는다 (터치 조작이 따로 처리)
	if event is InputEventMouseButton and event.pressed and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = clampf(zoom - 0.08, 0.8, 2.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clampf(zoom + 0.08, 0.8, 2.0)
		elif event.button_index == MOUSE_BUTTON_LEFT and _can_act():
			_shoot(event.position)


func _can_act() -> bool:
	return playing and not get_tree().paused


func _toggle_pause() -> void:
	if not playing:
		return
	pause_panel.visible = not pause_panel.visible
	get_tree().paused = pause_panel.visible


func _ground_point(screen: Vector2) -> Vector3:
	var from := camera.project_ray_origin(screen)
	var dir := camera.project_ray_normal(screen)
	var plane := Plane(Vector3.UP, 1.0)
	var hit = plane.intersects_ray(from, dir)
	return hit if hit != null else player.global_position + player.facing()


func _shoot(screen: Vector2) -> void:
	if fire_lock > 0:
		show_banner("총이 잠깐 멈췄어요…", Color(1, 0.6, 0.5), 0.8)
		return
	if mag <= 0:
		_open_quiz("reload")
		return
	mag -= 1
	# 화면에서 좀비 몸이나 답 글자 가까이를 누르면 그 좀비를 겨눈 것으로 본다
	var target: Zombie = null
	var best := ASSIST_PX
	for z in zombies:
		if not is_instance_valid(z) or not z.alive():
			continue
		for h in [1.1, 2.25]:
			var sp := camera.unproject_position(z.global_position + Vector3(0, h, 0))
			var d := sp.distance_to(screen)
			if d < best:
				best = d
				target = z
	var from := player.muzzle.global_position
	var aim := _ground_point(screen)
	var dir := aim - from
	dir.y = 0
	dir = dir.normalized()
	if target:
		dir = (target.global_position + Vector3(0, 1.1, 0) - from)
		dir.y = 0
		dir = dir.normalized()
		player.aim_point = target.global_position
	else:
		# 겨눈 방향 선에 가장 먼저 걸리는 좀비
		var nearest := 30.0
		for z in zombies:
			if not is_instance_valid(z) or not z.alive():
				continue
			var rel := z.global_position - from
			rel.y = 0
			var along := rel.dot(dir)
			if along <= 0 or along > nearest:
				continue
			if (rel - dir * along).length() < 0.7:
				nearest = along
				target = z
	# 벽·장애물에 막히는지
	var space := get_world_3d().direct_space_state
	var end := from + dir * 30.0
	if target:
		end = target.global_position + Vector3(0, 1.2, 0)
	var rq := PhysicsRayQueryParameters3D.create(from, end, 1)
	var blocked := space.intersect_ray(rq)
	if blocked:
		end = blocked.position
		target = null
	_tracer(from, end)
	player.play_shoot()
	shake = maxf(shake, 0.12)
	if target:
		if target.correct:
			if target.hit_correct(dir):
				_on_correct(target)
			else:
				_on_wounded(target)
		else:
			_on_wrong(target, dir)
	_refresh_hud()
	if mag == 0:
		show_banner("탄창이 비었어요! 클릭하거나 R을 눌러 재장전 퀴즈", Color(1, 0.75, 0.35), 2.0)


func _tracer(a: Vector3, b: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	var length := a.distance_to(b)
	m.size = Vector3(0.06, 0.06, length)
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 0.9, 0.5)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	world.add_child(mi)
	mi.global_position = (a + b) / 2
	if length > 0.01:
		mi.look_at(b, Vector3.UP)
	var flash := OmniLight3D.new()
	flash.light_color = Color(1, 0.8, 0.4)
	flash.light_energy = 3
	flash.omni_range = 4
	world.add_child(flash)
	flash.global_position = a
	var tw := create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.12)
	tw.parallel().tween_property(flash, "light_energy", 0.0, 0.1)
	tw.tween_callback(mi.queue_free)
	tw.tween_callback(flash.queue_free)


func _float_text(pos: Vector3, text: String, c: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = bold
	l.font_size = 72
	l.pixel_size = 0.007
	l.modulate = c
	l.outline_size = 16
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	world.add_child(l)
	l.global_position = pos
	var tw := create_tween()
	tw.tween_property(l, "global_position:y", pos.y + 1.4, 0.9)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.9).set_delay(0.3)
	tw.tween_callback(l.queue_free)


# ---------- 매 프레임 ----------

func _process(delta: float) -> void:
	var mouse := get_viewport().get_mouse_position()
	crosshair.position = mouse
	if touch_mode:
		touch.active = _can_act()
		if not touch.active:
			player.touch_move = Vector3.ZERO
		var vs := get_viewport().get_visible_rect().size
		rotate_hint.visible = vs.y > vs.x
	crosshair.queue_redraw()
	if banner_t > 0:
		banner_t -= delta
		if banner_t <= 0:
			banner.visible = false
	damage_rect.color.a = move_toward(damage_rect.color.a, 0, delta * 0.8)
	if demo:
		_demo_quiz(delta)
	if get_tree().paused:
		return
	if playing:
		run_time += delta
		fire_lock = maxf(0, fire_lock - delta)
		if touch_mode:
			_touch_aim_t = maxf(0, _touch_aim_t - delta)
			player.touch_move = Vector3(touch.move.x, 0, touch.move.y)
			if touch.move != Vector2.ZERO and _touch_aim_t <= 0:
				player.aim_point = player.global_position + player.touch_move.normalized() * 3
		elif not demo:
			player.aim_point = _ground_point(mouse)
	shake = move_toward(shake, 0, delta * 2)
	_update_camera(delta)
	if demo:
		_demo_step(delta)


# 시험용 자동 플레이: godot --path . -- --demo
func _demo_step(delta: float) -> void:
	if not playing:
		return
	_demo_t += delta
	for z in zombies:
		if is_instance_valid(z) and z.alive() and z.correct:
			player.aim_point = z.global_position
			if _demo_t > 1.6:
				_demo_t = 0
				_shoot(camera.unproject_position(z.global_position + Vector3(0, 1.1, 0)))
			break


var _demo_q := 0.0
func _demo_quiz(delta: float) -> void:
	if not quiz_panel.visible:
		_demo_q = 0
		return
	_demo_q += delta
	if _demo_q < 1.2:
		return
	_demo_q = -1.0
	if quiz_continue.visible:
		_on_quiz_continue()
		return
	for i in quiz_buttons.size():
		if quiz_buttons[i].visible and quiz_buttons[i].text == quiz_q.answer:
			_on_quiz_answer(i)
			return
