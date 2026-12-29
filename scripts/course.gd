class_name Course
extends Node3D
## Builds hole 1 in code: terrain, surfaces, water, trees, grass, flag.
## Everything the ball needs (height, slope, surface) is answered from here.

enum Surf { ROUGH, FAIRWAY, GREEN, BUNKER, WATER, TEE, OB }
const SURF_NAMES: Array[String] = ["Rough", "Fairway", "Green", "Bunker", "Water", "Tee", "Out of bounds"]

const X0 := -160.0
const X1 := 160.0
const Z0 := -340.0
const Z1 := 60.0
const CELL := 1.6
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
var trees: Array[Vector4] = []
var noise_tex: NoiseTexture2D

var _nx := 0
var _nz := 0
var _h := PackedFloat32Array()
var _n1 := FastNoiseLite.new()
var _n2 := FastNoiseLite.new()
var _green_h := 0.0
var _tee_h := 0.0
# signed distances of the last _eval() call (negative = inside)
var _df := 0.0
var _dg := 0.0
var _db := 0.0
var _dp := 0.0
var _dt := 0.0
var _web := false


func build() -> void:
	_web = OS.has_feature("web")
	_n1.seed = 7
	_n1.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n1.frequency = 0.006
	_n2.seed = 21
	_n2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n2.frequency = 0.03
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
	_build_trees()
	if not _web:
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


func _raw_height(x: float, z: float) -> float:
	_eval(Vector2(x, z))
	var n := _n1.get_noise_2d(x, z) * 8.0 + _n2.get_noise_2d(x, z) * 1.2
	var h := n * lerpf(0.22, 1.0, _ss(-5.0, 45.0, _df))
	h += _ss(30.0, 130.0, _df) * 9.0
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
	return Surf.ROUGH


func in_water(p: Vector3) -> bool:
	if p.y > WATER_LEVEL or height(p.x, p.z) > WATER_LEVEL:
		return false
	_eval(Vector2(p.x, p.z))
	return _dp < 6.0


# ---------------------------------------------------------------- meshes

func _shader_mat(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	m.set_shader_parameter("noise_tex", noise_tex)
	return m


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

	# surface mask: signed distances packed into a texture so edges stay crisp
	var w := 384
	var h := 480
	var data := PackedByteArray()
	data.resize(w * h * 4)
	for y in h:
		var z := Z0 + (y + 0.5) / h * (Z1 - Z0)
		for x in w:
			_eval(Vector2(X0 + (x + 0.5) / w * (X1 - X0), z))
			var o := (y * w + x) * 4
			data[o] = int(clampf(0.5 - minf(_df, _dt) / 16.0, 0.0, 1.0) * 255.0)
			data[o + 1] = int(clampf(0.5 - _dg / 16.0, 0.0, 1.0) * 255.0)
			data[o + 2] = int(clampf(0.5 - _db / 16.0, 0.0, 1.0) * 255.0)
			data[o + 3] = int(clampf(0.5 - _dp / 16.0, 0.0, 1.0) * 255.0)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data)
	var mat := _shader_mat("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("mask", ImageTexture.create_from_image(img))
	mat.set_shader_parameter("bounds", Vector4(X0, Z0, 1.0 / (X1 - X0), 1.0 / (Z1 - Z0)))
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


func _build_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var xf: Array[Transform3D] = []
	var cols: Array[Color] = []
	var tries := 0
	while xf.size() < 300 and tries < 6000:
		tries += 1
		var x := rng.randf_range(X0 + 8.0, X1 - 8.0)
		var z := rng.randf_range(Z0 + 8.0, Z1 - 8.0)
		_eval(Vector2(x, z))
		if _df < 9.0 or _dg < 16.0 or _dp < 7.0 or _dt < 14.0 or _db < 6.0:
			continue
		# thicker woods far from the fairway
		if rng.randf() > _ss(5.0, 60.0, _df) * 0.9 + 0.1:
			continue
		var s := rng.randf_range(0.8, 1.5)
		var y := height(x, z) - 0.2
		xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.25), s)), Vector3(x, y, z)))
		var g := rng.randf()
		cols.append(Color(lerpf(0.07, 0.20, g), lerpf(0.24, 0.36, g), lerpf(0.05, 0.07, g)))
		trees.append(Vector4(x, y + 7.0 * s, z, 3.6 * s))

	# bushes: small canopies sitting on the ground along the tree line
	var bxf: Array[Transform3D] = []
	var bcols: Array[Color] = []
	tries = 0
	while bxf.size() < 220 and tries < 6000:
		tries += 1
		var x := rng.randf_range(X0 + 8.0, X1 - 8.0)
		var z := rng.randf_range(Z0 + 8.0, Z1 - 8.0)
		_eval(Vector2(x, z))
		if _df < 14.0 or _df > 70.0 or _dg < 12.0 or _dp < 5.0 or _dt < 12.0 or _db < 5.0:
			continue
		var s := rng.randf_range(0.22, 0.4)
		bxf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.3, s, s * 1.3)), Vector3(x, height(x, z) - 4.6 * s, z)))
		var g := rng.randf()
		bcols.append(Color(lerpf(0.10, 0.26, g), lerpf(0.28, 0.40, g), lerpf(0.05, 0.08, g)))

	# one tree = trunk + a dark core + a shell of camera-facing leaf cards
	var blobs: Array[Vector4] = [Vector4(0, 6.2, 0, 3.0), Vector4(1.7, 7.4, 0.6, 2.3), Vector4(-1.5, 7.6, -0.9, 2.4), Vector4(0.2, 9.0, 0.3, 2.2), Vector4(-0.6, 6.0, 1.7, 2.1)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in blobs:
		var sm := SphereMesh.new()
		sm.radius = b.w * 0.78
		sm.height = b.w * 1.4
		sm.radial_segments = 10
		sm.rings = 6
		st.append_from(sm, 0, Transform3D(Basis(), Vector3(b.x, b.y, b.z)))
	var core := st.commit()

	var centre := Vector3(0, 6.6, 0)
	var cards := 38 if _web else 64
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vi := 0
	for b in blobs:
		for i in cards:
			# even spread over the blob (fibonacci sphere), lower hemisphere thinned out
			var yy := 1.0 - 2.0 * (i + 0.5) / cards
			if yy < -0.75:
				continue
			var rr := sqrt(1.0 - yy * yy)
			var th := i * 2.399963
			var d := Vector3(cos(th) * rr, yy * 0.8, sin(th) * rr)
			var pos := Vector3(b.x, b.y, b.z) + d * b.w * rng.randf_range(0.82, 1.0)
			var nrm := (pos - centre).normalized()
			var r1 := rng.randf()
			var r2 := rng.randf_range(0.8, 1.25)
			for c in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
				st.set_normal(nrm)
				st.set_uv(c)
				st.set_uv2(Vector2(r1, r2))
				st.add_vertex(pos)
			st.add_index(vi)
			st.add_index(vi + 1)
			st.add_index(vi + 2)
			st.add_index(vi)
			st.add_index(vi + 2)
			st.add_index(vi + 3)
			vi += 4
	var canopy := st.commit()

	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.26
	trunk.bottom_radius = 0.55
	trunk.height = 6.4
	trunk.radial_segments = 8
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(0.13, 0.085, 0.05)
	tmat.roughness = 1.0
	trunk.material = tmat

	var leaf_mat := _shader_mat("res://shaders/leaves.gdshader")
	leaf_mat.set_shader_parameter("leaf_tex", _leaf_texture())
	var all_xf := xf + bxf
	var all_cols := cols + bcols
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = canopy
	mm.instance_count = all_xf.size()
	var mc := MultiMesh.new()
	mc.transform_format = MultiMesh.TRANSFORM_3D
	mc.use_colors = true
	mc.mesh = core
	mc.instance_count = all_xf.size()
	for i in all_xf.size():
		mm.set_instance_transform(i, all_xf[i])
		mm.set_instance_color(i, all_cols[i])
		mc.set_instance_transform(i, all_xf[i])
		mc.set_instance_color(i, all_cols[i] * 0.45)
	var mt := MultiMesh.new()
	mt.transform_format = MultiMesh.TRANSFORM_3D
	mt.mesh = trunk
	mt.instance_count = xf.size()
	for i in xf.size():
		mt.set_instance_transform(i, xf[i] * Transform3D(Basis(), Vector3(0, 3.0, 0)))
	var a := MultiMeshInstance3D.new()
	a.multimesh = mm
	a.material_override = leaf_mat
	a.extra_cull_margin = 6.0
	add_child(a)
	var a2 := MultiMeshInstance3D.new()
	a2.multimesh = mc
	a2.material_override = _shader_mat("res://shaders/foliage.gdshader")
	add_child(a2)
	var b2 := MultiMeshInstance3D.new()
	b2.multimesh = mt
	add_child(b2)


func _leaf_texture() -> ImageTexture:
	# a clump of pointed leaves, drawn in code
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.5, 0.6, 0.4, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 26:
		var c := Vector2(0.5, 0.5) + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 0.27)
		var ang := rng.randf() * TAU
		var ln := rng.randf_range(0.13, 0.2)
		var wd := rng.randf_range(0.05, 0.075)
		var br := rng.randf_range(0.6, 1.15)
		var ax := Vector2.from_angle(ang)
		var ay := ax.orthogonal()
		var x0 := maxi(int((c.x - ln) * n), 0)
		var x1 := mini(int((c.x + ln) * n) + 1, n)
		var y0 := maxi(int((c.y - ln) * n), 0)
		var y1 := mini(int((c.y + ln) * n) + 1, n)
		for y in range(y0, y1):
			for x in range(x0, x1):
				var q := Vector2((x + 0.5) / n, (y + 0.5) / n) - c
				var u := q.dot(ax) / ln
				var v := q.dot(ay) / wd
				if absf(u) < 1.0 and absf(v) < 1.0 - u * u:
					var sh := br * (0.8 + 0.2 * (1.0 - absf(v))) * (0.85 if absf(v) < 0.08 else 1.0)
					img.set_pixel(x, y, Color(sh * 0.95, sh, sh * 0.8, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _build_backdrop() -> void:
	# two rings of far hills so the horizon isn't empty
	var cols: Array[Color] = [Color(0.075, 0.19, 0.075), Color(0.13, 0.23, 0.22)]
	for layer in 2:
		var r0 := 300.0 + layer * 230.0
		var seg := 120
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var ring: Array[PackedVector3Array] = []
		for i in seg + 1:
			var a := TAU * i / seg
			var d := Vector3(cos(a), 0, sin(a))
			var nz := _n1.get_noise_2d(cos(a) * 260.0 + layer * 500.0, sin(a) * 260.0)
			var nz2 := _n2.get_noise_2d(cos(a) * 160.0, sin(a) * 160.0 + layer * 90.0)
			var peak := 34.0 + layer * 42.0 + nz * 30.0 + nz2 * 9.0
			ring.append(PackedVector3Array([d * r0 + Vector3(0, -6, 0), d * (r0 + 70.0) + Vector3(0, peak * 0.62, 0), d * (r0 + 170.0) + Vector3(0, peak, 0), d * (r0 + 260.0) + Vector3(0, peak * 0.3, 0)]))
		for i in seg:
			for k in 3:
				var p00 := ring[i][k]
				var p01 := ring[i][k + 1]
				var p10 := ring[i + 1][k]
				var p11 := ring[i + 1][k + 1]
				for v in [p00, p10, p01, p10, p11, p01]:
					st.add_vertex(v)
		st.generate_normals()
		var m := StandardMaterial3D.new()
		m.albedo_color = cols[layer]
		m.roughness = 1.0
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = m
		mi.position = Vector3(0, 0, -140)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


func _build_grass() -> void:
	# a tuft = 5 thin blades
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		var ang := rng.randf() * TAU
		var o := Vector3(rng.randf_range(-0.18, 0.18), 0, rng.randf_range(-0.18, 0.18))
		var side := Vector3(cos(ang), 0, sin(ang)) * 0.035
		var lean := Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12))
		var hgt := rng.randf_range(0.14, 0.28)
		st.set_uv(Vector2(0, 0))
		st.add_vertex(o - side)
		st.set_uv(Vector2(1, 0))
		st.add_vertex(o + side)
		st.set_uv(Vector2(0.5, 1))
		st.add_vertex(o + lean + Vector3(0, hgt, 0))
	var tuft := st.commit()
	var xf: Array[Transform3D] = []
	var tries := 0
	while xf.size() < 110000 and tries < 600000:
		tries += 1
		var x := rng.randf_range(-90.0, 100.0)
		var z := rng.randf_range(Z0 + 10.0, 30.0)
		_eval(Vector2(x, z))
		if _df < 0.6 or _df > 38.0 or _dg < 2.6 or _db < 0.5 or _dt < 3.0 or _dp < 2.5:
			continue
		var s := rng.randf_range(0.8, 1.6)
		xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(x, height(x, z), z)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = tuft
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = _shader_mat("res://shaders/grass.gdshader")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_flag() -> void:
	var root := Node3D.new()
	root.position = pin
	add_child(root)
	var cup := CylinderMesh.new()
	cup.top_radius = 0.11
	cup.bottom_radius = 0.11
	cup.height = 0.02
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(0.01, 0.01, 0.01)
	cup.material = cm
	var c := MeshInstance3D.new()
	c.mesh = cup
	c.position.y = 0.012
	root.add_child(c)
	var pole := CylinderMesh.new()
	pole.top_radius = 0.018
	pole.bottom_radius = 0.018
	pole.height = 2.4
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.95, 0.9, 0.2)
	pm.roughness = 0.4
	pole.material = pm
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
	for sx in [-3.2, 3.2]:
		var s := SphereMesh.new()
		s.radius = 0.09
		s.height = 0.18
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.9, 0.9, 0.95)
		m.roughness = 0.3
		s.material = m
		var mi := MeshInstance3D.new()
		mi.mesh = s
		mi.position = Vector3(sx, height(sx, -0.6) + 0.07, -0.6)
		add_child(mi)
