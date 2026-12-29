extends Node3D
## One-off tool: turns the code-made hole 1 into an editable Terrain3D scene (courses/hole1/hole1.tscn).
## Running it again overwrites that scene's land, including any sculpting done by hand.
const DIR := "res://courses/hole1"
const TEX := [["Rough", Color(0.13, 0.28, 0.06)], ["Fairway", Color(0.21, 0.47, 0.10)], ["Green", Color(0.27, 0.59, 0.15)],
	["Sand", Color(0.93, 0.82, 0.57)], ["Wasteland", Color(0.75, 0.54, 0.32)], ["Rock", Color(0.62, 0.34, 0.19)]]

func _ready() -> void:
	var course := Course.new()
	add_child(course)
	course.build()
	var root := Node3D.new()
	root.name = "Hole1"
	add_child(root)
	var t := Terrain3D.new()
	t.name = "Terrain3D"
	t.free_editor_textures = false
	t.region_size = Terrain3D.SIZE_256
	root.add_child(t)
	t.owner = root
	t.material.world_background = Terrain3DMaterial.NONE
	for i in TEX.size():
		t.assets.set_texture_asset(i, _tex(TEX[i][0], TEX[i][1], i))
	var img := Image.create_empty(320, 400, false, Image.FORMAT_RF)
	for y in 400:
		for x in 320:
			img.set_pixel(x, y, Color(course.height(x - 160.0, y - 340.0), 0, 0))
	t.data.import_images([img, null, null], Vector3(-160, 0, -340), 0.0, 1.0)
	for y in 400:
		for x in 320:
			var p := Vector3(x - 160.0, 0, y - 340.0)
			var id := 0
			match course.surface(p.x, p.z):
				Course.Surf.FAIRWAY, Course.Surf.TEE: id = 1
				Course.Surf.GREEN: id = 2
				Course.Surf.BUNKER, Course.Surf.WATER: id = 3
				Course.Surf.WASTE, Course.Surf.OB: id = 5 if course.normal(p.x, p.z).y < 0.65 else 4
			t.data.set_control_base_id(p, id)
			t.data.set_control_auto(p, false)
	t.data.update_maps(Terrain3DRegion.TYPE_MAX, true, false)
	ResourceSaver.save(t.assets, DIR + "/assets.tres")
	t.assets.take_over_path(DIR + "/assets.tres")
	t.data.save_directory(DIR)
	# scene written as text: pointing a live terrain at a new folder crashes Terrain3D 1.1.0
	var f := FileAccess.open(DIR + "/hole1.tscn", FileAccess.WRITE)
	f.store_string("""[gd_scene format=3]

[ext_resource type="Terrain3DAssets" path="res://courses/hole1/assets.tres" id="1"]

[sub_resource type="Terrain3DMaterial" id="mat"]
world_background = 0

[node name="Hole1" type="Node3D"]

[node name="Terrain3D" type="Terrain3D" parent="."]
data_directory = "res://courses/hole1"
material = SubResource("mat")
assets = ExtResource("1")

[node name="Sun" type="DirectionalLight3D" parent="."]
rotation_degrees = Vector3(-38, 125, 0)
shadow_enabled = true
""")
	f.close()
	print("regions ", t.data.get_region_count())
	for p: Vector3 in [Vector3(0, 0, 0), Vector3(22, 0, -285), Vector3(-120, 0, -200)]:
		print("height ", p, " code=%.2f terrain=%.2f" % [course.height(p.x, p.z), t.data.get_height(p)])
	get_tree().quit()

func _tex(n: String, c: Color, i: int) -> Terrain3DTextureAsset:
	var fn := FastNoiseLite.new()
	fn.seed = i
	fn.frequency = 0.03
	var src := fn.get_seamless_image(512, 512)
	var a := Image.create_empty(512, 512, false, Image.FORMAT_RGBA8)
	for y in 512:
		for x in 512:
			var k := snappedf(src.get_pixel(x, y).r, 0.25)
			a.set_pixel(x, y, Color(c.r * (0.8 + k * 0.4), c.g * (0.8 + k * 0.4), c.b * (0.8 + k * 0.4), k))
	a.generate_mipmaps()
	var nm := Image.create_empty(512, 512, false, Image.FORMAT_RGBA8)
	nm.fill(Color(0.5, 0.5, 1.0, 1.0))
	nm.generate_mipmaps()
	var ta := Terrain3DTextureAsset.new()
	ta.name = n
	ta.albedo_texture = _save(a, n.to_lower() + "_color")
	ta.normal_texture = _save(nm, n.to_lower() + "_normal")
	return ta

func _save(img: Image, f: String) -> ImageTexture:
	var it := ImageTexture.create_from_image(img)
	ResourceSaver.save(it, "%s/%s.res" % [DIR, f], ResourceSaver.FLAG_COMPRESS)
	it.take_over_path("%s/%s.res" % [DIR, f])
	return it
