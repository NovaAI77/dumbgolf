class_name Course
extends Node3D
## Hole 1. The land comes from the Terrain3D scene in courses/hole1: its heights are the ground, and the
## texture painted at each spot decides how the ball behaves there. Looks and scenery are added here.
## Everything the ball needs (height, slope, surface) is answered from here.

enum Surf { ROUGH, FAIRWAY, GREEN, BUNKER, WATER, TEE, OB, WASTE, ROCK, ICE, MUD, BOUNCE, BOOST }
const SURF_NAMES: Array[String] = ["Rough", "Fairway", "Green", "Bunker", "Water", "Tee", "Out of bounds", "Wasteland", "Rock", "Ice", "Mud", "Bouncy", "Boost"]

# what each painted Terrain3D texture means, by its number in the palette
enum Paint { ROUGH, FAIRWAY, GREEN, SAND, WASTE, ROCK, WATER, ICE, MUD, BOUNCY, BOOST }
const PAINT_COLORS: Array[Color] = [Color(0.22, 0.42, 0.10), Color(0.38, 0.64, 0.15), Color(0.46, 0.78, 0.22), Color(0.96, 0.86, 0.6),
	Color(0.80, 0.62, 0.40), Color(0.62, 0.36, 0.22), Color(0.2, 0.55, 0.58), Color(0.75, 0.92, 1.0), Color(0.30, 0.20, 0.13),
	Color(1.0, 0.35, 0.68), Color(1.0, 0.55, 0.08)]
const LAND := "res://courses/hole1"
## test switch: plays the fairway as another ground
static var test_paint := -1

const X0 := -160.0
const X1 := 160.0
const Z0 := -340.0
const Z1 := 60.0
const CELL := 1.0
const PAR := 4

var tee_c := Vector2(0, 0)

var tee := Vector3.ZERO
var pin := Vector3.ZERO
## things the ball can hit: xyz = centre, w = radius
var obstacles: Array[Vector4] = []
var obstacle_names: Array[String] = []
var noise_tex: NoiseTexture2D
var terrain_mat: ShaderMaterial
var map_tex: ImageTexture
var grass_mat: ShaderMaterial

var _nx := 0
var _nz := 0
var _h := PackedFloat32Array()
var _n1 := FastNoiseLite.new()
var _n2 := FastNoiseLite.new()
var _id := PackedByteArray()          # painted ground, one per metre
var _sd: Array[PackedFloat32Array] = []   # distance to the edge of each ground (negative inside)
var _wl := PackedFloat32Array()       # water level by cell, -999 where dry
# signed distances of the last _eval() call (negative = inside)
var _df := 0.0
var _dg := 0.0
var _db := 0.0
var _dp := 0.0
var _dt := 0.0
var _dw := 0.0
var _dr := 0.0
var _dx := 0.0        # nearest special ground
var _play := 0.0
var _web := false


func build() -> void:
	_web = OS.has_feature("web")
	_n1.seed = 7
	_n1.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n1.frequency = 0.006
	_n2.seed = 21
	_n2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n2.frequency = 0.03

	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = 0.012
	fn.fractal_octaves = 5
	noise_tex = NoiseTexture2D.new()
	noise_tex.width = 512
	noise_tex.height = 512
	noise_tex.seamless = true
	noise_tex.generate_mipmaps = true
	noise_tex.noise = fn

	_load_land()
	tee = Vector3(tee_c.x, height(tee_c.x, tee_c.y), tee_c.y)
	pin.y = height(pin.x, pin.z)
	_build_terrain()
	_build_water()
	_build_scrub()
	_build_dead_trees()
	_build_rocks()
	_build_junk()
	_build_poles()
	_build_grass()
	_build_flag()
	_build_tee_markers()
	_build_backdrop()


# ---------------------------------------------------------------- shapes

func _ss(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _at(a: PackedFloat32Array, k: int, tx: float, tz: float) -> float:
	if a.is_empty():
		return 99.0
	return lerpf(lerpf(a[k], a[k + 1], tx), lerpf(a[k + _nx], a[k + _nx + 1], tx), tz)


func _eval(p: Vector2) -> void:
	var fx := clampf(p.x - X0, 0.0, _nx - 1.001)
	var fz := clampf(p.y - Z0, 0.0, _nz - 1.001)
	var tx := fx - int(fx)
	var tz := fz - int(fz)
	var k := int(fz) * _nx + int(fx)
	_df = _at(_sd[Paint.FAIRWAY], k, tx, tz)
	_dg = _at(_sd[Paint.GREEN], k, tx, tz)
	_db = _at(_sd[Paint.SAND], k, tx, tz)
	_dp = _at(_sd[Paint.WATER], k, tx, tz)
	_dr = _at(_sd[Paint.ROCK], k, tx, tz)
	_dw = -_at(_sd[Paint.WASTE], k, tx, tz)
	_dx = 99.0
	for i in range(Paint.ICE, Paint.BOOST + 1):
		_dx = minf(_dx, _at(_sd[i], k, tx, tz))
	var q := (p - tee_c).abs() - Vector2(4.5, 6.0)
	_dt = maxf(q.x, q.y)
	# how far outside anything golf-related this point is
	_play = minf(_df, minf(_dg + 7.0, _dt + 8.0))
	# walk-out from the tee toward the hole, kept clear of scenery
	var out := Vector2(pin.x, pin.z) - tee_c
	var along := clampf((p - tee_c).dot(out.normalized()), 0.0, 45.0)
	_play = minf(_play, p.distance_to(tee_c + out.normalized() * along) - 4.0)


func _load_land() -> void:
	_nx = int(X1 - X0) + 1
	_nz = int(Z1 - Z0) + 1
	_h.resize(_nx * _nz)
	_id.resize(_nx * _nz)
	_id.fill(Paint.WASTE)
	# tee and flag are the two markers in the land scene, so they can be dragged about in the editor
	pin = Vector3(25, 0, -289)
	var st := (load(LAND + "/hole1.tscn") as PackedScene).get_state()
	for i in st.get_node_count():
		for j in st.get_node_property_count(i):
			if st.get_node_property_name(i, j) == &"transform":
				var at: Vector3 = (st.get_node_property_value(i, j) as Transform3D).origin
				if st.get_node_name(i) == &"Tee":
					tee_c = Vector2(at.x, at.z)
				elif st.get_node_name(i) == &"Flag":
					pin = at
	var water_painted := false
	for f in ResourceLoader.list_directory(LAND):
		if not f.begins_with("terrain3d"):
			continue
		var r: Resource = load(LAND + "/" + f)
		var size: int = r.get("region_size")
		var loc: Vector2i = r.get("location")
		var hs := (r.get("height_map") as Image).get_data().to_float32_array()
		var cs := (r.get("control_map") as Image).get_data().to_int32_array()
		for y in size:
			var j := loc.y * size + y - int(Z0)
			if j < 0 or j >= _nz:
				continue
			for x in size:
				var i := loc.x * size + x - int(X0)
				if i < 0 or i >= _nx:
					continue
				var c := cs[y * size + x]
				# bits: base texture 27-31, overlay 22-26, blend 14-21, auto-paint 0
				var id := (c >> 27) & 31
				if (c >> 14) & 255 > 127:
					id = (c >> 22) & 31
				if c & 1:
					id = Paint.WASTE
				_id[j * _nx + i] = mini(id, Paint.BOOST)
				_h[j * _nx + i] = hs[y * size + x]
				water_painted = water_painted or id == Paint.WATER
	# the converted land stops one short of the far edges
	for j in _nz:
		_h[j * _nx + _nx - 1] = _h[j * _nx + _nx - 2]
		_id[j * _nx + _nx - 1] = _id[j * _nx + _nx - 2]
	for i in _nx:
		_h[(_nz - 1) * _nx + i] = _h[(_nz - 2) * _nx + i]
		_id[(_nz - 1) * _nx + i] = _id[(_nz - 2) * _nx + i]
	for k in _id.size():
		if test_paint >= 0 and _id[k] == Paint.FAIRWAY and k / _nx < (250 if test_paint == 99 else 230):
			# 99 lays every special ground out in strips
			_id[k] = test_paint if test_paint < 99 else [6, 7, 8, 9, 10, 5][clampi((250 - k / _nx) / 16, 0, 5)]
		if not water_painted and _id[k] == Paint.SAND and _h[k] < -0.75:
			# land saved before the Water paint existed: the pond was painted as sand
			var e := Vector2((k % _nx + X0 - 47.0) / 24.0, (k / _nx + Z0 + 185.0) / 31.0)
			if e.length() < 1.0:
				_id[k] = Paint.WATER
	_make_distances()
	_fill_water()
	var img := Image.create_empty(_nx, _nz, false, Image.FORMAT_RGB8)
	for k in _id.size():
		img.set_pixel(k % _nx, k / _nx, PAINT_COLORS[_id[k]])
	map_tex = ImageTexture.create_from_image(img)


func _make_distances() -> void:
	# greens, sand and the special grounds sit on top of whatever surrounds them: find that base for each cell
	var base := _id.duplicate()
	var far := PackedFloat32Array()
	far.resize(_id.size())
	for k in _id.size():
		var id := _id[k]
		if id == Paint.ROCK:
			base[k] = Paint.WASTE
		far[k] = 0.0 if id in [Paint.ROUGH, Paint.FAIRWAY, Paint.WASTE, Paint.ROCK] else 1e6
	for dir: int in [1, -1]:
		for n in _id.size():
			var k := n if dir == 1 else _id.size() - 1 - n
			if far[k] == 0.0:
				continue
			for o: int in [-dir, -dir * _nx]:
				var q := k + o
				if q >= 0 and q < _id.size() and far[q] + 1.0 < far[k]:
					far[k] = far[q] + 1.0
					base[k] = base[q]
	_sd.resize(PAINT_COLORS.size())
	var lock := Mutex.new()
	var job := func(id: int) -> void:
		var src := base if id == Paint.FAIRWAY or id == Paint.WASTE else _id
		var d := _distance(src, id)
		lock.lock()
		_sd[id] = d
		lock.unlock()
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(job, _sd.size()))


func _distance(src: PackedByteArray, id: int) -> PackedFloat32Array:
	# signed distance in metres to the edge of one ground: negative inside, empty if it isn't used
	if src.find(id) < 0 or id == Paint.ROUGH:
		return PackedFloat32Array()
	var n := src.size()
	var w := _nx
	var d := PackedFloat32Array()
	d.resize(n)
	for k in n:
		var on := src[k] == id
		var x := k % w
		var edge := (x > 0 and (src[k - 1] == id) != on) or (x < w - 1 and (src[k + 1] == id) != on) \
			or (k >= w and (src[k - w] == id) != on) or (k < n - w and (src[k + w] == id) != on)
		d[k] = 0.5 if edge else 999.0
	for k in range(w + 1, n):
		if k % w == 0 or k % w == w - 1:
			d[k] = minf(d[k], d[k - w] + 1.0)
		else:
			d[k] = minf(d[k], minf(minf(d[k - 1], d[k - w]) + 1.0, minf(d[k - w - 1], d[k - w + 1]) + 1.414))
	for k in range(n - w - 2, -1, -1):
		if k % w == 0 or k % w == w - 1:
			d[k] = minf(d[k], d[k + w] + 1.0)
		else:
			d[k] = minf(d[k], minf(minf(d[k + 1], d[k + w]) + 1.0, minf(d[k + w - 1], d[k + w + 1]) + 1.414))
	for k in n:
		if src[k] == id:
			d[k] = -d[k]
	# round off the one-metre stair-steps left by the brush
	for pass_n in 2:
		var o := d.duplicate()
		for k in range(w + 1, n - w - 1):
			d[k] = o[k] * 0.4 + (o[k - 1] + o[k + 1] + o[k - w] + o[k + w]) * 0.15
	return d


func _fill_water() -> void:
	# every painted pool finds its own level from its lowest bank, and its bed is dug out below that
	_wl.resize(_id.size())
	_wl.fill(-999.0)
	var seen := PackedByteArray()
	seen.resize(_id.size())
	for start in _id.size():
		if _id[start] != Paint.WATER or seen[start] == 1:
			continue
		var pool := PackedInt32Array([start])
		seen[start] = 1
		var rim := 1e6
		var at := 0
		while at < pool.size():
			var k := pool[at]
			at += 1
			var x := k % _nx
			for o: int in [-1, 1, -_nx, _nx]:
				var q := k + o
				if q < 0 or q >= _id.size() or (o == -1 and x == 0) or (o == 1 and x == _nx - 1):
					continue
				if _id[q] == Paint.WATER:
					if seen[q] == 0:
						seen[q] = 1
						pool.append(q)
				else:
					rim = minf(rim, _h[q])
		var level := rim - 0.12
		for k in pool:
			_h[k] = minf(_h[k], level - 0.2 - clampf(-_sd[Paint.WATER][k] * 0.4, 0.0, 2.2))
			for dz in range(-2, 3):
				for dx in range(-2, 3):
					var q := k + dz * _nx + dx
					if q >= 0 and q < _wl.size():
						_wl[q] = level


# ---------------------------------------------------------------- queries

func height(x: float, z: float) -> float:
	var fx := clampf((x - X0) / CELL, 0.0, _nx - 1.001)
	var fz := clampf((z - Z0) / CELL, 0.0, _nz - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var k := j * _nx + i
	var a := lerpf(_h[k], _h[k + 1], tx)
	var b := lerpf(_h[k + _nx], _h[k + _nx + 1], tx)
	return lerpf(a, b, tz)


func gradient(x: float, z: float) -> Vector2:
	var e := 0.4
	return Vector2(height(x + e, z) - height(x - e, z), height(x, z + e) - height(x, z - e)) / (2.0 * e)


func normal(x: float, z: float) -> Vector3:
	var g := gradient(x, z)
	return Vector3(-g.x, 1.0, -g.y).normalized()


func water_level(x: float, z: float) -> float:
	return _wl[clampi(roundi(z - Z0), 0, _nz - 1) * _nx + clampi(roundi(x - X0), 0, _nx - 1)]


func surface(x: float, z: float) -> int:
	if x < X0 + 4.0 or x > X1 - 4.0 or z < Z0 + 4.0 or z > Z1 - 4.0:
		return Surf.OB
	if height(x, z) < water_level(x, z) - 0.03:
		return Surf.WATER
	_eval(Vector2(x, z))
	if _dx < 0.0:
		var id := _id[roundi(z - Z0) * _nx + roundi(x - X0)]
		if id >= Paint.ICE:
			return Surf.ICE + id - Paint.ICE
	if _db < 0.0:
		return Surf.BUNKER
	if _dg < 0.0:
		return Surf.GREEN
	if _dt < 0.0:
		return Surf.TEE
	if _df < 0.0:
		return Surf.FAIRWAY
	if _dr < 0.0:
		return Surf.ROCK
	if _dw > 0.0:
		return Surf.WASTE
	return Surf.ROUGH


func in_water(p: Vector3) -> bool:
	var level := water_level(p.x, p.z)
	return p.y <= level and height(p.x, p.z) < level


## how long the grass is here: 0 = mown, 1 = deep rough
func grass_depth(x: float, z: float) -> float:
	if surface(x, z) != Surf.ROUGH:
		return 0.0
	return _ss(0.0, 9.0, minf(_df, minf(_dg - 1.0, _dt))) * 0.85 + 0.15


# ---------------------------------------------------------------- helpers

func _shader_mat(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	m.set_shader_parameter("noise_tex", noise_tex)
	return m


func _toon(c: Color, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_TOON
	return m


func _faceted(mesh: Mesh) -> ArrayMesh:
	# flat-shaded copy: hard facets read as hand-cut rock in the comic style
	var st := SurfaceTool.new()
	st.create_from(mesh, 0)
	st.deindex()
	st.generate_normals(true)
	return st.commit()


func _spot(rng: RandomNumberGenerator, ok: Callable, tries := 40) -> Vector2:
	for i in tries:
		var p := Vector2(rng.randf_range(X0 + 6.0, X1 - 6.0), rng.randf_range(Z0 + 6.0, Z1 - 6.0))
		_eval(p)
		if _dx > 3.0 and ok.call():
			return p
	return Vector2.INF


func _multi(mesh: Mesh, xf: Array[Transform3D], cols: Array[Color] = [], mat: Material = null, shadows := true) -> void:
	if xf.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not cols.is_empty()
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		if mm.use_colors:
			mm.set_instance_color(i, cols[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	if mat:
		mi.material_override = mat
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _vcol_mat() -> StandardMaterial3D:
	var m := _toon(Color.WHITE, 0.8)
	m.vertex_color_use_as_albedo = true
	return m


# ---------------------------------------------------------------- terrain

func _build_terrain() -> void:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	verts.resize(_nx * _nz)
	norms.resize(_nx * _nz)
	for j in _nz:
		for i in _nx:
			var k := j * _nx + i
			verts[k] = Vector3(X0 + i * CELL, _h[k], Z0 + j * CELL)
			var hl := _h[k - 1] if i > 0 else _h[k]
			var hr := _h[k + 1] if i < _nx - 1 else _h[k]
			var hd := _h[k - _nx] if j > 0 else _h[k]
			var hu := _h[k + _nx] if j < _nz - 1 else _h[k]
			norms[k] = Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()
	idx.resize((_nx - 1) * (_nz - 1) * 6)
	var n := 0
	for j in _nz - 1:
		for i in _nx - 1:
			var k := j * _nx + i
			idx[n] = k
			idx[n + 1] = k + 1
			idx[n + 2] = k + _nx
			idx[n + 3] = k + 1
			idx[n + 4] = k + _nx + 1
			idx[n + 5] = k + _nx
			n += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

	# surface masks: signed distances packed into textures so edges stay crisp
	var d1 := PackedByteArray()
	var d2 := PackedByteArray()
	var d3 := PackedByteArray()
	d1.resize(_id.size() * 4)
	d2.resize(_id.size() * 4)
	d3.resize(_id.size() * 4)
	for k in _id.size():
		_eval(Vector2(X0 + k % _nx, Z0 + k / _nx))
		var o := k * 4
		d1[o] = _enc(minf(_df, _dt))
		d1[o + 1] = _enc(_dg)
		d1[o + 2] = _enc(_db)
		d1[o + 3] = _enc(_dp)
		d2[o] = _enc(-_dw)
		d2[o + 1] = int(clampf(_play / 120.0, 0.0, 1.0) * 255.0)
		d2[o + 2] = _enc(_dr)
		d2[o + 3] = 255
		for i in 4:
			var sd := _sd[Paint.ICE + i]
			d3[o + i] = 0 if sd.is_empty() else _enc(sd[k])
	var mat := _shader_mat("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("mask", ImageTexture.create_from_image(Image.create_from_data(_nx, _nz, false, Image.FORMAT_RGBA8, d1)))
	mat.set_shader_parameter("mask2", ImageTexture.create_from_image(Image.create_from_data(_nx, _nz, false, Image.FORMAT_RGBA8, d2)))
	mat.set_shader_parameter("mask3", ImageTexture.create_from_image(Image.create_from_data(_nx, _nz, false, Image.FORMAT_RGBA8, d3)))
	mat.set_shader_parameter("tee_at", tee_c)
	mat.set_shader_parameter("flag_dir", (Vector2(pin.x, pin.z) - tee_c).normalized())
	mat.set_shader_parameter("bounds", Vector4(X0 - 0.5, Z0 - 0.5, 1.0 / _nx, 1.0 / _nz))
	terrain_mat = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)


func _enc(d: float) -> int:
	return int(clampf(0.5 - d / 16.0, 0.0, 1.0) * 255.0)


func _build_water() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var any := false
	for k in _wl.size():
		if _wl[k] < -900.0:
			continue
		any = true
		var c := Vector3(X0 + k % _nx, _wl[k], Z0 + k / _nx)
		for v: Vector3 in [Vector3(-0.5, 0, -0.5), Vector3(0.5, 0, -0.5), Vector3(0.5, 0, 0.5), Vector3(-0.5, 0, -0.5), Vector3(0.5, 0, 0.5), Vector3(-0.5, 0, 0.5)]:
			st.add_vertex(c + v)
	if not any:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _shader_mat("res://shaders/water.gdshader")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ---------------------------------------------------------------- plants

func _leaf_texture() -> ImageTexture:
	# a clump of pointed leaves with inked rims, drawn in code
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.5, 0.6, 0.4, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 22:
		var c := Vector2(0.5, 0.5) + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 0.27)
		var ang := rng.randf() * TAU
		var ln := rng.randf_range(0.13, 0.2)
		var wd := rng.randf_range(0.05, 0.075)
		var br := 0.75 if rng.randf() < 0.5 else 1.0
		var ax := Vector2.from_angle(ang)
		var ay := ax.orthogonal()
		for y in range(maxi(int((c.y - ln) * n), 0), mini(int((c.y + ln) * n) + 1, n)):
			for x in range(maxi(int((c.x - ln) * n), 0), mini(int((c.x + ln) * n) + 1, n)):
				var q := Vector2((x + 0.5) / n, (y + 0.5) / n) - c
				var u := q.dot(ax) / ln
				var v := q.dot(ay) / wd
				var edge := 1.0 - u * u
				if absf(u) < 1.0 and absf(v) < edge:
					var ink := absf(v) > edge - 0.28 or absf(u) > 0.9
					var sh := 0.12 if ink else br
					img.set_pixel(x, y, Color(sh, sh, sh, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _build_scrub() -> void:
	# tough olive scrub where the rough runs out into the wasteland
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var xf: Array[Transform3D] = []
	var cols: Array[Color] = []
	for k in 260:
		var p := _spot(rng, func() -> bool: return _play > 9.0 and _df > 9.0 and _dw > -4.0 and _dw < 10.0 and _dg > 10.0 and _dp > 5.0 and _dt > 10.0 and _db > 4.0)
		if p == Vector2.INF:
			continue
		var s := rng.randf_range(0.5, 1.1)
		xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.4, s, s * 1.4)), Vector3(p.x, height(p.x, p.y) - 0.3 * s, p.y)))
		var g := rng.randf()
		cols.append(Color(lerpf(0.30, 0.48, g), lerpf(0.40, 0.48, g), lerpf(0.12, 0.16, g)))
		obstacles.append(Vector4(p.x, height(p.x, p.y) + 1.0 * s, p.y, 1.3 * s))
		obstacle_names.append("Bush!")
	# one bush = a shell of camera-facing leaf cards
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vi := 0
	var blobs: Array[Vector4] = [Vector4(0, 0.9, 0, 1.1), Vector4(0.8, 0.7, 0.3, 0.8), Vector4(-0.7, 0.75, -0.3, 0.85)]
	for b in blobs:
		var cards := 26
		for i in cards:
			var yy := 1.0 - 2.0 * (i + 0.5) / cards
			if yy < -0.5:
				continue
			var rr := sqrt(1.0 - yy * yy)
			var th := i * 2.399963
			var d := Vector3(cos(th) * rr, yy * 0.75, sin(th) * rr)
			var pos := Vector3(b.x, b.y, b.z) + d * b.w * rng.randf_range(0.8, 1.0)
			var nrm := (pos - Vector3(0, 0.4, 0)).normalized()
			var r1 := rng.randf()
			var r2 := rng.randf_range(0.8, 1.2)
			for c in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
				st.set_normal(nrm)
				st.set_uv(c)
				st.set_uv2(Vector2(r1, r2))
				st.add_vertex(pos)
			for t in [0, 1, 2, 0, 2, 3]:
				st.add_index(vi + t)
			vi += 4
	var mat := _shader_mat("res://shaders/leaves.gdshader")
	mat.set_shader_parameter("leaf_tex", _leaf_texture())
	mat.set_shader_parameter("size", 1.1)
	_multi(st.commit(), xf, cols, mat)


func _branch(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float) -> void:
	# a tapered 6-sided limb from a to b
	var ax := (b - a).normalized()
	var side := ax.cross(Vector3.UP if absf(ax.y) < 0.95 else Vector3.RIGHT).normalized()
	var up := side.cross(ax)
	var sides := 6
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := side * cos(a0) + up * sin(a0)
		var d1 := side * cos(a1) + up * sin(a1)
		var p := [a + d0 * r0, a + d1 * r0, b + d1 * r1, b + d0 * r1]
		for t in [0, 2, 1, 0, 3, 2]:
			st.add_vertex(p[t])


func _dead_tree_mesh(seed_v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stack: Array = [[Vector3.ZERO, Vector3(rng.randf_range(-0.15, 0.15), 1, rng.randf_range(-0.15, 0.15)).normalized(), 3.2, 0.42, 0]]
	while not stack.is_empty():
		var it: Array = stack.pop_back()
		var p: Vector3 = it[0]
		var d: Vector3 = it[1]
		var ln: float = it[2]
		var r: float = it[3]
		var depth: int = it[4]
		# limbs kink as they grow
		var mid := p + d * ln * 0.5 + Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)) * ln * 0.2
		var end := p + d * ln
		_branch(st, p, mid, r, r * 0.8)
		_branch(st, mid, end, r * 0.8, r * 0.55)
		if depth < 3:
			var kids := 2 if depth > 0 else 3
			for k in kids:
				var nd := (d + Vector3(rng.randf_range(-1, 1), rng.randf_range(0.1, 0.7), rng.randf_range(-1, 1)) * 0.9).normalized()
				stack.append([end, nd, ln * rng.randf_range(0.55, 0.75), r * 0.55, depth + 1])
	st.generate_normals(true)
	return st.commit()


func _build_dead_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4321
	var meshes: Array[ArrayMesh] = [_dead_tree_mesh(1), _dead_tree_mesh(2), _dead_tree_mesh(3)]
	var xfs: Array = [[], [], []]
	for k in 150:
		var p := _spot(rng, func() -> bool: return _df > 12.0 and _dw > 2.0 and _dg > 16.0 and _dp > 6.0 and _dt > 14.0)
		if p == Vector2.INF:
			continue
		var s := rng.randf_range(0.9, 1.7)
		var y := height(p.x, p.y) - 0.15
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
		var arr: Array = xfs[k % 3]
		arr.append(Transform3D(basis, Vector3(p.x, y, p.y)))
		obstacles.append(Vector4(p.x, y + 4.5 * s, p.y, 1.6 * s))
		obstacle_names.append("Tree!")
	var mat := _toon(Color(0.30, 0.22, 0.16), 0.9)
	for i in 3:
		var arr: Array[Transform3D] = []
		arr.assign(xfs[i])
		_multi(meshes[i], arr, [], mat)


func _rock_mesh(seed_v: int) -> ArrayMesh:
	var sm := SphereMesh.new()
	sm.radial_segments = 9
	sm.rings = 6
	var arrays := sm.get_mesh_arrays()
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var fn := FastNoiseLite.new()
	fn.seed = seed_v
	fn.frequency = 1.6
	for i in v.size():
		var p := v[i]
		p *= 1.0 + fn.get_noise_3dv(p) * 0.45
		p.y = maxf(p.y, -0.15) * 0.8
		v[i] = p
	arrays[Mesh.ARRAY_VERTEX] = v
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _faceted(m)


func _build_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 999
	var meshes: Array[ArrayMesh] = [_rock_mesh(1), _rock_mesh(2), _rock_mesh(3)]
	var xfs: Array = [[], [], []]
	var cols: Array = [[], [], []]
	for k in 220:
		var p := _spot(rng, func() -> bool: return _dw > -2.0 and _df > 10.0 and _dg > 14.0 and _dp > 4.0 and _dt > 12.0)
		if p == Vector2.INF:
			continue
		var s := rng.randf_range(0.5, 2.6) * (2.0 if rng.randf() < 0.1 else 1.0)
		var y := height(p.x, p.y)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * rng.randf_range(0.9, 1.4), s, s))
		var i := k % 3
		var arr: Array = xfs[i]
		arr.append(Transform3D(basis, Vector3(p.x, y, p.y)))
		var g := rng.randf()
		var carr: Array = cols[i]
		carr.append(Color(lerpf(0.55, 0.72, g), lerpf(0.36, 0.50, g), lerpf(0.24, 0.32, g)))
		obstacles.append(Vector4(p.x, y + 0.4 * s, p.y, 0.95 * s))
		obstacle_names.append("Rock!")
	var mat := _shader_mat("res://shaders/rock.gdshader")
	for i in 3:
		var arr: Array[Transform3D] = []
		arr.assign(xfs[i])
		var carr: Array[Color] = []
		carr.assign(cols[i])
		_multi(meshes[i], arr, carr, mat)


func _build_junk() -> void:
	# rusty oil drums and tyre piles dumped out in the waste
	var rng := RandomNumberGenerator.new()
	rng.seed = 555
	var drum := CylinderMesh.new()
	drum.top_radius = 0.3
	drum.bottom_radius = 0.3
	drum.height = 0.9
	drum.radial_segments = 12
	var tyre := TorusMesh.new()
	tyre.inner_radius = 0.22
	tyre.outer_radius = 0.42
	tyre.rings = 14
	tyre.ring_segments = 8
	var dxf: Array[Transform3D] = []
	var dcol: Array[Color] = []
	var txf: Array[Transform3D] = []
	for k in 26:
		var p := _spot(rng, func() -> bool: return _dw > 1.0 and _df > 14.0 and _dg > 16.0 and _dt > 14.0 and _dp > 6.0)
		if p == Vector2.INF:
			continue
		for j in rng.randi_range(2, 5):
			var q := p + Vector2(rng.randf_range(-2.0, 2.0), rng.randf_range(-2.0, 2.0))
			var y := height(q.x, q.y)
			if rng.randf() < 0.6:
				var tipped := rng.randf() < 0.35
				var b := Basis(Vector3.UP, rng.randf() * TAU)
				if tipped:
					b = b * Basis(Vector3.RIGHT, PI / 2.0)
				dxf.append(Transform3D(b, Vector3(q.x, y + (0.3 if tipped else 0.45), q.y)))
				var pal: Array[Color] = [Color(0.62, 0.22, 0.12), Color(0.78, 0.48, 0.12), Color(0.25, 0.34, 0.40)]
				dcol.append(pal[rng.randi() % 3])
			else:
				for t in rng.randi_range(1, 3):
					txf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.1, 0.1)), Vector3(q.x, y + 0.1 + t * 0.2, q.y)))
	_multi(drum, dxf, dcol, _vcol_mat())
	_multi(tyre, txf, [], _toon(Color(0.08, 0.08, 0.09), 0.8))


func _build_poles() -> void:
	# a run of leaning power poles with sagging wires along the left of the hole
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wires := SurfaceTool.new()
	wires.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var tops: Array[PackedVector3Array] = []
	var z := 30.0
	while z > -330.0:
		var x := -62.0 + sin(z * 0.013) * 10.0
		var y := height(x, z)
		var lean := Vector3(rng.randf_range(-0.12, 0.12), 1, rng.randf_range(-0.08, 0.08)).normalized()
		var top := Vector3(x, y, z) + lean * 9.0
		_branch(st, Vector3(x, y - 0.5, z), top, 0.16, 0.12)
		var arm := Vector3(1, rng.randf_range(-0.08, 0.08), 0).normalized()
		_branch(st, top - lean * 0.6 - arm * 1.3, top - lean * 0.6 + arm * 1.3, 0.08, 0.08)
		tops.append(PackedVector3Array([top - lean * 0.5 - arm * 1.1, top - lean * 0.5 + arm * 1.1]))
		obstacles.append(Vector4(x, y + 4.5, z, 0.4))
		obstacle_names.append("Clang!")
		z -= rng.randf_range(34.0, 42.0)
	for i in tops.size() - 1:
		for side in 2:
			var a := tops[i][side]
			var b := tops[i + 1][side]
			var prev := a
			for s in range(1, 11):
				var t := s / 10.0
				var p := a.lerp(b, t) - Vector3(0, sin(t * PI) * 1.4, 0)
				_branch(wires, prev, p, 0.025, 0.025)
				prev = p
	st.generate_normals(true)
	wires.generate_normals(true)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _toon(Color(0.36, 0.25, 0.16), 0.9)
	add_child(mi)
	var wi := MeshInstance3D.new()
	wi.mesh = wires.commit()
	wi.material_override = _toon(Color(0.05, 0.05, 0.05), 1.0)
	wi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wi)


func _build_grass() -> void:
	# a tuft = 5 thin blades; green in the rough, straw-coloured out in the waste
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		var ang := rng.randf() * TAU
		var o := Vector3(rng.randf_range(-0.18, 0.18), 0, rng.randf_range(-0.18, 0.18))
		var side := Vector3(cos(ang), 0, sin(ang)) * 0.04
		var lean := Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12))
		var hgt := rng.randf_range(0.16, 0.3)
		st.set_uv(Vector2(0, 0))
		st.add_vertex(o - side)
		st.set_uv(Vector2(1, 0))
		st.add_vertex(o + side)
		st.set_uv(Vector2(0.5, 1))
		st.add_vertex(o + lean + Vector3(0, hgt, 0))
	var tuft := st.commit()
	var xf: Array[Transform3D] = []
	var cols: Array[Color] = []
	var count := 45000 if _web else 120000
	var tries := 0
	while xf.size() < count and tries < count * 6:
		tries += 1
		var x := rng.randf_range(-95.0, 105.0)
		var z := rng.randf_range(Z0 + 10.0, 30.0)
		_eval(Vector2(x, z))
		if _dx < 0.8 or _df < 0.8 or _dg < 2.6 or _db < 0.5 or _dt < 3.0 or _dp < 2.5:
			continue
		var dry := _dw > 0.0
		if dry and (rng.randf() > 0.12 or _dw > 14.0):
			continue
		if not dry and _dw > -3.0 and rng.randf() < 0.5:
			continue
		# first cut is short, deep rough is knee-high to a golf ball
		var deep := _ss(0.0, 9.0, minf(_df, minf(_dg - 1.0, _dt)))
		var s := rng.randf_range(0.8, 1.3) * (1.3 if dry else lerpf(0.55, 1.5, deep))
		xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(x, height(x, z), z)))
		var g := rng.randf()
		if dry:
			cols.append(Color(lerpf(0.62, 0.78, g), lerpf(0.52, 0.62, g), lerpf(0.28, 0.34, g)))
		else:
			cols.append(Color(lerpf(0.20, 0.30, g), lerpf(0.42, 0.52, g), lerpf(0.10, 0.14, g)))
	grass_mat = _shader_mat("res://shaders/grass.gdshader")
	_multi(tuft, xf, cols, grass_mat, false)


# ---------------------------------------------------------------- golf bits

func _build_flag() -> void:
	var root := Node3D.new()
	root.position = pin
	add_child(root)
	var cup := CylinderMesh.new()
	cup.top_radius = 0.11
	cup.bottom_radius = 0.11
	cup.height = 0.02
	cup.material = _toon(Color(0.01, 0.01, 0.01))
	var c := MeshInstance3D.new()
	c.mesh = cup
	c.position.y = 0.012
	root.add_child(c)
	var pole := CylinderMesh.new()
	pole.top_radius = 0.022
	pole.bottom_radius = 0.022
	pole.height = 2.4
	pole.material = _toon(Color(0.95, 0.85, 0.15), 0.4)
	var p := MeshInstance3D.new()
	p.mesh = pole
	p.position.y = 1.2
	root.add_child(p)
	var q := QuadMesh.new()
	q.size = Vector2(0.75, 0.45)
	q.subdivide_width = 8
	var f := MeshInstance3D.new()
	f.mesh = q
	f.position = Vector3(0.39, 2.15, 0)
	var fm := ShaderMaterial.new()
	fm.shader = load("res://shaders/flag.gdshader")
	f.material_override = fm
	root.add_child(f)


func _build_tee_markers() -> void:
	# two red-and-white hazard barrels as tee markers
	for sx in [-3.4, 3.4]:
		var s := CylinderMesh.new()
		s.top_radius = 0.16
		s.bottom_radius = 0.16
		s.height = 0.4
		s.radial_segments = 12
		s.material = _toon(Color(0.85, 0.18, 0.1), 0.5)
		var mi := MeshInstance3D.new()
		mi.mesh = s
		mi.position = Vector3(tee_c.x + sx, height(tee_c.x + sx, tee_c.y - 0.6) + 0.2, tee_c.y - 0.6)
		add_child(mi)
		var band := CylinderMesh.new()
		band.top_radius = 0.165
		band.bottom_radius = 0.165
		band.height = 0.08
		band.material = _toon(Color(0.95, 0.93, 0.85), 0.5)
		var b := MeshInstance3D.new()
		b.mesh = band
		b.position = mi.position + Vector3(0, 0.06, 0)
		add_child(b)


func _butte(rng: RandomNumberGenerator, rad: float, hgt: float) -> ArrayMesh:
	# talus skirt, sheer cliff, ledge, second cliff, flat cap
	var prof: Array[Vector2] = [Vector2(1.75, -0.1), Vector2(1.18, 0.30), Vector2(1.0, 0.33), Vector2(0.94, 0.68), Vector2(0.80, 0.70), Vector2(0.75, 1.0), Vector2(0.0, 1.02)]
	var seg := 30
	var wob := PackedFloat32Array()
	var off := rng.randf() * 1000.0
	for i in seg:
		var a := TAU * i / seg
		wob.append(1.0 + _n2.get_noise_2d(cos(a) * 38.0 + off, sin(a) * 38.0) * 0.45 + rng.randf_range(-0.05, 0.05))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in prof.size() - 1:
		for i in seg:
			var j := (i + 1) % seg
			var q: Array[Vector3] = []
			for c: Vector2i in [Vector2i(i, k), Vector2i(j, k), Vector2i(j, k + 1), Vector2i(i, k + 1)]:
				var a := TAU * c.x / seg
				var r := prof[c.y].x * rad * wob[c.x]
				q.append(Vector3(cos(a) * r, prof[c.y].y * hgt, sin(a) * r))
			for t in [0, 1, 2, 0, 2, 3]:
				st.add_vertex(q[t])
	st.generate_normals(true)
	return st.commit()


func _build_backdrop() -> void:
	# free-standing buttes, Monument Valley style, on a desert floor that runs to the horizon
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var pm := PlaneMesh.new()
	pm.size = Vector2(2400, 2400)
	var floor_mi := MeshInstance3D.new()
	floor_mi.mesh = pm
	floor_mi.position = Vector3(0, -7, -140)
	floor_mi.material_override = _toon(Color(0.74, 0.50, 0.28), 1.0)
	add_child(floor_mi)
	var cols: Array[Color] = [Color(0.72, 0.32, 0.15), Color(0.66, 0.36, 0.24), Color(0.58, 0.40, 0.38)]
	for i in 44:
		var layer := i % 3
		var a := TAU * (i + rng.randf_range(-0.35, 0.35)) / 44.0
		var dist := 290.0 + layer * 170.0 + rng.randf_range(0.0, 60.0)
		var rad := rng.randf_range(16.0, 46.0) * (1.0 + layer * 0.35)
		var hgt := rng.randf_range(38.0, 95.0) * (1.0 + layer * 0.3)
		var m := _shader_mat("res://shaders/cliff.gdshader")
		m.set_shader_parameter("base", cols[layer])
		m.set_shader_parameter("band_scale", 8.0 + layer * 4.0)
		var mi := MeshInstance3D.new()
		mi.mesh = _butte(rng, rad, hgt)
		mi.material_override = m
		mi.position = Vector3(cos(a) * dist, -7.0, sin(a) * dist - 140.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
