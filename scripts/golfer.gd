class_name Golfer
extends Node3D
## The robot golfer. Local space: ball at the origin, aim is -Z.
## The robot faces down the fairway with the ball off its right side. No swing animation:
## the bowl tilts toward the ball while aiming, then the dome (arms, head, club) spins on it.
## Re-skinned model: res://models/robot_golfer.scn (built from robot.fbx by tools/rig).

const TILT := 0.56            # how far the bowl leans toward the ball at address (radians, ~32 deg)
const WIND_UP := 5.2          # how far it winds back at full power (~300 deg)
const EXTRA_TURNS := 2        # full spins before the club meets the ball
const CLUB_LEN := 1.12

var _model: Node3D
var _sk: Skeleton3D
var _club: Node3D
var _bowl := -1               # Spine bone: tilts
var _dome := -1               # Spine2 bone: spins
var _hand := -1
var _tilt_axis := Vector3.FORWARD
var _spin_axis := Vector3.UP
var _spin := 0.0
var _tilt := 0.0
var _spin_tween: Tween
var _head := -1
var _head_yaw := Vector3.UP
var _head_nod := Vector3.RIGHT
var spin_speed := 0.0         # radians per second, for blur
var impact_in := -1.0         # seconds until the club meets the ball (-1 = not swinging)
var _last_spin := 0.0
var _swoosh: MeshInstance3D
var _swoosh_mesh := ImmediateMesh.new()
var _club_len := 1.0
var _tilt_tween: Tween


func _ready() -> void:
	_model = (load("res://models/robot_golfer.scn") as PackedScene).instantiate() as Node3D
	add_child(_model)
	_sk = _model.find_children("*", "Skeleton3D", true, false)[0]
	for i in _sk.get_bone_count():
		var nm := _sk.get_bone_name(i)
		if nm.ends_with("Spine"):
			_bowl = i
		elif nm.ends_with("Spine2"):
			_dome = i
		elif nm.ends_with("RightHand"):
			_hand = i
		elif nm.ends_with("_Head"):
			_head = i
	_toon_materials()
	# axes expressed in each bone's own frame (the armature is rotated and scaled x100)
	var rel := _model.global_transform.basis.inverse() * _sk.global_transform.basis
	var up_s := (rel.inverse() * Vector3.UP).normalized()
	var fwd_s := (rel.inverse() * Vector3.BACK).normalized()   # the model looks down its +Z
	_spin_axis = (_sk.get_bone_global_rest(_dome).basis.inverse() * up_s).normalized()
	_tilt_axis = (_sk.get_bone_global_rest(_bowl).basis.inverse() * fwd_s).normalized()
	if _head >= 0:
		var hb := _sk.get_bone_global_rest(_head).basis.inverse()
		_head_yaw = (hb * up_s).normalized()
		_head_nod = (hb * (rel.inverse() * Vector3.RIGHT).normalized()).normalized()
	_model.rotation.y = PI
	_place_beside_ball()
	_attach_club()
	_apply(0.0, 0.0)
	_swoosh = MeshInstance3D.new()
	_swoosh.mesh = _swoosh_mesh
	_swoosh.top_level = true
	_swoosh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_swoosh.extra_cull_margin = 100.0
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_swoosh.material_override = m
	add_child(_swoosh)


func _process(delta: float) -> void:
	spin_speed = (_spin - _last_spin) / maxf(delta, 0.0001)
	_last_spin = _spin
	if impact_in >= 0.0:
		impact_in -= delta
	# motion-blurred sweep of the club: the arc it covered in the last few hundredths of a second
	_swoosh_mesh.clear_surfaces()
	if absf(spin_speed) < 7.0 or _club == null:
		return
	var bone := _sk.global_transform * _sk.get_bone_global_pose(_dome)
	var axis := (bone.basis * _spin_axis).normalized()
	var tip := _club.global_transform * Vector3(0, 0, -_club_len) - bone.origin
	var mid := _club.global_transform * Vector3(0, 0, -_club_len * 0.45) - bone.origin
	var sweep := clampf(spin_speed * 0.07, -2.6, 2.6)
	var n := 28
	_swoosh_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in n + 1:
		var t := float(i) / n
		var a := 0.75 * (1.0 - t) * (1.0 - t)
		_swoosh_mesh.surface_set_color(Color(1.0, 0.96, 0.8, a))
		_swoosh_mesh.surface_add_vertex(bone.origin + tip.rotated(axis, -sweep * t))
		_swoosh_mesh.surface_set_color(Color(1.0, 0.75, 0.25, 0.0))
		_swoosh_mesh.surface_add_vertex(bone.origin + mid.rotated(axis, -sweep * t))
	_swoosh_mesh.surface_end()


## middle of the spinning top, for the blur mask
func dome_center() -> Vector3:
	return _sk.global_transform * _sk.get_bone_global_pose(_dome).origin + Vector3(0, 0.3, 0)


func _toon_materials() -> void:
	for n in _model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m:
				m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
				m.specular_mode = BaseMaterial3D.SPECULAR_TOON
				m.metallic = 0.0
				m.roughness = 0.55
				m.metallic_texture = null


func _apply(spin: float, tilt: float) -> void:
	_spin = spin
	_tilt = tilt
	_sk.set_bone_pose_rotation(_bowl, _sk.get_bone_rest(_bowl).basis.get_rotation_quaternion() * Quaternion(_tilt_axis, tilt))
	_sk.set_bone_pose_rotation(_dome, _sk.get_bone_rest(_dome).basis.get_rotation_quaternion() * Quaternion(_spin_axis, spin))
	if _head >= 0:
		# eyes on the ball while leaning over it, straight ahead once the top is whirling
		var look := clampf(tilt / TILT, 0.0, 1.0) * clampf(1.0 - absf(spin) / 0.6, 0.0, 1.0)
		_sk.set_bone_pose_rotation(_head, _sk.get_bone_rest(_head).basis.get_rotation_quaternion() * Quaternion(_head_yaw, -1.1 * look) * Quaternion(_head_nod, 0.35 * look))


func _set_spin(a: float) -> void:
	_apply(a, _tilt)


func _set_tilt(a: float) -> void:
	_apply(_spin, a)


func _hand_pos() -> Vector3:
	# right hand in golfer space, at whatever pose is set right now
	var grip_bone := _hand
	for i in _sk.get_bone_count():
		if _sk.get_bone_name(i).ends_with("RightHandMiddle1"):
			grip_bone = i
	return to_local(_sk.global_transform * _sk.get_bone_global_pose(grip_bone).origin)


func _place_beside_ball() -> void:
	# lean over at address, then slide the robot so the club reaches the ball
	_model.position = Vector3.ZERO
	_apply(0.0, TILT)
	var h := _hand_pos()
	var reach := sqrt(maxf(CLUB_LEN * CLUB_LEN - h.y * h.y, 0.09))
	_model.position = Vector3(-reach - h.x, 0.0, -h.z)


func _attach_club() -> void:
	# held rigidly in the right hand; fitted at the leaning address pose so the head sits at the ball
	_apply(0.0, TILT)
	var att := BoneAttachment3D.new()
	_sk.add_child(att)
	att.bone_idx = _hand
	_club = Node3D.new()
	att.add_child(_club)
	var grip := to_global(_hand_pos())
	# head rests on the golfer's side of the ball so the ball stays in view
	var target := to_global(Vector3(-0.13, 0.02, 0.02))
	var want := Transform3D(Basis(), grip).looking_at(target, global_transform.basis.x)
	var hand_xf := _sk.global_transform * _sk.get_bone_global_pose(_hand)
	_club.transform = hand_xf.affine_inverse() * want
	var length := grip.distance_to(target)
	_club_len = length
	if not _add_club_model(length):
		_add_simple_club(length)


func _add_club_model(length: float) -> bool:
	# Fits models/club.glb to the hand whichever way the model happens to be lying.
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
	var mid := Vector3.ZERO
	var nmid := 0
	for p in pts:
		var t := (p - mean).dot(axis)
		if t > lo + span * 0.35 and t < lo + span * 0.65:
			mid += p - axis * t
			nmid += 1
	mid /= maxi(nmid, 1)
	var off_lo := Vector3.ZERO
	var off_hi := Vector3.ZERO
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
	var hold := 0.15
	var s := length / (span * (1.0 - hold))
	var ez := -axis
	var ey := toe
	var ex := ey.cross(ez).normalized()
	var fit := Basis(ex, ey, ez).transposed()
	var origin := butt + axis * span * hold
	scene.transform = Transform3D(fit.scaled(Vector3.ONE * s), -(fit * origin) * s)
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var cm := (n as MeshInstance3D).mesh.surface_get_material(0) as BaseMaterial3D
		if cm:
			cm.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
			cm.specular_mode = BaseMaterial3D.SPECULAR_TOON
	_club.add_child(scene)
	return true


func _add_simple_club(length: float) -> void:
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.011
	shaft.bottom_radius = 0.008
	shaft.height = length + 0.14
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.75, 0.76, 0.8)
	shaft.material = sm
	var sh := MeshInstance3D.new()
	sh.mesh = shaft
	sh.rotation.x = PI / 2.0
	sh.position.z = -(length - 0.14) / 2.0
	_club.add_child(sh)


## Leans over the ball. Called when a new shot is set up.
func reset_pose() -> void:
	if _spin_tween:
		_spin_tween.kill()
	if _tilt_tween:
		_tilt_tween.kill()
	_apply(0.0, 0.0)
	impact_in = -1.0
	_tilt_tween = create_tween()
	_tilt_tween.tween_interval(0.15)
	_tilt_tween.tween_method(_set_tilt, 0.0, TILT, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 0 = at address, 1 = fully wound back
func set_backswing(t: float) -> void:
	if _tilt_tween and _tilt_tween.is_running():
		_tilt_tween.kill()
		_tilt = TILT
	_set_spin(-WIND_UP * clampf(t, 0.0, 1.0))


## Spins from wherever the wind-up got to; calls `on_impact` as the club comes round to the ball.
func swing(on_impact: Callable, putt := false) -> void:
	if _spin_tween:
		_spin_tween.kill()
	_tilt = TILT
	var from := _spin
	# impact happens each time the angle is a whole number of turns
	var hit := 0.0 if putt else TAU * EXTRA_TURNS
	var d1 := hit - from
	var t1 := 0.22 if putt else 0.5 + 0.09 * d1 / TAU
	var d2 := 0.6 * d1 if putt else TAU * 3.0
	var t2 := 3.0 * d2 * t1 / (2.0 * d1) if d1 > 0.01 else 0.3
	impact_in = t1
	_spin_tween = create_tween()
	_spin_tween.tween_method(_set_spin, from, hit, t1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_spin_tween.tween_callback(on_impact)
	_spin_tween.tween_method(_set_spin, hit, hit + d2, t2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if putt:
		_spin_tween.tween_method(_set_spin, hit + d2, hit, 0.45).set_trans(Tween.TRANS_SINE)
	# straighten up once it has spun down
	_spin_tween.tween_method(_set_tilt, TILT, 0.0, 0.5).set_trans(Tween.TRANS_SINE)
