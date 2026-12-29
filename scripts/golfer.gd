class_name Golfer
extends Node3D
## The golfer. Local space: ball at the origin, aim is -Z, golfer stands on the left facing +X.
## Uses res://models/golfer.fbx (Meshy model with the Mixamo "golf_drive" animation).
## A models/golfer.glb next to a desktop build overrides it, so new models can be tried without a rebuild.

# times inside the golf_drive animation
const T_TOP := 0.95
const T_IMPACT := 1.21
# where the ball sits relative to the model's feet (model faces +Z, swings toward +X)
const BALL_IN_MODEL := Vector3(-0.05, 0.0, 0.93)

var _model: Node3D
var _anim: AnimationPlayer
var _clip := ""
var _club: Node3D
var _on_impact := Callable()
var _putt_tween: Tween

# robot golfer: no swing animation, the whole top half spins on the legs
const WIND_UP := 5.2          # radians it winds back at full power (about 300 degrees)
const EXTRA_TURNS := 2        # full spins before the club meets the ball
var _robot := false
var _sk: Skeleton3D
var _spine := -1
var _spine_axis := Vector3.UP
var _spin := 0.0
var _spin_tween: Tween


func _ready() -> void:
	_model = _load_model()
	if _model == null:
		push_warning("No golfer model found")
		return
	add_child(_model)
	if _robot:
		_setup_robot()
		_attach_club.call_deferred()
		return
	_fix_materials()
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	if players.size() > 0:
		_anim = players[0]
		for a in _anim.get_animation_list():
			var low := String(a).to_lower()
			if _clip == "" or "golf" in low or "swing" in low or "drive" in low:
				_clip = a
		if _clip != "":
			_anim.get_animation(_clip).loop_mode = Animation.LOOP_NONE
	_model.rotation.y = PI / 2.0
	_model.position = -(Basis(Vector3.UP, PI / 2.0) * BALL_IN_MODEL)
	_pose_at(0.0)
	_attach_club.call_deferred()


func _setup_robot() -> void:
	_sk = _model.find_children("*", "Skeleton3D", true, false)[0]
	var hand := Vector3.ZERO
	for i in _sk.get_bone_count():
		var nm := _sk.get_bone_name(i)
		if nm.ends_with("Spine"):
			_spine = i
		if nm.ends_with("RightHand"):
			hand = (_sk.global_transform * _sk.get_bone_global_rest(i)).origin - _model.global_position
	# world "up" as seen from inside the spine bone, so the spin stays level
	var up_s := (_sk.global_transform.basis.inverse() * Vector3.UP).normalized()
	_spine_axis = (_sk.get_bone_global_rest(_spine).basis.inverse() * up_s).normalized()
	# faces down the fairway with the club held out to its right, where the ball sits
	var club_len := 1.0
	var reach := sqrt(maxf(club_len * club_len - hand.y * hand.y, 0.04))
	var radius := Vector2(hand.x, hand.z).length() + reach
	_model.rotation.y = PI
	_model.position = Vector3(-radius, 0, 0)


func _set_spin(a: float) -> void:
	_spin = a
	if _sk and _spine >= 0:
		_sk.set_bone_pose_rotation(_spine, _sk.get_bone_rest(_spine).basis.get_rotation_quaternion() * Quaternion(_spine_axis, a))


func _robot_swing(on_impact: Callable, putt: bool) -> void:
	if _spin_tween:
		_spin_tween.kill()
	var from := _spin
	# impact happens each time the angle is a whole number of turns
	var hit := 0.0 if putt else TAU * EXTRA_TURNS
	var d1 := hit - from
	var t1 := 0.22 if putt else 0.5 + 0.09 * d1 / TAU
	var d2 := 0.6 * d1 if putt else TAU * 3.0
	var t2 := 3.0 * d2 * t1 / (2.0 * d1) if d1 > 0.01 else 0.3
	_spin_tween = create_tween()
	_spin_tween.tween_method(_set_spin, from, hit, t1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_spin_tween.tween_callback(on_impact)
	_spin_tween.tween_method(_set_spin, hit, hit + d2, t2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if putt:
		_spin_tween.tween_method(_set_spin, hit + d2, 0.0, 0.5).set_trans(Tween.TRANS_SINE)


func _load_model() -> Node3D:
	if ResourceLoader.exists("res://models/robot_golfer.scn"):
		_robot = true
		return (load("res://models/robot_golfer.scn") as PackedScene).instantiate() as Node3D
	if not OS.has_feature("web"):
		var path := OS.get_executable_path().get_base_dir().path_join("models/golfer.glb")
		if FileAccess.file_exists(path):
			var doc := GLTFDocument.new()
			var state := GLTFState.new()
			if doc.append_from_file(path, state) == OK:
				return doc.generate_scene(state) as Node3D
	for p in ["res://models/golfer.fbx", "res://models/golfer.glb"]:
		if ResourceLoader.exists(p):
			var ps: PackedScene = load(p)
			if ps:
				return ps.instantiate() as Node3D
	return null


func _fix_materials() -> void:
	# the FBX only wires up colour + normal; add the roughness map and keep him non-metallic
	for n in _model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null:
				continue
			m.metallic = 0.0
			m.roughness = 1.0
			if m.roughness_texture == null and ResourceLoader.exists("res://models/golfer_2.png"):
				m.roughness_texture = load("res://models/golfer_2.png")
				m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED


func _pose_at(t: float) -> void:
	if _anim == null or _clip == "":
		return
	if _anim.current_animation != _clip:
		_anim.play(_clip)
	_anim.speed_scale = 0.0
	_anim.seek(t, true)


func _attach_club() -> void:
	# a driver held rigidly in the right hand, pointed at the ball in the address pose
	var l := _model.find_children("*", "Skeleton3D", true, false)
	if l.size() == 0:
		return
	var sk: Skeleton3D = l[0]
	var bone := -1
	for i in sk.get_bone_count():
		if sk.get_bone_name(i).ends_with("RightHand"):
			bone = i
	if bone < 0:
		return
	_pose_at(0.0)
	if _anim:
		_anim.advance(0.0)
	var att := BoneAttachment3D.new()
	sk.add_child(att)
	att.bone_idx = bone
	_club = Node3D.new()
	att.add_child(_club)
	# grip sits in the palm (knuckle bone), not at the wrist
	var grip := (sk.global_transform * sk.get_bone_global_pose(bone)).origin
	for i in sk.get_bone_count():
		if sk.get_bone_name(i).ends_with("RightHandMiddle1"):
			grip = (sk.global_transform * sk.get_bone_global_pose(i)).origin
	# rest the club head just behind the ball so the ball stays in view
	var target := global_position + Vector3(0, 0.02, 0) + global_transform.basis.z * 0.11
	# -Z runs down the shaft to the ball, +Y (the toe of the club) points away from the golfer.
	# looking_at gives a clean, unscaled basis (the skeleton itself is scaled x100)
	_club.global_transform = Transform3D(Basis(), grip).looking_at(target, global_transform.basis.x)
	var length := grip.distance_to(target)
	if not _add_club_model(length):
		_add_simple_club(length)


func _add_club_model(length: float) -> bool:
	# Fits models/club.glb to the hands whichever way the model happens to be lying.
	if not ResourceLoader.exists("res://models/club.glb"):
		return false
	var scene := (load("res://models/club.glb") as PackedScene).instantiate() as Node3D
	var meshes := scene.find_children("*", "MeshInstance3D", true, false)
	if meshes.size() == 0:
		return false
	var mi := meshes[0] as MeshInstance3D
	var verts: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var step := maxi(verts.size() / 6000, 1)
	var pts: Array[Vector3] = []
	var mean := Vector3.ZERO
	for i in range(0, verts.size(), step):
		pts.append(verts[i])
		mean += verts[i]
	mean /= pts.size()
	# long axis of the club (power iteration on the spread of its points)
	var axis := mi.get_aabb().size.normalized()
	for it in 12:
		var acc := Vector3.ZERO
		for p in pts:
			var q := p - mean
			acc += q * q.dot(axis)
		axis = acc.normalized()
	var lo := 1e9
	var hi := -1e9
	for p in pts:
		var t := (p - mean).dot(axis)
		lo = minf(lo, t)
		hi = maxf(hi, t)
	# the head is the end that sticks out sideways from the shaft
	var span := hi - lo
	var off_lo := Vector3.ZERO
	var off_hi := Vector3.ZERO
	var mid := Vector3.ZERO
	var nmid := 0
	for p in pts:
		var t := (p - mean).dot(axis)
		if t > lo + span * 0.35 and t < lo + span * 0.65:
			mid += p - axis * (p - mean).dot(axis)
			nmid += 1
	mid /= maxi(nmid, 1)
	var n_lo := 0
	var n_hi := 0
	for p in pts:
		var t := (p - mean).dot(axis)
		var perp := (p - axis * t) - mid
		if t < lo + span * 0.06:
			off_lo += perp
			n_lo += 1
		elif t > hi - span * 0.06:
			off_hi += perp
			n_hi += 1
	off_lo /= maxi(n_lo, 1)
	off_hi /= maxi(n_hi, 1)
	var toe := off_hi
	var butt := mid + axis * lo
	if off_lo.length() > off_hi.length():
		axis = -axis
		toe = off_lo
		butt = mid - axis * hi
	toe = (toe - axis * toe.dot(axis)).normalized()
	# hands hold it a little below the butt end; scale so the head reaches the ball
	var hold := 0.15
	var s := length / (span * (1.0 - hold))
	var ez := -axis
	var ey := toe
	var ex := ey.cross(ez).normalized()
	var fit := Basis(ex, ey, ez).transposed()
	var origin := butt + axis * span * hold
	scene.transform = Transform3D(fit.scaled(Vector3.ONE * s), -(fit * origin) * s)
	_club.add_child(scene)
	return true


func _add_simple_club(length: float) -> void:
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.011
	shaft.bottom_radius = 0.008
	shaft.height = length + 0.14
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.75, 0.76, 0.8)
	sm.metallic = 0.9
	sm.roughness = 0.25
	shaft.material = sm
	var sh := MeshInstance3D.new()
	sh.mesh = shaft
	sh.rotation.x = PI / 2.0
	sh.position.z = -(length - 0.14) / 2.0
	_club.add_child(sh)
	var head := SphereMesh.new()
	head.radius = 0.06
	head.height = 0.085
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0.04, 0.04, 0.05)
	hm.metallic = 0.6
	hm.roughness = 0.2
	head.material = hm
	var h := MeshInstance3D.new()
	h.mesh = head
	h.scale = Vector3(1.0, 1.0, 1.5)
	h.position = Vector3(0, 0.02, -length + 0.03)
	_club.add_child(h)


## 0 = at address, 1 = top of the backswing
func set_backswing(t: float) -> void:
	if _robot:
		_set_spin(-WIND_UP * clampf(t, 0.0, 1.0))
		return
	_pose_at(T_TOP * clampf(t, 0.0, 1.0))


## Plays the swing from wherever the backswing got to; calls `on_impact` as the club meets the ball.
func swing(on_impact: Callable, putt := false) -> void:
	if _robot:
		_robot_swing(on_impact, putt)
		return
	if _anim == null or _clip == "":
		on_impact.call()
		return
	if putt:
		# little tap: ease the short backswing back to address
		var from := _anim.current_animation_position
		if _putt_tween:
			_putt_tween.kill()
		_putt_tween = create_tween()
		_putt_tween.tween_method(_pose_at, from, 0.0, 0.14)
		_putt_tween.tween_callback(on_impact)
		return
	_on_impact = on_impact
	_anim.speed_scale = 1.7


func _process(_delta: float) -> void:
	if _on_impact.is_valid() and _anim and _anim.current_animation_position >= T_IMPACT:
		var cb := _on_impact
		_on_impact = Callable()
		_anim.speed_scale = 1.0
		cb.call()


func reset_pose() -> void:
	if _robot:
		if _spin_tween:
			_spin_tween.kill()
		_set_spin(0.0)
		return
	_on_impact = Callable()
	if _putt_tween:
		_putt_tween.kill()
	_pose_at(0.0)
