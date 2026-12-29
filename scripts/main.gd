extends Node3D
## Dumb Golf: one hole, behind-the-golfer camera, 3-click swing, Borderlands-style wasteland.

## flight cameras, cycled with C
enum Cam { BALL, CHASE, TV, TEE }
const CAM_NAMES: Array[String] = ["Ball cam", "Chase", "TV", "Tee"]

enum State { AIM, POWER, ACCURACY, SWINGING, FLIGHT, SETTLE, HOLED }

const G := 9.81
const KD := 0.0016
const BALL_R := 0.035
const YD := 1.0936
# name, carry in metres, loft in degrees
const CLUBS := [["Driver", 240.0, 15.0], ["3 Wood", 215.0, 17.0], ["5 Iron", 180.0, 21.0], ["7 Iron", 150.0, 26.0],
	["9 Iron", 120.0, 32.0], ["Pitching Wedge", 100.0, 38.0], ["Sand Wedge", 70.0, 48.0], ["Putter", 0.0, 0.0]]
const PUTTER := 7
# per surface: rough, fairway, green, bunker, water, tee, ob, waste, rock, ice, mud, bouncy, boost
const REST := [0.22, 0.32, 0.30, 0.05, 0.0, 0.32, 0.2, 0.36, 0.62, 0.34, 0.0, 0.95, 0.35]
const TANG := [0.45, 0.46, 0.52, 0.15, 0.0, 0.46, 0.5, 0.48, 0.60, 0.97, 0.04, 0.34, 1.15]
const FRIC := [7.0, 5.0, 1.0, 14.0, 20.0, 5.0, 7.0, 5.5, 4.5, 0.35, 22.0, 3.0, 0.6]
const LIFT := 0.10            # Magnus force: spin (0..1) x speed
# natural backspin per club, and how hard each surface grabs a spinning ball
const BACKSPIN := [0.42, 0.48, 0.60, 0.70, 0.80, 0.90, 1.0, 0.0]
const GRIP := [0.2, 0.7, 1.0, 0.1, 0.0, 0.7, 0.2, 0.4, 0.3, 0.05, 0.0, 0.2, 0.05]
const ARC_DOTS := 48
const FACE_R := 0.065

var course: Course
var golfer: Golfer
var cam: Camera3D
var hud: Control
var ball: Node3D
var ball_face: Node3D
var ball_faces: Array[Node3D] = []
var kind := 0                 # which ball from Balls.LIST
var trick_ready := false      # one trick per shot
var glide_t := 0.0
var zero_g := 0.0
var bite := false             # Tit- will grab and spin back when it lands
var pads := 0                  # springy bounces left this shot
var boosted := false
var skips := 0                # water skips left (Floaty)
var marker: Node3D
var arc: MultiMeshInstance3D
var tracer: MeshInstance3D
var tracer_mesh: ImmediateMesh
var tracer_pts: PackedVector3Array = []
var tracer_fade := 0.0

var state := State.AIM
var club := 0
var club_speed: Array[float] = []
var aim_yaw := 0.0
var strokes := 0
var lie := 0
var pin_dist := 0.0
var putt_max := 10.0
var meter := 0.0
var power := 0.0
var wind := Vector3.ZERO
var message := ""
var message_t := 0.0
var carry_preview := 0.0
var land_preview := Vector3.ZERO

var ball_pos := Vector3.ZERO
var ball_vel := Vector3.ZERO
var last_pos := Vector3.ZERO
var rolling := false
var spin_b := 0.0             # + backspin, - topspin
var spin_s := 0.0             # + curves right, - curves left
var spin_added := 0.0
var lie_depth := 0.0          # how deep the ball sits in the grass, 0..1
var ball_q := Quaternion.IDENTITY
var zoom := 0.0
var impact_cam := false
var cam_mode := Cam.BALL
var landed := false           # touched down since the last hit
var tee_cam := Vector3.ZERO
var flight_est := 5.0         # expected seconds in the air
var shake := 0.0
var blur: ShaderMaterial
var _prev_cam := Transform3D()
var _cut := true
var shot_dir := Vector3.FORWARD
var hit_something := false
var flight_t := 0.0
var settle_t := 0.0
var cam_look := Vector3.ZERO
var land_cam := Vector3.INF
var chip := 1.0               # short-game scale: full power reaches a bit past the pin
var _skip: Array[int] = []    # scenery the ball started inside, so it can get out
var _tracer_t := 0.0
var _shot_path := ""
var _frames := 0
var _auto := false
var _pose := -1.0
var _trick_at := -1
var _club_pick := -1
var _aim_off := 0.0
var _close := false
var _flow := -1
var _flows: Array[int] = []
var _start := Vector3.INF


func _ready() -> void:
	_setup_input()
	_setup_world()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--paint="):
			Course.test_paint = int(a.trim_prefix("--paint="))
	course = Course.new()
	add_child(course)
	course.build()
	for c in CLUBS:
		club_speed.append(_calibrate(c[1], c[2], BACKSPIN[club_speed.size()]) if c[1] > 0.0 else 0.0)

	golfer = Golfer.new()
	add_child(golfer)
	_build_ball()
	_build_marker()
	_build_arc()
	_build_tracer()
	cam = Camera3D.new()
	cam.fov = 50.0
	cam.near = 0.05
	cam.far = 1200.0
	add_child(cam)
	cam.make_current()
	_build_ink()
	_build_blur()
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Control.new()
	hud.set_script(load("res://scripts/hud.gd"))
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set("game", self)
	layer.layer = 2
	layer.add_child(hud)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_shot_path = a.trim_prefix("--shot=")
		if a == "--auto":
			_auto = true
		if a == "--close":
			_close = true
		if a.begins_with("--flow="):
			for x in a.trim_prefix("--flow=").split(","):
				_flows.append(int(x))
			_flow = _flows[0]
		if a.begins_with("--cam="):
			cam_mode = int(a.trim_prefix("--cam=")) as Cam
		if a.begins_with("--aim="):
			_aim_off = float(a.trim_prefix("--aim="))
		if a.begins_with("--club="):
			_club_pick = int(a.trim_prefix("--club="))
		if a.begins_with("--ball="):
			_pick_ball(int(a.trim_prefix("--ball=")))
		if a.begins_with("--trick="):
			_trick_at = int(a.trim_prefix("--trick="))
		if a.begins_with("--at="):
			var xz := a.trim_prefix("--at=").split(",")
			_start = Vector3(float(xz[0]), 0, float(xz[1]))
		if a.begins_with("--pose="):
			_pose = float(a.trim_prefix("--pose="))
	if _shot_path != "":
		# capture mode only (needs --fixed-fps): skip drawing until the last frames
		RenderingServer.render_loop_enabled = false
	_new_hole()
	_snap_camera()


func _setup_input() -> void:
	_action("aim_left", [KEY_A, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT], JOY_AXIS_LEFT_X, -1.0)
	_action("aim_right", [KEY_D, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT], JOY_AXIS_LEFT_X, 1.0)
	_action("club_up", [KEY_W, KEY_UP], [JOY_BUTTON_DPAD_UP])
	_action("club_down", [KEY_S, KEY_DOWN], [JOY_BUTTON_DPAD_DOWN])
	_action("swing", [KEY_SPACE, KEY_ENTER], [JOY_BUTTON_A])
	_action("zoom", [KEY_Z], [JOY_BUTTON_LEFT_SHOULDER])
	var rb := InputEventMouseButton.new()
	rb.button_index = MOUSE_BUTTON_RIGHT
	InputMap.action_add_event("zoom", rb)
	_action("ball", [KEY_B], [JOY_BUTTON_X])
	_action("camera", [KEY_C], [JOY_BUTTON_RIGHT_SHOULDER])
	_action("restart", [KEY_R], [JOY_BUTTON_Y])
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event("swing", mb)


func _action(action: String, keys: Array, buttons: Array = [], axis := -1, axis_value := 0.0) -> void:
	InputMap.add_action(action, 0.4)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)
	for b in buttons:
		var j := InputEventJoypadButton.new()
		j.button_index = b
		InputMap.action_add_event(action, j)
	if axis >= 0:
		var m := InputEventJoypadMotion.new()
		m.axis = axis
		m.axis_value = axis_value
		InputMap.action_add_event(action, m)


func _setup_world() -> void:
	var web := OS.has_feature("web")
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, 125.0, 0.0)
	sun.light_color = Color(1.0, 0.93, 0.80)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 220.0
	sun.shadow_blur = 0.6
	add_child(sun)

	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = 0.008
	fn.fractal_octaves = 5
	var nt := NoiseTexture2D.new()
	nt.width = 512
	nt.height = 512
	nt.seamless = true
	nt.noise = fn
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/sky.gdshader")
	sm.set_shader_parameter("noise_tex", nt)
	var sky := Sky.new()
	sky.sky_material = sm
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.62, 0.72)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	# dusty air: distant things fade to the warm horizon haze
	env.fog_enabled = true
	env.fog_light_color = Color(0.95, 0.74, 0.52)
	env.fog_density = 0.0005
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env.adjustment_contrast = 1.05
	if not web:
		env.ssao_enabled = true
		env.ssao_intensity = 1.2
		env.ssao_radius = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_ink() -> void:
	# full-screen outline pass, drawn before every other see-through effect
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/ink.gdshader")
	m.render_priority = -128
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = m
	mi.extra_cull_margin = 16384.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0, 0, -1)
	cam.add_child(mi)


func _build_blur() -> void:
	# sits between the 3D view and the HUD, so the HUD stays sharp
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	var r := ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blur = ShaderMaterial.new()
	blur.shader = load("res://shaders/blur.gdshader")
	r.material = blur
	layer.add_child(r)


func _burst(pos: Vector3, c: Color, amount: int, speed: float, size := 0.05) -> void:
	# chunky comic debris: divots, sand, dust, splashes
	var ps := CPUParticles3D.new()
	ps.one_shot = true
	ps.explosiveness = 0.95
	ps.amount = amount
	ps.lifetime = 0.9
	ps.direction = Vector3.UP
	ps.spread = 55.0
	ps.initial_velocity_min = speed * 0.4
	ps.initial_velocity_max = speed
	ps.gravity = Vector3(0, -9.8, 0)
	ps.scale_amount_min = 0.4
	ps.scale_amount_max = 1.3
	var cv := Curve.new()
	cv.add_point(Vector2(0, 1))
	cv.add_point(Vector2(1, 0))
	ps.scale_amount_curve = cv
	var sm := SphereMesh.new()
	sm.radius = size
	sm.height = size * 1.6
	sm.radial_segments = 6
	sm.rings = 3
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.roughness = 1.0
	sm.material = m
	ps.mesh = sm
	ps.position = pos
	add_child(ps)
	ps.emitting = true
	get_tree().create_timer(1.6).timeout.connect(ps.queue_free)


func _surf_color(surf: int) -> Color:
	match surf:
		Course.Surf.BUNKER:
			return Color(0.93, 0.80, 0.52)
		Course.Surf.WASTE:
			return Color(0.72, 0.50, 0.28)
		Course.Surf.ROCK:
			return Color(0.60, 0.36, 0.22)
		Course.Surf.ICE:
			return Color(0.80, 0.95, 1.0)
		Course.Surf.MUD:
			return Color(0.25, 0.16, 0.09)
		Course.Surf.BOUNCE:
			return Color(1.0, 0.45, 0.72)
		Course.Surf.BOOST:
			return Color(1.0, 0.70, 0.15)
		Course.Surf.WATER:
			return Color(0.55, 0.85, 0.88)
	return Color(0.22, 0.42, 0.10)


func _unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _build_ball() -> void:
	ball = Node3D.new()
	add_child(ball)
	for b in Balls.LIST:
		var own := "res://models/ball_%s.glb" % b["id"]
		var has_own := ResourceLoader.exists(own)
		var f := _ball_model(own if has_own else "res://models/ball.glb", Color.WHITE if has_own else b["color"] as Color)
		f.visible = false
		add_child(f)
		ball_faces.append(f)
	_pick_ball(kind)


func _ball_model(path: String, tint: Color) -> Node3D:
	# scaled to radius 1, face toward +Z
	var root := Node3D.new()
	var inner := (load(path) as PackedScene).instantiate() as Node3D
	root.add_child(inner)
	var box := AABB()
	var first := true
	for n in inner.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		# models from different tools carry their own scale and offset on the way down
		var to_root := Transform3D()
		var up: Node = mi
		while up != inner:
			to_root = (up as Node3D).transform * to_root
			up = up.get_parent()
		var bb := to_root * mi.get_aabb()
		box = bb if first else box.merge(bb)
		first = false
		var src := mi.mesh.surface_get_material(0) as BaseMaterial3D
		if src:
			var m := src.duplicate() as BaseMaterial3D
			m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
			m.specular_mode = BaseMaterial3D.SPECULAR_TOON
			m.metallic = 0.0
			m.albedo_color = tint
			if path.ends_with("ball_classic.glb"):
				# plain white: soft shading and stronger dimples, or it burns out to a blank disc
				m.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
				m.albedo_color = Color(0.66, 0.67, 0.70)
				m.normal_scale = 3.0
			mi.material_override = m
	var k := 2.0 / maxf(maxf(box.size.x, box.size.y), 0.001)
	inner.transform = Transform3D(Basis().scaled(Vector3.ONE * k), -box.get_center() * k)
	if box.size.z > box.size.x * 0.8:
		return root
	# only a front half came out of Meshy: give it a dimpled back so it can tumble
	inner.position.z = -box.position.z * k - 0.35
	var hs := SphereMesh.new()
	hs.radius = 0.97
	hs.height = 0.97
	hs.is_hemisphere = true
	var hm := ShaderMaterial.new()
	hm.shader = load("res://shaders/dimples.gdshader")
	hm.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	hs.material = hm
	var hmi := MeshInstance3D.new()
	hmi.mesh = hs
	hmi.rotation.x = -PI / 2.0
	hmi.position.z = -0.3
	root.add_child(hmi)
	return root


func _pick_ball(i: int) -> void:
	kind = posmod(i, Balls.LIST.size())
	for j in ball_faces.size():
		ball_faces[j].visible = j == kind
	if ball_face:
		ball_faces[kind].transform = ball_face.transform
	ball_face = ball_faces[kind]


func trick_open() -> bool:
	return trick_ready and state == State.FLIGHT and flight_t > 0.15 and not impact_cam and (not landed or bool(Balls.LIST[kind]["late"]))


func _trick() -> void:
	var b := Balls.LIST[kind]
	trick_ready = false
	_say(String(b["trick"]) + "!", 1.1)
	_burst(ball_pos, b["color"], 24, 5.0, 0.05)
	shake = maxf(shake, 0.06)
	match String(b["id"]):
		"screamer":
			ball_vel += shot_dir * 13.0 + Vector3.UP * 5.0
		"boinger":
			rolling = false
			ball_vel = Vector3(ball_vel.x, maxf(ball_vel.y, 0.0) + 13.0, ball_vel.z) + shot_dir * 2.0
		"boomer":
			rolling = false
			ball_pos.y += 0.1
			var keep := maxf(Vector2(ball_vel.x, ball_vel.z).length(), 12.0)
			ball_vel = shot_dir.rotated(Vector3.UP, randf_range(-0.22, 0.22)) * maxf(keep * 0.72, 20.0) + Vector3.UP * 12.0
			_burst(ball_pos, Color(1.0, 0.55, 0.08), 50, 11.0, 0.14)
			_burst(ball_pos, Color(0.12, 0.10, 0.10), 40, 7.0, 0.18)
			shake = 0.3
		"dizzy":
			var to_pin := course.pin - ball_pos
			var want := atan2(-to_pin.x, -to_pin.z)
			var now := atan2(-ball_vel.x, -ball_vel.z)
			ball_vel = ball_vel.rotated(Vector3.UP, clampf(angle_difference(now, want), -0.7, 0.7))
			spin_s = 0.0
		"gummy":
			ball_vel = Vector3(ball_vel.x * 0.04, -30.0, ball_vel.z * 0.04)
			spin_b = 0.0
			spin_s = 0.0
		"classic":
			bite = true
			spin_s = 0.0
		"earth":
			zero_g = 0.9
		"floaty":
			glide_t = 1.3
			ball_vel.y = maxf(ball_vel.y, 1.5)
	if not landed:
		_park_land_cam()


func _build_marker() -> void:
	# landing target: a yellow ring on the ground with a beam, as in the classic golf games
	marker = Node3D.new()
	add_child(marker)
	var t := TorusMesh.new()
	t.inner_radius = 1.3
	t.outer_radius = 1.6
	t.material = _unshaded(Color(1.0, 0.85, 0.1, 0.9))
	var ring := MeshInstance3D.new()
	ring.mesh = t
	ring.scale.y = 0.15
	ring.position.y = 0.12
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.add_child(ring)
	var c := CylinderMesh.new()
	c.top_radius = 0.12
	c.bottom_radius = 0.12
	c.height = 14.0
	c.material = _unshaded(Color(1.0, 0.9, 0.3, 0.35))
	var beam := MeshInstance3D.new()
	beam.mesh = c
	beam.position.y = 7.0
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.add_child(beam)


func _build_arc() -> void:
	# dotted preview of the ball's flight
	var s := SphereMesh.new()
	s.radius = 0.5
	s.height = 1.0
	s.radial_segments = 8
	s.rings = 4
	s.material = _unshaded(Color(1.0, 0.95, 0.6))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = s
	mm.instance_count = ARC_DOTS
	arc = MultiMeshInstance3D.new()
	arc.multimesh = mm
	arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(arc)


func _build_tracer() -> void:
	tracer_mesh = ImmediateMesh.new()
	tracer = MeshInstance3D.new()
	tracer.mesh = tracer_mesh
	var m := _unshaded(Color(1, 1, 1, 0.99))
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	tracer.material_override = m
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tracer.extra_cull_margin = 16384.0
	add_child(tracer)


# ---------------------------------------------------------------- flow

func _new_hole() -> void:
	strokes = 0
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var a := rng.randf() * TAU
	var sp := rng.randf_range(0.0, 5.0)
	wind = Vector3(cos(a), 0, sin(a)) * sp
	if _flow > 0:
		wind = Vector3.ZERO
	ball_pos = course.tee + Vector3(0, BALL_R, 0)
	if _start != Vector3.INF:
		ball_pos = _start
	_setup_shot()


func _dir() -> Vector3:
	return Vector3(sin(aim_yaw), 0, -cos(aim_yaw))


func _right() -> Vector3:
	return Vector3(cos(aim_yaw), 0, sin(aim_yaw))


func _setup_shot() -> void:
	ball_pos.y = course.height(ball_pos.x, ball_pos.z) + BALL_R
	ball_vel = Vector3.ZERO
	rolling = false
	land_cam = Vector3.INF
	impact_cam = false
	Engine.time_scale = 1.0
	spin_b = 0.0
	spin_s = 0.0
	_cut = true
	last_pos = ball_pos
	lie = course.surface(ball_pos.x, ball_pos.z)
	# in long grass the ball settles somewhere between sitting up and buried
	lie_depth = course.grass_depth(ball_pos.x, ball_pos.z) * randf_range(0.55, 1.0)
	var to_pin := course.pin - ball_pos
	pin_dist = Vector2(to_pin.x, to_pin.z).length()
	aim_yaw = atan2(to_pin.x, -to_pin.z) + _aim_off
	if lie == Course.Surf.GREEN:
		club = PUTTER
	else:
		club = PUTTER - 1
		for i in PUTTER:
			if CLUBS[i][1] <= pin_dist + 8.0:
				club = i
				break
	if _club_pick >= 0:
		club = _club_pick
	chip = clampf(pin_dist * 1.35 / 70.0, 0.12, 1.0)
	putt_max = clampf(pin_dist * 1.6, 4.0, 45.0)
	meter = 0.0
	power = 0.0
	golfer.reset_pose()
	state = State.AIM
	_update_aim()


func _update_aim() -> void:
	golfer.position = ball_pos - Vector3(0, BALL_R, 0)
	golfer.rotation = Vector3(0, -aim_yaw, 0)
	var pts := PackedVector3Array()
	if club == PUTTER:
		# putts: dots along the ground
		for i in 30:
			var p := ball_pos + _dir() * putt_max * (i + 1) / 30.0
			p.y = course.height(p.x, p.z) + 0.03
			pts.append(p)
	else:
		pts = _trajectory(ball_pos, _launch_velocity(1.0, aim_yaw), _club_spin(), 0.0)
	land_preview = pts[pts.size() - 1]
	land_preview.y = course.height(land_preview.x, land_preview.z)
	carry_preview = Vector2(land_preview.x - ball_pos.x, land_preview.z - ball_pos.z).length()
	marker.position = land_preview
	marker.visible = true
	# spread the dots evenly along the path
	var mm := arc.multimesh
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i].distance_to(pts[i - 1])
	var step := total / ARC_DOTS
	var acc := 0.0
	var j := 1
	for k in ARC_DOTS:
		var want := step * (k + 0.5)
		while j < pts.size() - 1 and acc + pts[j].distance_to(pts[j - 1]) < want:
			acc += pts[j].distance_to(pts[j - 1])
			j += 1
		var seg := pts[j].distance_to(pts[j - 1])
		var p := pts[j - 1].lerp(pts[j], clampf((want - acc) / maxf(seg, 0.001), 0.0, 1.0))
		var r := 0.035 if club == PUTTER else clampf(0.05 + p.distance_to(ball_pos) * 0.0025, 0.05, 0.5)
		mm.set_instance_transform(k, Transform3D(Basis().scaled(Vector3.ONE * r * 2.0), p))
	arc.visible = true
	course.terrain_mat.set_shader_parameter("putt_grid", 1.0 if club == PUTTER else 0.0)


func _magnus(v: Vector3, back: float, side: float) -> Vector3:
	# spin axis crossed with velocity: backspin lifts, sidespin bends
	return (_shot_right() * back - Vector3.UP * side).cross(v) * LIFT


func _shot_right() -> Vector3:
	return shot_dir.cross(Vector3.UP) if state == State.FLIGHT else _right()


func _club_spin() -> float:
	# grass between club and ball kills backspin
	return BACKSPIN[club] * (1.0 - 0.7 * lie_depth)


func _trajectory(p: Vector3, v: Vector3, back: float, side: float) -> PackedVector3Array:
	# same physics as the real flight, sampled for the preview arc and the landing camera
	var pts := PackedVector3Array([p])
	var dt := 1.0 / 30.0
	for i in 900:
		var rel := v - wind * float(Balls.LIST[kind]["wind"])
		v += (Vector3(0, -G, 0) - KD * rel.length() * rel + _magnus(v, back, side)) * dt
		back *= 1.0 - 0.05 * dt
		p += v * dt
		pts.append(p)
		if p.y <= course.height(p.x, p.z) and v.y < 0.0:
			break
	return pts


func _lie_factor() -> float:
	match lie:
		Course.Surf.ROUGH:
			# long grass wraps the club: irons and woods suffer far more than wedges
			var loft: float = CLUBS[club][2]
			return 1.0 - lie_depth * lerpf(0.5, 0.2, clampf((loft - 15.0) / 33.0, 0.0, 1.0))
		Course.Surf.WASTE, Course.Surf.ROCK:
			return 0.85
		Course.Surf.MUD:
			return 0.6
		Course.Surf.ICE:
			return 0.95
		Course.Surf.BUNKER:
			return 0.92 if club == PUTTER - 1 else 0.7
	return 1.0


func _launch_velocity(p: float, yaw: float) -> Vector3:
	var sp: float = club_speed[club] * pow(p * (chip if club == PUTTER - 1 else 1.0), 0.6) * _lie_factor() * float(Balls.LIST[kind]["dist"])
	var loft := deg_to_rad(CLUBS[club][2])
	var d := Vector3(sin(yaw), 0, -cos(yaw))
	return d * cos(loft) * sp + Vector3.UP * sin(loft) * sp


func _calibrate(carry: float, loft_deg: float, back: float) -> float:
	var lo := 10.0
	var hi := 140.0
	var loft := deg_to_rad(loft_deg)
	for it in 24:
		var sp := (lo + hi) * 0.5
		var p := Vector2.ZERO
		var v := Vector2(cos(loft), sin(loft)) * sp
		var dt := 1.0 / 60.0
		while p.y >= 0.0:
			v += (Vector2(0, -G) - KD * v.length() * v + Vector2(-v.y, v.x) * LIFT * back) * dt
			p += v * dt
		if p.x < carry:
			lo = sp
		else:
			hi = sp
	return (lo + hi) * 0.5


func _say(text: String, t := 2.5) -> void:
	message = text
	message_t = t


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		var num: int = e.physical_keycode - KEY_1
		if state == State.AIM and num >= 0 and num < Balls.LIST.size():
			_pick_ball(num)
			_update_aim()
			return
		if e.physical_keycode == KEY_F11:
			var w := get_window()
			w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
		elif e.physical_keycode == KEY_ESCAPE and not OS.has_feature("web"):
			get_tree().quit()
	if e.is_action_pressed("restart"):
		_new_hole()
		return
	if e.is_action_pressed("camera"):
		cam_mode = ((cam_mode + 1) % Cam.size()) as Cam
		_cut = state != State.AIM
		_say(CAM_NAMES[cam_mode], 0.9)
		return
	if e.is_action_pressed("ball") and state == State.AIM:
		_pick_ball(kind + 1)
		_update_aim()
		return
	if e.is_action_pressed("club_up") and state == State.AIM:
		club = maxi(club - 1, 0)
		_update_aim()
	elif e.is_action_pressed("club_down") and state == State.AIM:
		club = mini(club + 1, PUTTER)
		_update_aim()
	if not e.is_action_pressed("swing"):
		return
	match state:
		State.AIM:
			meter = 0.0
			state = State.POWER
		State.POWER:
			power = maxf(meter, 0.05)
			state = State.ACCURACY
		State.ACCURACY:
			_fire(clampf(meter / 0.14, -1.0, 1.0))
		State.FLIGHT:
			if trick_open():
				_trick()
		State.HOLED:
			_new_hole()


func _fire(err: float) -> void:
	if absf(err) < 0.12:
		err = 0.0
		_say("Perfect!", 1.2)
	if power > 1.0:
		err = clampf(err * (1.0 + (power - 1.0) * 8.0) + (power - 1.0) * signf(err + 0.001) * 1.5, -1.6, 1.6)
	if lie == Course.Surf.ROUGH or lie == Course.Surf.BUNKER or lie == Course.Surf.WASTE:
		err *= 1.4 + lie_depth
	if lie_depth > 0.0 and club != PUTTER:
		# the grass can snag and twist the face
		err += randf_range(-0.5, 0.5) * lie_depth
	err *= float(Balls.LIST[kind].get("miss", 1.0))
	state = State.SWINGING
	marker.visible = false
	arc.visible = false
	course.terrain_mat.set_shader_parameter("putt_grid", 0.0)
	golfer.swing(_launch.bind(err), club == PUTTER)


func _launch(err: float) -> void:
	strokes += 1
	last_pos = ball_pos
	hit_something = false
	_skip.clear()
	for i in course.obstacles.size():
		var o := course.obstacles[i]
		if Vector3(o.x, o.y, o.z).distance_to(ball_pos) < o.w + 0.5:
			_skip.append(i)
	flight_t = 0.0
	landed = false
	trick_ready = club != PUTTER
	glide_t = 0.0
	zero_g = 0.0
	bite = false
	pads = 5
	boosted = false
	skips = 3 if Balls.LIST[kind]["id"] == "floaty" else 0
	tee_cam = ball_pos - _dir() * 5.8 + _right() * 0.9 + Vector3(0, 2.3, 0)
	shot_dir = _dir()
	tracer_pts = PackedVector3Array([ball_pos])
	tracer_fade = 1.0
	_tracer_t = 0.0
	if club == PUTTER:
		var yaw := aim_yaw + err * deg_to_rad(3.0)
		var v0 := sqrt(2.0 * FRIC[Course.Surf.GREEN] * putt_max * minf(power, 1.1))
		if lie != Course.Surf.GREEN:
			v0 *= 0.8
		ball_vel = Vector3(sin(yaw), 0, -cos(yaw)) * v0
		rolling = true
		spin_b = 0.0
		spin_s = 0.0
		tracer_pts.clear()
	else:
		ball_vel = _launch_velocity(power, aim_yaw + err * deg_to_rad(6.0))
		spin_b = _club_spin() * clampf(power, 0.4, 1.0)
		spin_s = err * 0.9 * power
		spin_added = 0.0
		ball_q = Quaternion.IDENTITY
		shake = 0.12 * power
		_burst(ball_pos, _surf_color(lie), 26, 4.5 * power + 1.0, 0.03)
		rolling = false
		# where it is going to come down: park a camera there to watch it land
		flight_est = _park_land_cam()
	state = State.FLIGHT


func _park_land_cam() -> float:
	# puts the TV camera where the ball is due to come down; returns the seconds until it does
	var path := _trajectory(ball_pos, ball_vel, spin_b, spin_s)
	var land := path[path.size() - 1]
	land_cam = Vector3.INF
	if land.distance_to(last_pos) > 70.0:
		var side := -1.0 if spin_s > 0.0 else 1.0
		land_cam = land + shot_dir * 30.0 + _right() * side * 16.0
		land_cam.y = maxf(course.height(land_cam.x, land_cam.z), land.y) + 6.0
	return path.size() / 30.0


# ---------------------------------------------------------------- ball

func _physics_process(delta: float) -> void:
	if state != State.FLIGHT:
		return
	flight_t += delta
	if not rolling and not landed and club != PUTTER and spin_added < 0.9 * float(Balls.LIST[kind]["spin"]):
		var steer := 0.8 * float(Balls.LIST[kind]["spin"])
		# spin control: work the ball while it's in the air
		var fb := Input.get_axis("club_up", "club_down")
		var lr := Input.get_axis("aim_left", "aim_right")
		if absf(fb) + absf(lr) > 0.1:
			spin_b = clampf(spin_b + fb * steer * delta, -0.8, maxf(1.5, steer))
			spin_s = clampf(spin_s + lr * steer * delta, -maxf(1.4, steer), maxf(1.4, steer))
			spin_added += steer * delta
	for i in 4:
		if state == State.FLIGHT:
			_step(delta / 4.0)
	if not rolling:
		_tracer_t += delta
		if _tracer_t > 0.03:
			_tracer_t = 0.0
			tracer_pts.append(ball_pos)
	if flight_t > 40.0 and state == State.FLIGHT:
		_stop()


func _step(dt: float) -> void:
	if rolling:
		_roll(dt)
		return
	var rel := ball_vel - wind * float(Balls.LIST[kind]["wind"])
	var grav := G
	if zero_g > 0.0:
		# Earth switches its gravity off and sails dead straight
		zero_g -= dt
	if glide_t > 0.0:
		glide_t -= dt
		grav = G * 0.35 if ball_vel.y < 0.0 else G * 0.7
	if zero_g <= 0.0:
		ball_vel += (Vector3(0, -grav, 0) - KD * rel.length() * rel + _magnus(ball_vel, spin_b, spin_s)) * dt
	spin_b *= 1.0 - 0.05 * dt
	ball_pos += ball_vel * dt
	if not hit_something:
		for i in course.obstacles.size():
			var o := course.obstacles[i]
			if Vector3(o.x, o.y, o.z).distance_squared_to(ball_pos) < o.w * o.w and not _skip.has(i):
				hit_something = true
				landed = true
				spin_b *= 0.2
				spin_s = 0.0
				_burst(ball_pos, Color(0.4, 0.3, 0.2), 20, 4.0)
				var away := (ball_pos - Vector3(o.x, o.y, o.z)).normalized()
				ball_vel = ball_vel.bounce(away) * 0.3 + Vector3(randf_range(-1, 1), -0.5, randf_range(-1, 1))
				land_cam = Vector3.INF
				_say(course.obstacle_names[i], 1.5)
				break
	var h := course.height(ball_pos.x, ball_pos.z)
	if course.in_water(ball_pos) and skips > 0 and Vector2(ball_vel.x, ball_vel.z).length() > 5.0:
		# Floaty skims off the surface like a flat stone
		skips -= 1
		ball_pos.y = course.water_level(ball_pos.x, ball_pos.z) + BALL_R
		ball_vel = Vector3(ball_vel.x * 0.85, absf(ball_vel.y) * 0.45 + 2.5, ball_vel.z * 0.85)
		_burst(ball_pos, _surf_color(Course.Surf.WATER), 30, 5.0, 0.07)
		_say("Skip!", 0.7)
		if _flow > 0:
			print("SKIP")
		return
	if course.in_water(ball_pos):
		_burst(ball_pos, _surf_color(Course.Surf.WATER), 60, 9.0, 0.09)
		_hazard("Splash!  +1 stroke")
		return
	if ball_pos.y > h + BALL_R:
		return
	ball_pos.y = h + BALL_R
	landed = true
	var surf := course.surface(ball_pos.x, ball_pos.z)
	if surf == Course.Surf.OB:
		_hazard("Out of bounds  +1 stroke")
		return
	if Balls.LIST[kind]["bounce"] == 0.0:
		_burst(ball_pos, Balls.LIST[kind]["color"], 30, 3.0, 0.05)
		_stop()
		return
	var n := course.normal(ball_pos.x, ball_pos.z)
	var vn := ball_vel.dot(n)
	if vn < 0.0:
		var vt := ball_vel - n * vn
		var rest: float = REST[surf]
		var tang: float = TANG[surf]
		var deep := course.grass_depth(ball_pos.x, ball_pos.z)
		if deep > 0.0:
			# long grass swallows the bounce
			rest = lerpf(0.30, 0.03, deep)
			tang = lerpf(0.62, 0.18, deep)
		rest = minf(rest * float(Balls.LIST[kind]["bounce"]), 0.78)
		if -vn > 3.0:
			_burst(ball_pos, _surf_color(surf), int(clampf(-vn * 1.6, 8, 40)), clampf(-vn * 0.25, 1.5, 5.0), 0.045)
		if surf == Course.Surf.BOUNCE:
			# bouncy ground throws the ball back up, but not for ever
			pads -= 1
			rest = 0.95 if pads >= 0 else 0.3
			if pads >= 0:
				vn = minf(vn, -9.0)
				_say("Boing!", 0.6)
		elif surf == Course.Surf.MUD:
			rest = 0.0
			_say("Plugged!", 1.0)
		if bite:
			bite = false
			tang *= 0.45
			spin_b = 1.3
		ball_vel = vt * tang - n * vn * rest
		# the spinning ball bites: backspin checks it (or sucks it back), topspin kicks it on
		var g: float = GRIP[surf] * clampf(-vn / 14.0, 0.2, 1.0)
		ball_vel -= shot_dir * spin_b * 6.5 * g
		ball_vel += _shot_right() * spin_s * 2.5 * g
		spin_b *= 1.0 - 0.45 * GRIP[surf]
		spin_s *= 0.4
		if -vn * rest < 1.3:
			rolling = true


func _roll(dt: float) -> void:
	var surf := course.surface(ball_pos.x, ball_pos.z)
	if surf == Course.Surf.WATER:
		_hazard("Splash!  +1 stroke")
		return
	if surf == Course.Surf.OB:
		_hazard("Out of bounds  +1 stroke")
		return
	var v := Vector2(ball_vel.x, ball_vel.z)
	var slope := -course.gradient(ball_pos.x, ball_pos.z) * G
	var fr: float = FRIC[surf]
	var deep := course.grass_depth(ball_pos.x, ball_pos.z)
	if deep > 0.0:
		# blades drag harder the deeper they are and the faster it ploughs through
		fr = lerpf(3.5, 9.0, deep) + v.length() * deep * 1.4
	if spin_b != 0.0:
		var bite := spin_b * 3.2 * float(GRIP[surf])
		v -= Vector2(shot_dir.x, shot_dir.z) * bite * dt
		spin_b = move_toward(spin_b, 0.0, 0.9 * dt)
	if v.length() < 0.12 and absf(spin_b) * float(GRIP[surf]) < 0.25 and slope.length() < fr * 0.8:
		_stop()
		return
	if surf == Course.Surf.BOOST and v.length() > 0.2:
		# boost strips fling the ball the way it's already going
		v += v.normalized() * 34.0 * dt
		v = v.limit_length(30.0)
		if not boosted:
			boosted = true
			_say("Boost!", 0.9)
	v += slope * dt
	if Balls.LIST[kind].has("pull") and v.length() > 0.15:
		# Earth's own gravity: a putt that comes close bends toward the hole
		var hole := Vector2(course.pin.x - ball_pos.x, course.pin.z - ball_pos.z)
		if hole.length() < 4.0:
			v += hole.normalized() * 1.6 * (1.0 - hole.length() / 4.0) * dt * minf(v.length(), 2.0)
	var sp := v.length()
	if sp > 0.0:
		v -= v / sp * minf(fr * dt, sp)
	ball_pos.x += v.x * dt
	ball_pos.z += v.y * dt
	ball_pos.y = course.height(ball_pos.x, ball_pos.z) + BALL_R
	ball_vel = Vector3(v.x, 0, v.y)
	var d := Vector2(course.pin.x - ball_pos.x, course.pin.z - ball_pos.z).length()
	if d < 0.12 and sp < 3.5:
		_holed()


func _stop() -> void:
	if _flow > 0:
		print("STOP %s %.0f yd, %.0f yd to pin, %s" % [Balls.LIST[kind]["id"], last_pos.distance_to(ball_pos) * YD, ball_pos.distance_to(course.pin) * YD, Course.SURF_NAMES[course.surface(ball_pos.x, ball_pos.z)]])
	ball_vel = Vector3.ZERO
	state = State.SETTLE
	settle_t = 1.4


func _hazard(text: String) -> void:
	if _flow > 0:
		print("STOP %s %s" % [Balls.LIST[kind]["id"], text])
	strokes += 1
	_say(text, 2.5)
	ball_pos = last_pos
	ball_vel = Vector3.ZERO
	state = State.SETTLE
	settle_t = 2.2


func _holed() -> void:
	ball_pos = course.pin + Vector3(0, -0.05, 0)
	ball_vel = Vector3.ZERO
	state = State.HOLED
	var diff := strokes - Course.PAR
	var names := {-3: "Albatross!", -2: "Eagle!", -1: "Birdie!", 0: "Par", 1: "Bogey", 2: "Double Bogey", 3: "Triple Bogey"}
	var n: String = "Hole in one!!" if strokes == 1 else String(names.get(diff, "+%d" % diff))
	_say("%s\n%d strokes  -  press Space to play again" % [n, strokes], 9999.0)


# ---------------------------------------------------------------- frame

func _process(delta: float) -> void:
	message_t -= delta
	match state:
		State.AIM:
			var ax := Input.get_axis("aim_left", "aim_right")
			if absf(ax) > 0.01:
				var rate := 0.12 if club == PUTTER else 0.45
				if Input.is_key_pressed(KEY_SHIFT):
					rate *= 0.25
				aim_yaw += ax * rate * delta
				_update_aim()
		State.POWER:
			meter += 0.8 * delta
			golfer.set_backswing(minf(meter, 1.0) * (0.12 if club == PUTTER else 1.0))
			if meter >= 1.12:
				power = 1.12
				state = State.ACCURACY
		State.ACCURACY:
			meter -= 1.15 * delta
			if meter <= -0.14:
				_fire(-1.0)
		State.SETTLE:
			settle_t -= delta
			if settle_t <= 0.0:
				_setup_shot()
	# last instant of a full swing: slow motion, cut in tight on the ball
	if state == State.SWINGING and club != PUTTER and power > 0.35 and not impact_cam and golfer.impact_in < 0.16:
		impact_cam = true
		_cut = true
		Engine.time_scale = 0.18
	if impact_cam and state == State.FLIGHT and flight_t > 0.035:
		impact_cam = false
		_cut = true
		Engine.time_scale = 1.0
	shake = maxf(shake - delta * 0.35, 0.0)
	zoom = move_toward(zoom, 1.0 if state == State.AIM and Input.is_action_pressed("zoom") else 0.0, delta * 4.0)
	course.grass_mat.set_shader_parameter("ball", Vector4(ball_pos.x, ball_pos.y, ball_pos.z, 0.34))
	ball.position = ball_pos
	_update_camera(delta)
	_update_ball_face(delta)
	_draw_tracer(delta)
	_update_blur(delta)
	hud.queue_redraw()
	if _auto:
		# self-play for automated checks: taps swing on a timer
		_frames += 1
		if _frames % 45 == 0:
			if state == State.AIM:
				_pick_ball(kind + 1)
				_update_aim()
			var ev := InputEventAction.new()
			ev.action = "swing"
			ev.pressed = true
			Input.parse_input_event(ev)
		if _frames % 300 == 0:
			print("state=%d strokes=%d club=%s lie=%s pin=%.1f pos=%s" % [state, strokes, CLUBS[club][0], Course.SURF_NAMES[lie], pin_dist, ball_pos])
		return
	if _shot_path != "" and _flow > 0:
		# capture a scripted full-power drive at frame _flow (needs --fixed-fps 60)
		_frames += 1
		if _frames == 10 or _frames == 85 or _frames == 137 or _frames == _trick_at:
			var ev := InputEventAction.new()
			ev.action = "swing"
			ev.pressed = true
			Input.parse_input_event(ev)
		if _frames == _flow - 5:
			RenderingServer.render_loop_enabled = true
		if _frames == _flow:
			get_viewport().get_texture().get_image().save_png("%s_%d.png" % [_shot_path, _flow])
			_flows.pop_front()
			if _flows.is_empty():
				get_tree().quit()
				return
			_flow = _flows[0]
			RenderingServer.render_loop_enabled = _flow - _frames < 6
		return
	if _shot_path != "":
		_frames += 1
		if OS.get_cmdline_user_args().has("--zoom"):
			Input.action_press("zoom")
		if _pose >= 0.0:
			golfer.set_backswing(_pose)
		if _frames == 54:
			RenderingServer.render_loop_enabled = true
		if _frames == 60:
			get_viewport().get_texture().get_image().save_png(_shot_path)
			get_tree().quit()


func _draw_tracer(delta: float) -> void:
	tracer_mesh.clear_surfaces()
	if state != State.FLIGHT and state != State.SETTLE:
		return
	if state == State.SETTLE:
		tracer_fade = maxf(tracer_fade - delta * 0.8, 0.0)
	var pts := tracer_pts.duplicate()
	if state == State.FLIGHT and not rolling:
		pts.append(ball_pos)
	if pts.size() < 2 or tracer_fade <= 0.0:
		return
	# a camera-facing ribbon, thicker further away so it stays visible
	tracer_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in pts.size():
		var p := pts[i]
		var d := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var to_cam := (cam.position - p).normalized()
		var w := clampf(cam.position.distance_to(p) * 0.004 * tan(deg_to_rad(cam.fov * 0.5)) / 0.466, 0.012, 0.9)
		var side := d.cross(to_cam).normalized() * w
		var a := tracer_fade * (0.25 + 0.75 * float(i) / pts.size())
		var c := Color(1.0, 0.95, 0.75, a)
		tracer_mesh.surface_set_color(c)
		tracer_mesh.surface_add_vertex(p - side)
		tracer_mesh.surface_set_color(c)
		tracer_mesh.surface_add_vertex(p + side)
	tracer_mesh.surface_end()


func _update_ball_face(delta: float) -> void:
	if ball_face == null:
		return
	var moving := state == State.FLIGHT
	# grows with distance so the face stays readable while it flies
	var dist := cam.position.distance_to(ball_pos)
	var r := maxf(FACE_R, dist * 0.022 * tan(deg_to_rad(cam.fov * 0.5)) / 0.466) if moving and not rolling else FACE_R
	if state == State.HOLED:
		r = FACE_R * 0.6
	var cur := ball_face.scale.x
	r = lerpf(cur, r, 1.0 - exp(-delta * 10.0)) if cur > 0.001 else r
	ball_face.scale = Vector3.ONE * r
	# nestles down into long grass when it stops
	var sink := lie_depth * 0.04 if state <= State.SWINGING else 0.0
	ball_face.position = ball_pos + Vector3(0, r - BALL_R - sink, 0)
	var to_cam := cam.position - ball_face.position
	var facing := Quaternion.IDENTITY
	if to_cam.length() > 0.05:
		facing = Basis.looking_at(-to_cam, Vector3.UP).get_rotation_quaternion()
	if moving:
		# tumble about the true spin axis (slowed down enough for the eye to read)
		var axis := Vector3.ZERO
		if rolling:
			var flat := Vector3(ball_vel.x, 0, ball_vel.z)
			axis = Vector3.UP.cross(flat) * 2.2 + _shot_right() * maxf(spin_b, 0.0) * 14.0
		else:
			axis = _shot_right() * (5.0 + spin_b * 9.0) - Vector3.UP * spin_s * 7.0
			# hang on the scream each time the face comes round, whip through the back
			var seen := clampf((ball_q * Vector3.BACK).dot(to_cam.normalized()), 0.0, 1.0)
			axis *= lerpf(1.7, 0.45, seen)
		if axis.length() > 0.01:
			ball_q = Quaternion(axis.normalized(), minf(axis.length() * delta, 1.2)) * ball_q
		if flight_t < 0.04 and not rolling:
			ball_q = facing
	else:
		ball_q = facing if _cut or state == State.SWINGING else ball_q.slerp(facing, 1.0 - exp(-delta * 7.0))
	ball_q = ball_q.normalized()
	ball_face.basis = Basis(ball_q).scaled(Vector3.ONE * r)


func _update_blur(delta: float) -> void:
	var sz := get_viewport().get_visible_rect().size
	var real := delta / maxf(Engine.time_scale, 0.01)
	# camera pan: how far a distant point moved across the screen since the last frame
	var pan := Vector2.ZERO
	if not _cut:
		var far := _prev_cam.origin - _prev_cam.basis.z * 60.0
		if not cam.is_position_behind(far):
			pan = (cam.unproject_position(far) / sz - Vector2(0.5, 0.5)) * clampf(0.5 * 0.0167 / maxf(real, 0.001), 0.2, 1.0)
			pan = pan.limit_length(0.05)
	blur.set_shader_parameter("pan", pan)
	# speed rush: everything streaks away from the ball, which stays sharp
	var rush := 0.0
	if state == State.FLIGHT and not rolling and not impact_cam:
		var gap := cam.position.distance_to(ball_pos)
		rush = clampf(ball_vel.length() / 70.0, 0.0, 1.0) * (0.16 if gap < 2.0 else (0.07 if gap < 25.0 else 0.03))
		blur.set_shader_parameter("sharp", 0.19 if gap < 2.0 else 0.06)
		if not cam.is_position_behind(ball_pos):
			blur.set_shader_parameter("radial_center", cam.unproject_position(ball_pos) / sz)
	blur.set_shader_parameter("radial", rush)
	# the robot's whirling top
	var smear := Vector2.ZERO
	var dc := golfer.dome_center()
	if absf(golfer.spin_speed) > 5.0 and not cam.is_position_behind(dc):
		var c := cam.unproject_position(dc)
		var e := cam.unproject_position(dc + cam.global_transform.basis.x * 0.85)
		var rad := c.distance_to(e)
		blur.set_shader_parameter("spin_center", c / sz)
		blur.set_shader_parameter("spin_size", Vector2(rad, rad * 1.15) / sz)
		var tilt_dir := Vector2(1.0, 0.35).normalized()
		smear = tilt_dir * rad / sz * clampf(absf(golfer.spin_speed) / 45.0, 0.0, 0.7)
	blur.set_shader_parameter("spin_dir", smear)
	_prev_cam = cam.global_transform
	_cut = false


func _camera_goal() -> Array:
	var d := _dir()
	if _close and OS.get_cmdline_user_args().has("--front"):
		return [ball_pos + d * 1.7 + _right() * 0.6 + Vector3(0, 1.2, 0), ball_pos - _right() * 0.9 + Vector3(0, 0.85, 0)]
	if _close:
		return [ball_pos - d * 2.4 + _right() * 1.8 + Vector3(0, 1.3, 0), ball_pos - _right() * 0.7 + Vector3(0, 0.8, 0)]
	if impact_cam:
		return [ball_pos + d * 0.95 + _right() * 0.75 + Vector3(0, 0.22, 0), ball_pos - _right() * 0.12 + Vector3(0, 0.1, 0)]
	if state == State.FLIGHT or state == State.SETTLE or state == State.HOLED:
		if state == State.FLIGHT and not rolling:
			if cam_mode == Cam.BALL and not landed:
				# riding with the ball: starts out front looking back at the scream and the robot
				# shrinking away, then swings round behind it to watch the ground come up
				var turn := smoothstep(0.35, 0.75, flight_t / maxf(flight_est, 0.5))
				var ang := lerpf(0.55, PI - 0.6, turn)
				var out := (shot_dir * cos(ang) + _shot_right() * sin(ang)) * 0.52
				return [ball_pos + out + Vector3(0, lerpf(0.05, 0.17, turn), 0), ball_pos + Vector3(0, 0.03, 0)]
		if cam_mode == Cam.TEE and state != State.HOLED and ball_pos.distance_to(tee_cam) > 8.0:
			return [tee_cam, ball_pos]
		# long shots: once it starts coming down, cut to the camera waiting at the landing zone
		if cam_mode == Cam.TV and land_cam != Vector3.INF and (ball_vel.y < 0.0 or rolling or state != State.FLIGHT) and ball_pos.distance_to(land_cam) < 140.0 and Vector2(ball_pos.x - land_cam.x, ball_pos.z - land_cam.z).length() > 16.0:
			return [land_cam, ball_pos]
		var back := 4.5 if rolling or state != State.FLIGHT else 9.0
		var up := 2.0 if rolling or state != State.FLIGHT else 3.2
		return [ball_pos - shot_dir * back + Vector3(0, up, 0), ball_pos]
	if club == PUTTER:
		return [ball_pos - d * 3.8 + _right() * 0.3 + Vector3(0, 1.8, 0), ball_pos + d * 7.0]
	# behind the ball, golfer on the left of the frame, fairway opening up ahead
	var look := ball_pos + d * 40.0
	look.y = maxf(course.height(look.x, look.z), ball_pos.y - 3.0) + 1.5
	return [ball_pos - d * 5.8 + _right() * 0.9 + Vector3(0, 2.3, 0), look]


func _riding() -> bool:
	return cam_mode == Cam.BALL and state == State.FLIGHT and not rolling and not landed and not impact_cam


func _camera_fov() -> float:
	if impact_cam:
		return 42.0
	if _riding():
		return 46.0
	if cam_mode == Cam.TEE and state != State.AIM and cam.position.distance_to(tee_cam) < 1.0:
		return clampf(rad_to_deg(2.0 * atan(8.0 / maxf(cam.position.distance_to(ball_pos), 1.0))), 5.0, 50.0)
	if land_cam != Vector3.INF and cam.position.distance_to(land_cam) < 1.0:
		# broadcast zoom: hold the ball at a readable size however far off it is
		return clampf(rad_to_deg(2.0 * atan(9.0 / maxf(cam.position.distance_to(ball_pos), 1.0))), 11.0, 50.0)
	if (state == State.FLIGHT or state == State.SETTLE) and rolling and ball_pos.distance_to(course.pin) < 12.0:
		return 34.0
	return lerpf(50.0, 13.0, zoom * zoom * (3.0 - 2.0 * zoom))


func _update_camera(delta: float) -> void:
	var goal := _camera_goal()
	if zoom > 0.0:
		goal[1] = (goal[1] as Vector3).lerp(land_preview + Vector3(0, 2, 0), zoom)
	var jump: bool = (goal[0] as Vector3).distance_to(cam.position) > 40.0
	var cutting := jump or (_cut and state != State.AIM)
	if cutting:
		cam.position = goal[0]
		cam_look = goal[1]
		_cut = true
	# the ball cam is bolted to the ball; the others drift after it
	var k := 1.0 if _riding() else 1.0 - exp(-delta * (5.0 if state == State.FLIGHT else 3.5))
	var p: Vector3 = cam.position.lerp(goal[0], k)
	p.y = maxf(p.y, course.height(p.x, p.z) + (0.12 if impact_cam or _riding() else 0.6))
	cam.position = p
	cam_look = goal[1] if _riding() else cam_look.lerp(goal[1], 1.0 - exp(-delta * 8.0))
	var fov := _camera_fov()
	cam.fov = fov if cutting else lerpf(cam.fov, fov, 1.0 - exp(-delta * 7.0))
	if cam.position.distance_squared_to(cam_look) > 0.01:
		cam.look_at(cam_look, Vector3.UP)
	if shake > 0.0:
		cam.rotation += Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake * 0.12


func _snap_camera() -> void:
	var goal := _camera_goal()
	cam.position = goal[0]
	cam_look = goal[1]
	cam.look_at(cam_look, Vector3.UP)
