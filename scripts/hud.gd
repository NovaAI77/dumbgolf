extends Control
## All on-screen info, drawn in code.

var game

const INK := Color(0.05, 0.07, 0.09, 0.72)
const GOLD := Color(1.0, 0.82, 0.2)


func _panel(r: Rect2) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = INK
	sb.set_corner_radius_all(14)
	sb.border_color = Color(1, 1, 1, 0.12)
	sb.set_border_width_all(2)
	draw_style_box(sb, r)


func _text(pos: Vector2, s: String, size: int, col := Color.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var f := ThemeDB.fallback_font
	draw_string_outline(f, pos, s, align, width, size, 6, Color(0, 0, 0, 0.6))
	draw_string(f, pos, s, align, width, size, col)


func _draw() -> void:
	if game == null:
		return
	var sz := size
	var st: int = game.state
	var putting: bool = game.club == game.PUTTER

	# hole / score
	_panel(Rect2(24, 24, 300, 112))
	_text(Vector2(44, 64), "HOLE 1", 30, GOLD)
	_text(Vector2(170, 64), "PAR %d" % Course.PAR, 30)
	_text(Vector2(44, 112), "Stroke %d" % (game.strokes + (1 if st <= game.State.ACCURACY else 0)), 30)

	# wind
	_panel(Rect2(sz.x - 224, 24, 200, 150))
	_text(Vector2(sz.x - 224, 58), "WIND", 22, GOLD, HORIZONTAL_ALIGNMENT_CENTER, 200)
	var w: Vector3 = game.wind
	var mph := w.length() * 2.237
	var c := Vector2(sz.x - 124, 100)
	if mph > 0.5:
		# arrow relative to where we're aiming (up = downwind)
		var d: Vector3 = game._dir()
		var r: Vector3 = game._right()
		var a := Vector2(w.dot(r), -w.dot(d)).normalized()
		var tip := c + a * 26.0
		draw_line(c - a * 26.0, tip, Color.WHITE, 5.0, true)
		var n := Vector2(-a.y, a.x)
		draw_colored_polygon(PackedVector2Array([tip + a * 12.0, tip + n * 10.0, tip - n * 10.0]), Color.WHITE)
	_text(Vector2(sz.x - 224, 160), "%d mph" % roundi(mph), 26, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 200)

	# club / lie / distance
	_panel(Rect2(24, sz.y - 190, 360, 166))
	_text(Vector2(44, sz.y - 148), String(game.CLUBS[game.club][0]), 32, GOLD)
	if putting:
		_text(Vector2(44, sz.y - 108), "Full putt: %d ft" % roundi(game.putt_max * 3.281), 24)
	else:
		_text(Vector2(44, sz.y - 108), "Full swing: %d yd" % roundi(game.carry_preview * game.YD), 24)
	var pd: float = game.pin_dist
	var ds := "%d ft" % roundi(pd * 3.281) if pd < 30.0 else "%d yd" % roundi(pd * game.YD)
	_text(Vector2(44, sz.y - 72), "To pin: %s" % ds, 24)
	_text(Vector2(44, sz.y - 38), "Lie: %s" % Course.SURF_NAMES[game.lie], 24)

	# controls
	if st == game.State.AIM:
		_text(Vector2(sz.x - 624, sz.y - 34), "A/D aim (Shift = fine)   W/S club   Space swing   R restart", 20, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_RIGHT, 600)

	# swing meter
	if st <= game.State.SWINGING:
		var bw := minf(720.0, sz.x * 0.5)
		var x0 := (sz.x - bw) * 0.5
		var y := sz.y - 96.0
		var lo := -0.14
		var hi := 1.12
		var px := func(u: float) -> float: return x0 + (u - lo) / (hi - lo) * bw
		_panel(Rect2(x0 - 16, y - 16, bw + 32, 72))
		draw_rect(Rect2(x0, y, bw, 40), Color(0.1, 0.12, 0.14))
		# overswing zone
		draw_rect(Rect2(px.call(1.0), y, px.call(hi) - px.call(1.0), 40), Color(0.75, 0.15, 0.1))
		# accuracy zone
		draw_rect(Rect2(px.call(lo), y, px.call(0.14) - px.call(lo), 40), Color(0.25, 0.3, 0.36))
		draw_rect(Rect2(px.call(-0.017), y, px.call(0.017) - px.call(-0.017), 40), Color(1, 1, 1))
		var m: float = game.meter
		var pw: float = game.power
		if st == game.State.POWER:
			draw_rect(Rect2(px.call(0.0), y + 6, px.call(m) - px.call(0.0), 28), GOLD)
		elif st >= game.State.ACCURACY:
			draw_rect(Rect2(px.call(0.0), y + 6, px.call(pw) - px.call(0.0), 28), Color(GOLD, 0.55))
			draw_rect(Rect2(px.call(pw) - 3, y - 4, 6, 48), GOLD)
		for t in [0.25, 0.5, 0.75, 1.0]:
			draw_rect(Rect2(px.call(t) - 1, y, 2, 40), Color(1, 1, 1, 0.5))
		if st == game.State.POWER or st == game.State.ACCURACY:
			draw_rect(Rect2(px.call(m) - 4, y - 8, 8, 56), Color.WHITE)
		_text(Vector2(px.call(1.0) - 30, y - 24), "100%", 18)

	# big message
	if game.message_t > 0.0 and game.message != "":
		var lines: PackedStringArray = game.message.split("\n")
		var yy := sz.y * 0.3
		for i in lines.size():
			_text(Vector2(0, yy), lines[i], 72 if i == 0 else 34, GOLD if i == 0 else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, sz.x)
			yy += 70
