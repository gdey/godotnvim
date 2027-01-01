## A Control that runs an embedded Neovim and draws its ext_linegrid UI.
##
## Keyboard and mouse input go to Neovim. Nodes and files dragged from the
## editor's docks are inserted the way Godot's own script editor does it,
## via [member drop_builder].
@tool
class_name NvimView
extends Control

signal attached_to_nvim
## [param breakpoints]: the buffer's 1-based breakpoint lines at save time.
signal file_saved(path: String, breakpoints: Array)
signal buffer_entered(path: String)
## res:// (or absolute) paths of buffers with unsaved changes.
signal modified_changed(paths: PackedStringArray)
## The user toggled a breakpoint in Neovim; [param line] is 1-based.
signal breakpoint_requested(path: String, line: int, enabled: bool)
## A :Godot run command: [param action] is "project", "current", "scene"
## (with [param arg] a scene path, or "" to pick one), "file" (with
## [param arg] an EditorScript to run), "pause" or "stop".
signal run_requested(action: String, arg: String)
## The user entered the Neovim tab page of the scene [param key] (see
## [method sync_scenes]).
signal scene_tab_entered(key: String)
## The user asked to open the file at res:// [param path] (a double-click on
## its icon, or :GodotOpenResource).
signal resource_open_requested(path: String)
signal nvim_exited

@export var nvim_path := "nvim"
@export var nvim_args := PackedStringArray()
@export var font: Font
@export var font_size := 14
## Optional working directory for Neovim (":cd" on startup).
@export var working_dir := ""
## Godot's GDScript language server; port 0 leaves LSP to the user's config.
@export var lsp_host := "127.0.0.1"
@export var lsp_port := 0
## Where Neovim saves its open files and layout when it exits, and restores
## them from when it starts. Empty for neither.
@export var session_file := ""
## Start Neovim with --clean: without the user's config, plugins and ShaDa.
## This plugin's own Lua still loads, as it is sent over RPC.
@export var clean := false
## Give each scene open in Godot its own Neovim tab page; see
## [method sync_scenes].
@export var link_scene_tabs := false
## Start Neovim again (on the last file) if it exits on its own, e.g. :qa.
@export var auto_restart := true
## Attach with ext_multigrid: each Neovim window gets a grid of its own,
## which the view places, so windows can scroll smoothly. Takes effect
## when Neovim (re)starts.
@export var multigrid := true
## Slide a window's text when it scrolls instead of jumping (needs
## [member multigrid]).
@export var smooth_scroll := true:
	set(v):
		smooth_scroll = v
		grid.smooth_scroll = v
## Key presses matching these go to the editor instead of Neovim, so editor
## shortcuts (such as running the project) keep working.
var passthrough_shortcuts: Array[Shortcut] = []

## Callable(data: Variant, modifier: bool) -> Dictionary returning what
## [method DropText.build] returns. Unset means drops are refused.
var drop_builder := Callable()
## Callable(picker: ColorPicker) applying the editor's color picker settings
## to the :GodotColor picker. Unset leaves the picker's defaults.
var color_picker_setup := Callable()
## Callable(current: String, type: String, done: Callable) letting the user
## pick a file of [param type] in place of the res:// path [param current];
## it calls [param done] with the new res:// path. Unset means
## :GodotPickResource does nothing.
var resource_picker := Callable()
## Callable(path: String) -> String: the type of the file at res://
## [param path]. Unset goes by the extension.
var resource_type := Callable()
## Callable(path: String, set: Callable) giving the icon for the file at
## res:// [param path]: it calls [param set] with a Texture2D, now and again
## when a better one (a preview) is ready. Unset means no icons are drawn.
var resource_icon := Callable()

var rpc := NvimRpc.new()
var grid := NvimGrid.new()
var attached := false
## Neovim has finished starting (config loaded, session restored), and
## takes files.
var entered := false

var _cell := Vector2(8, 16)
var _ascent := 12.0
var _fonts := {}  # "b"/"i"/"bi" -> Font
var _mouse_button := ""
## Last file shown, reopened after a restart.
var _last_file := ""
var _restarting := false
## [path, line, column, method] asked for before [member entered].
var _pending_open := []
## [scenes, closed, current] given to sync_scenes before [member entered].
var _pending_scenes := []
var _last_mouse_target := []
## The grid the mouse button went down on.
var _mouse_grid := 0
## Neovim was attached with ext_multigrid.
var _multigrid := false
## Grid id -> its canvas items (see _items_for).
var _items := {}
var _cursor_item := RID()
## A scroll animation ran last frame.
var _animating := false
var _color_popup: NvimColorPopup
## [buf, row, byte column] of the literal the color popup edits.
var _color_at := []
## res:// path -> the character standing for its icon in Neovim.
var _icon_chars := {}
## Icon character -> its Texture2D.
var _icon_textures := {}
## The view had the keyboard focus when it last moved to a visible control.
var _owns_focus := false

## Each resource path gets a character of its own from Unicode's
## supplementary private-use area, from here up, which Neovim shows before
## the path followed by a space. The view draws the path's icon over both
## cells; no font draws these characters, so they stand only for icons.
const ICON_BASE := 0xF0000


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_IBEAM


func _ready() -> void:
	rpc.notification.connect(_on_notification)
	rpc.exited.connect(_on_exited)
	resized.connect(_on_resized)
	_update_metrics()


func _enter_tree() -> void:
	get_viewport().gui_focus_changed.connect(_on_focus_changed)


func _exit_tree() -> void:
	get_viewport().gui_focus_changed.disconnect(_on_focus_changed)
	# Leaving the tree may only be a move: Godot 4.8 moves a main screen's
	# control into an EditorDock of its own, after the plugin's
	# _enter_tree. Keep Neovim running unless the view stays out.
	_stop_if_removed.call_deferred()


func _stop_if_removed() -> void:
	if not is_inside_tree():
		stop()


## Reloading a file in Godot's script editor (on :w, or when Godot's window
## gets the focus back) focuses its text editor even while that editor is
## hidden behind this one. Take the focus back, and turn off the IME that
## the text editor turned on: on Linux an active IME holds the window's
## keyboard input (on X11 it moves the input focus to a helper window),
## and this view has no use for it.
func _on_focus_changed(node: Control) -> void:
	if not is_instance_valid(node):
		return
	if node == self:
		_owns_focus = true
	elif node.is_visible_in_tree():
		_owns_focus = false
	elif _owns_focus and is_visible_in_tree():
		_reclaim_focus.call_deferred()


func _reclaim_focus() -> void:
	if not _owns_focus or not is_visible_in_tree():
		return
	grab_focus()
	var wid := get_window().get_window_id()
	if DisplayServer.has_feature(DisplayServer.FEATURE_IME) and wid != DisplayServer.INVALID_WINDOW_ID:
		DisplayServer.window_set_ime_active(false, wid)


func _process(delta: float) -> void:
	rpc.poll()
	var moving := grid.animate(delta)
	if attached and (moving or _animating):
		_place_items()
	_animating = moving


func start() -> Error:
	if rpc.is_running():
		return OK
	var args := PackedStringArray()
	if clean:
		args.append("--clean")
	if working_dir != "":
		# Through the environment, so no quoting rules (Windows backslashes,
		# spaces) can mangle the path.
		OS.set_environment("GODOT_NVIM_CWD", working_dir)
		args.append_array(["--cmd", "lua vim.fn.chdir(vim.env.GODOT_NVIM_CWD)"])
	args.append_array(nvim_args)
	var err := rpc.start(nvim_path, args)
	if err != OK:
		push_error("godot_nvim: could not start %s (%s)" % [nvim_path, error_string(err)])
		return err
	rpc.request("nvim_get_api_info", [], _on_api_info)
	return OK


func stop() -> void:
	attached = false
	entered = false
	_pending_scenes = []
	rpc.stop()
	_free_all_items()


## Quits Neovim (saving the session) and starts it again on the last file,
## e.g. to apply [member clean].
func restart() -> void:
	stop()
	_restarting = true
	start()


## Opens [param path] (res:// or absolute) in Neovim, at [param line] if > 0.
## With a [param method], at the func of that name instead, as Neovim's buffer
## has it.
func open_file(path: String, line := 0, column := 0, method := "") -> void:
	if not rpc.is_running():
		start()
	var abs_path := ProjectSettings.globalize_path(path)
	_last_file = abs_path
	grab_focus()
	if not entered:
		_pending_open = [abs_path, line, column, method]
		return
	if method != "":
		rpc.request("nvim_exec_lua", ["godot_nvim.open_method(...)", [abs_path, method]])
	else:
		rpc.request("nvim_exec_lua", ["godot_nvim.open(...)", [abs_path, line, column]])


## Writes every modified buffer, waiting for Neovim to finish.
func save_all() -> void:
	if attached:
		rpc.request_sync("nvim_command", ["silent! wall"])


## Changes [member session_file] while Neovim runs; it takes effect when
## Neovim exits.
func set_session_file(path: String) -> void:
	session_file = path
	if attached:
		rpc.request("nvim_exec_lua", ["godot_nvim.session = ...", [path if path != "" else null]])


## Turns [member link_scene_tabs] on or off while Neovim runs.
func set_link_scene_tabs(on: bool) -> void:
	link_scene_tabs = on
	if attached:
		rpc.request("nvim_exec_lua", ["godot_nvim.set_scene_tabs(...)", [on]])


## Tells Neovim which scenes Godot has open, so it shows [param current]'s
## tab page, making one when needed. [param scenes]: Dictionaries in tab
## order with "key" (the scene's res:// path, or "new:<id>" while unsaved)
## and "prev" when the key changed since the last call. [param closed]: keys
## of scenes closed since then; their tab pages close. Held back until
## Neovim has restored its session.
func sync_scenes(scenes: Array, closed: PackedStringArray, current: Variant) -> void:
	if not attached:
		return
	if not entered:
		var all := closed
		if not _pending_scenes.is_empty():
			all = _pending_scenes[1] + closed
		_pending_scenes = [scenes, all, current]
		return
	rpc.request("nvim_exec_lua", ["godot_nvim.sync_scenes(...)", [scenes, closed, current]])


## Drops the link between [param key]'s scene and its Neovim tab page.
func unlink_scene(key: String) -> void:
	if attached:
		rpc.request("nvim_exec_lua", ["godot_nvim.unlink_scene(...)", [key]])


## Marks methods in [param path]'s buffer that scene signals connect to.
## [param conns]: Dictionaries with method, signal, source, target, missing.
func set_connections(path: String, conns: Array) -> void:
	if attached:
		rpc.request("nvim_exec_lua", ["godot_nvim.set_connections(...)",
			[ProjectSettings.globalize_path(path), conns]])


## Marks methods in [param path]'s buffer that override a base class method.
## [param methods]: method name -> base script path or engine class name.
func set_overrides(path: String, methods: Dictionary) -> void:
	if attached:
		rpc.request("nvim_exec_lua", ["godot_nvim.set_overrides(...)",
			[ProjectSettings.globalize_path(path), methods]])


## Switches Neovim to the "godot" colorscheme built from [param colors]
## (see theme_colors.gd).
func set_colorscheme(colors: Dictionary) -> void:
	if attached:
		rpc.request("nvim_exec_lua", ["godot_nvim.set_theme(...)", [colors]])


## Sets the GDScript formatter: [param cmd] reads code on stdin and writes
## it formatted to stdout. [param on_save] formats .gd files before writing.
func set_formatter(cmd: PackedStringArray, on_save: bool) -> void:
	if attached:
		rpc.request("nvim_exec_lua", ["godot_nvim.set_formatter(...)", [cmd, on_save]])


## Shows [param lines] (1-based) as breakpoint signs in [param path]'s buffer.

func set_breakpoints(path: String, lines: Array) -> void:
	if attached:
		rpc.request("nvim_exec_lua", ["godot_nvim.set_breakpoints(...)",
			[ProjectSettings.globalize_path(path), lines]])


## Greys out breakpoint signs while the debugger skips breakpoints.
func set_skip_breakpoints(skip: bool) -> void:
	if attached:
		rpc.request("nvim_exec_lua", ["godot_nvim.set_skip_breakpoints(...)", [skip]])


## Marks [param line] (1-based) of [param path] as the line the debugger
## stopped at; an empty [param path] clears the mark.
func set_executing(path: String, line: int) -> void:
	if attached:
		rpc.request("nvim_exec_lua", ["godot_nvim.set_executing(...)",
			[ProjectSettings.globalize_path(path) if path != "" else "", line]])


## Opens [param path] at method [param method_name], adding [param lines]
## (the method, indented with tabs) at the end when there is no such method.
## Returns false when Neovim can't take it yet.
func add_function(path: String, method_name: String, lines: PackedStringArray) -> bool:
	if not attached or not entered:
		return false
	_last_file = ProjectSettings.globalize_path(path)
	grab_focus()
	rpc.request("nvim_exec_lua", ["godot_nvim.add_function(...)", [_last_file, method_name, lines]])
	return true


## Reloads the buffers of [param paths] after Godot changed the files on
## disk, all buffers when it's empty. Buffers with unsaved changes are kept.
func reload_files(paths: PackedStringArray) -> void:
	if attached:
		var abs_paths := PackedStringArray()
		for p in paths:
			abs_paths.append(ProjectSettings.globalize_path(p))
		rpc.request("nvim_exec_lua", ["godot_nvim.reload_files(...)", [abs_paths]])


## Shows [param msg] in Neovim with vim.notify; [param level] is a
## vim.log.levels value (2 info, 3 warn, 4 error).
func notify(msg: String, level := 2) -> void:
	if attached:
		rpc.request("nvim_exec_lua", ["vim.notify(...)", [msg, level]])


func cell_size() -> Vector2:
	return _cell


func _on_api_info(err: Variant, res: Variant) -> void:
	if err != null:
		push_error("godot_nvim: %s" % [err])
		return
	var chan: int = res[0]
	var src := FileAccess.get_file_as_string(get_script().resource_path.get_base_dir().path_join("godot_nvim.lua"))
	var opts := {"root": working_dir if working_dir != "" else ProjectSettings.globalize_path("res://")}
	opts["project"] = ProjectSettings.globalize_path("res://")
	opts["runtime"] = ProjectSettings.globalize_path(get_script().resource_path.get_base_dir().path_join("nvim"))
	if session_file != "":
		opts["session"] = session_file
	if clean:
		opts["clean"] = true
	opts["scene_tabs"] = link_scene_tabs
	if lsp_port > 0:
		opts["lsp"] = {"host": lsp_host, "port": lsp_port}
	rpc.request("nvim_exec_lua", [src, [chan, opts]])
	var dims := _grid_dims()
	# A view not laid out yet (Godot 4.8 moves a main screen's view into a
	# dock of its own while Neovim starts) would start Neovim in a window too
	# small for its startup messages; _on_resized fixes the size later.
	if dims.x < 20 or dims.y < 5:
		dims = Vector2i(80, 24)
	_multigrid = multigrid
	grid = NvimGrid.new()
	grid.smooth_scroll = smooth_scroll
	grid.flushed.connect(_on_flushed)
	rpc.request("nvim_ui_attach", [dims.x, dims.y, {"ext_linegrid": true, "ext_multigrid": _multigrid, "rgb": true}])
	attached = true
	attached_to_nvim.emit()
	if _restarting and _last_file != "":
		open_file(_last_file)
	_restarting = false


func _on_notification(method: String, params: Array) -> void:
	match method:
		"redraw":
			grid.apply(params)
		"godot_nvim_saved":
			file_saved.emit(ProjectSettings.localize_path(params[0]), params[1] if params.size() > 1 else [])
		"godot_nvim_modified":
			var paths := PackedStringArray()
			for p in params[0]:
				paths.append(ProjectSettings.localize_path(p))
			modified_changed.emit(paths)
		"godot_nvim_set_breakpoint":
			breakpoint_requested.emit(ProjectSettings.localize_path(params[0]), params[1], params[2])
		"godot_nvim_run":
			var arg: String = params[1] if params.size() > 1 else ""
			run_requested.emit(params[0], ProjectSettings.localize_path(arg) if arg != "" else "")
		"godot_nvim_entered":
			entered = true
			# Scenes first, so the file opens in its scene's tab.
			if not _pending_scenes.is_empty():
				var s: Array = _pending_scenes
				_pending_scenes = []
				sync_scenes(s[0], s[1], s[2])
			if not _pending_open.is_empty():
				var p: Array = _pending_open
				_pending_open = []
				open_file(p[0], p[1], p[2], p[3])
		"godot_nvim_scene_tab":
			scene_tab_entered.emit(params[0])
		"godot_nvim_colors":
			_send_swatches(params[0], params[1], params[2])
		"godot_nvim_pick_color":
			_pick_color(params[0], params[1], params[2], params[3], params[4], params[5])
		"godot_nvim_resources":
			_send_resource_icons(params[0], params[1], params[2], params[3])
		"godot_nvim_resource":
			_on_resource_command(params[0], params[1], params[2], params[3], params[4], params[5])
		"godot_nvim_buf_enter":
			if params[0] != "":
				_last_file = params[0]
			buffer_entered.emit(ProjectSettings.localize_path(params[0]))


func _on_exited() -> void:
	attached = false
	entered = false
	nvim_exited.emit()
	queue_redraw()
	if auto_restart and is_inside_tree():
		_restarting = true
		start()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_PREDELETE:
			rpc.stop()
			_free_all_items()
		NOTIFICATION_THEME_CHANGED:
			# Icons follow the editor theme.
			for path in _icon_chars:
				_request_icon(path, _icon_chars[path])
			_update_metrics()
		NOTIFICATION_FOCUS_ENTER:
			if attached:
				rpc.request("nvim_ui_set_focus", [true])
			_draw_cursor()
		NOTIFICATION_FOCUS_EXIT:
			if attached:
				rpc.request("nvim_ui_set_focus", [false])
			_draw_cursor()


func _on_resized() -> void:
	if attached:
		var d := _grid_dims()
		if d.x != grid.width or d.y != grid.height:
			rpc.request("nvim_ui_try_resize", [d.x, d.y])


func _grid_dims() -> Vector2i:
	return Vector2i(maxi(int(size.x / _cell.x), 1), maxi(int(size.y / _cell.y), 1))


func _base_font() -> Font:
	if font:
		return font
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Menlo", "SF Mono", "DejaVu Sans Mono", "Consolas", "monospace"])
	font = f
	return f


func _update_metrics() -> void:
	var f := _base_font()
	_fonts.clear()
	_cell = Vector2(ceilf(f.get_char_size("M".unicode_at(0), font_size).x), ceilf(f.get_height(font_size)))
	_ascent = f.get_ascent(font_size)
	_on_resized()
	_repaint(true)


func _font_for(a: Dictionary) -> Font:
	var key := ("b" if a.get("bold", false) else "") + ("i" if a.get("italic", false) else "")
	if key == "":
		return _base_font()
	if not _fonts.has(key):
		var v := FontVariation.new()
		v.base_font = _base_font()
		if "b" in key:
			v.variation_embolden = 0.7
		if "i" in key:
			v.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.2, 1), Vector2.ZERO)
		_fonts[key] = v
	return _fonts[key]


# --- Drawing -----------------------------------------------------------------
#
# Each grid draws into canvas items of its own, children of the view's:
# root (placed at the grid's position, clipped to it) holds "fixed" (rows
# outside the scroll region, such as a winbar) and "region" (clipped to the
# scroll region), which holds "content" (the region's rows and the rows that
# scrolled out of it). A scroll animation only moves "content", so frames
# in between draw no text. Cells are drawn again only when Neovim changes
# them.

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), grid.default_bg)


func _on_flushed() -> void:
	_repaint(grid.colors_dirty)
	grid.colors_dirty = false


## Draws grids whose cells changed (all of them with [param all]), then
## places every grid and the cursor.
func _repaint(all := false) -> void:
	if not attached:
		return
	for id in grid.grids:
		var g: NvimGrid.Grid = grid.grids[id]
		if all or g.dirty:
			_paint(g)
			g.dirty = false
	for id in _items.keys():
		if not grid.grids.has(id):
			_free_items(id)
	_place_items()
	queue_redraw()


func _items_for(g: NvimGrid.Grid) -> Dictionary:
	if not _items.has(g.id):
		var rs := RenderingServer
		var root := rs.canvas_item_create()
		rs.canvas_item_set_parent(root, get_canvas_item())
		rs.canvas_item_set_clip(root, true)
		var fixed := rs.canvas_item_create()
		rs.canvas_item_set_parent(fixed, root)
		var region := rs.canvas_item_create()
		rs.canvas_item_set_parent(region, root)
		rs.canvas_item_set_clip(region, true)
		var content := rs.canvas_item_create()
		rs.canvas_item_set_parent(content, region)
		_items[g.id] = {"root": root, "fixed": fixed, "region": region, "content": content}
	return _items[g.id]


func _free_items(id: int) -> void:
	var it: Dictionary = _items[id]
	for k in ["content", "region", "fixed", "root"]:
		RenderingServer.free_rid(it[k])
	_items.erase(id)


func _free_all_items() -> void:
	for id in _items.keys():
		_free_items(id)
	if _cursor_item.is_valid():
		RenderingServer.free_rid(_cursor_item)
		_cursor_item = RID()


## [top, bottom) rows of [param g] that scroll.
static func _region(g: NvimGrid.Grid) -> Vector2i:
	if g.scroll_bot > g.scroll_top:
		return Vector2i(g.scroll_top, mini(g.scroll_bot, g.height))
	return Vector2i(0, g.height)


func _paint(g: NvimGrid.Grid) -> void:
	var it := _items_for(g)
	RenderingServer.canvas_item_clear(it["fixed"])
	RenderingServer.canvas_item_clear(it["content"])
	var reg := _region(g)
	for r in g.height:
		var ci: RID = it["content"] if r >= reg.x and r < reg.y else it["fixed"]
		_draw_row(ci, g.text[r], g.hl[r], r * _cell.y)
	for k in g.scrollback:
		_draw_row(it["content"], g.scrollback[k][0], g.scrollback[k][1], k * _cell.y)


## Moves every grid's items to where the grid is now, in drawing order.
func _place_items() -> void:
	var rs := RenderingServer
	var shown := {}
	var i := 0
	for g in grid.ordered():
		var it := _items_for(g)
		shown[g.id] = true
		var px := Vector2(g.width, g.height) * _cell
		rs.canvas_item_set_visible(it["root"], true)
		rs.canvas_item_set_draw_index(it["root"], i)
		rs.canvas_item_set_transform(it["root"], Transform2D(0, g.pos * _cell))
		rs.canvas_item_set_custom_rect(it["root"], true, Rect2(Vector2.ZERO, px))
		var reg := _region(g)
		rs.canvas_item_set_custom_rect(it["region"], true, Rect2(0, reg.x * _cell.y, px.x, (reg.y - reg.x) * _cell.y))
		rs.canvas_item_set_transform(it["content"], Transform2D(0, Vector2(0, g.scroll_offset * _cell.y)))
		i += 1
	for id in _items:
		if not shown.has(id):
			rs.canvas_item_set_visible(_items[id]["root"], false)
	_draw_cursor()


func _draw_row(ci: RID, t: PackedStringArray, ids: PackedInt32Array, y: float) -> void:
	var width := t.size()
	var c := 0
	while c < width:
		var id := ids[c]
		var start := c
		var blank := true
		while c < width and ids[c] == id:
			if blank and t[c] != " " and t[c] != "":
				blank = false
			c += 1
		var cols := grid.colors(id)
		var x := start * _cell.x
		var w := (c - start) * _cell.x
		# Every cell paints its background: grids stack over each other.
		RenderingServer.canvas_item_add_rect(ci, Rect2(x, y, w, _cell.y), cols[1])
		var a := grid.attr(id)
		if not blank:
			# One glyph per cell: bold/italic variants and fractional advances
			# would otherwise drift off the grid over a run.
			var f := _font_for(a)
			for i in range(start, c):
				var tex: Texture2D = _icon_textures.get(t[i]) if t[i].length() == 1 and t[i].unicode_at(0) >= ICON_BASE else null
				if tex:
					_draw_icon(ci, tex, i, y, i + 1 < width and t[i + 1] == " ")
					continue
				if t[i] != "" and t[i] != " ":
					f.draw_string(ci, Vector2(i * _cell.x, y + _ascent), t[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, cols[0])
		_draw_decorations(ci, a, cols, x, y, w)


## [param tex] at cell [param col] of the row at [param y], over the next
## cell too when [param two] (it is a space): icons are square, cells tall.
## Previews keep their aspect.
func _draw_icon(ci: RID, tex: Texture2D, col: int, y: float, two: bool) -> void:
	var w := _cell.x * (2 if two else 1)
	var side := minf(w, _cell.y) - 2
	var ts := tex.get_size()
	var sz := Vector2(side, side)
	if ts.x > 0 and ts.y > 0:
		sz = ts * (side / maxf(ts.x, ts.y))
	var pos := Vector2(col * _cell.x + (w - sz.x) / 2, y + (_cell.y - sz.y) / 2)
	tex.draw_rect(ci, Rect2(pos, sz), false)


func _draw_decorations(ci: RID, a: Dictionary, cols: Array[Color], x: float, y: float, w: float) -> void:
	var rs := RenderingServer
	var base := y + _cell.y - 1
	var sp: Color = cols[2] if a.has("special") else cols[0]
	if a.get("underline", false):
		rs.canvas_item_add_line(ci, Vector2(x, base), Vector2(x + w, base), sp)
	if a.get("underdouble", false):
		rs.canvas_item_add_line(ci, Vector2(x, base), Vector2(x + w, base), sp)
		rs.canvas_item_add_line(ci, Vector2(x, base - 2), Vector2(x + w, base - 2), sp)
	if a.get("undercurl", false) or a.get("underdashed", false) or a.get("underdotted", false):
		var pts := PackedVector2Array()
		var step := 2.0
		var i := 0
		var px := x
		while px <= x + w:
			pts.append(Vector2(px, base - (i % 2) * 2))
			px += step
			i += 1
		if pts.size() > 1:
			rs.canvas_item_add_polyline(ci, pts, PackedColorArray([sp]))
	if a.get("strikethrough", false):
		var mid := y + _cell.y / 2
		rs.canvas_item_add_line(ci, Vector2(x, mid), Vector2(x + w, mid), cols[0])


func _draw_cursor() -> void:
	if not attached:
		return
	var rs := RenderingServer
	if not _cursor_item.is_valid():
		_cursor_item = rs.canvas_item_create()
		rs.canvas_item_set_parent(_cursor_item, get_canvas_item())
		rs.canvas_item_set_draw_index(_cursor_item, 1 << 20)
	var ci := _cursor_item
	rs.canvas_item_clear(ci)
	var g := grid.cursor_owner()
	if g.height == 0 or g.width == 0 or grid.height == 0:
		return
	var r := clampi(grid.cursor_local.y, 0, g.height - 1)
	var c := clampi(grid.cursor_local.x, 0, g.width - 1)
	var info: Dictionary = grid.mode_info.get(grid.mode, {})
	var shape: String = info.get("cursor_shape", "block")
	var pct: float = info.get("cell_percentage", 100) / 100.0
	if pct <= 0:
		pct = 1.0
	var id := g.hl[r][c]
	var cols := grid.colors(id)
	var cur_bg := cols[0]
	var cur_fg := cols[1]
	var cid: int = info.get("attr_id", 0)
	if cid > 0:
		var cc := grid.colors(cid)
		cur_bg = cc[1]
		cur_fg = cc[0]
	var pos := (g.pos + Vector2(c, r)) * _cell
	var reg := _region(g)
	if r >= reg.x and r < reg.y:
		pos.y += g.scroll_offset * _cell.y
	var wide := c + 1 < g.width and g.text[r][c + 1] == ""
	var cw := _cell.x * (2 if wide else 1)
	if not has_focus():
		var box := Rect2(pos + Vector2(0.5, 0.5), Vector2(cw, _cell.y) - Vector2.ONE)
		rs.canvas_item_add_polyline(ci, PackedVector2Array([box.position, Vector2(box.end.x, box.position.y),
			box.end, Vector2(box.position.x, box.end.y), box.position]), PackedColorArray([cur_bg]))
		return
	match shape:
		"vertical":
			rs.canvas_item_add_rect(ci, Rect2(pos, Vector2(maxf(cw * pct, 1), _cell.y)), cur_bg)
		"horizontal":
			var h := maxf(_cell.y * pct, 1)
			rs.canvas_item_add_rect(ci, Rect2(pos + Vector2(0, _cell.y - h), Vector2(cw, h)), cur_bg)
		_:
			rs.canvas_item_add_rect(ci, Rect2(pos, Vector2(cw, _cell.y)), cur_bg)
			var ch := g.text[r][c]
			if ch.strip_edges() != "":
				_font_for(grid.attr(id)).draw_string(ci, pos + Vector2(0, _ascent), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, cur_fg)


# --- Input -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if not attached:
		return
	if event is InputEventKey:
		for sc in passthrough_shortcuts:
			if sc and sc.matches_event(event):
				return
		if event.pressed:
			var keys := NvimKeys.from_event(event)
			if keys != "":
				rpc.request("nvim_input", [keys])
		accept_event()
	elif event is InputEventMouseButton:
		_mouse_button_event(event)
		accept_event()
	elif event is InputEventMouseMotion:
		if _mouse_button != "":
			var target := _mouse_target(event.position, true)
			if target != _last_mouse_target:
				_last_mouse_target = target
				_send_mouse(_mouse_button, "drag", event, target)
			accept_event()


func _mouse_button_event(e: InputEventMouseButton) -> void:
	match e.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
			if e.pressed:
				var dir: String = {MOUSE_BUTTON_WHEEL_UP: "up", MOUSE_BUTTON_WHEEL_DOWN: "down",
					MOUSE_BUTTON_WHEEL_LEFT: "left", MOUSE_BUTTON_WHEEL_RIGHT: "right"}[e.button_index]
				_send_mouse("wheel", dir, e, _mouse_target(e.position, false))
			return
	var button: String = {MOUSE_BUTTON_LEFT: "left", MOUSE_BUTTON_RIGHT: "right",
		MOUSE_BUTTON_MIDDLE: "middle"}.get(e.button_index, "")
	if button == "":
		return
	if e.pressed:
		grab_focus()
		var target := _mouse_target(e.position, false)
		_mouse_button = button
		_mouse_grid = target[0]
		_last_mouse_target = target
		_send_mouse(button, "press", e, target)
	else:
		_send_mouse(button, "release", e, _mouse_target(e.position, true))
		_mouse_button = ""


## [grid, row, col] for the mouse at [param p]. With multigrid, the grid
## under it (the pressed one while dragging, so a drag keeps to one
## window); else grid 0, the screen.
func _mouse_target(p: Vector2, drag: bool) -> Array:
	var cell := _cell_at(p)
	if not _multigrid:
		return [0, cell.y, cell.x]
	if drag and grid.grids.has(_mouse_grid):
		var g: NvimGrid.Grid = grid.grids[_mouse_grid]
		var l := cell - Vector2i(g.pos.round())
		return [g.id, clampi(l.y, 0, maxi(g.height - 1, 0)), clampi(l.x, 0, maxi(g.width - 1, 0))]
	var hit := grid.grid_at(cell)
	return [hit[0].id, hit[1].y, hit[1].x]


func _send_mouse(button: String, action: String, e: InputEventWithModifiers, target: Array) -> void:
	rpc.request("nvim_input_mouse", [button, action, NvimKeys.modifiers(e), target[0], target[1], target[2]])


func _cell_at(p: Vector2) -> Vector2i:
	return Vector2i(clampi(int(p.x / _cell.x), 0, maxi(grid.width - 1, 0)),
		clampi(int(p.y / _cell.y), 0, maxi(grid.height - 1, 0)))


# --- Drag and drop -------------------------------------------------------------

func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return attached and drop_builder.is_valid() and not drop_builder.call(data, false).is_empty()


func _drop_data(at: Vector2, data: Variant) -> void:
	var modifier := Input.is_key_pressed(KEY_META if OS.has_feature("macos") else KEY_CTRL)
	var res: Dictionary = drop_builder.call(data, modifier)
	if res.is_empty():
		return
	drop_text_at(_cell_at(at), res)
	grab_focus()


## Inserts [param res] ({"kind", "text"}) at the buffer position under
## [param cell]. A mouse click lets Neovim map the cell to a buffer
## position itself, so folds, wrapping and sign columns are handled.
func drop_text_at(cell: Vector2i, res: Dictionary) -> void:
	# One Lua call: nvim_input is a "fast" API that Neovim acts on before
	# queued requests, so sending the payload separately would race the input.
	var target := [0, cell.y, cell.x]
	if _multigrid:
		var hit := grid.grid_at(cell)
		target = [hit[0].id, hit[1].y, hit[1].x]
	rpc.request("nvim_exec_lua", ["godot_nvim.queue_drop(...)", [res["kind"], res["text"], target[1], target[2], target[0]]])


# --- Colors --------------------------------------------------------------------

## Answers godot_nvim.request_swatches: [param lines] are [row, text] pairs
## of buffer [param buf] at changedtick [param tick].
func _send_swatches(buf: int, tick: int, lines: Array) -> void:
	var swatches := []
	for l in lines:
		var text: String = l[1]
		for lit in ColorLiteral.parse(text):
			swatches.append([l[0], ColorLiteral.byte_col(text, lit["start"]),
				ColorLiteral.byte_col(text, lit["end"] + 1), lit["color"].to_html(false)])
	rpc.request("nvim_exec_lua", ["godot_nvim.set_swatches(...)", [buf, tick, swatches]])


## Answers :GodotColor: opens the color picker on the Color literal at byte
## [param col] of [param line] (0-based [param row] of buffer [param buf]).
## The cursor is at screen cell [param screen_row], [param screen_col].
func _pick_color(buf: int, row: int, line: String, col: int, screen_row: int, screen_col: int) -> void:
	var lit := ColorLiteral.at(line, ColorLiteral.char_col(line, col))
	if lit.is_empty():
		notify("godot_nvim: no Color literal under the cursor", 3)
		return
	if _color_popup == null:
		_color_popup = NvimColorPopup.new()
		_color_popup.picked.connect(_on_color_picked)
		_color_popup.popup_hide.connect(func() -> void: _color_at = []; grab_focus())
		add_child(_color_popup)
	if color_picker_setup.is_valid():
		color_picker_setup.call(_color_popup.picker)
	var start := ColorLiteral.byte_col(line, lit["start"])
	_color_at = [buf, row, start]
	# The cursor's cell, moved back to the literal's first character. Both
	# are on one screen line unless the literal wraps.
	var cells := line.substr(lit["start"], ColorLiteral.char_col(line, col) - lit["start"]).length()
	var cell := Vector2(maxi(screen_col - cells, 0), screen_row)
	var rect := Rect2(get_screen_position() + cell * _cell, _cell)
	_color_popup.open(lit, line.substr(lit["start"], lit["end"] - lit["start"] + 1), rect)


func _on_color_picked(old_text: String, new_text: String) -> void:
	if _color_at.is_empty():
		return
	rpc.request("nvim_exec_lua", ["return godot_nvim.replace_color(...)",
		[_color_at[0], _color_at[1], _color_at[2], old_text, new_text]],
		func(err: Variant, res: Variant) -> void:
			if err != null or not res:
				# The buffer changed under the picker; stop writing to it.
				_color_at = []
				if _color_popup:
					_color_popup.hide())


# --- Resource paths ------------------------------------------------------------

## Answers godot_nvim.request_resource_icons: [param lines] are [row, text]
## pairs of buffer [param buf] at changedtick [param tick], whose file is
## [param file].
func _send_resource_icons(buf: int, tick: int, file: String, lines: Array) -> void:
	var script_path := ProjectSettings.localize_path(file) if file != "" else ""
	var icons := []
	for l in lines:
		var text: String = l[1]
		for lit in ResourceLiteral.parse(text, script_path):
			var path := ResourceLiteral.resolve(lit["path"], script_path)
			icons.append([l[0], ColorLiteral.byte_col(text, lit["start"]), _icon_char(path)])
	rpc.request("nvim_exec_lua", ["godot_nvim.set_resource_icons(...)", [buf, tick, icons]])


## The character standing for [param path]'s icon.
func _icon_char(path: String) -> String:
	if not _icon_chars.has(path):
		var ch := char(ICON_BASE + _icon_chars.size())
		_icon_chars[path] = ch
		_request_icon(path, ch)
	return _icon_chars[path]


func _request_icon(path: String, ch: String) -> void:
	if resource_icon.is_valid():
		resource_icon.call(path, func(tex: Texture2D) -> void:
			_icon_textures[ch] = tex
			_repaint(true))


func _type_of(path: String) -> String:
	var t: String = resource_type.call(path) if resource_type.is_valid() else ""
	return t if t != "" else ResourceLiteral.guess_type(path)


## Answers :GodotOpenResource ([param action] "open") and
## :GodotPickResource ("pick") on the resource path at byte [param col] of
## [param line], 0-based [param row] of buffer [param buf], whose file is
## [param file].
func _on_resource_command(action: String, buf: int, file: String, row: int, line: String, col: int) -> void:
	var script_path := ProjectSettings.localize_path(file) if file != "" else ""
	var lit := ResourceLiteral.at(line, ColorLiteral.char_col(line, col), script_path)
	if lit.is_empty():
		notify("godot_nvim: no resource path under the cursor", 3)
		return
	var path := ResourceLiteral.resolve(lit["path"], script_path)
	if action == "open":
		if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
			notify("godot_nvim: no file at " + path, 3)
			return
		resource_open_requested.emit(path)
		return
	if not resource_picker.is_valid():
		return
	var start := ColorLiteral.byte_col(line, lit["path_start"])
	resource_picker.call(path, ResourceLiteral.pick_base(_type_of(path)), func(new_path: String) -> void:
		var text := ResourceLiteral.write_as(lit["path"], new_path)
		rpc.request("nvim_exec_lua", ["return godot_nvim.replace_text(...)",
			[buf, row, start, lit["path"], text]],
			func(err: Variant, res: Variant) -> void:
				if err != null or not res:
					notify("godot_nvim: the line changed; the path was not replaced", 3)))
