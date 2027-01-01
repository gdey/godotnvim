## Headless tests. Run with:
##   godot --headless --path . -s tests/run_tests.gd
## Add --editor to also run an EditorScript (:GodotRunFile).
## Set NVIM to the nvim binary if it is not on PATH.
extends SceneTree

var _failures := 0


func _init() -> void:
	await process_frame
	_test_msgpack()
	_test_keys()
	_test_drop_text()
	_test_color_literal()
	_test_resource_literal()
	_test_overrides()
	_test_editor_profiles()
	_test_script_actions()
	_test_find_executable()
	_test_run_editor_script()
	_test_export()
	await _test_embed()
	await _test_view_drop()
	await _test_view_colors()
	await _test_view_resources()
	await _test_script_editor_parity()
	await _test_session()
	await _test_clean()
	await _test_scene_tabs()
	await _test_project_errors()
	await _test_lsp_late_start()
	await _test_focus_steal()
	await _test_reparent()
	await _test_multigrid()
	print("FAILED: %d" % _failures if _failures else "ALL PASSED")
	quit(1 if _failures else 0)


## Saving reloads the file in Godot's script editor, which focuses its
## hidden text editor; the view takes the focus back. Visible controls keep
## the focus they take, and a hidden view doesn't take it back.
func _test_focus_steal() -> void:
	print("focus steal")
	var view := NvimView.new()
	view.size = Vector2(400, 200)
	root.add_child(view)
	var hidden := Control.new()
	hidden.hide()
	root.add_child(hidden)
	var code := CodeEdit.new()
	hidden.add_child(code)
	var line := LineEdit.new()
	root.add_child(line)

	view.grab_focus()
	code.grab_focus()
	check(code.has_focus(), "hidden editor took the focus: %s" % [root.gui_get_focus_owner()])
	await process_frame
	check(view.has_focus(), "view took the focus back from a hidden editor: %s" % [root.gui_get_focus_owner()])

	line.grab_focus()
	code.grab_focus()
	await process_frame
	check(code.has_focus(), "focus moved away from the view stays where it went: %s" % [root.gui_get_focus_owner()])

	view.grab_focus()
	view.hide()
	code.grab_focus()
	await process_frame
	check(code.has_focus(), "hidden view leaves the focus alone: %s" % [root.gui_get_focus_owner()])

	view.queue_free()
	hidden.queue_free()
	line.queue_free()
	await process_frame


## Godot 4.8 moves a main screen's view into an EditorDock right after the
## plugin adds it, while Neovim starts: Neovim keeps running through the
## move, starts at a usable size, and stops once the view leaves for good.
func _test_reparent() -> void:
	print("reparent")
	var first := Control.new()
	var second := Control.new()
	root.add_child(first)
	root.add_child(second)
	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["--clean", "-n"])
	first.add_child(view)
	view.start()
	view.reparent.call_deferred(second, false)
	check(await _wait(func(): return view.attached and view.grid.height > 0), "attached across the move")
	check(view.rpc.is_running() and view.get_parent() == second, "Neovim still running after the move")
	check(view.grid.width >= 20 and view.grid.height >= 5, "started at a usable size though not laid out: %dx%d" % [view.grid.width, view.grid.height])
	second.remove_child(view)
	await process_frame
	check(not view.rpc.is_running(), "stopped once out of the tree")
	view.free()
	first.queue_free()
	second.queue_free()
	await process_frame


## Godot's language server starts after Neovim has opened the session's
## files: the plugin waits for it instead of failing to connect.
func _test_lsp_late_start() -> void:
	print("lsp late start")
	var cwd := OS.get_cache_dir().path_join("godot nvim late lsp")
	_remove_dir(cwd)
	DirAccess.make_dir_recursive_absolute(cwd)
	FileAccess.open(cwd.path_join("a.gd"), FileAccess.WRITE).store_string("extends Node\n")
	var lsp := FakeLsp.new()
	var port := lsp.listen()
	lsp.server.stop()
	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["--clean", "-n"])
	view.working_dir = cwd
	view.lsp_port = port
	view.size = Vector2(800, 400)
	root.add_child(view)
	view.start()
	await _wait(func(): return view.attached and view.grid.height > 0)
	view.open_file(cwd.path_join("a.gd"))
	await _wait(func(): return false, 1500)
	var msgs: Array = await _req(view, "nvim_exec2", ["messages", {"output": true}])
	check(not str(msgs[1]).contains("Could not connect"), "no connection error while the server is down: %s" % [msgs[1]])
	var g: Array = await _req(view, "nvim_eval", ["get(g:, 'godot_nvim', v:false)"])
	check(g[1] == true, "vim.g.godot_nvim set: %s" % [g])
	lsp.listen(port)
	check(await _wait(func():
		lsp.poll()
		return lsp.opened.has("a.gd"), 5000), "attached once the server is up: %s" % [lsp.opened])
	view.stop()
	view.queue_free()
	_remove_dir(cwd)


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		_failures += 1
		print("  FAIL ", what)


func _test_msgpack() -> void:
	print("msgpack")
	var values := [null, true, false, 0, 127, 128, 255, 256, 65535, 65536, 1 << 40,
		-1, -32, -33, -128, -129, -40000, -(1 << 40), 1.5, "", "hi",
		"x".repeat(40), "y".repeat(300), "z".repeat(70000), [1, [2, "three"]],
		{"a": 1, "b": [true]}, PackedByteArray([1, 2, 3])]
	for v in values:
		var back: Variant = Msgpack.decode(Msgpack.encode(v))
		check(typeof(back) == typeof(v) and back == v, "roundtrip %s" % str(v).left(30))
	var e := Msgpack.Ext.new(0, Msgpack.encode(7))
	var eb: Variant = Msgpack.decode(Msgpack.encode(e))
	check(eb is Msgpack.Ext and eb.type == 0 and eb.as_int() == 7, "ext roundtrip")
	# Streaming: feed byte by byte.
	var bytes := Msgpack.encode([1, "hello", {"k": [1, 2]}]) + Msgpack.encode(42)
	var d := Msgpack.Decoder.new()
	var got := []
	for b in bytes:
		d.feed(PackedByteArray([b]))
		var r := d.next()
		if r[0]:
			got.append(r[1])
	check(got == [[1, "hello", {"k": [1, 2]}], 42], "streaming decode")


func _nvim_path() -> String:
	var p := OS.get_environment("NVIM")
	return p if p != "" else "nvim"


func _test_embed() -> void:
	print("embed")
	var rpc := NvimRpc.new()
	var grid := NvimGrid.new()
	rpc.notification.connect(func(m, p): if m == "redraw": grid.apply(p))
	check(rpc.start(_nvim_path(), ["--clean", "-n"]) == OK, "start nvim")
	var info := []
	rpc.request("nvim_get_api_info", [], func(err, res): info.append(res))
	rpc.request("nvim_ui_attach", [40, 5, {"ext_linegrid": true, "rgb": true}])
	rpc.request("nvim_input", ["ihello world<Esc>"])
	var flushes := [0]
	grid.flushed.connect(func(): flushes[0] += 1)
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		rpc.poll()
		if flushes[0] > 0 and grid.height > 0 and grid.row_string(0).begins_with("hello world"):
			break
		await process_frame
	check(info.size() == 1 and info[0][0] is int, "api info has channel id")
	check(grid.width == 40 and grid.height == 5, "grid sized 40x5")
	check(grid.row_string(0).begins_with("hello world"), "typed text on row 0: '%s'" % grid.row_string(0).strip_edges())
	check(grid.cursor_row == 0 and grid.cursor_col == 10, "cursor at 0,10 (%d,%d)" % [grid.cursor_row, grid.cursor_col])
	rpc.stop()


func _key(code: Key, unicode := 0, mods := "", label: Key = KEY_NONE) -> String:
	var e := InputEventKey.new()
	e.pressed = true
	e.keycode = code
	e.key_label = label if label != KEY_NONE else code
	e.unicode = unicode
	e.ctrl_pressed = "c" in mods
	e.shift_pressed = "s" in mods
	e.alt_pressed = "a" in mods
	e.meta_pressed = "m" in mods
	return NvimKeys.from_event(e)


func _test_keys() -> void:
	print("keys")
	check(_key(KEY_A, "a".unicode_at(0)) == "a", "a")
	check(_key(KEY_A, "A".unicode_at(0), "s") == "A", "shift-a")
	check(_key(KEY_COMMA, "<".unicode_at(0), "s") == "<lt>", "<")
	check(_key(KEY_ESCAPE) == "<Esc>", "esc")
	check(_key(KEY_ENTER) == "<CR>", "enter")
	check(_key(KEY_TAB, 0, "s") == "<S-Tab>", "shift-tab")
	check(_key(KEY_W, 0, "c") == "<C-w>", "ctrl-w: " + _key(KEY_W, 0, "c"))
	check(_key(KEY_S, 0, "m") == "<D-s>", "cmd-s")
	check(_key(KEY_X, 0, "a") == "<M-x>", "alt-x")
	check(_key(KEY_BACKSLASH, 0, "c") == "<C-Bslash>", "ctrl-backslash")
	check(_key(KEY_SPACE, " ".unicode_at(0)) == " ", "space")
	check(_key(KEY_SPACE, 0, "c") == "<C-Space>", "ctrl-space")
	check(_key(KEY_SHIFT, 0, "s") == "", "bare shift ignored")


func _test_drop_text() -> void:
	print("drop text")
	var main := Node2D.new()
	main.name = "Main"
	var script := GDScript.new()
	script.source_code = "extends Node\n"
	script.reload()
	var holder := Node.new()
	holder.name = "Holder"
	main.add_child(holder)
	holder.owner = main
	holder.set_script(script)
	var player := CharacterBody2D.new()
	player.name = "Player"
	main.add_child(player)
	player.owner = main
	var odd := Sprite2D.new()
	odd.name = "Odd Name"
	player.add_child(odd)
	odd.owner = main
	var hud := Control.new()
	hud.name = "HUD"
	main.add_child(hud)
	hud.owner = main
	hud.unique_name_in_owner = true
	root.add_child(main)

	var sn := DropText.find_script_node(main, script)
	check(sn == holder, "finds script node")
	var data := {"type": "nodes", "nodes": [player.get_path()]}
	check(DropText.build(data, main, main, false, true) == {"kind": "text", "text": "$Player"}, "plain drop")
	check(DropText.build(data, main, holder, false, true)["text"] == "$\"../Player\"", "relative to script node (quoted, like Godot)")
	data = {"type": "nodes", "nodes": [odd.get_path(), hud.get_path()]}
	check(DropText.build(data, main, main, false, true)["text"] == "$\"Player/Odd Name\", %HUD", "quoted + unique")
	var r := DropText.build(data, main, main, true, true)
	check(r == {"kind": "lines", "text": "@onready var odd_name: Sprite2D = $\"Player/Odd Name\"\n@onready var hud: Control = %HUD\n"}, "onready lines: " + str(r))
	r = DropText.build({"type": "nodes", "nodes": [player.get_path()]}, main, main, true, false)
	check(r["text"] == "@onready var player = $Player\n", "onready without hints")
	r = DropText.build({"type": "files", "files": ["res://art/my_icon.png"]}, main, main, false, true)
	check(r["text"] == "\"res://art/my_icon.png\"", "file drop")
	r = DropText.build({"type": "files", "files": ["res://art/my_icon.png"]}, main, main, true, true)
	check(r["text"] == "const MyIcon = preload(\"res://art/my_icon.png\")\n", "file preload: " + r["text"])
	var prop := func(obj: Object, name: String, from: Node, mod: bool) -> String:
		return DropText.build({"type": "obj_property", "object": obj, "property": name}, main, from, mod, true).get("text", "")
	check(prop.call(odd, "modulate", main, false) == "$\"Player/Odd Name\".modulate", "property drop")
	check(prop.call(player, "velocity", holder, false) == "$\"../Player\".velocity", "property relative to script node")
	check(prop.call(hud, "theme_override_colors/font_color", main, false) == "%HUD.get(\"theme_override_colors/font_color\")", "slashed property uses get()")
	check(prop.call(holder, "process_mode", holder, false) == "process_mode", "own property is bare")
	check(prop.call(odd, "modulate", main, true) == "\"Player/Odd Name:modulate\"", "property NodePath with modifier")
	check(prop.call(player, "position", holder, true) == "\"../Player:position\"", "relative NodePath with modifier")
	check(prop.call(holder, "process_mode", holder, true) == "\".:process_mode\"", "own NodePath with modifier")
	check(prop.call(CanvasItemMaterial.new(), "blend_mode", main, false) == "\"blend_mode\"", "non-node property drops its name")
	var stray := Node.new()
	check(prop.call(stray, "name", main, false) == "\"name\"", "node outside the scene drops its name")
	stray.free()
	check(DropText.build({"type": "obj_property"}, main, main, false, true).is_empty(), "ignores property drag without a property")
	check(DropText.build({"type": "resource"}, main, main, false, true).is_empty(), "ignores other drags")
	main.queue_free()


func _test_color_literal() -> void:
	print("color literal")
	var cases := [
		["Color(1, 0, 0)", Color(1, 0, 0), ColorLiteral.Mode.RGB],
		["Color(1, 0.5, 0, 0.25)", Color(1, 0.5, 0, 0.25), ColorLiteral.Mode.RGB],
		["Color()", Color(), ColorLiteral.Mode.RGB],
		["Color(\"#ff8000\")", Color("#ff8000"), ColorLiteral.Mode.STRING],
		["Color('red')", Color.RED, ColorLiteral.Mode.STRING],
		["Color(0xff8000ff)", Color("#ff8000"), ColorLiteral.Mode.HEX],
		["Color.from_hsv(0.5, 1, 1)", Color.from_hsv(0.5, 1, 1), ColorLiteral.Mode.HSV],
		["Color.from_ok_hsl(0.5, 1, 0.5, 1)", Color.from_ok_hsl(0.5, 1, 0.5), ColorLiteral.Mode.OKHSL],
		["Color.from_rgba8(255, 128, 0)", Color.from_rgba8(255, 128, 0), ColorLiteral.Mode.RGB8],
		["Color.DARK_GREEN", Color.DARK_GREEN, ColorLiteral.Mode.RGB],
	]
	for c in cases:
		var line: String = "var c := %s # x" % c[0]
		var lits := ColorLiteral.parse(line)
		check(lits.size() == 1 and lits[0]["start"] == 9 and lits[0]["end"] == 8 + c[0].length()
			and lits[0]["color"].is_equal_approx(c[1]) and lits[0]["mode"] == c[2], "parse %s: %s" % [c[0], lits])
	for bad in ["Color(a, 0, 0)", "Colors(1, 0, 0)", "my_Color(1, 0, 0)", "Color.ABC", "Color.lerp(x)", "Color.NOPE", "Color(1, 0)"]:
		check(ColorLiteral.parse(bad).is_empty(), "not a literal: %s" % bad)
	var two := "lerp(Color.RED, Color(0, 0, 1), t)"
	var lits := ColorLiteral.parse(two)
	check(lits.size() == 2 and lits[0]["end"] == 13 and lits[1]["start"] == 16, "two literals on a line: %s" % [lits])
	check(ColorLiteral.at(two, 20)["start"] == 16 and ColorLiteral.at(two, 14).is_empty(), "literal at a column")
	var f := ColorLiteral.forms(Color(1, 0.5, 0, 1))
	check(f[0] == "Color(1, 0.5, 0, 1)" and f[1] == "Color(\"ff8000ff\")" and f[4] == "Color.from_rgba8(255, 128, 0, 255)"
		and f[5] == "Color(0xff8000ff)", "forms: %s" % [f])
	var u := "# é: Color(1, 0, 0)"
	check(ColorLiteral.byte_col(u, 5) == 6 and ColorLiteral.char_col(u, 6) == 5, "byte and character columns")


func _test_resource_literal() -> void:
	print("scene literal")
	var script := "res://tests/fixtures/sample.gd"
	var cases := [
		["preload(\"res://tests/fixtures/scene.tscn\")", "res://tests/fixtures/scene.tscn"],
		["load('res://a/b.scn')", "res://a/b.scn"],
		["ResourceLoader.load(\"res://x.tscn\", \"PackedScene\")", "res://x.tscn"],
		["preload(\"uid://dtcw6ovtjqs4o\")", "res://tests/fixtures/scene.tscn"],
		["preload(\"other.tscn\")", "res://tests/fixtures/other.tscn"],
		["preload(\"../x.tscn\")", "res://tests/x.tscn"],
	]
	for c in cases:
		var line: String = "const S := %s # x" % c[0]
		var lits := ResourceLiteral.parse(line, script)
		check(lits.size() == 1 and lits[0]["start"] == 11 and lits[0]["end"] == line.find(")")
			and line.substr(lits[0]["path_start"], lits[0]["path_end"] - lits[0]["path_start"]) == lits[0]["path"]
			and ResourceLiteral.resolve(lits[0]["path"], script) == c[1], "parse %s: %s" % [c[0], lits])
	for ok in ["load(\"res://icon.svg\")", "preload(\"res://hero.tres\")", "load(\"util.gd\")"]:
		check(ResourceLiteral.parse(ok, script).size() == 1, "any file: %s" % ok)
	for bad in ["preload(\"res://dir/\")", "load(\"res://noext\")", "reload(\"res://a.tscn\")", "my.load(\"res://a.tscn\")",
			"preload(path)", "preload(\"uid://nope\")", "load(\"a.tscn\")"]:
		check(ResourceLiteral.parse(bad).is_empty(), "not a resource path: %s" % bad)
	var two := "var a := [preload(\"res://a.tscn\"), load(\"res://b.tscn\")]"
	var lits := ResourceLiteral.parse(two)
	check(lits.size() == 2 and lits[1]["path"] == "res://b.tscn", "two on a line: %s" % [lits])
	check(ResourceLiteral.at(two, 12)["path"] == "res://a.tscn" and ResourceLiteral.at(two, 33)["path"] == "res://b.tscn"
		and ResourceLiteral.at(two, 5)["path"] == "res://a.tscn" and ResourceLiteral.at(two, 55).is_empty(), "path at or after a column")
	check(ResourceLiteral.write_as("uid://dtcw6ovtjqs4o", "res://tests/fixtures/other.tscn") == "uid://bwbm1earrcmnw"
		and ResourceLiteral.write_as("res://a.tscn", "res://tests/fixtures/other.tscn") == "res://tests/fixtures/other.tscn",
		"picks keep uid:// paths uid://")
	check(ResourceLiteral.guess_type("res://a.PNG") == "Texture2D" and ResourceLiteral.guess_type("res://a.xyz") == "Resource", "types by extension")
	check(ResourceLiteral.pick_base("CompressedTexture2D") == "Texture2D" and ResourceLiteral.pick_base("AudioStreamOggVorbis") == "AudioStream"
		and ResourceLiteral.pick_base("GDScript") == "Script" and ResourceLiteral.pick_base("StandardMaterial3D") == "Material"
		and ResourceLiteral.pick_base("Curve") == "Curve", "Quick Open types")


func _test_editor_profiles() -> void:
	print("editor profiles")
	var Profiles = load("res://addons/godot_nvim/editor_profiles.gd")
	var dir := OS.get_cache_dir().path_join("godot_nvim_profiles")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	var read := func(name: String) -> Dictionary:
		return JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(name + ".profile")))
	check(Profiles.create(dir) == PackedStringArray(["Default-neovim"]), "no profiles: makes Default-neovim")
	check(read.call("Default-neovim").get("disabled_features") == ["script"], "Default-neovim hides the Script screen")
	# Written like Godot's EditorFeatureProfile.save_to_file.
	FileAccess.open(dir.path_join("2D.profile"), FileAccess.WRITE).store_string(JSON.stringify({"type": "feature_profile",
		"disabled_classes": ["Node3D"], "disabled_editors": [], "disabled_properties": [], "disabled_features": ["3d"]}, "\t"))
	FileAccess.open(dir.path_join("Full.profile"), FileAccess.WRITE).store_string(JSON.stringify({"type": "feature_profile"}))
	DirAccess.remove_absolute(dir.path_join("Default-neovim.profile"))
	var made: PackedStringArray = Profiles.create(dir)
	made.sort()
	check(made == PackedStringArray(["2D-neovim", "Full-neovim"]), "one -neovim per profile, none for -neovim ones: %s" % [made])
	var p2d: Dictionary = read.call("2D-neovim")
	check(p2d.get("disabled_features") == ["3d", "script"] and p2d.get("disabled_classes") == ["Node3D"], "2D-neovim keeps 2D's settings: %s" % [p2d])
	check(Profiles.create(dir).is_empty(), "existing -neovim profiles are left alone")


## Which of Attach / Extend / Detach Script the Scene dock offers while a
## profile hides scripts, and reading that from the profile.
func _test_script_actions() -> void:
	print("script actions")
	var Actions = load("res://addons/godot_nvim/script_actions.gd")
	var Profiles = load("res://addons/godot_nvim/editor_profiles.gd")
	var dir := OS.get_cache_dir().path_join("godot_nvim_profiles")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("x.profile")
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify({"type": "feature_profile", "disabled_features": ["3d", "script"]}))
	check(Profiles.disables_scripts(path), "profile with script off")
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify({"type": "feature_profile", "disabled_features": ["3d"]}))
	check(not Profiles.disables_scripts(path), "profile with script on")
	DirAccess.remove_absolute(path)
	check(not Profiles.disables_scripts(path) and not Profiles.disables_scripts(""), "no profile")
	var file_script := load("res://tests/fixtures/sample.gd") as Script
	var built_in := GDScript.new()
	built_in.source_code = "extends Node\n"
	built_in.reload()
	built_in.resource_path = "res://tests/fixtures/scene.tscn::GDScript_1"
	var plain := Node.new()
	var scripted := Node.new()
	scripted.set_script(file_script)
	var inline := Node.new()
	inline.set_script(built_in)
	var custom := Node.new()
	custom.set_script(file_script)
	custom.set_meta(&"_custom_type_script", file_script)
	var a := func(nodes: Array) -> Array:
		var d: Dictionary = Actions.actions(nodes)
		return [d["attach"], d["extend"], d["detach"]]
	check(a.call([plain]) == [true, false, false], "no script: attach")
	check(a.call([scripted]) == [false, true, true], "file script: extend, detach")
	check(a.call([inline]) == [false, false, true], "built-in script: detach only")
	check(a.call([custom]) == [false, true, false], "custom type's own script: extend only")
	check(a.call([plain, scripted]) == [false, false, true], "two nodes: detach only")
	check(a.call([plain, plain]) == [false, false, false], "two nodes without scripts: nothing")
	for n in [plain, scripted, inline, custom]:
		n.free()


func _test_overrides() -> void:
	var base_path := "user://godot_nvim_test_base.gd"
	FileAccess.open(base_path, FileAccess.WRITE).store_string("extends CharacterBody2D\nfunc hit():\n\tpass\n")
	var s := GDScript.new()
	s.source_code = "extends \"%s\"\nfunc own():\n\tpass\n" % [base_path]
	s.reload()
	var methods: Dictionary = load("res://addons/godot_nvim/plugin.gd").overridable_methods(s)
	check(methods.get("_ready") == "Node", "_ready comes from Node: %s" % [methods.get("_ready")])
	check(methods.get("_physics_process") == "Node", "_physics_process from Node")
	check(methods.get("move_and_slide") == "CharacterBody2D", "move_and_slide from CharacterBody2D")
	check(methods.get("hit") == base_path, "hit from the base script: %s" % [methods.get("hit")])
	check(not methods.has("own"), "the script's own methods aren't overrides")


func _test_find_executable() -> void:
	print("find executable")
	var find: Callable = load("res://addons/godot_nvim/plugin.gd")._find_executable
	var godot := OS.get_executable_path()
	check(find.call(godot) == godot, "absolute path to an existing file")
	check(find.call(godot + "-missing") == "", "absolute path to a missing file")
	check(find.call(godot.get_file()) == "" or find.call(godot.get_file()).is_absolute_path(), "bare name gives an absolute path or nothing")
	check(find.call("godot-nvim-no-such-tool") == "", "missing bare name")


func _test_run_editor_script() -> void:
	print("run editor script")
	var run: Callable = load("res://addons/godot_nvim/plugin.gd").run_editor_script
	var dir := "res://tests/run_tmp"
	DirAccess.make_dir_recursive_absolute(dir)
	var scripts := {
		"ok.gd": "@tool\nextends EditorScript\nfunc _run():\n\tEngine.set_meta(\"godot_nvim_ran\", Engine.get_meta(\"godot_nvim_ran\", 0) + 1)\n",
		"not_tool.gd": "extends EditorScript\nfunc _run():\n\tpass\n",
		"node.gd": "@tool\nextends Node\n",
		"broken.gd": "@tool\nextends EditorScript\nfunc _run(:\n",
	}
	for name in scripts:
		var f := FileAccess.open(dir.path_join(name), FileAccess.WRITE)
		f.store_string(scripts[name])
		f.close()
	# Only the editor can make an EditorScript.
	if Engine.is_editor_hint():
		check(run.call(dir.path_join("ok.gd")) == "" and Engine.get_meta("godot_nvim_ran", 0) == 1, "runs _run()")
		# Edits on disk are picked up, as after :w.
		var f := FileAccess.open(dir.path_join("ok.gd"), FileAccess.WRITE)
		f.store_string(scripts["ok.gd"].replace("+ 1", "+ 10"))
		f.close()
		check(run.call(dir.path_join("ok.gd")) == "" and Engine.get_meta("godot_nvim_ran", 0) == 11, "reloads from disk: %s" % Engine.get_meta("godot_nvim_ran", 0))
		# Files outside the project run too, as in Godot's script editor.
		var outside := OS.get_cache_dir().path_join("godot_nvim_outside.gd")
		f = FileAccess.open(outside, FileAccess.WRITE)
		f.store_string(scripts["ok.gd"].replace("+ 1", "+ 100"))
		f.close()
		check(run.call(outside) == "" and Engine.get_meta("godot_nvim_ran", 0) == 111, "runs a file outside the project: %s" % Engine.get_meta("godot_nvim_ran", 0))
		DirAccess.remove_absolute(outside)
	else:
		print("  skip running an EditorScript (needs --editor)")
	check("not a tool script" in run.call(dir.path_join("not_tool.gd")), "refuses non-tool script")
	check("does not extend EditorScript" in run.call(dir.path_join("node.gd")), "refuses non-EditorScript")
	check("has errors" in run.call(dir.path_join("broken.gd")), "refuses script with errors")
	check("not a script" in run.call("res://project.godot"), "refuses non-script")
	check("not a script" in run.call(OS.get_cache_dir().path_join("godot_nvim_missing.gd")), "refuses a missing file")
	for name in scripts:
		DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	Engine.remove_meta("godot_nvim_ran")


func _copy_dir(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for f in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for d in DirAccess.get_directories_at(from):
		_copy_dir(from.path_join(d), to.path_join(d))


func _remove_dir(dir: String) -> void:
	var d := DirAccess.open(dir)
	if not d:
		return
	d.include_hidden = true
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_remove_dir(dir.path_join(sub))
	DirAccess.remove_absolute(dir)


## Exports a small game with the addon enabled and checks the .pck has none of
## the addon's files. A .pck-only export needs no export templates.
func _test_export() -> void:
	print("export")
	var godot := OS.get_executable_path()
	# Export plugins run sorted by name, and GDScript's would claim our scripts.
	check(load("res://addons/godot_nvim/export_excluder.gd").NAME < "GDScript", "excluder runs before the GDScript exporter")
	var root := OS.get_cache_dir().path_join("godot_nvim_export")
	var game := root.path_join("game")
	var lister := root.path_join("lister")
	_remove_dir(root)
	_copy_dir(ProjectSettings.globalize_path("res://addons/godot_nvim"), game.path_join("addons/godot_nvim"))
	var files := {
		"project.godot": "config_version=5\n[application]\nrun/main_scene=\"res://main.tscn\"\n"
			+ "[editor_plugins]\nenabled=PackedStringArray(\"res://addons/godot_nvim/plugin.cfg\")\n",
		"main.gd": "extends Node\n",
		"main.tscn": "[gd_scene format=3]\n[ext_resource type=\"Script\" path=\"res://main.gd\" id=\"1\"]\n"
			+ "[node name=\"Main\" type=\"Node\"]\nscript = ExtResource(\"1\")\n",
		"export_presets.cfg": "[preset.0]\nname=\"Linux\"\nplatform=\"Linux\"\nexport_filter=\"all_resources\"\n"
			+ "include_filter=\"\"\nexclude_filter=\"\"\nexport_path=\"\"\n[preset.0.options]\n",
	}
	for name in files:
		FileAccess.open(game.path_join(name), FileAccess.WRITE).store_string(files[name])
	# Lists every file in a .pck, from a project of its own so res:// is clean.
	DirAccess.make_dir_recursive_absolute(lister)
	FileAccess.open(lister.path_join("project.godot"), FileAccess.WRITE).store_string("config_version=5\n")
	FileAccess.open(lister.path_join("list.gd"), FileAccess.WRITE).store_string("""extends SceneTree
func _init():
	ProjectSettings.load_resource_pack(OS.get_cmdline_user_args()[0])
	_walk("res://")
	quit()
func _walk(dir):
	var d = DirAccess.open(dir)
	d.include_hidden = true
	for f in d.get_files():
		print("PCK ", dir.path_join(f))
	for sub in d.get_directories():
		_walk(dir.path_join(sub))
""")
	var pck := root.path_join("game.pck")
	var out := []
	# Import first, so the addon's class_names are known when it loads.
	OS.execute(godot, ["--headless", "--path", game, "--editor", "--quit"], out, true)
	OS.execute(godot, ["--headless", "--path", game, "--export-pack", "Linux", pck], out, true)
	check(FileAccess.file_exists(pck), "exported a .pck")
	out.clear()
	OS.execute(godot, ["--headless", "--path", lister, "-s", "list.gd", "--", pck], out, true)
	var paths := PackedStringArray()
	for line in "".join(out).split("\n"):
		if line.begins_with("PCK res://"):
			paths.append(line.trim_prefix("PCK "))
	check("res://main.gd.remap" in paths, "the game's script is exported: %d files" % paths.size())
	var addon := Array(paths).filter(func(p): return p.begins_with("res://addons/godot_nvim/"))
	check(addon.is_empty(), "no addon files in the .pck: %s" % [addon])
	_remove_dir(root)


func _wait(cond: Callable, ms := 3000) -> bool:
	var deadline := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < deadline:
		if cond.call():
			return true
		await process_frame
	return cond.call()


## Sends a request and waits for its [error, result].
func _req(view: NvimView, method: String, params: Array) -> Array:
	var out := []
	view.rpc.request(method, params, func(e, r): out.append_array([e, r]))
	await _wait(func(): return out.size() == 2)
	return out if out.size() == 2 else ["timeout", null]


func _test_view_drop() -> void:
	print("view drop")
	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["--clean", "-u", ProjectSettings.globalize_path("res://tests/fixtures/init.lua"), "-n"])
	var cwd := OS.get_cache_dir().path_join("godot nvim cwd")
	DirAccess.make_dir_recursive_absolute(cwd)
	view.working_dir = cwd
	view.size = Vector2(800, 400)
	root.add_child(view)
	# Like the plugin, send colors on attach: before the user's config runs
	# (fixtures/init.lua, which resets 'runtimepath' and sets a colorscheme).
	view.attached_to_nvim.connect(func(): view.set_colorscheme({"background_color": "#202830", "dark": true}))
	check(view.start() == OK, "view starts nvim")
	check(await _wait(func(): return view.attached and view.grid.height > 0), "view attached")
	var got_cwd: Array = view.rpc.request_sync("nvim_call_function", ["getcwd", []])
	check(got_cwd[1] == cwd, "working dir with a space: %s" % [got_cwd])
	var first: Array = await _req(view, "nvim_exec_lua", ["return {vim.g.colors_name, vim.api.nvim_get_hl(0, {name = 'Normal'}).bg}", []])
	check(first[1] == ["godot", 0x202830], "colors sent on attach win over the user's config: %s" % [first])
	var path := OS.get_cache_dir().path_join("godot_nvim_test.gd")
	FileAccess.open(path, FileAccess.WRITE).store_string("extends Node\n\nfunc _ready():\n    pass\n")
	view.open_file(path)
	check(await _wait(func(): return view.grid.row_string(0).strip_edges(true, false).begins_with("extends Node")), "file shown in grid")
	# Signal connections: a sign on the connected func, a warning for a missing one.
	view.set_connections(path, [
		{"method": "_ready", "signal": "pressed", "source": "Button", "target": "Main", "missing": false},
		{"method": "_gone", "signal": "toggled", "source": "Button", "target": "Main", "missing": true}])
	var marks: Array = await _req(view, "nvim_exec_lua", ["local ns = vim.api.nvim_get_namespaces() local r = {} for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns.godot_nvim_slots, 0, -1, {})) do table.insert(r, m[2] + 1) end return {r, #vim.diagnostic.get(0, {namespace = ns.godot_nvim_missing_methods})}", []])
	check(marks[1] == [[3], 1], "slot sign on func _ready, one missing-method warning: %s" % [marks])
	# Double-clicking the gutter on row 2 ("func _ready():") asks Godot to set
	# a breakpoint on line 3; a double-click in the text doesn't.
	var bp_reqs := []
	view.breakpoint_requested.connect(func(p, l, on): bp_reqs.append([l, on]))
	for i in 2:
		view.rpc.request("nvim_input_mouse", ["left", "press", "", 0, 2, 0])
		view.rpc.request("nvim_input_mouse", ["left", "release", "", 0, 2, 0])
	check(await _wait(func(): return bp_reqs.size() > 0), "gutter double-click requests a breakpoint")
	check(bp_reqs == [[3, true]], "breakpoint on line 3: %s" % [bp_reqs])
	await create_timer(0.6).timeout
	for i in 2:
		view.rpc.request("nvim_input_mouse", ["left", "press", "", 0, 2, 8])
		view.rpc.request("nvim_input_mouse", ["left", "release", "", 0, 2, 8])
	await create_timer(0.5).timeout
	check(bp_reqs.size() == 1, "double-click in the text doesn't toggle: %s" % [bp_reqs])
	view.rpc.request("nvim_input", ["<Esc>"])
	# The rest of the test counts cells from the left edge.
	view.rpc.request("nvim_command", ["setlocal signcolumn=no"])
	# Overrides: their own sign, and a combined one on a connected override.
	var signs_lua := "local ns = vim.api.nvim_get_namespaces() local r = {} for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns.godot_nvim_slots, 0, -1, {details = true})) do table.insert(r, {m[2] + 1, vim.trim(m[4].sign_text), m[4].sign_hl_group}) end return r"
	view.set_overrides(path, {"_ready": "Node", "_process": "Node"})
	marks = await _req(view, "nvim_exec_lua", [signs_lua, []])
	check(marks[1] == [[3, "↱⇠", "GodotSignalSlot"]], "combined sign on connected override: %s" % [marks])
	view.set_connections(path, [])
	marks = await _req(view, "nvim_exec_lua", [signs_lua, []])
	check(marks[1] == [[3, "↱", "GodotMethodOverride"]], "override sign on func _ready: %s" % [marks])
	# A newly typed override gets its sign on the next edit.
	view.rpc.request("nvim_buf_set_lines", [0, -1, -1, false, ["", "func _process(delta):", "    pass"]])
	view.rpc.request("nvim_exec_autocmds", ["TextChanged", {"buffer": 0}])
	marks = await _req(view, "nvim_exec_lua", [signs_lua, []])
	check(marks[1].size() == 2 and marks[1][1][0] == 6, "sign follows a new override: %s" % [marks])
	view.rpc.request("nvim_buf_set_lines", [0, -4, -1, false, []])
	view.set_overrides(path, {})
	# The "godot" colorscheme from the editor's colors.
	view.set_colorscheme({"background_color": "#1a1a1a", "text_color": "#c0c0c0", "keyword_color": "#ff7085",
		"breakpoint_color": "#ff7869", "gdscript/annotation_color": "#ffb373", "dark": true})
	var hl: Array = await _req(view, "nvim_exec_lua", ["local h = function(n) return vim.api.nvim_get_hl(0, {name = n, link = false}) end return {vim.g.colors_name, h('Normal').bg, h('Keyword').fg, h('PreProc').fg, h('GodotBreakpoint').fg, h('GodotMethodOverride').fg ~= nil, vim.o.background}", []])
	check(hl[1] == ["godot", 0x1a1a1a, 0xff7085, 0xffb373, 0xff7869, true, "dark"], "godot colorscheme applied: %s" % [hl])
	check(await _wait(func(): return view.grid.default_bg == Color("#1a1a1a")), "view background follows the theme: %s" % [view.grid.default_bg])
	# Editor shortcuts pass through; other keys still reach Neovim.
	# Wait for the mapping: nvim_input is handled ahead of queued requests.
	await _req(view, "nvim_command", ["nnoremap <F5> <Cmd>let g:f5 = get(g:, 'f5', 0) + 1<CR>"])
	var f5 := Shortcut.new()
	var f5_event := InputEventKey.new()
	f5_event.keycode = KEY_F5
	f5.events = [f5_event]
	view.passthrough_shortcuts = [f5]
	var press := InputEventKey.new()
	press.keycode = KEY_F5
	press.pressed = true
	view._gui_input(press)
	view.passthrough_shortcuts = []
	view._gui_input(press)
	# Wait for the mapping to run, then give a stray second F5 time to arrive.
	var f5_count: Array = [null, 0]
	for i in 30:
		f5_count = await _req(view, "nvim_eval", ["get(g:, 'f5', 0)"])
		if f5_count[1] >= 1:
			break
		await create_timer(0.1).timeout
	await create_timer(0.3).timeout
	f5_count = await _req(view, "nvim_eval", ["get(g:, 'f5', 0)"])
	check(f5_count[1] == 1, "passthrough shortcut skips Neovim: %s" % [f5_count])
	# :Godot run commands.
	var runs := []
	view.run_requested.connect(func(a, arg): runs.append([a, arg]))
	view.rpc.request("nvim_command", ["GodotRun"])
	view.rpc.request("nvim_command", ["GodotRunScene " + ProjectSettings.globalize_path("res://main.tscn")])
	await _req(view, "nvim_command", ["GodotRunFile " + ProjectSettings.globalize_path("res://tools/gen.gd")])
	# No file: the current buffer's, written first when modified. It is
	# outside the project, so Neovim asks first: cancel, then run.
	await _req(view, "nvim_command", ["set modified"])
	for key in ["c", "r"]:
		view.rpc.request("nvim_command", ["GodotRunFile"])
		var asking := await _wait(func():
			var m := view.rpc.request_sync("nvim_get_mode")
			# Neovim 0.12 reports the prompt as mode "r?"; older ones as blocking.
			return m[1] is Dictionary and (m[1].get("blocking", false) or m[1].get("mode") == "r?"))
		check(asking, ":GodotRunFile asks before running a file outside the project")
		view.rpc.request("nvim_input", [key])
		var mod: Array = await _req(view, "nvim_eval", ["&modified"])
		check(mod[1] == (1 if key == "c" else 0), "%s: buffer modified = %s" % [key, mod])
	view.rpc.request("nvim_command", ["GodotStop"])
	await _wait(func(): return runs.size() >= 5)
	check(runs == [["project", ""], ["scene", "res://main.tscn"], ["file", "res://tools/gen.gd"], ["file", path], ["stop", ""]], "run commands: %s" % [runs])
	# Drop onto row 2 ("func _ready():") inserts the line above it.
	view.drop_text_at(Vector2i(3, 2), {"kind": "lines", "text": "@onready var player: Node = $Player\n"})
	check(await _wait(func(): return view.grid.row_string(2).begins_with("@onready var player")), "onready line inserted at drop row")
	# Drop "$HUD" on the "a" of "    pass" (row 4).
	view.drop_text_at(Vector2i(5, 4), {"kind": "text", "text": "$HUD"})
	await _wait(func(): return "$HUD" in view.grid.row_string(4))
	var lines := []
	view.rpc.request("nvim_buf_get_lines", [0, 0, -1, false], func(e, res): lines.append(res))
	await _wait(func(): return lines.size() > 0)
	check(lines.size() > 0 and lines[0][4] == "    p$HUDass", "text inserted at cell: %s" % [lines[0][4] if lines.size() else lines])
	view.rpc.request("nvim_command", ["write"])
	var saved := []
	view.file_saved.connect(func(p, _bps): saved.append(p))
	check(await _wait(func(): return saved.size() > 0), "save notification")
	# :q / :wq on the last window act like :bd / :w + :bd: Neovim stays,
	# the buffer goes, and no new buffers pile up.
	var pid := view.rpc.pid
	var path2 := OS.get_cache_dir().path_join("godot_nvim_test2.gd")
	FileAccess.open(path2, FileAccess.WRITE).store_string("extends Node2D\n")
	view.open_file(path2)
	await _wait(func(): return view.grid.row_string(0).strip_edges(true, false).begins_with("extends Node2D"))
	view.rpc.request("nvim_input", [":q<CR>"])
	check(await _wait(func(): return view.grid.row_string(0).strip_edges(true, false).begins_with("extends Node ")), ":q shows the previous file")
	var bufs: Array = await _req(view, "nvim_exec_lua", ["return {#vim.fn.getbufinfo({buflisted = 1}), #vim.api.nvim_list_bufs(), vim.fn.bufexists(...) == 1 and vim.fn.buflisted(vim.fn.bufnr(...)) == 1}", [path2]])
	check(view.rpc.pid == pid and view.rpc.is_running(), ":q keeps nvim running")
	check(bufs[1][2] == false, ":q removed the quit buffer from the list: %s" % [bufs])
	for i in 3:
		view.rpc.request("nvim_input", [":wq<CR>" if i == 0 else ":q<CR>"])
		await create_timer(0.3).timeout
	var after: Array = await _req(view, "nvim_exec_lua", ["return {#vim.fn.getbufinfo({buflisted = 1}), #vim.api.nvim_list_bufs(), #vim.api.nvim_tabpage_list_wins(0)}", []])
	check(view.rpc.pid == pid and view.rpc.is_running(), ":wq and repeated :q keep nvim running")
	check(after[1][0] == 0 and after[1][2] == 1, "no listed buffers left, one window: %s" % [after])
	check(after[1][1] <= bufs[1][1], "no buffers piled up (%s -> %s)" % [bufs[1][1], after[1][1]])
	view.open_file(path)
	check(await _wait(func(): return view.grid.row_string(0).strip_edges(true, false).begins_with("extends Node")), "file reopens after :wq")
	# :qa! really exits; the view restarts Neovim on the last file.
	view.open_file(path)
	await _wait(func(): return view.grid.row_string(0).strip_edges(true, false).begins_with("extends Node"))
	view.rpc.request("nvim_input", [":qa!<CR>"])
	check(await _wait(func(): return view.rpc.pid != pid and view.attached), "restarts after :qa!")
	check(await _wait(func(): return view.grid.row_string(0).strip_edges(true, false).begins_with("extends Node")), "last file reopened after restart")
	# :GodotFunc opens a func by name from the project's .gd files.
	DirAccess.make_dir_recursive_absolute(cwd.path_join("scripts"))
	FileAccess.open(cwd.path_join("scripts/stats.gd"), FileAccess.WRITE).store_string("extends Node\n\nfunc _ready():\n\tpass\n\nstatic func _get_stat(n):\n\treturn n\n")
	FileAccess.open(cwd.path_join("scripts/other.gd"), FileAccess.WRITE).store_string("extends Node\n\nfunc _get_stat_name():\n\tpass\n")
	# The project folder, not Neovim's working directory, is searched.
	view.rpc.request("nvim_command", ["cd /"])
	var names: Array = await _req(view, "nvim_call_function", ["getcompletion", ["GodotFunc _get", "cmdline"]])
	check(names[1] == ["_get_stat", "_get_stat_name"], ":GodotFunc completes func names: %s" % [names])
	view.rpc.request("nvim_command", ["GodotFunc _get_stat"])
	var at: Array = await _req(view, "nvim_exec_lua", ["return {vim.fn.expand('%:t'), vim.fn.line('.')}", []])
	check(at[1] == ["stats.gd", 6], ":GodotFunc jumps to the func: %s" % [at])
	view.rpc.request("nvim_command", ["GodotFunc stat"])
	var qf: Array = await _req(view, "nvim_exec_lua", ["return vim.tbl_map(function(i) return vim.fn.fnamemodify(vim.fn.bufname(i.bufnr), ':t') .. ':' .. i.lnum end, vim.fn.getqflist())", []])
	qf[1].sort()
	check(qf[1] == ["other.gd:3", "stats.gd:6"], ":GodotFunc lists partial matches: %s" % [qf])
	view.rpc.request("nvim_command", ["cclose"])
	view.rpc.request("nvim_command", ["cd " + cwd.replace(" ", "\\ ")])
	await _test_format(view, cwd)
	view.open_file(path)
	await _wait(func(): return view.grid.row_string(0).strip_edges(true, false).begins_with("extends Node"))
	# Unsaved buffers are reported, and save_all writes them.
	var modified := []
	view.modified_changed.connect(func(paths): modified.append(paths))
	view.rpc.request("nvim_buf_set_lines", [0, 0, 0, false, ["# edited"]])
	check(await _wait(func(): return modified.size() > 0 and modified[-1].size() == 1), "modified buffer reported")
	view.save_all()
	check(FileAccess.get_file_as_string(path).begins_with("# edited"), "save_all wrote the buffer")
	check(await _wait(func(): return modified.size() > 0 and modified[-1].is_empty()), "no unsaved buffers after save")
	# The Signals dock's "Go to Method": the func is found in the buffer, so
	# unsaved lines above it count.
	view.rpc.request("nvim_buf_set_lines", [0, 1, 1, false, ["var a := 1", "var b := 2"]])
	view.open_file(path, 0, 0, "_ready")
	var cur: Array = await _req(view, "nvim_exec_lua", ["return {vim.fn.line('.'), vim.fn.getline('.'), vim.fn.search('^var b', 'nw')}", []])
	check(cur[1][1].begins_with("func _ready") and cur[1][2] < cur[1][0], "go to method finds the func in the unsaved buffer: %s" % [cur])
	view.open_file(path, 0, 0, "_gone")
	var msg: Array = await _req(view, "nvim_exec_lua", ["return vim.trim(vim.fn.execute('1messages'))", []])
	check(msg[1] == "No func _gone() in godot_nvim_test.gd", "a missing method warns: %s" % [msg])
	view.rpc.request("nvim_command", ["silent edit!"])
	# A clean stop removes Neovim's swap file.
	view.rpc.request("nvim_buf_set_lines", [0, 0, 0, false, ["# unsaved"]])
	var swap: Array = view.rpc.request_sync("nvim_eval", ["swapname('%')"])
	var had_swap: bool = swap[0] == null and swap[1] != "" and FileAccess.file_exists(swap[1])
	view.stop()
	if had_swap:
		check(not FileAccess.file_exists(swap[1]), "swap file removed on stop")
	view.queue_free()


func _test_view_colors() -> void:
	print("view colors")
	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["--clean", "-n"])
	view.size = Vector2(800, 400)
	root.add_child(view)
	check(view.start() == OK, "view starts nvim")
	check(await _wait(func(): return view.attached and view.entered), "view entered")
	var path := OS.get_cache_dir().path_join("godot_nvim_colors.gd")
	FileAccess.open(path, FileAccess.WRITE).store_string("extends Node\n\nvar a := Color(1, 0, 0)\nvar b := Color.BLUE\n")
	view.open_file(path)
	var swatch_lua := "local ns = vim.api.nvim_get_namespaces().godot_nvim_colors local r = {} for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {details = true})) do table.insert(r, {m[2], m[3], m[4].virt_text[1][2]}) end return r"
	var got := []
	var marks_ready := func() -> bool:
		got.assign(view.rpc.request_sync("nvim_exec_lua", [swatch_lua, []]))
		return got[0] == null and got[1].size() == 2
	var has_swatches: bool = await _wait(marks_ready)
	check(has_swatches and got[1] == [[2, 9, "GodotColor_ff0000"], [3, 9, "GodotColor_0000ff"]], "a swatch before each literal: %s" % [got])
	# :GodotColor on the second literal opens the picker; a pick rewrites it.
	view.rpc.request("nvim_win_set_cursor", [0, [4, 12]])
	view.rpc.request("nvim_command", ["GodotColor"])
	check(await _wait(func(): return view._color_popup != null and view._color_popup.visible), "picker opens on the literal")
	if view._color_popup:
		check(view._color_popup.picker.color == Color.BLUE, "picker starts at the literal's color")
		view._color_popup.picker.color = Color(0, 1, 0)
		view._color_popup.picker.color_changed.emit(Color(0, 1, 0))
		view._color_popup.forms.select(ColorLiteral.Mode.STRING)
		view._color_popup.forms.item_selected.emit(ColorLiteral.Mode.STRING)
		var line := []
		var rewritten := func() -> bool:
			line.assign(view.rpc.request_sync("nvim_exec_lua", ["return vim.fn.getline(4)", []]))
			return line[1] == "var b := Color(\"00ff00ff\")"
		check(await _wait(rewritten), "picks rewrite the literal: %s" % [line])
		view._color_popup.hide()
		view.rpc.request("nvim_command", ["undo"])
		line = view.rpc.request_sync("nvim_exec_lua", ["return vim.fn.getline(4)", []])
		check(line[1] == "var b := Color.BLUE", "one undo takes back every pick: %s" % [line])
	# A click on a swatch opens the picker too.
	if view._color_popup:
		view._color_popup.hide()
	view.rpc.request("nvim_command", ["set mouse=a"])
	var sp: Array = await _req(view, "nvim_exec_lua", ["return vim.fn.screenpos(0, 3, 10)", []])
	for action in ["press", "release"]:
		view.rpc.request("nvim_input_mouse", ["left", action, "", 0, sp[1]["row"] - 1, sp[1]["col"] - 1])
	check(await _wait(func(): return view._color_popup != null and view._color_popup.visible), "a click on a swatch opens the picker: %s" % [sp])
	if view._color_popup:
		view._color_popup.hide()
	# Not on a literal: a warning, no picker.
	view.rpc.request("nvim_command", ["messages clear"])
	view.rpc.request("nvim_win_set_cursor", [0, [1, 0]])
	view.rpc.request("nvim_command", ["GodotColor"])
	var msg := []
	var warned := func() -> bool:
		msg.assign(view.rpc.request_sync("nvim_exec_lua", ["return vim.trim(vim.fn.execute('1messages'))", []]))
		return msg[1] != ""
	check(await _wait(warned) and msg[1] == "godot_nvim: no Color literal under the cursor", "warns off a literal: %s" % [msg])
	view.rpc.request("nvim_command", ["silent edit!"])
	view.stop()
	view.queue_free()


## Godot's script editor features 0.7 adds: the debugger's current line,
## signal methods from the Node dock, Replace in Files and 4.8's underline
## colors.
func _test_script_editor_parity() -> void:
	print("script editor parity")
	var mk: Callable = load("res://addons/godot_nvim/plugin.gd").make_function
	check(mk.call("_on_hit", PackedStringArray(["body: Node2D", "source:Button"]), true)
		== PackedStringArray(["func _on_hit(body: Node2D, source: Button) -> void:", "\tpass # Replace with function body."]),
		"make_function with type hints: %s" % [mk.call("_on_hit", PackedStringArray(["body: Node2D", "source:Button"]), true)])
	check(mk.call("_on_hit", PackedStringArray(["body: Node2D"]), false)[0] == "func _on_hit(body):", "make_function without type hints")
	check(mk.call("_on_pressed", PackedStringArray(), true)[0] == "func _on_pressed() -> void:", "make_function without arguments")
	var colors := {"brace_mismatch_color": "#ff3333", "comment_markers/warning_color": "#ffcc00"}
	load("res://addons/godot_nvim/theme_colors.gd").add_fallbacks(colors)
	check(colors.get("error_underline_color") == "#ff3333" and colors.get("warning_underline_color") == "#ffcc00",
		"before 4.8, underlines take the brace mismatch and warning marker colors: %s" % [colors])
	colors = {"brace_mismatch_color": "#ff3333", "error_underline_color": "#ff0000"}
	load("res://addons/godot_nvim/theme_colors.gd").add_fallbacks(colors)
	check(colors.get("error_underline_color") == "#ff0000", "4.8's own underline color wins")

	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["--clean", "-n"])
	view.size = Vector2(800, 400)
	root.add_child(view)
	check(view.start() == OK, "view starts nvim")
	check(await _wait(func(): return view.attached and view.entered), "view entered")
	var path := OS.get_cache_dir().path_join("godot_nvim_parity.gd")
	FileAccess.open(path, FileAccess.WRITE).store_string("extends Node\n\n\nfunc _ready() -> void:\n\tpass\n")
	view.open_file(path)
	var lua := func(code: String) -> Variant:
		var r: Array = view.rpc.request_sync("nvim_exec_lua", [code, []])
		return r[1] if r[0] == null else "error: %s" % [r[0]]
	check(await _wait(func(): return lua.call("return vim.fn.expand('%:t')") == "godot_nvim_parity.gd"), "file open")

	# The debugger's current line.
	var exec_lua := "local ns = vim.api.nvim_get_namespaces().godot_nvim_executing local r = {} for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {details = true})) do table.insert(r, {m[2], vim.trim(m[4].sign_text), m[4].sign_hl_group}) end return r"
	view.set_executing(path, 4)
	check(await _wait(func(): return lua.call(exec_lua) == [[3, "▶", "GodotExecutingLine"]]), "an arrow on the current line: %s" % [lua.call(exec_lua)])
	view.set_executing("", 0)
	check(await _wait(func(): return lua.call(exec_lua) == []), "continuing clears the arrow: %s" % [lua.call(exec_lua)])

	# A signal's method: added at the end, then found rather than added again.
	var lines: PackedStringArray = mk.call("_on_button_pressed", PackedStringArray(["value: int"]), true)
	var buf_text := "return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\\n')"
	check(view.add_function(path, "_on_button_pressed", lines), "add_function accepted")
	var want := "extends Node\n\n\nfunc _ready() -> void:\n\tpass\n\n\nfunc _on_button_pressed(value: int) -> void:\n\tpass # Replace with function body."
	check(await _wait(func(): return lua.call(buf_text) == want), "the method is added after two blank lines: %s" % [lua.call(buf_text)])
	check(lua.call("return vim.api.nvim_win_get_cursor(0)") == [9, 1], "cursor in the new method's body: %s" % [lua.call("return vim.api.nvim_win_get_cursor(0)")])
	check(lua.call("return vim.bo.modified") == true, "the buffer is left unsaved")
	view.rpc.request("nvim_win_set_cursor", [0, [1, 0]])
	view.add_function(path, "_ready", mk.call("_ready", PackedStringArray(), true))
	check(await _wait(func(): return lua.call("return vim.api.nvim_win_get_cursor(0)") == [5, 1]), "an existing method is jumped to: %s" % [lua.call("return vim.api.nvim_win_get_cursor(0)")])
	check(lua.call(buf_text) == want, "and not added again")
	view.rpc.request("nvim_command", ["silent edit!"])
	view.rpc.request("nvim_command", ["setlocal expandtab shiftwidth=4"])
	view.add_function(path, "_on_timeout", mk.call("_on_timeout", PackedStringArray(), true))
	check(await _wait(func(): return lua.call("return vim.fn.getline('$')") == "    pass # Replace with function body."), "indented with spaces under expandtab: %s" % [lua.call("return vim.fn.getline('$')")])

	# Replace in Files: unmodified buffers reload, modified ones stay.
	view.rpc.request("nvim_command", ["silent edit!"])
	FileAccess.open(path, FileAccess.WRITE).store_string("extends Node2D\n")
	view.reload_files(PackedStringArray([path]))
	check(await _wait(func(): return lua.call("return vim.fn.getline(1)") == "extends Node2D"), "an unmodified buffer reloads: %s" % [lua.call("return vim.fn.getline(1)")])
	view.rpc.request("nvim_command", ["normal! Ochanged"])
	FileAccess.open(path, FileAccess.WRITE).store_string("extends Control\n")
	view.rpc.request("nvim_command", ["messages clear"])
	view.reload_files(PackedStringArray())
	await _wait(func(): return lua.call("return vim.trim(vim.fn.execute('messages'))") != "", 1000)
	check(lua.call("return vim.fn.getline(1)") == "changed", "a modified buffer is kept: %s" % [lua.call("return vim.fn.getline(1)")])
	view.reload_files(PackedStringArray([path]))
	check(await _wait(func(): return String(lua.call("return vim.fn.execute('messages')")).contains("parity.gd changed on disk; kept your unsaved changes")), "and a warning says so: %s" % [lua.call("return vim.fn.execute('messages')")])

	# Underline colors.
	view.rpc.request("nvim_exec_lua", ["godot_nvim.set_theme(...)", [{"background_color": "#202020", "text_color": "#eeeeee", "dark": true,
		"error_underline_color": "#ff0000", "warning_underline_color": "#e3b233", "executing_line_color": "#fae345"}]])
	var hl := func(name: String) -> Variant:
		return lua.call("local h = vim.api.nvim_get_hl(0, {name = '%s'}) return {h.sp or h.fg or -1, h.undercurl or false}" % [name])
	check(await _wait(func(): return hl.call("DiagnosticUnderlineError") == [0xff0000, true]), "error underline color: %s" % [hl.call("DiagnosticUnderlineError")])
	check(hl.call("DiagnosticUnderlineWarn") == [0xe3b233, true], "warning underline color: %s" % [hl.call("DiagnosticUnderlineWarn")])
	check(hl.call("GodotExecutingLine")[0] == 0xfae345, "current line arrow color: %s" % [hl.call("GodotExecutingLine")])
	view.rpc.request("nvim_command", ["silent edit!"])
	view.stop()
	view.queue_free()
	DirAccess.remove_absolute(path)


func _test_view_resources() -> void:
	print("view resources")
	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["--clean", "-n"])
	view.size = Vector2(800, 400)
	var opened := []
	view.resource_open_requested.connect(func(p: String) -> void: opened.append(p))
	var picks := []
	view.resource_picker = func(current: String, type: String, done: Callable) -> void:
		picks.append([current, type])
		done.call("res://tests/fixtures/other.tscn")
	var icon := PlaceholderTexture2D.new()
	view.resource_icon = func(_path: String, set_icon: Callable) -> void: set_icon.call(icon)
	root.add_child(view)
	check(view.start() == OK, "view starts nvim")
	check(await _wait(func(): return view.attached and view.entered), "view entered")
	var path := OS.get_cache_dir().path_join("godot_nvim_resources.gd")
	FileAccess.open(path, FileAccess.WRITE).store_string("extends Node\n\nconst A := preload(\"res://tests/fixtures/scene.tscn\")\nvar b = load(\"uid://dtcw6ovtjqs4o\")\nvar c := preload(\"res://tests/fixtures/sample.gd\")\nvar d = 1\n")
	view.open_file(path)
	view.rpc.request("nvim_command", ["setfiletype gdscript"])
	var icon_lua := "local ns = vim.api.nvim_get_namespaces().godot_nvim_resources local r = {} for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {details = true})) do table.insert(r, {m[2], m[3], m[4].virt_text[1][1]}) end return r"
	var got := []
	var marks_ready := func() -> bool:
		got.assign(view.rpc.request_sync("nvim_exec_lua", [icon_lua, []]))
		return got[0] == null and got[1].size() == 3
	var has_icons: bool = await _wait(marks_ready)
	var scene_ch := char(NvimView.ICON_BASE + view._icon_chars.keys().find("res://tests/fixtures/scene.tscn"))
	var gd_ch := char(NvimView.ICON_BASE + view._icon_chars.keys().find("res://tests/fixtures/sample.gd"))
	check(has_icons and got[1] == [[2, 11, scene_ch + " "], [3, 8, scene_ch + " "], [4, 9, gd_ch + " "]] and scene_ch != gd_ch,
		"an icon before each path, one per file: %s" % [got])
	check(view._icon_textures.get(scene_ch) == icon, "icons come from resource_icon")
	# :GodotOpenResource opens the file, by res:// or uid:// path.
	view.rpc.request("nvim_win_set_cursor", [0, [4, 20]])
	view.rpc.request("nvim_command", ["GodotOpenResource"])
	check(await _wait(func(): return opened == ["res://tests/fixtures/scene.tscn"]), "opens the file: %s" % [opened])
	# A double-click on the icon does too.
	view.rpc.request("nvim_command", ["set mouse=a"])
	var sp: Array = await _req(view, "nvim_exec_lua", ["return vim.fn.screenpos(0, 5, 10)", []])
	for i in 2:
		for action in ["press", "release"]:
			view.rpc.request("nvim_input_mouse", ["left", action, "", 0, sp[1]["row"] - 1, sp[1]["col"] - 1])
	check(await _wait(func(): return opened.size() == 2 and opened[1] == "res://tests/fixtures/sample.gd"), "a double-click on the icon opens the file: %s" % [opened])
	# :GodotPickResource replaces the path; a uid:// path stays one.
	view.rpc.request("nvim_win_set_cursor", [0, [4, 0]])
	view.rpc.request("nvim_command", ["GodotPickResource"])
	var line := []
	var rewritten := func() -> bool:
		line.assign(view.rpc.request_sync("nvim_exec_lua", ["return vim.fn.getline(4)", []]))
		return line[1] == "var b = load(\"uid://bwbm1earrcmnw\")"
	check(await _wait(rewritten) and picks == [["res://tests/fixtures/scene.tscn", "PackedScene"]], "a pick replaces the path: %s %s" % [line, picks])
	view.rpc.request("nvim_win_set_cursor", [0, [3, 0]])
	view.rpc.request("nvim_command", ["GodotPickResource"])
	rewritten = func() -> bool:
		line.assign(view.rpc.request_sync("nvim_exec_lua", ["return vim.fn.getline(3)", []]))
		return line[1] == "const A := preload(\"res://tests/fixtures/other.tscn\")"
	check(await _wait(rewritten), "a res:// path stays one: %s" % [line])
	view.rpc.request("nvim_win_set_cursor", [0, [5, 0]])
	view.rpc.request("nvim_command", ["GodotPickResource"])
	check(await _wait(func(): return picks.size() == 3 and picks[2][1] == "Script"), "picks offer the file's type: %s" % [picks])
	# No path: a warning.
	view.rpc.request("nvim_command", ["messages clear"])
	view.rpc.request("nvim_win_set_cursor", [0, [6, 0]])
	view.rpc.request("nvim_command", ["GodotOpenResource"])
	var msg := []
	var warned := func() -> bool:
		msg.assign(view.rpc.request_sync("nvim_exec_lua", ["return vim.trim(vim.fn.execute('1messages'))", []]))
		return msg[1] != ""
	check(await _wait(warned) and msg[1] == "godot_nvim: no resource path under the cursor", "warns off a path: %s" % [msg])
	view.rpc.request("nvim_command", ["silent edit!"])
	view.stop()
	view.queue_free()


## Format on save, with sed standing in for gdformat (spaces to tabs).
func _test_format(view: NvimView, cwd: String) -> void:
	var fmt_path := cwd.path_join("scripts/fmt.gd")
	FileAccess.open(fmt_path, FileAccess.WRITE).store_string("extends Node\n\nfunc a():\n    pass\n\nfunc b():\n    pass\n")
	view.set_formatter(PackedStringArray(["sed", "s/^    /\t/"]), true)
	view.open_file(fmt_path)
	await _wait(func(): return view.grid.row_string(0).strip_edges(true, false).begins_with("extends Node"))
	view.set_breakpoints(fmt_path, [6])
	view.rpc.request("nvim_command", ["write"])
	var bps: Array = await _req(view, "nvim_exec_lua", ["return godot_nvim.buf_breakpoints(0)", []])
	check(FileAccess.get_file_as_string(fmt_path) == "extends Node\n\nfunc a():\n\tpass\n\nfunc b():\n\tpass\n",
		"formatted on save: %s" % [FileAccess.get_file_as_string(fmt_path).c_escape()])
	check(bps[1] == [6], "breakpoint stays on its line: %s" % [bps])
	# Formatting off: written as is. :GodotFormat still formats.
	view.set_formatter(PackedStringArray(["sed", "s/^    /\t/"]), false)
	view.rpc.request("nvim_buf_set_lines", [0, 3, 4, false, ["    print(1)"]])
	view.rpc.request("nvim_command", ["write"])
	await _req(view, "nvim_eval", ["1"])
	check(FileAccess.get_file_as_string(fmt_path).contains("\n    print(1)\n"), "format_on_save off writes as is")
	await _req(view, "nvim_command", ["GodotFormat"])
	var line: Array = await _req(view, "nvim_buf_get_lines", [0, 3, 4, false])
	check(line[1] == ["\tprint(1)"], ":GodotFormat formats: %s" % [line])
	# A failing or missing formatter still saves, unformatted.
	for cmd in [["sed", "-e", "bogus{"], ["godot-nvim-no-such-formatter"]]:
		view.set_formatter(PackedStringArray(cmd), true)
		view.rpc.request("nvim_buf_set_lines", [0, 3, 4, false, ["    print(%d)" % cmd.size()]])
		view.rpc.request("nvim_command", ["write"])
		await _req(view, "nvim_eval", ["1"])
		check(FileAccess.get_file_as_string(fmt_path).contains("\n    print(%d)\n" % cmd.size()), "%s: saved unformatted" % cmd[0])
	# No formatter installed: saved as is, with no warning to dismiss.
	view.set_formatter(PackedStringArray(), true)
	view.rpc.request("nvim_buf_set_lines", [0, 3, 4, false, ["    print(0)"]])
	view.rpc.request("nvim_command", ["write"])
	await _req(view, "nvim_eval", ["1"])
	check(FileAccess.get_file_as_string(fmt_path).contains("\n    print(0)\n"), "no formatter: saved as is")
	# The real thing, when installed: GDQuest's formatter indents with tabs.
	var gdquest: String = load("res://addons/godot_nvim/plugin.gd")._find_executable.call("gdscript-formatter")
	if gdquest != "":
		view.set_formatter(PackedStringArray([gdquest]), true)
		view.rpc.request("nvim_buf_set_lines", [0, 0, -1, false, ["extends Node", "func a( ):", "    pass"]])
		view.rpc.request("nvim_command", ["write"])
		await _req(view, "nvim_eval", ["1"])
		check(FileAccess.get_file_as_string(fmt_path) == "extends Node\n\n\nfunc a():\n\tpass\n",
			"gdscript-formatter on save: %s" % FileAccess.get_file_as_string(fmt_path).c_escape())
	view.set_formatter(PackedStringArray(), false)


func _session_view(session: String, cwd: String) -> NvimView:
	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["--clean", "-u", ProjectSettings.globalize_path("res://tests/fixtures/init.lua"), "-n"])
	view.working_dir = cwd
	view.session_file = session
	# A user option the session script would reset.
	view.nvim_args.append_array(["--cmd", "set winwidth=30"])
	view.auto_restart = false
	view.size = Vector2(800, 400)
	root.add_child(view)
	return view


## Open files, cursors, splits and tabs come back after a restart.
func _test_session() -> void:
	print("session")
	var cwd := OS.get_cache_dir().path_join("godot nvim session")
	DirAccess.make_dir_recursive_absolute(cwd)
	var session := cwd.path_join(".godot/godot_nvim/session.vim")
	DirAccess.remove_absolute(session)
	var a := cwd.path_join("a.gd")
	var b := cwd.path_join("b.gd")
	var c := cwd.path_join("c.gd")
	for p in [a, b, c]:
		FileAccess.open(p, FileAccess.WRITE).store_string("extends Node\n\n# %s\n\nfunc _ready():\n\tpass\n" % p.get_file())
	var layout_lua := "local r = {} for _, t in ipairs(vim.api.nvim_list_tabpages()) do local ws = {} for _, w in ipairs(vim.api.nvim_tabpage_list_wins(t)) do table.insert(ws, vim.fn.fnamemodify(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(w)), ':t') .. ':' .. vim.api.nvim_win_get_cursor(w)[1]) end table.insert(r, ws) end return {r, vim.fn.expand('%:t'), vim.fn.winlayout(1)[1]}"

	var view := _session_view(session, cwd)
	view.start()
	check(await _wait(func(): return view.entered and view.grid.height > 0), "session view started")
	# Nothing open: nothing saved.
	view.stop()
	check(not FileAccess.file_exists(session), "no session without open files")
	view.start()
	await _wait(func(): return view.entered)
	# Tab 1: a and b side by side; tab 2: c. Cursor ends in b.
	view.open_file(a, 3)
	view.rpc.request("nvim_command", ["vsplit " + b.replace(" ", "\\ ")])
	view.rpc.request("nvim_win_set_cursor", [0, [5, 0]])
	view.rpc.request("nvim_command", ["tabedit " + c.replace(" ", "\\ ")])
	view.rpc.request("nvim_win_set_cursor", [0, [6, 0]])
	view.rpc.request("nvim_command", ["tabprevious"])
	var before: Array = await _req(view, "nvim_exec_lua", [layout_lua, []])
	check(before[1] == [[["b.gd:5", "a.gd:3"], ["c.gd:6"]], "b.gd", "row"], "layout to save: %s" % [before])
	view.stop()
	check(FileAccess.file_exists(session), "session saved on stop")
	view.start()
	await _wait(func(): return view.entered)
	var after: Array = []
	await _wait(func():
		after.assign(view.rpc.request_sync("nvim_exec_lua", [layout_lua, []]))
		return after[1] == before[1])
	check(after[1] == before[1], "files, cursors, splits and tabs restored: %s" % [after])
	var names: Array = await _req(view, "nvim_exec_lua", ["return vim.fn.bufname()", []])
	check(names[1] == "b.gd", "names relative to the working directory: %s" % [names])
	# Row 0 is the tabline.
	check(await _wait(func(): return view.grid.row_string(1).contains("extends Node")), "restored files shown")
	var ft: Array = await _req(view, "nvim_eval", ["&filetype"])
	check(ft[1] == "gdscript", "restored buffers get their filetype: %s" % [ft])
	var ww: Array = await _req(view, "nvim_eval", ["&winwidth"])
	check(ww[1] == 30, "user's options kept: winwidth=%s" % [ww[1]])
	view.stop()

	# A file Godot opens at startup keeps the focus; deleted files stay closed.
	DirAccess.remove_absolute(c)
	view.start()
	view.open_file(a, 6)
	await _wait(func():
		after.assign(view.rpc.request_sync("nvim_exec_lua", [layout_lua, []]))
		return after[1] is Array and after[1][1] == "a.gd")
	check(after[1] is Array and after[1][0] == [["b.gd:5", "a.gd:6"]] and after[1][1] == "a.gd", "Godot's file focused at its line, deleted file's tab gone: %s" % [after])
	var listed: Array = await _req(view, "nvim_exec_lua", ["return vim.tbl_map(function(i) return vim.fn.fnamemodify(i.name, ':t') end, vim.fn.getbufinfo({buflisted = 1}))", []])
	check(not listed[1].has("c.gd"), "deleted file not reopened: %s" % [listed])

	# A split closed after restoring stays closed: quitting from a single
	# window must not save the spare window :q handling opens.
	view.rpc.request("nvim_command", ["only"])
	await _req(view, "nvim_eval", ["1"])
	view.stop()
	view.start()
	await _wait(func(): return view.entered)
	await _wait(func():
		after.assign(view.rpc.request_sync("nvim_exec_lua", [layout_lua, []]))
		return after[1] is Array and after[1][1] == "a.gd")
	check(after[1] is Array and after[1][0] == [["a.gd:6"]], "closed split stays closed: %s" % [after])

	# Turned off: not saved, and the old session isn't restored.
	view.set_session_file("")
	view.rpc.request("nvim_command", ["only"])
	view.stop()
	var kept := FileAccess.get_file_as_string(session)
	view.session_file = ""
	view.start()
	await _wait(func(): return view.entered)
	await create_timer(0.3).timeout
	var off: Array = await _req(view, "nvim_exec_lua", [layout_lua, []])
	check(off[1][1] == "", "no restore when off: %s" % [off])
	view.stop()
	check(FileAccess.get_file_as_string(session) == kept, "no save when off")
	view.queue_free()


## start_clean skips the user's config, but not the plugin's own Lua, and a
## restart applies it on the file that was open.
func _test_clean() -> void:
	print("clean")
	var cwd := OS.get_cache_dir().path_join("godot nvim clean")
	DirAccess.make_dir_recursive_absolute(cwd.path_join("config/nvim"))
	FileAccess.open(cwd.path_join("config/nvim/init.lua"), FileAccess.WRITE).store_string("vim.g.user_config = 1\n")
	var a := cwd.path_join("a.gd")
	FileAccess.open(a, FileAccess.WRITE).store_string("extends Node\n")
	var xdg := OS.get_environment("XDG_CONFIG_HOME")
	OS.set_environment("XDG_CONFIG_HOME", cwd.path_join("config"))
	var state_lua := "return {vim.g.user_config or 0, _G.godot_nvim ~= nil, #vim.api.nvim_get_runtime_file('colors/godot.lua', false), vim.tbl_contains(vim.v.argv, '--clean'), vim.fn.expand('%:t')}"
	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["-n"])
	view.working_dir = cwd
	view.auto_restart = false
	view.size = Vector2(800, 400)
	root.add_child(view)
	view.start()
	view.open_file(a)
	var st: Array = []
	await _wait(func():
		st.assign(view.rpc.request_sync("nvim_exec_lua", [state_lua, []]))
		return st[1] is Array and st[1][4] == "a.gd")
	check(st[1] is Array and st[1][0] == 1 and not st[1][3], "user config loads when off: %s" % [st])
	view.clean = true
	view.restart()
	await _wait(func():
		st.assign(view.rpc.request_sync("nvim_exec_lua", [state_lua, []]))
		return view.entered and st[1] is Array and st[1][4] == "a.gd")
	check(st[1] is Array and st[1][3], "started with --clean: %s" % [st])
	check(st[1] is Array and st[1][0] == 0, "user config skipped: %s" % [st])
	check(st[1] is Array and st[1][1] and st[1][2] > 0, "plugin Lua and runtime loaded: %s" % [st])
	check(st[1] is Array and st[1][4] == "a.gd", "restart reopens the last file: %s" % [st])
	var msgs: Array = await _req(view, "nvim_exec2", ["messages", {"output": true}])
	check(msgs[1] is Dictionary and String(msgs[1].get("output", "")).contains("started clean"), "says it started clean: %s" % [msgs])
	view.stop()
	view.queue_free()
	if xdg != "":
		OS.set_environment("XDG_CONFIG_HOME", xdg)
	else:
		OS.unset_environment("XDG_CONFIG_HOME")
## Each Godot scene gets a tab page; switching either side follows.
func _test_scene_tabs() -> void:
	print("scene tabs")
	var cwd := OS.get_cache_dir().path_join("godot nvim scenes")
	DirAccess.make_dir_recursive_absolute(cwd)
	var session := cwd.path_join(".godot/godot_nvim/session.vim")
	DirAccess.remove_absolute(session)
	DirAccess.remove_absolute(session.get_basename() + ".scenes.json")
	var a := cwd.path_join("a.gd")
	var b := cwd.path_join("b.gd")
	for p in [a, b]:
		FileAccess.open(p, FileAccess.WRITE).store_string("extends Node\n# %s\n" % p.get_file())
	# Per tab: its scene (or ""), and the files of its windows. Then the
	# current tab's number.
	var tabs_lua := "local r = {} for _, t in ipairs(vim.api.nvim_list_tabpages()) do local ok, k = pcall(vim.api.nvim_tabpage_get_var, t, 'godot_scene') local ws = {} for _, w in ipairs(vim.api.nvim_tabpage_list_wins(t)) do table.insert(ws, vim.fn.fnamemodify(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(w)), ':t')) end table.insert(r, {ok and k or '', ws}) end return {r, vim.fn.tabpagenr()}"
	var tabs := func(view: NvimView) -> Array:
		var r: Array = await _req(view, "nvim_exec_lua", [tabs_lua, []])
		return r[1] if r[1] != null else []
	var A := "res://a.tscn"
	var B := "res://b.tscn"
	var C := "res://c.tscn"

	var view := _session_view(session, cwd)
	view.link_scene_tabs = true
	var entered := []
	view.scene_tab_entered.connect(func(k): entered.append(k))
	view.start()
	check(await _wait(func(): return view.attached), "scene tabs view attached")
	# Sent before Neovim has started: held back, then applied.
	view.sync_scenes([{"key": A}], PackedStringArray(), A)
	view.open_file(a)
	await _wait(func(): return view.entered)
	var t: Array = await tabs.call(view)
	check(t == [[[A, ["a.gd"]]], 1], "first scene takes the first tab: %s" % [t])
	view.sync_scenes([{"key": A}, {"key": B}], PackedStringArray(), B)
	view.open_file(b)
	t = await tabs.call(view)
	check(t == [[[A, ["a.gd"]], [B, ["b.gd"]]], 2], "new scene, new tab: %s" % [t])
	# a.gd is open in A's tab, but opens here: going there would switch scenes.
	view.open_file(a, 2)
	t = await tabs.call(view)
	check(t == [[[A, ["a.gd"]], [B, ["a.gd"]]], 2], "file opens in the current scene's tab: %s" % [t])
	view.sync_scenes([{"key": A}, {"key": B}], PackedStringArray(), A)
	t = await tabs.call(view)
	check(t[1] == 1 and entered.is_empty(), "Godot switching scenes switches tabs, without an echo: %s %s" % [t, entered])
	view.rpc.request("nvim_command", ["tabnext"])
	check(await _wait(func(): return entered == [B]), "entering a scene's tab asks Godot to switch: %s" % [entered])
	# Godot follows; nothing more is asked.
	view.sync_scenes([{"key": A}, {"key": B}], PackedStringArray(), B)
	await _req(view, "nvim_eval", ["1"])
	check(entered == [B], "no echo of Godot's switch: %s" % [entered])
	# A scene opened between them gets its tab between them too.
	var mid := "res://mid.tscn"
	view.sync_scenes([{"key": A}, {"key": mid}, {"key": B}], PackedStringArray(), mid)
	t = await tabs.call(view)
	check(t[0].map(func(x): return x[0]) == [A, mid, B] and t[1] == 2, "tabs follow Godot's scene order: %s" % [t])
	view.sync_scenes([{"key": A}, {"key": B}], PackedStringArray([mid]), B)
	await _req(view, "nvim_eval", ["1"])
	# The user's own tab is left alone.
	view.rpc.request("nvim_command", ["tabnew"])
	view.rpc.request("nvim_command", ["tabprevious"])
	await _req(view, "nvim_eval", ["1"])
	view.rpc.request("nvim_command", ["tablast"])
	await _req(view, "nvim_eval", ["1"])
	check(entered == [B], "unlinked tabs don't switch scenes: %s" % [entered])
	view.rpc.request("nvim_command", ["tabclose"])
	# An unsaved scene, then saved as c.tscn: its tab follows.
	var unsaved := "new:42"
	view.sync_scenes([{"key": A}, {"key": B}, {"key": unsaved}], PackedStringArray(), unsaved)
	t = await tabs.call(view)
	check(t[0].size() == 3 and t[0][2][0] == unsaved and t[1] == 3, "unsaved scene gets a tab: %s" % [t])
	view.sync_scenes([{"key": A}, {"key": B}, {"key": C, "prev": unsaved}], PackedStringArray(), C)
	t = await tabs.call(view)
	check(t[0].size() == 3 and t[0][2][0] == C and t[1] == 3, "saved scene keeps its tab: %s" % [t])
	var line: Array = await _req(view, "nvim_eval", ["&tabline"])
	var label: Array = await _req(view, "nvim_exec_lua", ["return godot_nvim.tabline()", []])
	check(line[1] == "%!v:lua.godot_nvim.tabline()" and "a.tscn │ a.gd" in String(label[1]), "tab labels name the scene: %s" % [label])
	# :bw in a scene's tab shows the next buffer there, as with one tab
	# page, instead of closing the tab page and switching scenes.
	view.rpc.request("nvim_command", ["tabnext 2"])
	await _req(view, "nvim_eval", ["1"])
	view.sync_scenes([{"key": A}, {"key": B}, {"key": C}], PackedStringArray(), B)
	view.rpc.request("nvim_command", ["edit " + b.replace(" ", "\\ ")])
	var asked := entered.size()
	await _req(view, "nvim_command", ["bwipeout"])
	await create_timer(0.3).timeout
	t = await tabs.call(view)
	check(t == [[[A, ["a.gd"]], [B, ["a.gd"]], [C, [""]]], 2], ":bw keeps the scene's tab, on the next buffer: %s" % [t])
	check(entered.size() == asked, ":bw doesn't switch Godot's scene: %s" % [entered])
	# A wiped buffer that was alone in other scenes' tabs keeps those too.
	await _req(view, "nvim_command", ["bdelete"])
	await create_timer(0.3).timeout
	t = await tabs.call(view)
	check(t[0].size() == 3 and t[0].map(func(x): return x[0]) == [A, B, C] and t[1] == 2, ":bd keeps every scene's tab: %s" % [t])
	check(entered.size() == asked, ":bd doesn't switch Godot's scene: %s" % [entered])
	# Back to a.gd in A's and B's tabs, as before.
	view.open_file(a)
	await _req(view, "nvim_exec_lua", ["vim.api.nvim_win_set_buf(vim.api.nvim_tabpage_get_win(vim.api.nvim_list_tabpages()[1]), vim.fn.bufnr(...))", [a]])
	# Closing B closes its tab; its edited buffer is kept.
	view.rpc.request("nvim_command", ["tabnext 2"])
	await _req(view, "nvim_eval", ["1"])
	view.sync_scenes([{"key": A}, {"key": B}, {"key": C}], PackedStringArray(), B)
	view.rpc.request("nvim_command", ["edit " + b.replace(" ", "\\ ")])
	view.rpc.request("nvim_buf_set_lines", [0, 0, 0, false, ["# edited"]])
	view.sync_scenes([{"key": A}, {"key": C}], PackedStringArray([B]), A)
	t = await tabs.call(view)
	check(t == [[[A, ["a.gd"]], [C, [""]]], 1], "closed scene's tab closed: %s" % [t])
	var kept: Array = await _req(view, "nvim_exec_lua", ["local b = vim.fn.bufnr(...) return {vim.fn.buflisted(b), vim.bo[b].modified}", [b]])
	check(kept[1] == [1, true], "its unsaved buffer is kept: %s" % [kept])
	view.rpc.request("nvim_command", ["buffer " + b.replace(" ", "\\ ")])
	view.rpc.request("nvim_command", ["write"])
	# An unsaved scene that's gone was closed, even unannounced.
	view.sync_scenes([{"key": A}, {"key": C}, {"key": "new:7"}], PackedStringArray(), "new:7")
	view.sync_scenes([{"key": A}, {"key": C}], PackedStringArray(), C)
	t = await tabs.call(view)
	check(t[0].size() == 2 and t[1] == 2, "closed unsaved scene's tab closed: %s" % [t])
	# Scenes Godot hasn't reopened yet keep their tabs.
	view.sync_scenes([{"key": A}], PackedStringArray(), A)
	t = await tabs.call(view)
	check(t[0].size() == 2 and t[1] == 1, "tab kept until its scene is said closed: %s" % [t])
	# Restart: the links come back with the session.
	view.stop()
	check(FileAccess.file_exists(session.get_basename() + ".scenes.json"), "scene links saved next to the session")
	view.start()
	await _wait(func(): return view.entered)
	var back: Array = []
	await _wait(func():
		var r: Array = view.rpc.request_sync("nvim_exec_lua", [tabs_lua, []])
		back.assign(r[1] if r[1] is Array else [])
		return back.size() == 2 and back[0].size() == 2)
	check(back.size() == 2 and back[0].size() == 2 and back[0][0][0] == A and back[0][1][0] == C, "scene links restored: %s" % [back])
	view.sync_scenes([{"key": A}, {"key": C}], PackedStringArray(), C)
	t = await tabs.call(view)
	check(t[1] == 2, "restored tab shown for its scene: %s" % [t])
	# Off: links dropped, tabs stay, no more requests.
	view.set_link_scene_tabs(false)
	view.rpc.request("nvim_command", ["tabprevious"])
	t = await tabs.call(view)
	line = await _req(view, "nvim_eval", ["&tabline"])
	check(t[0].size() == 2 and t[0][0][0] == "" and t[0][1][0] == "" and line[1] == "", "turned off: tabs unlinked, tabline back: %s %s" % [t, line])
	view.stop()
	check(not FileAccess.file_exists(session.get_basename() + ".scenes.json"), "no scene links saved when off")
	view.queue_free()


## A stand-in for Godot's language server: reports a line with "ERROR" as an
## error and one with "WARN" as a warning, and records what is opened.
class FakeLsp:
	var server := TCPServer.new()
	var peer: StreamPeerTCP
	var buf := PackedByteArray()
	var open := {} # uri -> true
	var opened := []
	var closed := []
	var double_open := false
	## Answers for files under the key's folder as if under the value's, as
	## Godot does for a project reached through a symlink.
	var rename := {}
	## Every connection and message, oldest first, for a failing test to
	## print: "<msec> <what> [<file>]".
	var log := []

	func _log(what: String, uri := "") -> void:
		log.append("%d %s %s" % [Time.get_ticks_msec(), what, uri.get_file()])

	func listen(port := 0) -> int:
		server.listen(port, "127.0.0.1")
		return server.get_local_port()

	func poll() -> void:
		if peer != null:
			peer.poll()
			# The plugin checks that the port is up with a connection it
			# closes again: drop that one for the next.
			if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				_log("disconnected, %d bytes unread" % buf.size())
				peer = null
				buf.clear()
		if peer == null and server.is_connection_available():
			peer = server.take_connection()
			peer.poll()
			_log("connected")
		if peer == null or peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return
		var n := peer.get_available_bytes()
		if n > 0:
			buf.append_array(peer.get_data(n)[1])
		while true:
			var text := buf.get_string_from_ascii()
			var head_end := text.find("\r\n\r\n")
			if head_end < 0:
				return
			var length := text.substr(0, head_end).get_slice("Content-Length: ", 1).to_int()
			if buf.size() < head_end + 4 + length:
				return
			var body := buf.slice(head_end + 4, head_end + 4 + length).get_string_from_utf8()
			buf = buf.slice(head_end + 4 + length)
			_handle(JSON.parse_string(body))

	func _send(msg: Dictionary) -> void:
		if msg.has("method"):
			_log("sent " + msg.method, msg.params.get("uri", ""))
		msg["jsonrpc"] = "2.0"
		var body := JSON.stringify(msg).to_utf8_buffer()
		peer.put_data(("Content-Length: %d\r\n\r\n" % body.size()).to_ascii_buffer() + body)

	func _publish(uri: String, text: String) -> void:
		var diags := []
		var lines := text.split("\n")
		for i in lines.size():
			for kind in [["ERROR", 1], ["WARN", 2]]:
				if lines[i].contains(kind[0]):
					diags.append({"range": {"start": {"line": i, "character": 0}, "end": {"line": i, "character": 1}},
						"severity": kind[1], "message": kind[0].to_lower() + " here", "source": "gdscript"})
		for from in rename:
			uri = uri.replace(from, rename[from])
		_send({"method": "textDocument/publishDiagnostics", "params": {"uri": uri, "diagnostics": diags}})

	func _handle(msg: Dictionary) -> void:
		var method: String = msg.get("method", "")
		var params: Dictionary = msg.get("params", {}) if msg.get("params") is Dictionary else {}
		var doc: Variant = params.get("textDocument")
		_log(method if method != "" else "response", doc.get("uri", "") if doc is Dictionary else "")
		match method:
			"initialize":
				_send({"id": msg.id, "result": {"capabilities": {"textDocumentSync": 1, "documentSymbolProvider": true}}})
			"textDocument/didOpen":
				var uri: String = params.textDocument.uri
				double_open = double_open or open.has(uri)
				open[uri] = true
				opened.append(uri.get_file())
				_publish(uri, params.textDocument.text)
			"textDocument/didChange":
				_publish(params.textDocument.uri, params.contentChanges[-1].text)
			"textDocument/didClose":
				open.erase(params.textDocument.uri)
				closed.append(params.textDocument.uri.get_file())
			_:
				if msg.has("id"):
					_send({"id": msg.id, "result": [] if method == "textDocument/documentSymbol" else null})


## :GodotErrors opens every script with the language server and lists the
## errors in the quickfix list.
func _test_project_errors() -> void:
	print("project errors")
	var failures_before := _failures
	var cwd := OS.get_cache_dir().path_join("godot nvim errors")
	_remove_dir(cwd)
	DirAccess.make_dir_recursive_absolute(cwd.path_join("sub"))
	FileAccess.open(cwd.path_join("good.gd"), FileAccess.WRITE).store_string("extends Node\n")
	FileAccess.open(cwd.path_join("sub/bad.gd"), FileAccess.WRITE).store_string("extends Node\nERROR\n\nERROR\n")
	FileAccess.open(cwd.path_join("warn.gd"), FileAccess.WRITE).store_string("extends Node # WARN\n")
	var lsp := FakeLsp.new()
	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["--clean", "-n"])
	view.working_dir = cwd
	view.lsp_port = lsp.listen()
	view.size = Vector2(800, 400)
	root.add_child(view)
	view.start()
	check(await _wait(func(): return view.attached and view.grid.height > 0), "errors view attached")
	await _req(view, "nvim_eval", ["1"])
	var qf_lua := "local wins = vim.tbl_filter(function(w) return vim.fn.getwininfo(w)[1].quickfix == 1 end, vim.api.nvim_list_wins()) return {vim.fn.getqflist({title = 0}).title, vim.tbl_map(function(i) return vim.fn.fnamemodify(vim.fn.bufname(i.bufnr), ':t') .. ':' .. i.lnum .. ':' .. i.type end, vim.fn.getqflist()), #wins}"
	var run := func(cmd: String, want_closed: int) -> Array:
		view.rpc.request("nvim_command", [cmd])
		var all_closed := func():
			lsp.poll()
			return lsp.closed.size() >= want_closed
		check(await _wait(all_closed, 5000), "%s: %d closes arrived: %s" % [cmd, want_closed, lsp.closed])
		# The quickfix list is filled once the closes are sent.
		for i in 5:
			lsp.poll()
			await _req(view, "nvim_eval", ["1"])
		var r: Array = await _req(view, "nvim_exec_lua", [qf_lua, []])
		return r[1] if r[1] is Array else []
	var got: Array = await run.call("GodotErrors", 3)
	var files := lsp.opened.duplicate()
	files.sort()
	check(files == ["bad.gd", "good.gd", "warn.gd"], "every script opened with the language server: %s" % [lsp.opened])
	check(lsp.open.is_empty(), "and closed again: %s" % [lsp.open])
	check(got == [":GodotErrors", ["bad.gd:2:E", "bad.gd:4:E"], 1], "errors in the quickfix list, opened: %s" % [got])
	got = await run.call("GodotErrors!", 6)
	check(got == [":GodotErrors!", ["bad.gd:2:E", "bad.gd:4:E", "warn.gd:1:W"], 1], "with !, warnings too: %s" % [got])
	# A script open in Neovim is left to Neovim, which already has it open.
	view.rpc.request("nvim_command", ["wincmd p"])
	view.open_file(cwd.path_join("sub/bad.gd"))
	check(await _wait(func():
		lsp.poll()
		return lsp.open.size() == 1), "Neovim opened bad.gd with the language server: %s" % [lsp.open])
	FileAccess.open(cwd.path_join("sub/bad.gd"), FileAccess.WRITE).store_string("extends Node\n")
	view.rpc.request("nvim_command", ["edit!"])
	for i in 10:
		lsp.poll()
		await _req(view, "nvim_eval", ["1"])
	got = await run.call("GodotErrors", 8)
	# edit! may send its own close, so the count above can be reached
	# before the last of :GodotErrors' closes arrives.
	await _wait(func():
		lsp.poll()
		return lsp.open.size() == 1)
	check(not lsp.double_open, "no second open of a script Neovim has open")
	check(lsp.open.size() == 1, "Neovim's own script stays open: %s" % [lsp.open])
	check(got == [":GodotErrors", [], 0], "no errors: our list emptied and closed: %s" % [got])
	if _failures > failures_before:
		await _dump_project_errors(view, lsp)
	view.stop()
	view.queue_free()
	_remove_dir(cwd)
	await _test_project_errors_symlink()


## Prints what the language server got and what Neovim has open, so that a
## failure that doesn't reproduce still shows its cause.
func _dump_project_errors(view: NvimView, lsp: FakeLsp) -> void:
	print("  language server log (msec, message, file):")
	for l in lsp.log:
		print("    ", l)
	var lua := "local get = vim.lsp.get_clients or vim.lsp.get_active_clients " \
		+ "local bufs = {} for _, b in ipairs(vim.api.nvim_list_bufs()) do " \
		+ "table.insert(bufs, string.format('%d %s loaded=%s clients=%s', b, vim.api.nvim_buf_get_name(b), " \
		+ "tostring(vim.api.nvim_buf_is_loaded(b)), vim.inspect(vim.tbl_map(function(c) return c.id end, get({ bufnr = b }))))) end " \
		+ "local wins = {} for _, w in ipairs(vim.api.nvim_list_wins()) do " \
		+ "table.insert(wins, string.format('%d buf=%d', w, vim.api.nvim_win_get_buf(w))) end " \
		+ "return {bufs, wins, vim.api.nvim_get_current_win(), " \
		+ "vim.tbl_map(function(c) return c.id .. ' ' .. c.name end, get()), vim.fn.execute('messages')}"
	var r: Array = await _req(view, "nvim_exec_lua", [lua, []])
	if r[0] != null or not r[1] is Array:
		print("  Neovim state unavailable: %s" % [r])
		return
	print("  Neovim buffers:")
	for b in r[1][0]:
		print("    ", b)
	print("  windows: %s, current %s" % [r[1][1], r[1][2]])
	print("  language server clients: %s" % [r[1][3]])
	print("  messages:", String(r[1][4]).indent("    "))


## A project reached through a symlink: Godot reports diagnostics under the
## resolved path.
func _test_project_errors_symlink() -> void:
	var real := OS.get_cache_dir().path_join("godot nvim errors real")
	var link := OS.get_cache_dir().path_join("godot nvim errors link")
	_remove_dir(real)
	DirAccess.remove_absolute(link)
	DirAccess.make_dir_recursive_absolute(real)
	FileAccess.open(real.path_join("bad.gd"), FileAccess.WRITE).store_string("extends Node\nERROR\n")
	if DirAccess.open(OS.get_cache_dir()).create_link(real, link) != OK:
		print("  skip symlinked project (can't make a symlink here)")
		_remove_dir(real)
		return
	var lsp := FakeLsp.new()
	lsp.rename[link.uri_encode().replace("%2F", "/")] = real.uri_encode().replace("%2F", "/")
	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["--clean", "-n"])
	view.working_dir = link
	view.lsp_port = lsp.listen()
	view.size = Vector2(800, 400)
	root.add_child(view)
	view.start()
	await _wait(func(): return view.attached and view.grid.height > 0)
	await _req(view, "nvim_eval", ["1"])
	view.rpc.request("nvim_command", ["GodotErrors"])
	var closed := func():
		lsp.poll()
		return lsp.closed.size() >= 1
	await _wait(closed, 5000)
	for i in 5:
		lsp.poll()
		await _req(view, "nvim_eval", ["1"])
	var got: Array = await _req(view, "nvim_exec_lua", ["return vim.tbl_map(function(i) return vim.fn.fnamemodify(vim.fn.bufname(i.bufnr), ':t') .. ':' .. i.lnum end, vim.fn.getqflist())", []])
	check(got[1] == ["bad.gd:2"], "symlinked project: errors under the resolved path count: %s" % [got])
	view.stop()
	view.queue_free()
	DirAccess.remove_absolute(link)
	_remove_dir(real)


## ext_multigrid: each window is a grid of its own, placed by the view;
## floats go on top; a window that scrolls slides into place; the mouse and
## drops reach the window under them.
func _test_multigrid() -> void:
	print("multigrid")
	var view := NvimView.new()
	view.nvim_path = _nvim_path()
	view.nvim_args = PackedStringArray(["--clean", "-n"])
	view.size = Vector2(800, 400)
	root.add_child(view)
	view.start()
	check(await _wait(func(): return view.attached and view.grid.height > 0), "multigrid view attached")
	await _req(view, "nvim_exec_lua", ["vim.o.laststatus = 2 vim.o.signcolumn = 'no' vim.wo.number = false "
		+ "vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.tbl_map(function(i) return 'line ' .. i end, vim.fn.range(1, 200))) "
		+ "vim.cmd('vsplit')", []])
	var wins := func() -> Array:
		return view.grid.ordered().filter(func(g): return g.kind == "win")
	check(await _wait(func(): return wins.call().size() == 2), "two window grids: %d" % wins.call().size())
	var w: Array = wins.call()
	w.sort_custom(func(a, b): return a.pos.x < b.pos.x)
	var left: NvimGrid.Grid = w[0]
	var right: NvimGrid.Grid = w[1]
	check(left.pos == Vector2.ZERO and right.pos.x > left.width, "windows side by side: %s, %s" % [left.pos, right.pos])
	check(await _wait(func(): return view.grid.row_string(0).begins_with("line 1 ") and view.grid.row_string(0).substr(int(right.pos.x)).begins_with("line 1")),
		"screen row shows both windows: '%s'" % view.grid.row_string(0))
	# Scrolling slides the window; deleting a line doesn't.
	var cur: NvimGrid.Grid = view.grid.cursor_owner()
	view.rpc.request("nvim_input", ["<C-e><C-e><C-e>"])
	check(await _wait(func(): return cur.is_scrolling()), "<C-e> starts a scroll animation")
	check(cur.scroll_offset > 0 and not cur.scrollback.is_empty(), "rows that left the window are kept: offset %.2f, %d kept" % [cur.scroll_offset, cur.scrollback.size()])
	check(await _wait(func(): return not cur.is_scrolling(), 2000), "the animation settles")
	check(view.grid.row_string(0).begins_with("line 4 "), "window scrolled by 3: '%s'" % view.grid.row_string(0).substr(0, 20))
	await _req(view, "nvim_input", ["5jdd"])
	await create_timer(0.2).timeout
	check(not cur.is_scrolling(), "dd doesn't animate")
	# A float draws over the windows.
	await _req(view, "nvim_exec_lua", ["local b = vim.api.nvim_create_buf(false, true) "
		+ "vim.api.nvim_buf_set_lines(b, 0, -1, false, {'FLOATTEXT'}) "
		+ "vim.api.nvim_open_win(b, false, {relative = 'editor', row = 2, col = 5, width = 12, height = 1})", []])
	check(await _wait(func(): return view.grid.row_string(2).substr(5).begins_with("FLOATTEXT")), "float drawn over the windows: '%s'" % view.grid.row_string(2))
	# A click in the window on the right (the cursor is in the left one)
	# reaches that window.
	var before: Array = await _req(view, "nvim_get_current_win", [])
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = (right.pos + Vector2(2, 4) + Vector2(0.5, 0.5)) * view.cell_size()
	click.pressed = true
	view._gui_input(click)
	click.pressed = false
	view._gui_input(click)
	await create_timer(0.2).timeout
	var after: Array = await _req(view, "nvim_get_current_win", [])
	check(after[1].as_int() != before[1].as_int(), "click moved to the other window")
	# A drop on the left window's row 0 lands there, though the cursor is
	# in the right one.
	view.drop_text_at(Vector2i(1, 0), {"kind": "lines", "text": "# dropped\n"})
	var line: Array = [null, null]
	for i in 20:
		line = await _req(view, "nvim_exec_lua", ["return {vim.api.nvim_get_current_win() == ..., vim.api.nvim_get_current_line()}", [before[1]]])
		if line[1] is Array and line[1][1] == "# dropped":
			break
		await create_timer(0.1).timeout
	check(line[1] is Array and line[1] == [true, "# dropped"], "drop reached the window under it: %s" % [line])
	view.stop()
	view.queue_free()
	await process_frame
