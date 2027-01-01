# Asset Store submission

The fields of the Godot Asset Store's submission form, filled in for the
current version. Update this file with each release, then copy the fields
over. Images to upload are listed at the end. Requirements match the
README's.

# Asset Name

godotnvim

# Asset Summary (max 500)

Godot Neovim replaces Godot's script editor with an embedded Neovim, keeping drag-and-drop, LSP, breakpoints, signal icons and Go to Method, editor colors and run shortcuts, and adds format on save, project-wide function search, session restore and a Neovim tab page per open scene.

# Detailed Description (max 20000)

A Godot 4 editor plugin that edits GDScript, shaders and other text files in
an embedded Neovim, drawn inside the editor with Neovim's UI protocol
(`ext_linegrid`). It keeps the parts of Godot's script editor that matter and
adds what it doesn't have. Your Neovim config, plugins and keymaps load as
usual.

![Neovim tab with breakpoint, override and signal signs in the editor's colors](https://raw.githubusercontent.com/gdey/godotnvim/main/docs/screenshots/overview.png)

## Features

**Editing**

- Open scripts, shaders (`.gdshader`, `.gdshaderinc`), `.json` and plain text
  files (`.cfg`, `.txt`, `.md`, …) from the FileSystem dock, and they open in
  the **Neovim** tab. `:w` saves, and Godot reloads the file.
- Unsaved buffers are written when you save a scene or run the project, and
  Godot asks about them when it closes, as with its own script editor.
- `:q` on the last window closes the file instead of Neovim, so Neovim keeps
  running for as long as the editor does. If it exits anyway, it restarts on
  the last file.
- Find in Files results open in Neovim at the match, and Replace in Files
  reloads the buffers of the files it changed, keeping unsaved edits.
- Smooth scrolling: each split is drawn on its own, and its text slides into
  place when it scrolls. Floating windows draw on top of the splits.

**Drag and drop**

- Drop a node from the Scene dock to insert `$Path/To/Node` (or `%Name`).
  Hold Ctrl (Cmd on macOS) to insert an `@onready var` for it instead.
- Drop a file from the FileSystem dock to insert `"res://path"`, or with
  Ctrl/Cmd, a `const Name = preload("res://path")`.
- Drop a property from the Inspector to insert `$Path/To/Node.property`, or
  with Ctrl/Cmd, the NodePath string `"Path/To/Node:property"` that animation
  tracks take.

**Language server**

- `.gd` buffers connect to the GDScript language server the editor runs:
  hover docs (including the engine class reference), go-to-definition,
  references, rename and completion.
- `:GodotFunc <name>` jumps to a function anywhere in the project, with name
  completion. Godot's language server has no project-wide symbol search.
- `:GodotErrors` checks every script in the project and lists the errors in
  the quickfix list (`:GodotErrors!` adds warnings). Godot's language server
  only reports errors for files you have open.

**Debugger**

- Breakpoints show as signs in the gutter and stay in sync with Godot's
  Breakpoints list, whichever side sets them. They turn grey while Skip
  Breakpoints is on.
- `F9`, `:GodotToggleBreakpoint` or a double-click on the gutter toggles one.
  Signs move with your edits, and Godot's breakpoints follow on `:w`.
- Double-clicking a breakpoint, error or stack frame in the debugger opens the
  file in Neovim at that line.
- While the debugger is stopped, an arrow marks the line it stopped at, and
  follows the stack frame you pick.

**Signals and overrides**

- Signs mark methods that a signal in the edited scene connects to, and
  methods that override a base class, in the colors of Godot's own icons.
- `:GodotConnections` lists the signals and the overridden method for the
  function under the cursor. A connection to a missing method shows as a
  warning.
- **Go to Method** in the Signals dock, or double-clicking a connection,
  opens the connected method in Neovim, even when unsaved edits moved it.
- Connecting a signal in the Node dock adds its method in Neovim, as Godot's
  script editor does, or jumps to it if the script already has it.

**Colors**

- A swatch before each `Color` literal, as in Godot's script editor.
  Clicking it, `:GodotColor` or `gC` opens Godot's color picker on the
  literal; picks rewrite it as `Color(r, g, b, a)`, a hex string, HSV,
  OKHSL, 8-bit or 0x hex, and one undo takes them back.
- Language server errors and warnings are underlined in the script editor's
  colors (Godot 4.8's underline colors, or the nearest ones before 4.8).

**Resource paths**

- An icon before each `preload` or `load` path: the file's FileSystem icon,
  or the image itself for textures. Double-clicking it or
  `:GodotOpenResource` opens the file: scenes in Godot, scripts in Neovim,
  anything else in the Inspector. `:GodotPickResource` picks another file
  of the same kind in Godot's Quick Open dialog and replaces the path,
  keeping `uid://` paths as UIDs.

**Running**

- Godot's run, pause and stop shortcuts keep working while you type, following
  your bindings in Editor Settings → Shortcuts.
- `:GodotRun`, `:GodotRunCurrent`, `:GodotRunScene`, `:GodotPause` and
  `:GodotStop` do the same from Neovim.
- `:GodotRunFile` runs a `@tool` `EditorScript`, as the script editor's
  File → Run does. Its `print()` output goes to the Output panel.

**Formatting**

- GDScript files are formatted on save with GDQuest's `gdscript-formatter` or
  gdtoolkit's `gdformat`, whichever is installed. Only changed lines are
  replaced, so breakpoints, marks and the cursor stay put, and one `u` undoes
  your change and the formatting together.
- `:GodotFormat` formats on demand.

**Colors**

- Neovim takes its colors from the script editor's theme and follows it when
  you change it. `:colorscheme godot` switches back after using another.
- vim2godot, a separate command-line tool in the same repository (prebuilt for
  Linux, macOS and Windows in each GitHub release), goes the other way: it
  turns any Vim or Neovim colorscheme into a Godot editor theme.

**Sessions**

- Open files, cursor positions, splits and tabs are saved when the editor
  closes and come back when the project reopens.

**Scene tabs**

- Each open scene gets its own Neovim tab page. Switching scenes in Godot
  switches tab pages, and switching tab pages in Neovim switches the scene.

**Editor profiles**

- Project → Tools → Create Neovim Editor Profiles makes copies of your editor
  feature profiles with the Script tab hidden, so Neovim is the only script
  editor, and offers to switch to one. Attach, Extend and Detach Script stay
  in the Scene dock with the Script tab hidden.

## Requirements

- **Godot 4.5 or newer.** The tests pass on 4.5.1, 4.6.1, 4.7.1, 4.7.2 and
  4.8-stable (4.8 needs 0.6.2 or newer). On 4.4
  the editor can be killed by `SIGPIPE` when Neovim stops, and 4.3 lacks
  APIs the plugin uses.
- **Neovim 0.10 or newer**, installed separately. 0.11+ is recommended for its
  default LSP mappings.
- **Optional:** `gdscript-formatter` or `gdformat` for format on save.
- **Platforms:** Linux is tested. macOS is in daily use. Windows should work
  but is untested; reports welcome.

## Installation

1. Install Neovim.
2. Download the asset, or `godot_nvim-<version>.zip` from the GitHub
   releases, and copy `addons/godot_nvim` into your project's `addons/`
   folder.
3. Enable **Neovim Script Editor** under Project → Project Settings →
   Plugins. A **Neovim** tab appears next to 2D / 3D / Script.
4. Optional: run Project → Tools → Create Neovim Editor Profiles to hide the
   Script tab. Godot otherwise keeps opening its own script editor alongside.

The plugin looks for `nvim` in `/opt/homebrew/bin`, `/usr/local/bin` and
`/usr/bin`, since apps started from the macOS Dock don't see your shell's
`PATH`. Neovim starts in the project folder and loads your usual config.

## Configuration

Editor Settings → `godot_nvim/` (some need Advanced Settings on):

| Setting | Default | What it does |
| --- | --- | --- |
| `nvim_path` | found automatically | The `nvim` binary |
| `nvim_args` | empty | Extra arguments for Neovim, such as `-u NONE` |
| `connect_lsp` | on | Attach Godot's GDScript language server to `.gd` buffers |
| `use_editor_colors` | on | Use the `godot` colorscheme built from the script editor's colors |
| `format_on_save` | on | Format `.gd` files when saving, if a formatter is installed |
| `formatter_command` | empty: `gdscript-formatter`, else `gdformat -` | The formatter command; reads stdin, prints the result |
| `restore_session` | on | Save the open files, cursors, splits and tabs on close and restore them on open |
| `link_scene_tabs` | on | Give each open scene its own Neovim tab page, and switch them together |
| `multigrid` | on | Draw each Neovim window on its own grid (needed for smooth scrolling); applies when Neovim restarts |
| `smooth_scroll` | on | Slide a split's text into place when it scrolls |
| `start_clean` | off | Start Neovim with `--clean`, without your config and plugins, to rule them out when something misbehaves |

From your Neovim config:

- If you already set up a `gdscript` LSP client, the plugin uses yours.
- Restyle the signs with the highlight groups `GodotBreakpoint`,
  `GodotBreakpointSkipped`, `GodotSignalSlot` and `GodotMethodOverride`, and
  change their glyphs with `vim.g.godot_nvim_slot_sign`,
  `vim.g.godot_nvim_override_sign` and `vim.g.godot_nvim_override_slot_sign`.
- `vim.b.godot_nvim_format = false` skips formatting for one buffer.
- Your own `F9` or `<2-LeftMouse>` mappings are left alone.

The language server's host and port come from Editor Settings →
`network/language_server/`. The run shortcuts follow Editor Settings →
Shortcuts.

## Architecture

The plugin starts `nvim --embed` with `OS.execute_with_pipe` and talks to it
over msgpack-RPC, written in GDScript with no native code. Neovim draws
through the `ext_multigrid` UI protocol, one grid per window, into a Control
on the editor's main screen, which sends keyboard, mouse and drop events
back. A Lua module loaded into Neovim handles the Neovim side: save and
buffer notifications, `:q`, sessions, signs, LSP setup and the commands. An
EditorDebuggerPlugin forwards the debugger's go-to-line and breakpoint
events.

| File | What it does |
| --- | --- |
| `msgpack.gd` | MessagePack encoder and streaming decoder |
| `nvim_rpc.gd` | Starts `nvim --embed`, msgpack-RPC requests and notifications |
| `nvim_grid.gd` | `ext_linegrid`/`ext_multigrid` screen state (each grid's cells and place, highlights, cursor, mode, scroll animation) |
| `nvim_view.gd` | Control that draws the grids and sends keyboard, mouse and drops to Neovim |
| `nvim_keys.gd` | Turns Godot key events into Neovim key notation |
| `drop_text.gd` | Builds the text for dropped nodes, files and Inspector properties |
| `godot_nvim.lua` | Neovim side: notifications, `:q` handling, sessions, drops, signs, LSP setup, commands |
| `theme_colors.gd` | Reads the script editor's colors for Neovim's `godot` colorscheme |
| `nvim/colors/godot.lua` | The `godot` colorscheme |
| `debugger_bridge.gd` | EditorDebuggerPlugin: forwards the debugger's go-to-line and breakpoint events |
| `editor_profiles.gd` | Makes the `-neovim` editor feature profiles |
| `plugin.gd` | EditorPlugin: the main-screen tab, opening files, settings, breakpoint, connection, override and color sync, run actions |

## Limitations

- Godot's breakpoint API lives in its own script editor, so the plugin keeps
  scripts with breakpoints open there in the background.
- Godot's own editors still load each file in the background: plain text
  files get a tab in the script editor, and shaders may open the shader
  editor panel. The engine does this before any plugin sees the file. Edit in
  Neovim only, or the copies can drift apart.
- The popup menu, cmdline and messages are drawn by Neovim as cells, not as
  Godot controls.
- Scenes and `.tres` resources still open in their usual editors.
- The session doesn't save options, mappings or windows on scratch buffers
  such as file trees, and deleted files don't come back.
- Godot's language server has no project-wide symbol search, which is why
  `:GodotFunc` exists; it only finds functions in `.gd` files under the
  project.
- Windows is untested.

# Tags

`Neovim` `vim` `Code Editor`

# Type

Addon (tools, assets, etc...)

# License

MIT

# Source Code URL

https://github.com/gdey/godotnvim/tree/main

# AI Usage Explanation

The code is generated by AI. It generated the GDScript and Lua bindings.

# Versions

- Version: 0.6.2
- Min. Godot Version: Godot 4.5.1
- Max. Godot Version: None
- Release Date: the time the `v0.6.2` tag's GitHub release was published
- Version Notes: Works on Godot 4.8 and starts again on Neovim 0.13+. The
  debugger's current line is marked in Neovim, connecting a signal adds its
  method in Neovim, and Find in Files opens results in Neovim. Godot 4.5.1+
  and Neovim 0.10+, unchanged.

# Images

From `docs/store/`. Each major feature gets its own screenshot, showing
only the Neovim tab (a `-neovim` editor profile).

- Thumbnail: `thumbnail-1920x1080.webp`. The upload form asks for a 16:9
  image (mandatory), WebP at 1920x1080 recommended, at least 1280x720 and at
  most 600 KB. The store's
  [guidelines](https://store.godotengine.org/guidelines/) also want it
  recognizable at small sizes, and reject ones dominated by text such as
  feature lists or slogans, so it carries only the icon, the name and the
  Neovim tab.
- Featured image: `featured-1920x1080.webp`
- Screenshots: `overview.webp`, `drag-and-drop.webp`, `lsp-hover.webp`,
  `function-search.webp`, `format-on-save.webp`, `editor-profiles.webp`,
  `inspector-drop.webp`, `run-file.webp`, `session-restore.webp`,
  `scene-tabs.webp`, `signals-go-to-method.webp`, `project-errors.webp`,
  `color-picker.webp`, `resource-icons.webp`, `debugger-current-line.webp`,
  `signal-method.webp`, `multigrid.webp`
