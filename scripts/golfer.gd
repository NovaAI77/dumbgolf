class_name Golfer
extends Node3D
## The golfer. Local space: aims down -Z, stands to the left of the ball, faces +X.
## Uses res://models/golfer.glb (or models/golfer.glb next to the game) when present,
## otherwise a stand-in figure so the game is playable before the real model exists.

const STAND_OFF := 0.85

var _body: Node3D
var _arms: Node3D
var _anim: AnimationPlayer
var _tween: Tween
var _custom := false


func _ready() -> void:
	var model := _load_model()
	if model:
		_custom = true
		add_child(model)
		_fit(model)
		_anim = _find_anim(model)
		play("idle")
	else:
		_build_stand_in()


func _load_model() -> Node3D:
	if ResourceLoader.exists("res://models/golfer.glb"):
		var ps: PackedScene = load("res://models/golfer.glb")
		if ps:
			return ps.instantiate() as Node3D
	if OS.has_feature("web"):
		return null
	var path := OS.get_executable_path().get_base_dir().path_join("models/golfer.glb")
	if FileAccess.file_exists(path):
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(path, state) == OK:
			return doc.generate_scene(state) as Node3D
	return null


func _fit(model: Node3D) -> void:
	# scale to 1.8 m tall, feet on the ground, standing beside the ball
	var box := AABB()
	var first := true
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var b: AABB = (model.global_transform.affine_inverse() * mi.global_transform) * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first or box.size.y <= 0.001:
		return
	var s := 1.8 / box.size.y
	model.scale = Vector3.ONE * s
	model.position = Vector3(-STAND_OFF, -box.position.y * s, 0)
	model.rotation.y = PI / 2.0


func _find_anim(n: Node) -> AnimationPlayer:
	var l := n.find_children("*", "AnimationPlayer", true, false)
	return l[0] as AnimationPlayer if l.size() > 0 else null


func play(key: String) -> void:
	if _anim == null:
		return
	for a in _anim.get_animation_list():
		if key in String(a).to_lower():
			_anim.play(a)
			return


func _mat(c: Color, rough := 0.7) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _part(parent: Node3D, mesh: PrimitiveMesh, pos: Vector3, c: Color) -> MeshInstance3D:
	mesh.material = _mat(c)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi


func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	return c


func _build_stand_in() -> void:
	_body = Node3D.new()
	_body.position = Vector3(-STAND_OFF, 0, 0)
	add_child(_body)
	var skin := Color(0.85, 0.62, 0.47)
	_part(_body, _capsule(0.095, 0.9), Vector3(0, 0.45, 0.14), Color(0.12, 0.13, 0.2))
	_part(_body, _capsule(0.095, 0.9), Vector3(0, 0.45, -0.14), Color(0.12, 0.13, 0.2))
	var torso := _part(_body, _capsule(0.2, 0.75), Vector3(0.06, 1.18, 0), Color(0.85, 0.1, 0.12))
	torso.rotation.z = -0.25
	var s := SphereMesh.new()
	s.radius = 0.15
	s.height = 0.3
	_part(_body, s, Vector3(0.16, 1.68, 0), skin)
	var cap := SphereMesh.new()
	cap.radius = 0.155
	cap.height = 0.2
	_part(_body, cap, Vector3(0.16, 1.76, 0), Color(0.95, 0.95, 0.95))

	# arms + club swing as one piece around the shoulders
	_arms = Node3D.new()
	_arms.position = Vector3(0.15, 1.4, 0)
	_body.add_child(_arms)
	var to_ball := Vector3(STAND_OFF - 0.15, -1.4, 0)
	var holder := Node3D.new()
	_arms.add_child(holder)
	# point holder's -Y along to_ball
	holder.rotation.z = atan2(to_ball.x, -to_ball.y)
	var l := to_ball.length()
	_part(holder, _capsule(0.055, 0.6), Vector3(0, -0.3, 0.09), skin)
	_part(holder, _capsule(0.055, 0.6), Vector3(0, -0.3, -0.09), skin)
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.012
	shaft.bottom_radius = 0.012
	shaft.height = l - 0.55
	_part(holder, shaft, Vector3(0, -0.55 - (l - 0.55) / 2.0, 0), Color(0.75, 0.75, 0.78))
	var head := BoxMesh.new()
	head.size = Vector3(0.1, 0.06, 0.13)
	_part(holder, head, Vector3(0, -l + 0.03, -0.03), Color(0.1, 0.1, 0.1))


## 0 = at address, 1 = top of the backswing
func set_backswing(t: float) -> void:
	if _arms:
		_arms.rotation.x = -2.5 * t
		_body.rotation.y = 0.5 * t


## Plays the downswing; calls `on_impact` when the club reaches the ball.
func swing(on_impact: Callable) -> void:
	if _custom:
		play("swing")
		get_tree().create_timer(0.35).timeout.connect(on_impact)
		get_tree().create_timer(2.0).timeout.connect(play.bind("idle"))
		return
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(_arms, "rotation:x", 0.0, 0.11).set_ease(Tween.EASE_IN)
	_tween.tween_property(_body, "rotation:y", 0.0, 0.11)
	_tween.chain().tween_callback(on_impact)
	_tween.chain().tween_property(_arms, "rotation:x", 2.4, 0.22).set_ease(Tween.EASE_OUT)
	_tween.parallel().tween_property(_body, "rotation:y", -0.9, 0.22)


func reset_pose() -> void:
	if _tween:
		_tween.kill()
	if _arms:
		_arms.rotation.x = 0.0
		_body.rotation.y = 0.0
	play("idle")
