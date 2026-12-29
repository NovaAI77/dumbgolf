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


func _ready() -> void:
	_model = _load_model()
	if _model == null:
		push_warning("No golfer model found")
		return
	add_child(_model)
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


func _load_model() -> Node3D:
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
	var hand := (sk.global_transform * sk.get_bone_global_pose(bone)).origin
	var target := global_position + Vector3(0, 0.02, 0)
	# looking_at gives a clean, unscaled basis (the skeleton itself is scaled x100)
	_club.global_transform = Transform3D(Basis(), hand).looking_at(target, Vector3.UP)
	var length := hand.distance_to(target)
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.011
	shaft.bottom_radius = 0.008
	shaft.height = length + 0.14
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.75, 0.76, 0.8)
	sm.metallic = 0.9
	sm.roughness = 0.25
	shaft.material = sm
	var s := MeshInstance3D.new()
	s.mesh = shaft
	s.rotation.x = PI / 2.0
	s.position.z = -(length - 0.14) / 2.0
	_club.add_child(s)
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
	_pose_at(T_TOP * clampf(t, 0.0, 1.0))


## Plays the swing from wherever the backswing got to; calls `on_impact` as the club meets the ball.
func swing(on_impact: Callable, putt := false) -> void:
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
	_on_impact = Callable()
	if _putt_tween:
		_putt_tween.kill()
	_pose_at(0.0)
