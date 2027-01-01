## Screen state for Neovim's UI: the grids, the highlight table, default
## colors, cursor and mode.
##
## With ext_linegrid alone Neovim draws everything on grid 1. With
## ext_multigrid each window gets a grid of its own, placed by win_pos,
## win_float_pos and msg_set_pos; [method ordered] gives them in drawing
## order. Window grids also keep the rows that scrolled out of them for a
## moment, so the view can slide them smoothly (see [NvimGrid.Grid]).
##
## Feed it the batches of a "redraw" notification with [method apply]; it
## emits [signal flushed] when Neovim says the screen is consistent.
class_name NvimGrid
extends RefCounted

signal flushed
signal title_changed(title: String)
signal mode_changed(mode: String)

const _UNSET := -1
## Neovim's z-index for the message grid.
const MSG_ZINDEX := 200


## One grid: its cells, where it sits on the screen, and its scroll
## animation.
class Grid:
	extends RefCounted

	var id := 0
	var width := 0
	var height := 0
	## Per row: PackedStringArray of cell text ("" for the right half of a wide char).
	var text: Array[PackedStringArray] = []
	## Per row: PackedInt32Array of highlight ids.
	var hl: Array[PackedInt32Array] = []

	## "base" (grid 1), "win", "float" or "msg".
	var kind := "base"
	var visible := true
	## Screen position in cells; floats can sit between cells.
	var pos := Vector2.ZERO
	var zindex := 0
	## Breaks zindex ties: the float placed last goes on top.
	var order := 0
	var mouse := true
	## win_float_pos: [anchor, anchor_grid, anchor_row, anchor_col].
	var anchor := []
	## win_viewport_margins: rows and columns that aren't buffer text
	## (winbar, float border).
	var margin_top := 0
	var margin_bottom := 0
	## win_viewport: 0-based topline, botline, line_count.
	var topline := 0
	var botline := 0
	var line_count := 0
	## Cells changed since the view last drew this grid.
	var dirty := true

	## Smooth scrolling. Rows [scroll_top, scroll_bot) are the region the
	## last grid_scroll moved. The view draws row r of it at
	## r + [member scroll_offset], which eases back to 0; rows that left the
	## region on the way sit in [member scrollback] by the row they'd be at
	## now (above scroll_top or at/after scroll_bot).
	var scroll_top := 0
	var scroll_bot := 0
	var scroll_offset := 0.0
	var scrollback := {}  # row -> [PackedStringArray, PackedInt32Array]
	## Rows scrolled since the last win_viewport, which says whether it was
	## the view moving (animate) or lines being deleted or inserted (don't).
	var _batch_rows := 0

	func resize(w: int, h: int) -> void:
		width = w
		height = h
		text.resize(h)
		hl.resize(h)
		for r in h:
			var t := PackedStringArray()
			t.resize(w)
			t.fill(" ")
			var a := PackedInt32Array()
			a.resize(w)
			text[r] = t
			hl[r] = a
		stop_scroll()
		dirty = true

	func line(row: int, col: int, cells: Array) -> void:
		if row < 0 or row >= height:
			return
		var t := text[row]
		var a := hl[row]
		var cur_hl := 0
		for cell in cells:
			var s: String = cell[0]
			if cell.size() > 1:
				cur_hl = cell[1]
			var rep: int = cell[2] if cell.size() > 2 else 1
			for _r in rep:
				if col >= width:
					break
				t[col] = s
				a[col] = cur_hl
				col += 1
		text[row] = t
		hl[row] = a
		dirty = true

	func scroll(top: int, bot: int, left: int, right: int, rows: int, smooth: bool) -> void:
		if smooth and left == 0 and right == width:
			_keep_scrolled_rows(top, bot, rows)
		else:
			stop_scroll()
		# Rows move up by `rows` (down if negative) inside the region; the
		# vacated rows keep stale content until Neovim redraws them.
		if rows > 0:
			for r in range(top, bot - rows):
				_copy_row(r + rows, r, left, right)
		elif rows < 0:
			for r in range(bot - 1, top - rows - 1, -1):
				_copy_row(r + rows, r, left, right)
		dirty = true

	func _keep_scrolled_rows(top: int, bot: int, rows: int) -> void:
		if top != scroll_top or bot != scroll_bot:
			stop_scroll()
			scroll_top = top
			scroll_bot = bot
		# Everything moves by -rows: the rows kept earlier, and the rows
		# leaving the region now.
		var kept := {}
		for k in scrollback:
			kept[k - rows] = scrollback[k]
		var leaving := range(top, mini(top + rows, bot)) if rows > 0 else range(maxi(bot + rows, top), bot)
		for r in leaving:
			kept[r - rows] = [text[r].duplicate(), hl[r].duplicate()]
		scrollback = kept
		var span := bot - top
		scroll_offset = clampf(scroll_offset + rows, -span, span)
		_batch_rows += rows
		_prune()

	## win_viewport arrived: a scroll counts only if the view moved.
	func viewport(delta: int) -> void:
		if _batch_rows != 0 and delta == 0:
			stop_scroll()
		_batch_rows = 0

	## Eases the scroll offset toward 0; true while it still moves.
	func animate(step: float) -> bool:
		if scroll_offset == 0.0:
			return false
		scroll_offset *= exp(-step * 14.0)
		if absf(scroll_offset) < 0.02:
			stop_scroll()
			return false
		_prune()
		return true

	func stop_scroll() -> void:
		scroll_offset = 0.0
		_batch_rows = 0
		if not scrollback.is_empty():
			scrollback.clear()
			dirty = true

	func is_scrolling() -> bool:
		return scroll_offset != 0.0

	## Drops kept rows that can't come into view any more.
	func _prune() -> void:
		var lo := scroll_top - ceili(maxf(scroll_offset, 0.0))
		var hi := scroll_bot + ceili(maxf(-scroll_offset, 0.0))
		for k in scrollback.keys():
			if k < lo or k >= hi:
				scrollback.erase(k)

	func _copy_row(src: int, dst: int, left: int, right: int) -> void:
		var st := text[src]
		var sa := hl[src]
		var dt := text[dst]
		var da := hl[dst]
		for c in range(left, right):
			dt[c] = st[c]
			da[c] = sa[c]
		text[dst] = dt
		hl[dst] = da

	## The grid's cells at screen cell [param cell], or (-1, -1).
	func local(cell: Vector2i) -> Vector2i:
		var p := Vector2i(cell) - Vector2i(pos.round())
		if p.x < 0 or p.y < 0 or p.x >= width or p.y >= height:
			return Vector2i(-1, -1)
		return p


## id -> Grid.
var grids := {}
## Slide scrolled window grids into place (multigrid only).
var smooth_scroll := true

var default_fg := Color.WHITE
var default_bg := Color.BLACK
var default_sp := Color.RED
## id -> Dictionary of rgb_attr as Neovim sends it.
var attrs := {0: {}}
## Highlights or default colors changed: every grid needs drawing again.
var colors_dirty := true

var cursor_grid := 1
## The cursor in [member cursor_grid]'s cells.
var cursor_local := Vector2i.ZERO
var mode := "normal"
## mode name -> Dictionary from mode_info_set ("cursor_shape", "cell_percentage", ...)
var mode_info := {}
var busy := false

## The screen: grid 1's size.
var width: int:
	get: return _base().width
var height: int:
	get: return _base().height
## The cursor in screen cells.
var cursor_row: int:
	get: return cursor_screen().y
var cursor_col: int:
	get: return cursor_screen().x

var _order := 0


func _init() -> void:
	grids[1] = Grid.new()
	grids[1].id = 1


func _base() -> Grid:
	return grids[1]


func grid(id: int) -> Grid:
	if not grids.has(id):
		var g := Grid.new()
		g.id = id
		g.kind = "win"
		g.visible = false
		grids[id] = g
	return grids[id]


## Resizes grid 1, the screen (tests and the single-grid UI).
func resize(w: int, h: int) -> void:
	_base().resize(w, h)


## Applies the params of one "redraw" notification.
func apply(batches: Array) -> void:
	for batch in batches:
		var name: String = batch[0]
		for i in range(1, batch.size()):
			_event(name, batch[i])


func _event(name: String, args: Array) -> void:
	match name:
		"grid_resize":
			grid(args[0]).resize(args[1], args[2])
		"grid_clear":
			var g := grid(args[0])
			g.resize(g.width, g.height)
		"grid_line":
			grid(args[0]).line(args[1], args[2], args[3])
		"grid_scroll":
			grid(args[0]).scroll(args[1], args[2], args[3], args[4], args[5], smooth_scroll and args[0] != 1)
		"grid_cursor_goto":
			cursor_grid = args[0]
			cursor_local = Vector2i(args[2], args[1])
		"grid_destroy":
			grids.erase(args[0])
		"win_pos":
			var g := grid(args[0])
			g.kind = "win"
			g.visible = true
			g.pos = Vector2(args[3], args[2])
		"win_float_pos":
			var g := grid(args[0])
			g.kind = "float"
			g.visible = true
			g.anchor = [args[2], args[3], float(args[4]), float(args[5])]
			g.mouse = args[6] if args.size() > 6 else true
			g.zindex = args[7] if args.size() > 7 else 50
			_order += 1
			g.order = _order
		"win_external_pos", "win_hide", "win_close":
			grid(args[0]).visible = false
		"msg_set_pos":
			if args[0] == 0:
				return
			var g := grid(args[0])
			g.kind = "msg"
			g.visible = true
			g.pos = Vector2(0, args[1])
			g.zindex = args[4] if args.size() > 4 else MSG_ZINDEX
			_order += 1
			g.order = _order
		"win_viewport":
			var g := grid(args[0])
			g.topline = args[2]
			g.botline = args[3]
			g.line_count = args[6]
			g.viewport(args[7] if args.size() > 7 else 0)
		"win_viewport_margins":
			var g := grid(args[0])
			g.margin_top = args[2]
			g.margin_bottom = args[3]
		"default_colors_set":
			default_fg = _rgb(args[0], Color.WHITE)
			default_bg = _rgb(args[1], Color.BLACK)
			default_sp = _rgb(args[2], Color.RED)
			colors_dirty = true
		"hl_attr_define":
			attrs[args[0]] = args[1]
			colors_dirty = true
		"mode_info_set":
			mode_info.clear()
			for info in args[1]:
				mode_info[info.get("name", "")] = info
		"mode_change":
			mode = args[0]
			mode_changed.emit(mode)
		"busy_start":
			busy = true
		"busy_stop":
			busy = false
		"set_title":
			title_changed.emit(args[0])
		"flush":
			_place_floats()
			flushed.emit()


## Floats sit relative to their anchor grid (which may be a float too),
## kept on the screen the way Neovim's own compositor keeps them.
func _place_floats() -> void:
	var done := {}
	for id in grids:
		_place(grids[id], done, 0)


func _place(g: Grid, done: Dictionary, depth: int) -> void:
	if g.kind != "float" or done.has(g.id) or g.anchor.is_empty():
		return
	done[g.id] = true
	var base := Vector2.ZERO
	var anchor_id: int = g.anchor[1]
	if grids.has(anchor_id) and anchor_id != g.id and depth < 16:
		var a: Grid = grids[anchor_id]
		_place(a, done, depth + 1)
		base = a.pos
	var p: Vector2 = base + Vector2(g.anchor[3], g.anchor[2])
	var corner: String = g.anchor[0]
	if corner.ends_with("E"):
		p.x -= g.width
	if corner.begins_with("S"):
		p.y -= g.height
	var screen := _base()
	p.x = clampf(p.x, 0, maxf(screen.width - g.width, 0))
	p.y = clampf(p.y, 0, maxf(screen.height - g.height, 0))
	g.pos = p


## Visible grids in drawing order: grid 1, the windows, then floats and
## the message grid by z-index.
func ordered() -> Array[Grid]:
	var wins: Array[Grid] = []
	var tops: Array[Grid] = []
	for id in grids:
		var g: Grid = grids[id]
		if id == 1 or not g.visible:
			continue
		if g.kind == "win":
			wins.append(g)
		else:
			tops.append(g)
	wins.sort_custom(func(a: Grid, b: Grid) -> bool: return a.id < b.id)
	tops.sort_custom(func(a: Grid, b: Grid) -> bool:
		return a.zindex < b.zindex or (a.zindex == b.zindex and a.order < b.order))
	var out: Array[Grid] = [_base()]
	out.append_array(wins)
	out.append_array(tops)
	return out


## The topmost grid under screen [param cell] that takes the mouse, and the
## cell in it: [Grid, Vector2i].
func grid_at(cell: Vector2i) -> Array:
	var all := ordered()
	for i in range(all.size() - 1, -1, -1):
		var g: Grid = all[i]
		if g.kind == "float" and not g.mouse:
			continue
		var p := g.local(cell)
		if p.x >= 0:
			return [g, p]
	return [_base(), cell]


func cursor_screen() -> Vector2i:
	var g: Grid = grids.get(cursor_grid, _base())
	return Vector2i(g.pos.round()) + cursor_local


## The cursor's grid.
func cursor_owner() -> Grid:
	return grids.get(cursor_grid, _base())


## Advances every scroll animation by [param step] seconds; true while any
## still moves.
func animate(step: float) -> bool:
	var moving := false
	for id in grids:
		if grids[id].animate(step):
			moving = true
	return moving


## Resolved colors for highlight [param id]: [fg, bg, sp], with reverse applied.
func colors(id: int) -> Array[Color]:
	var a: Dictionary = attrs.get(id, {})
	var fg := _rgb(a.get("foreground", _UNSET), default_fg)
	var bg := _rgb(a.get("background", _UNSET), default_bg)
	var sp := _rgb(a.get("special", _UNSET), default_sp)
	if a.get("reverse", false):
		var t := fg
		fg = bg
		bg = t
	if a.has("blend"):
		bg.a = 1.0 - float(a["blend"]) / 100.0
	return [fg, bg, sp]


func attr(id: int) -> Dictionary:
	return attrs.get(id, {})


## Returns the screen row as a plain string, with every visible grid on
## it, for tests and debugging.
func row_string(row: int) -> String:
	var base := _base()
	if row < 0 or row >= base.height:
		return ""
	var out := base.text[row].duplicate()
	for g in ordered():
		if g == base:
			continue
		var p := Vector2i(g.pos.round())
		var r := row - p.y
		if r < 0 or r >= g.height:
			continue
		for c in g.width:
			var x := p.x + c
			if x >= 0 and x < out.size():
				out[x] = g.text[r][c]
	return "".join(out)


static func _rgb(v: Variant, fallback: Color) -> Color:
	if v == null or int(v) < 0:
		return fallback
	return Color.hex((int(v) << 8) | 0xff)
