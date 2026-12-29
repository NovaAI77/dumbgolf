class_name Course
extends Node3D
## Hole 1, built in code: a green golf hole cut through a Borderlands-style wasteland.
## Everything the ball needs (height, slope, surface) is answered from here.

enum Surf { ROUGH, FAIRWAY, GREEN, BUNKER, WATER, TEE, OB, WASTE }
const SURF_NAMES: Array[String] = ["Rough", "Fairway", "Green", "Bunker", "Water", "Tee", "Out of bounds", "Wasteland"]

const X0 := -160.0
const X1 := 160.0
const Z0 := -340.0
const Z1 := 60.0
const CELL := 1.25
const WATER_LEVEL := -0.7
const PAR := 4

var fair_pts: Array[Vector2] = [Vector2(0, -45), Vector2(-8, -110), Vector2(6, -180), Vector2(16, -252)]
var fair_r := 17.0
var green_e := Vector4(22, -285, 15, 18)
var bunkers: Array[Vector4] = [Vector4(2, -269, 6, 5), Vector4(45, -283, 5, 8), Vector4(-28, -150, 8, 6)]
var pond_e := Vector4(47, -185, 20, 27)
var tee_c := Vector2(0, 0)

var tee := Vector3.ZERO
var pin := Vector3.ZERO
## things the ball can hit: xyz = centre, w = radius
var obstacles: Array[Vector4] = []
var obstacle_names: Array[String] = []
var noise_tex: NoiseTexture2D
var terrain_mat: ShaderMaterial
var grass_mat: ShaderMaterial

var _nx := 0
var _nz := 0
var _h := PackedFloat32Array()
var _n1 := FastNoiseLite.new()
var _n2 := FastNoiseLite.new()
var _n3 := FastNoiseLite.new()
var _green_h := 0.0
var _tee_h := 0.0
# signed distances of the last _eval() call (negative = inside)
var _df := 0.0
var _dg := 0.0
var _db := 0.0
var _dp := 0.0
var _dt := 0.0
var _dw := 0.0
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
	_n3.seed = 77
	_n3.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n3.frequency = 0.0065
	_n3.fractal_octaves = 2
	_green_h = _n1.get_noise_2d(green_e.x, green_e.y) * 8.0 * 0.22 + 0.5
	_tee_h = _n1.get_noise_2d(0, 0) * 8.0 * 0.22 + 0.6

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

	_build_heights()
	tee = Vector3(0, height(0, 0), 0)
	pin = Vector3(green_e.x + 3.0, height(green_e.x + 3.0, green_e.y - 4.0), green_e.y - 4.0)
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


func _ell(p: Vector2, e: Vector4) -> float:
	var q := Vector2((p.x - e.x) / e.z, (p.y - e.y) / e.w)
	return (q.length() - 1.0) * minf(e.z, e.w)


func _eval(p: Vector2) -> void:
	var w := _n2.get_noise_2d(p.x * 1.4 + 50.0, p.y * 1.4)
	var d := 1e9
	for i in fair_pts.size() - 1:
		var a := fair_pts[i]
		var ab := fair_pts[i + 1] - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		d = minf(d, p.distance_to(a + ab * t))
	_df = d - fair_r + w * 4.0
	_dg = _ell(p, green_e) + w * 1.5
	d = 1e9
	for b in bunkers:
		d = minf(d, _ell(p, b))
	_db = d + w * 1.6
	_dp = _ell(p, pond_e) + w * 3.0
	var q := (p - tee_c).abs() - Vector2(4.5, 6.0)
	_dt = maxf(q.x, q.y)
	# how far outside anything golf-related this point is; the wasteland starts past the rough
	_play = minf(_df, minf(_dg + 7.0, _dt + 8.0))
	# mown walk-out from the tee to the fairway, kept clear of scenery
	_play = minf(_play, p.distance_to(Vector2(0, clampf(p.y, -45.0, 0.0))) - 4.0)
	var w2 := _n2.get_noise_2d(p.x * 0.45 + 300.0, p.y * 0.45)
	_dw = _play - (13.0 + w2 * 8.0)


func _mesa(v: float) -> float:
	# terraced plateaus with cliff steps between them
	var t := clampf((v + 0.05) * 1.9, 0.0, 1.0) * 3.0
	var k := floorf(t)
	return (k + _ss(0.7, 0.92, t - k)) / 3.0


func _raw_height(x: float, z: float) -> float:
	_eval(Vector2(x, z))
	var n := _n1.get_noise_2d(x, z) * 8.0 + _n2.get_noise_2d(x, z) * 1.2
	var h := n * lerpf(0.22, 1.0, _ss(-5.0, 45.0, _df))
	h += _ss(30.0, 130.0, _df) * 6.0
	# buttes and mesas out in the wasteland
	h += _mesa(_n3.get_noise_2d(x, z)) * 24.0 * _ss(38.0, 85.0, _play)
	h = lerpf(h, _tee_h, _ss(9.0, 0.0, _dt))
	var gh := _green_h + (x - green_e.x) * 0.015 - (z - green_e.y) * 0.02 + _n2.get_noise_2d(x * 0.6, z * 0.6) * 0.35
	h = lerpf(h, gh, _ss(7.0, -1.0, _dg))
	h = lerpf(h, h * 0.2, _ss(30.0, 2.0, _dp))
	h = lerpf(h, -3.0, _ss(4.0, -7.0, _dp))
	h -= 0.85 * _ss(1.5, -2.5, _db)
	return h


func _build_heights() -> void:
	_nx = int((X1 - X0) / CELL) + 1
	_nz = int((Z1 - Z0) / CELL) + 1
	_h.resize(_nx * _nz)
	for j in _nz:
		var z := Z0 + j * CELL
		for i in _nx:
			_h[j * _nx + i] = _raw_height(X0 + i * CELL, z)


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


func surface(x: float, z: float) -> int:
	if x < X0 + 4.0 or x > X1 - 4.0 or z < Z0 + 4.0 or z > Z1 - 4.0:
		return Surf.OB
	_eval(Vector2(x, z))
	if _dp < 6.0 and height(x, z) < WATER_LEVEL - 0.03:
		return Surf.WATER
	if _db < 0.0:
		return Surf.BUNKER
	if _dg < 0.0:
		return Surf.GREEN
	if _dt < 0.0:
		return Surf.TEE
	if _df < 0.0:
		return Surf.FAIRWAY
	if _dw > 0.0:
		return Surf.WASTE
	return Surf.ROUGH


func in_water(p: Vector3) -> bool:
	if p.y > WATER_LEVEL or height(p.x, p.z) > WATER_LEVEL:
		return false
	_eval(Vector2(p.x, p.z))
	return _dp < 6.0


## how long the grass is here: 0 = mown, 1 = deep rough
func grass_depth(x: float, z: float) -> float:
	if surface(x, z) != Surf.ROUGH:
		return 0.0
	return _ss(0.0, 9.0, minf(_df, minf(_dg - 1.0, _dt))) * 0.85 + 0.15


## outline of the hole for the HUD map: fairway centre line, green, bunkers, pond
func map_shapes() -> Dictionary:
	return {"fairway": fair_pts, "fair_r": fair_r, "green": green_e, "bunkers": bunkers, "pond": pond_e}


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
		if ok.call():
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
	var w := 512
	var h := 640
	var d1 := PackedByteArray()
	var d2 := PackedByteArray()
	d1.resize(w * h * 4)
	d2.resize(w * h * 4)
	for y in h:
		var z := Z0 + (y + 0.5) / h * (Z1 - Z0)
		for x in w:
			_eval(Vector2(X0 + (x + 0.5) / w * (X1 - X0), z))
			var o := (y * w + x) * 4
			d1[o] = int(clampf(0.5 - minf(_df, _dt) / 16.0, 0.0, 1.0) * 255.0)
			d1[o + 1] = int(clampf(0.5 - _dg / 16.0, 0.0, 1.0) * 255.0)
			d1[o + 2] = int(clampf(0.5 - _db / 16.0, 0.0, 1.0) * 255.0)
			d1[o + 3] = int(clampf(0.5 - _dp / 16.0, 0.0, 1.0) * 255.0)
			d2[o] = int(clampf(0.5 + _dw / 16.0, 0.0, 1.0) * 255.0)
			d2[o + 1] = int(clampf(_play / 120.0, 0.0, 1.0) * 255.0)
			d2[o + 3] = 255
	var mat := _shader_mat("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("mask", ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, d1)))
	mat.set_shader_parameter("mask2", ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, d2)))
	mat.set_shader_parameter("bounds", Vector4(X0, Z0, 1.0 / (X1 - X0), 1.0 / (Z1 - Z0)))
	terrain_mat = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)


func _build_water() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(pond_e.z * 2.0 + 30.0, pond_e.w * 2.0 + 30.0)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.position = Vector3(pond_e.x, WATER_LEVEL, pond_e.y)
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
		if _df < 0.8 or _dg < 2.6 or _db < 0.5 or _dt < 3.0 or _dp < 2.5:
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
		mi.position = Vector3(sx, height(sx, -0.6) + 0.2, -0.6)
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
