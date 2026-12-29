extends SceneTree
func _init():
	var out := "/tmp/robdata/"
	DirAccess.make_dir_recursive_absolute(out)
	var n: Node = (load("res://models/robot.fbx") as PackedScene).instantiate()
	var mi: MeshInstance3D = n.find_children("*", "MeshInstance3D", true, false)[0]
	var sk: Skeleton3D = n.find_children("*", "Skeleton3D", true, false)[0]
	var mesh: ArrayMesh = mi.mesh
	print("surfaces ", mesh.get_surface_count(), " format ", mesh.surface_get_format(0), " 8w=", (mesh.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0, " mi xf ", mi.transform, " blend ", mesh.get_blend_shape_count())
	var a := mesh.surface_get_arrays(0)
	for i in a.size():
		if a[i] != null: print("array ", i, " ", typeof(a[i]), " len ", a[i].size())
	_w(out + "verts.bin", (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).to_byte_array())
	_w(out + "idx.bin", (a[Mesh.ARRAY_INDEX] as PackedInt32Array).to_byte_array())
	_w(out + "bones.bin", (a[Mesh.ARRAY_BONES] as PackedInt32Array).to_byte_array())
	_w(out + "weights.bin", (a[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array).to_byte_array())
	var info := {"binds": [], "bones": [], "rest": [], "parent": []}
	var skin := mi.skin
	for i in skin.get_bind_count():
		info.binds.append([String(skin.get_bind_name(i)), skin.get_bind_bone(i)])
	for i in sk.get_bone_count():
		info.bones.append(sk.get_bone_name(i))
		var o := sk.get_bone_global_rest(i).origin
		info.rest.append([o.x, o.y, o.z])
		info.parent.append(sk.get_bone_parent(i))
	_w(out + "info.json", JSON.stringify(info).to_utf8_buffer())
	quit()
func _w(p: String, b: PackedByteArray):
	var f := FileAccess.open(p, FileAccess.WRITE); f.store_buffer(b); f.close()
