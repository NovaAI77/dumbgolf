extends SceneTree
# Rebuilds the model's mesh with the cleaned skin weights and saves it as a ready-to-use scene.
func _init():
	var d := "/tmp/robdata/"
	var n: Node = (load("res://models/robot.fbx") as PackedScene).instantiate()
	var mi: MeshInstance3D = n.find_children("*", "MeshInstance3D", true, false)[0]
	var old: ArrayMesh = mi.mesh
	var a := old.surface_get_arrays(0)
	a[Mesh.ARRAY_BONES] = FileAccess.get_file_as_bytes(d + "bones_new.bin").to_int32_array()
	a[Mesh.ARRAY_WEIGHTS] = FileAccess.get_file_as_bytes(d + "weights_new.bin").to_float32_array()
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	m.surface_set_material(0, old.surface_get_material(0))
	m.surface_set_name(0, old.surface_get_name(0))
	mi.mesh = m
	var ps := PackedScene.new()
	print("pack ", ps.pack(n), " save ", ResourceSaver.save(ps, "res://models/robot_golfer.scn"))
	quit()
