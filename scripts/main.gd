extends Node3D
## Dumb Golf - first playable: one hole, behind-the-golfer camera, 3-click swing.

enum State { AIM, POWER, ACCURACY, SWINGING, FLIGHT, SETTLE, HOLED }

const G := 9.81
const KD := 0.0016
const BALL_R := 0.035
const YD := 1.0936
# name, carry in metres, loft in degrees
const CLUBS := [["Driver", 240.0, 15.0], ["3 Wood", 215.0, 17.0], ["5 Iron", 180.0, 21.0], ["7 Iron", 150.0, 26.0],
	["9 Iron", 120.0, 32.0], ["Pitching Wedge", 100.0, 38.0], ["Sand Wedge", 70.0, 48.0], ["Putter", 0.0, 0.0]]
const PUTTER := 7
# per surface: rough, fairway, green, bunker, water, tee, ob
const REST := [0.22, 0.42, 0.36, 0.05, 0.0, 0.42, 0.2]
const TANG := [0.50, 0.78, 0.72, 0.15, 0.0, 0.78, 0.5]
const FRIC := [7.0, 2.4, 1.0, 14.0, 20.0, 2.4, 7.0]

var course: Course
var golfer: Golfer
var cam: Camera3D
var hud: Control
var ball: MeshInstance3D
var ball_dot: MeshInstance3D
var marker: Node3D
var ball_face: Node3D
var ball_roll := 0.0
const FACE_R := 0.065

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

var ball_pos := Vector3.ZERO
var ball_vel := Vector3.ZERO
var last_pos := Vector3.ZERO
var rolling := false
var curve := 0.0
var side_dir := Vector3.ZERO
var shot_dir := Vector3.FORWARD
var tree_hit := false
var flight_t := 0.0
var settle_t := 0.0
var cam_look := Vector3.ZERO
var _shot_path := ""
var _frames := 0
var _auto := false
var _pose := -1.0
var _close := false


func _ready() -> void:
	_setup_input()
	_setup_world()
	course = Course.new()
	add_child(course)
	course.build()
	for c in CLUBS:
		club_speed.append(_calibrate(c[1], c[2]) if c[1] > 0.0 else 0.0)

	golfer = Golfer.new()
	add_child(golfer)
	_build_ball()
	_build_marker()
	cam = Camera3D.new()
	cam.fov = 55.0
	cam.far = 900.0
	add_child(cam)
	cam.make_current()
	if not OS.has_feature("web"):
		var ca := CameraAttributesPractical.new()
		ca.dof_blur_far_enabled = true
		ca.dof_blur_far_distance = 170.0
		ca.dof_blur_far_transition = 260.0
		ca.dof_blur_amount = 0.05
		cam.attributes = ca
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Control.new()
	hud.set_script(load("res://scripts/hud.gd"))
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set("game", self)
	layer.add_child(hud)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_shot_path = a.trim_prefix("--shot=")
		if a == "--auto":
			_auto = true
		if a == "--close":
			_close = true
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
	sun.rotation_degrees = Vector3(-31.0, 112.0, 0.0)
	sun.light_color = Color(1.0, 0.92, 0.78)
	sun.light_energy = 1.55
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 260.0
	sun.shadow_blur = 1.4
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
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.5, 0.66, 0.85)
	env.fog_density = 0.0006
	env.fog_aerial_perspective = 0.5
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.05
	if not web:
		env.glow_enabled = true
		env.glow_intensity = 0.5
		env.glow_bloom = 0.04
		env.ssao_enabled = true
		env.ssao_intensity = 2.2
		env.ssil_enabled = true
		env.ssr_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_ball() -> void:
	var s := SphereMesh.new()
	s.radius = BALL_R
	s.height = BALL_R * 2.0
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1)
	m.roughness = 0.25
	s.material = m
	ball = MeshInstance3D.new()
	ball.mesh = s
	add_child(ball)
	if ResourceLoader.exists("res://models/ball.glb"):
		# the screaming ball: a face that always looks at the camera (the model has no back)
		var inner := (load("res://models/ball.glb") as PackedScene).instantiate() as Node3D
		var box := AABB()
		for n in inner.find_children("*", "MeshInstance3D", true, false):
			box = box.merge((n as MeshInstance3D).get_aabb()) if box.size != Vector3.ZERO else (n as MeshInstance3D).get_aabb()
		var k := 2.0 / maxf(box.size.x, 0.001)
		inner.scale = Vector3.ONE * k
		inner.position = -box.get_center() * k
		inner.position.z = -box.position.z * k - 0.35
		ball_face = Node3D.new()
		ball_face.add_child(inner)
		add_child(ball_face)
		ball.mesh = null
	# small constant-size dot so the ball is always easy to follow in the air
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	var gr := Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 1))
	gr.set_color(1, Color(1, 1, 1, 0))
	gr.add_point(0.55, Color(1, 1, 1, 1))
	gt.gradient = gr
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.albedo_texture = gt
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	dm.fixed_size = true
	dm.no_depth_test = true
	var q := QuadMesh.new()
	q.size = Vector2(0.012, 0.012)
	q.material = dm
	ball_dot = MeshInstance3D.new()
	ball_dot.mesh = q
	ball_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball_dot.visible = false
	ball.add_child(ball_dot)


func _build_marker() -> void:
	marker = Node3D.new()
	add_child(marker)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.85, 0.1, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var t := TorusMesh.new()
	t.inner_radius = 1.3
	t.outer_radius = 1.6
	t.material = m
	var ring := MeshInstance3D.new()
	ring.mesh = t
	ring.scale.y = 0.15
	ring.position.y = 0.12
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.add_child(ring)
	var m2 := m.duplicate() as StandardMaterial3D
	m2.albedo_color = Color(1.0, 0.9, 0.3, 0.35)
	var c := CylinderMesh.new()
	c.top_radius = 0.12
	c.bottom_radius = 0.12
	c.height = 14.0
	c.material = m2
	var beam := MeshInstance3D.new()
	beam.mesh = c
	beam.position.y = 7.0
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.add_child(beam)


# ---------------------------------------------------------------- flow

func _new_hole() -> void:
	strokes = 0
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var a := rng.randf() * TAU
	var sp := rng.randf_range(0.0, 5.0)
	wind = Vector3(cos(a), 0, sin(a)) * sp
	ball_pos = course.tee + Vector3(0, BALL_R, 0)
	_setup_shot()


func _dir() -> Vector3:
	return Vector3(sin(aim_yaw), 0, -cos(aim_yaw))


func _right() -> Vector3:
	return Vector3(cos(aim_yaw), 0, sin(aim_yaw))


func _setup_shot() -> void:
	ball_pos.y = course.height(ball_pos.x, ball_pos.z) + BALL_R
	ball_vel = Vector3.ZERO
	rolling = false
	last_pos = ball_pos
	lie = course.surface(ball_pos.x, ball_pos.z)
	var to_pin := course.pin - ball_pos
	pin_dist = Vector2(to_pin.x, to_pin.z).length()
	aim_yaw = atan2(to_pin.x, -to_pin.z)
	if lie == Course.Surf.GREEN:
		club = PUTTER
	else:
		club = PUTTER - 1
		for i in PUTTER:
			if CLUBS[i][1] <= pin_dist + 8.0:
				club = i
				break
	putt_max = clampf(pin_dist * 1.6, 4.0, 45.0)
	meter = 0.0
	power = 0.0
	golfer.reset_pose()
	ball_dot.visible = false
	state = State.AIM
	_update_aim()


func _update_aim() -> void:
	golfer.position = ball_pos - Vector3(0, BALL_R, 0)
	golfer.rotation = Vector3(0, -aim_yaw, 0)
	var land := ball_pos
	if club == PUTTER:
		land = ball_pos + _dir() * putt_max
		land.y = course.height(land.x, land.z)
	else:
		land = _preview_landing()
	carry_preview = Vector2(land.x - ball_pos.x, land.z - ball_pos.z).length()
	marker.position = land
	marker.visible = true


func _lie_factor() -> float:
	if lie == Course.Surf.ROUGH:
		return 0.9
	if lie == Course.Surf.BUNKER:
		return 0.92 if club == PUTTER - 1 else 0.7
	return 1.0


func _launch_velocity(p: float, yaw: float) -> Vector3:
	var sp: float = club_speed[club] * pow(p, 0.6) * _lie_factor()
	var loft := deg_to_rad(CLUBS[club][2])
	var d := Vector3(sin(yaw), 0, -cos(yaw))
	return d * cos(loft) * sp + Vector3.UP * sin(loft) * sp


func _preview_landing() -> Vector3:
	var p := ball_pos
	var v := _launch_velocity(1.0, aim_yaw)
	var dt := 1.0 / 30.0
	for i in 600:
		v += (Vector3(0, -G, 0) - KD * v.length() * v) * dt
		p += v * dt
		if p.y <= course.height(p.x, p.z):
			break
	p.y = course.height(p.x, p.z)
	return p


func _calibrate(carry: float, loft_deg: float) -> float:
	var lo := 10.0
	var hi := 140.0
	var loft := deg_to_rad(loft_deg)
	for it in 24:
		var sp := (lo + hi) * 0.5
		var p := Vector2.ZERO
		var v := Vector2(cos(loft), sin(loft)) * sp
		var dt := 1.0 / 60.0
		while p.y >= 0.0:
			v += (Vector2(0, -G) - KD * v.length() * v) * dt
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
		if e.physical_keycode == KEY_F11:
			var w := get_window()
			w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
		elif e.physical_keycode == KEY_ESCAPE and not OS.has_feature("web"):
			get_tree().quit()
	if e.is_action_pressed("restart"):
		_new_hole()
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
		State.HOLED:
			_new_hole()


func _fire(err: float) -> void:
	if absf(err) < 0.12:
		err = 0.0
		_say("Perfect!", 1.2)
	if power > 1.0:
		err = clampf(err * (1.0 + (power - 1.0) * 8.0) + (power - 1.0) * signf(err + 0.001) * 1.5, -1.6, 1.6)
	if lie == Course.Surf.ROUGH or lie == Course.Surf.BUNKER:
		err *= 1.4
	state = State.SWINGING
	marker.visible = false
	golfer.swing(_launch.bind(err), club == PUTTER)


func _launch(err: float) -> void:
	strokes += 1
	last_pos = ball_pos
	tree_hit = false
	flight_t = 0.0
	shot_dir = _dir()
	if club == PUTTER:
		var yaw := aim_yaw + err * deg_to_rad(3.0)
		var v0 := sqrt(2.0 * FRIC[Course.Surf.GREEN] * putt_max * minf(power, 1.1))
		if lie != Course.Surf.GREEN:
			v0 *= 0.8
		ball_vel = Vector3(sin(yaw), 0, -cos(yaw)) * v0
		rolling = true
		curve = 0.0
	else:
		ball_vel = _launch_velocity(power, aim_yaw + err * deg_to_rad(6.0))
		side_dir = _right()
		curve = err * 5.0 * power
		rolling = false
		ball_dot.visible = ball_face == null
	state = State.FLIGHT


# ---------------------------------------------------------------- ball

func _physics_process(delta: float) -> void:
	if state != State.FLIGHT:
		return
	flight_t += delta
	for i in 4:
		if state == State.FLIGHT:
			_step(delta / 4.0)
	if flight_t > 40.0 and state == State.FLIGHT:
		_stop()


func _step(dt: float) -> void:
	if rolling:
		_roll(dt)
		return
	var rel := ball_vel - wind
	ball_vel += (Vector3(0, -G, 0) - KD * rel.length() * rel + side_dir * curve) * dt
	ball_pos += ball_vel * dt
	if not tree_hit:
		for t in course.trees:
			var c := Vector3(t.x, t.y, t.z)
			var hit_canopy := c.distance_squared_to(ball_pos) < t.w * t.w * 0.8
			var hit_trunk := ball_pos.y < t.y and Vector2(t.x - ball_pos.x, t.z - ball_pos.z).length_squared() < 0.3
			if hit_canopy or hit_trunk:
				tree_hit = true
				curve = 0.0
				if hit_trunk:
					ball_vel = Vector3(-ball_vel.x, ball_vel.y, -ball_vel.z) * 0.35
				else:
					ball_vel = ball_vel * 0.22 + Vector3(randf_range(-2, 2), -1.0, randf_range(-2, 2))
				_say("Tree!", 1.5)
				break
	var h := course.height(ball_pos.x, ball_pos.z)
	if course.in_water(ball_pos):
		_hazard("Splash!  +1 stroke")
		return
	if ball_pos.y > h + BALL_R:
		return
	ball_pos.y = h + BALL_R
	var surf := course.surface(ball_pos.x, ball_pos.z)
	if surf == Course.Surf.OB:
		_hazard("Out of bounds  +1 stroke")
		return
	var n := course.normal(ball_pos.x, ball_pos.z)
	var vn := ball_vel.dot(n)
	if vn < 0.0:
		var vt := ball_vel - n * vn
		ball_vel = vt * TANG[surf] - n * vn * REST[surf]
		curve = 0.0
		if -vn * REST[surf] < 1.3:
			rolling = true
			ball_dot.visible = false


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
	if v.length() < 0.12 and slope.length() < fr * 0.8:
		_stop()
		return
	v += slope * dt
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
	ball_vel = Vector3.ZERO
	ball_dot.visible = false
	state = State.SETTLE
	settle_t = 1.2


func _hazard(text: String) -> void:
	strokes += 1
	_say(text, 2.5)
	ball_pos = last_pos
	ball_vel = Vector3.ZERO
	ball_dot.visible = false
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
	ball.position = ball_pos
	_update_camera(delta)
	_update_ball_face(delta)
	hud.queue_redraw()
	if _auto:
		# self-play for automated checks: taps swing on a timer
		_frames += 1
		if _frames % 45 == 0:
			var ev := InputEventAction.new()
			ev.action = "swing"
			ev.pressed = true
			Input.parse_input_event(ev)
		if _frames % 300 == 0:
			print("state=%d strokes=%d club=%s lie=%s pin=%.1f pos=%s" % [state, strokes, CLUBS[club][0], Course.SURF_NAMES[lie], pin_dist, ball_pos])
		return
	if _shot_path != "":
		_frames += 1
		if _pose >= 0.0:
			golfer.set_backswing(_pose)
		if _frames == 34:
			RenderingServer.render_loop_enabled = true
		if _frames == 40:
			get_viewport().get_texture().get_image().save_png(_shot_path)
			get_tree().quit()


func _update_ball_face(delta: float) -> void:
	if ball_face == null:
		return
	var moving := state == State.FLIGHT
	# grows with distance so the face stays readable while it flies
	var dist := cam.position.distance_to(ball_pos)
	var r := maxf(FACE_R, dist * 0.016) if moving and not rolling else FACE_R
	if state == State.HOLED:
		r = FACE_R * 0.6
	var cur := ball_face.scale.x
	r = lerpf(cur, r, 1.0 - exp(-delta * 10.0)) if cur > 0.001 else r
	ball_face.scale = Vector3.ONE * r
	ball_face.position = ball_pos + Vector3(0, r - BALL_R, 0)
	var to_cam := cam.position - ball_face.position
	if to_cam.length() > 0.05:
		# model's face is +Z, look_at points -Z, so look away from the camera
		ball_face.look_at(ball_face.position - to_cam, Vector3.UP)
	if moving:
		if rolling:
			ball_roll += ball_vel.length() * delta / FACE_R * 0.5
		else:
			ball_roll = sin(flight_t * 31.0) * 0.22
	else:
		ball_roll = lerp_angle(ball_roll, 0.0, 1.0 - exp(-delta * 6.0))
	ball_face.rotate_object_local(Vector3.BACK, ball_roll)


func _camera_goal() -> Array:
	var d := _dir()
	if _close:
		return [ball_pos - d * 2.4 + _right() * 1.6 + Vector3(0, 1.3, 0), ball_pos - _right() * 0.6 + Vector3(0, 0.9, 0)]
	if state == State.FLIGHT or state == State.SETTLE or state == State.HOLED:
		var back := 4.5 if rolling or state != State.FLIGHT else 9.0
		var up := 2.0 if rolling or state != State.FLIGHT else 3.2
		return [ball_pos - shot_dir * back + Vector3(0, up, 0), ball_pos]
	if club == PUTTER:
		return [ball_pos - d * 3.6 - _right() * 0.25 + Vector3(0, 1.7, 0), ball_pos + d * 7.0]
	var look := ball_pos + d * 45.0
	look.y = maxf(course.height(look.x, look.z), ball_pos.y - 3.0) + 1.0
	return [ball_pos - d * 5.2 + _right() * 0.35 + Vector3(0, 2.2, 0), look]


func _update_camera(delta: float) -> void:
	var goal := _camera_goal()
	var k := 1.0 - exp(-delta * (5.0 if state == State.FLIGHT else 3.5))
	var p: Vector3 = cam.position.lerp(goal[0], k)
	p.y = maxf(p.y, course.height(p.x, p.z) + 0.6)
	cam.position = p
	cam_look = cam_look.lerp(goal[1], 1.0 - exp(-delta * 8.0))
	if cam.position.distance_squared_to(cam_look) > 0.01:
		cam.look_at(cam_look, Vector3.UP)


func _snap_camera() -> void:
	var goal := _camera_goal()
	cam.position = goal[0]
	cam_look = goal[1]
	cam.look_at(cam_look, Vector3.UP)
