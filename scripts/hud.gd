extends Control
## All on-screen info, drawn in code, in an inked comic-panel style.

var game

const INK := Color(0.06, 0.05, 0.05)
const PANEL := Color(0.97, 0.93, 0.82)
const GOLD := Color(1.0, 0.78, 0.1)
const RED := Color(0.85, 0.15, 0.08)


func _panel(r: Rect2, fill := PANEL) -> void:
	# slightly skewed panel with a thick ink border and a hard drop shadow
	var off := Vector2(6, 6)
	var sk := 8.0
	var pts := PackedVector2Array([r.position + Vector2(sk, 0), r.position + Vector2(r.size.x, 0), r.end - Vector2(sk, 0), r.position + Vector2(0, r.size.y)])
	var sh := PackedVector2Array()
	for p in pts:
		sh.append(p + off)
	draw_colored_polygon(sh, Color(0, 0, 0, 0.55))
	draw_colored_polygon(pts, fill)
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, INK, 4.0, true)


func _text(pos: Vector2, s: String, size: int, col := INK, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 0) -> void:
	var f := ThemeDB.fallback_font
	if outline > 0:
		draw_string_outline(f, pos, s, align, width, size, outline, INK)
	draw_string(f, pos, s, align, width, size, col)


func _draw() -> void:
	if game == null:
		return
	var sz := size
	var st: int = game.state
	var putting: bool = game.club == game.PUTTER

	# hole / score
	_panel(Rect2(24, 24, 330, 104))
	_text(Vector2(46, 66), "HOLE 1", 34, RED)
	_text(Vector2(196, 66), "PAR %d" % Course.PAR, 34)
	_text(Vector2(46, 110), "STROKE %d" % (game.strokes + (1 if st <= game.State.ACCURACY else 0)), 28)

	# wind
	_panel(Rect2(sz.x - 224, 24, 200, 150))
	_text(Vector2(sz.x - 224, 60), "WIND", 24, RED, HORIZONTAL_ALIGNMENT_CENTER, 200)
	var w: Vector3 = game.wind
	var mph := w.length() * 2.237
	var c := Vector2(sz.x - 124, 100)
	draw_arc(c, 30, 0, TAU, 32, INK, 3.0, true)
	if mph > 0.5:
		# arrow relative to where we're aiming (up = downwind)
		var d: Vector3 = game._dir()
		var r: Vector3 = game._right()
		var a := Vector2(w.dot(r), -w.dot(d)).normalized()
		var tip := c + a * 24.0
		draw_line(c - a * 22.0, tip, INK, 6.0, true)
		var n := Vector2(-a.y, a.x)
		draw_colored_polygon(PackedVector2Array([tip + a * 12.0, tip + n * 10.0, tip - n * 10.0]), RED)
	_text(Vector2(sz.x - 224, 160), "%d MPH" % roundi(mph), 26, INK, HORIZONTAL_ALIGNMENT_CENTER, 200)

	_draw_map(Rect2(sz.x - 224, 196, 200, 300))

	_panel(Rect2(sz.x - 224, 514, 200, 44))
	_text(Vector2(sz.x - 224, 545), "[C] %s" % String(game.CAM_NAMES[game.cam_mode]).to_upper(), 20, INK, HORIZONTAL_ALIGNMENT_CENTER, 200)

	# club / lie / distance
	_panel(Rect2(24, sz.y - 196, 380, 172))
	_text(Vector2(48, sz.y - 150), String(game.CLUBS[game.club][0]).to_upper(), 34, RED)
	if putting:
		_text(Vector2(48, sz.y - 112), "Full putt: %d ft" % roundi(game.putt_max * 3.281), 24)
	else:
		_text(Vector2(48, sz.y - 112), "Full swing: %d yd" % roundi(game.carry_preview * game.YD), 24)
	var pd: float = game.pin_dist
	var ds := "%d ft" % roundi(pd * 3.281) if pd < 30.0 else "%d yd" % roundi(pd * game.YD)
	_text(Vector2(48, sz.y - 76), "To pin: %s" % ds, 24)
	_text(Vector2(48, sz.y - 42), "Lie: %s%s" % [Course.SURF_NAMES[game.lie], "  %d%%" % roundi(game._lie_factor() * 100.0) if game._lie_factor() < 0.995 else ""], 24)

	_draw_balls(Rect2(sz.x - 444, sz.y - 196, 420, 172))

	# controls
	if st == game.State.AIM:
		_text(Vector2(0, 48), "A/D aim (Shift = fine)   W/S club   B or 1-6 ball   Z zoom   C camera   Space swing   R restart", 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 6)

	# spin control while the ball is in the air
	if st == game.State.FLIGHT and not game.rolling and not game.landed and not putting:
		var bc := Vector2(sz.x * 0.5, sz.y - 110)
		draw_circle(bc + Vector2(5, 5), 52, Color(0, 0, 0, 0.5))
		draw_circle(bc, 52, PANEL)
		draw_arc(bc, 52, 0, TAU, 40, INK, 4.0, true)
		draw_line(bc - Vector2(40, 0), bc + Vector2(40, 0), Color(INK, 0.3), 2.0)
		draw_line(bc - Vector2(0, 40), bc + Vector2(0, 40), Color(INK, 0.3), 2.0)
		var sp := Vector2(game.spin_s, game.spin_b) * 28.0
		draw_circle(bc + sp.limit_length(40), 10, RED)
		draw_arc(bc + sp.limit_length(40), 10, 0, TAU, 20, INK, 2.5, true)
		_text(Vector2(0, sz.y - 30), "HOLD W/A/S/D TO ADD SPIN", 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 7)

	if game.trick_open():
		_text(Vector2(0, sz.y - 180), "SPACE: %s!" % String(Balls.LIST[game.kind]["trick"]).to_upper(), 40, GOLD, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 10)

	# swing meter
	if st <= game.State.SWINGING and not game.impact_cam:
		var bw := minf(720.0, sz.x * 0.45)
		var x0 := (sz.x - bw) * 0.5
		var y := sz.y - 100.0
		var lo := -0.14
		var hi := 1.12
		var px := func(u: float) -> float: return x0 + (u - lo) / (hi - lo) * bw
		_panel(Rect2(x0 - 22, y - 18, bw + 44, 76), Color(0.18, 0.16, 0.14))
		draw_rect(Rect2(x0, y, bw, 40), Color(0.32, 0.30, 0.27))
		draw_rect(Rect2(px.call(1.0), y, px.call(hi) - px.call(1.0), 40), RED)
		draw_rect(Rect2(px.call(lo), y, px.call(0.14) - px.call(lo), 40), Color(0.45, 0.6, 0.65))
		draw_rect(Rect2(px.call(-0.017), y, px.call(0.017) - px.call(-0.017), 40), Color.WHITE)
		var m: float = game.meter
		var pw: float = game.power
		if st == game.State.POWER:
			draw_rect(Rect2(px.call(0.0), y + 6, px.call(m) - px.call(0.0), 28), GOLD)
		elif st >= game.State.ACCURACY:
			draw_rect(Rect2(px.call(0.0), y + 6, px.call(pw) - px.call(0.0), 28), Color(GOLD, 0.55))
			draw_rect(Rect2(px.call(pw) - 3, y - 4, 6, 48), GOLD)
		for t in [0.25, 0.5, 0.75, 1.0]:
			draw_rect(Rect2(px.call(t) - 1.5, y, 3, 40), INK)
		draw_rect(Rect2(x0, y, bw, 40), INK, false, 3.0)
		if st == game.State.POWER or st == game.State.ACCURACY:
			draw_rect(Rect2(px.call(m) - 5, y - 9, 10, 58), Color.WHITE)
			draw_rect(Rect2(px.call(m) - 5, y - 9, 10, 58), INK, false, 2.0)

	# big message, comic-style
	if game.message_t > 0.0 and game.message != "":
		var lines: PackedStringArray = game.message.split("\n")
		var yy := sz.y * 0.3
		for i in lines.size():
			_text(Vector2(0, yy), lines[i].to_upper(), 84 if i == 0 else 34, GOLD if i == 0 else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, sz.x, 14 if i == 0 else 8)
			yy += 76


func _draw_balls(r: Rect2) -> void:
	_panel(r)
	var b: Dictionary = Balls.LIST[game.kind]
	for i in Balls.LIST.size():
		var on: bool = i == game.kind
		var c := r.position + Vector2(48 + i * 65, 40)
		var rad := 25.0 if on else 18.0
		draw_circle(c, rad, Balls.LIST[i]["color"])
		draw_arc(c, rad, 0, TAU, 32, RED if on else INK, 5.0 if on else 3.0, true)
		_text(c + Vector2(-20, 7), str(i + 1), 20, Color.WHITE if i == 2 else INK, HORIZONTAL_ALIGNMENT_CENTER, 40)
	_text(r.position + Vector2(24, 102), String(b["name"]).to_upper(), 30, RED)
	_text(r.position + Vector2(190, 100), b["about"], 20)
	_text(r.position + Vector2(24, 134), "%s: %s" % [b["trick"], b["does"]], 21)
	_text(r.position + Vector2(24, 160), "Press Space in the air, once a shot", 17, Color(INK, 0.7))


func _draw_map(r: Rect2) -> void:
	# top-down hole map with the ball, the pin and the aim line
	_panel(r, Color(0.80, 0.62, 0.40))
	var shapes: Dictionary = game.course.map_shapes()
	var inner := r.grow(-14)
	# map world (x, z) into the panel, tee at the bottom and the green at the top
	var zmin := -312.0
	var zmax := 22.0
	var s := inner.size.y / (zmax - zmin)
	var cx := inner.get_center().x - 8.0 * s
	var to_map := func(p: Vector2) -> Vector2: return Vector2(cx + p.x * s, inner.position.y + (p.y - zmin) * s)
	var fair: Array[Vector2] = shapes["fairway"]
	var pts := PackedVector2Array([to_map.call(Vector2(0, 0))])
	for p in fair:
		pts.append(to_map.call(p))
	draw_polyline(pts, Color(0.22, 0.42, 0.10), (shapes["fair_r"] + 13.0) * 2.0 * s, true)
	draw_polyline(pts, Color(0.38, 0.64, 0.15), shapes["fair_r"] * 2.0 * s, true)
	var pond: Vector4 = shapes["pond"]
	_ellipse(to_map.call(Vector2(pond.x, pond.y)), Vector2(pond.z, pond.w) * s, Color(0.2, 0.55, 0.58))
	var g: Vector4 = shapes["green"]
	_ellipse(to_map.call(Vector2(g.x, g.y)), Vector2(g.z, g.w) * s, Color(0.46, 0.78, 0.22))
	for b: Vector4 in shapes["bunkers"]:
		_ellipse(to_map.call(Vector2(b.x, b.y)), Vector2(b.z, b.w) * s, Color(0.96, 0.86, 0.6))
	var bp: Vector3 = game.ball_pos
	var pin: Vector3 = game.course.pin
	var bm: Vector2 = to_map.call(Vector2(bp.x, bp.z))
	var pm: Vector2 = to_map.call(Vector2(pin.x, pin.z))
	if game.state <= game.State.ACCURACY:
		var lp: Vector3 = game.land_preview
		var lm: Vector2 = to_map.call(Vector2(lp.x, lp.z))
		draw_dashed_line(bm, lm, GOLD, 2.0, 6.0)
		draw_arc(lm, 5, 0, TAU, 16, GOLD, 2.0)
	draw_line(pm, pm + Vector2(0, -16), INK, 2.0)
	draw_colored_polygon(PackedVector2Array([pm + Vector2(0, -16), pm + Vector2(10, -12), pm + Vector2(0, -8)]), RED)
	draw_circle(bm, 5.0, Color.WHITE)
	draw_arc(bm, 5.0, 0, TAU, 16, INK, 2.0)


func _ellipse(c: Vector2, rad: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(c + Vector2(cos(a) * rad.x, sin(a) * rad.y))
	draw_colored_polygon(pts, col)
	pts.append(pts[0])
	draw_polyline(pts, INK, 1.5)
