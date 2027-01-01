# Changelog

All notable changes to this plugin are listed here. Versions follow
[Semantic Versioning](https://semver.org/); the version lives in
`addons/godot_nvim/plugin.cfg`.

Each version starts with a summary of at most three sentences, then has
Added, Removed and Fixed sections, with a screenshot for each major feature.
The release workflow turns a version's section into its GitHub release notes.

## [Unreleased]

**Smooth scrolling.** Each Neovim split is now drawn on its own, so its text
slides into place when it scrolls, and floating windows draw on top.
Godot 4.5 or newer and Neovim 0.10 or newer, unchanged.

### Added

- Smooth scrolling: the view attaches with Neovim's `ext_multigrid`, placing
  each window's grid itself, and a split that scrolls (`<C-e>`, `<C-d>`, the
  wheel, a jump) slides into place. Other splits, the statusline and the
  winbar stay still; deleting or inserting lines doesn't animate. Floats,
  the completion menu and messages are grids of their own, drawn on top.
  Clicks, drags and drops go to the window under the mouse. Editor Settings
  `godot_nvim/smooth_scroll` turns the animation off, and
  `godot_nvim/multigrid` goes back to one grid.

  ![Two splits scrolling smoothly](docs/screenshots/smooth-scroll.gif)

## [0.6.2] - 2026-12-20

**Godot 4.8 and Neovim 0.13 support, and more of the script editor.** The
Neovim screen now works on Godot 4.8 (tested on 4.8-stable), and the plugin
starts again on Neovim 0.13+. An arrow marks the line the debugger stopped
at, connecting a signal adds its method in Neovim, and Find in Files results
open in Neovim. Godot 4.5 or newer and Neovim 0.10 or newer, unchanged.

### Fixed

- While the debugger is stopped, `▶` marks the line it stopped at, as in
  Godot's script editor. It follows the stack frame you pick, and goes away
  when the project continues or stops. Highlight group `GodotExecutingLine`,
  glyph `vim.g.godot_nvim_executing_sign`.

  ![Stopped at a breakpoint: an arrow on the line in Neovim](docs/screenshots/debugger-current-line.png)
- Connecting a signal in the Node dock adds its method to the script in
  Neovim, with the cursor in its body, or jumps to it if the script already
  has it. Before, Godot's hidden script editor wrote the method into the
  file on disk, behind Neovim's back, and the next `:w` in Neovim dropped it.

  ![Connecting the Start button's pressed signal adds its method in Neovim](docs/screenshots/signal-method.png)
- Language server errors and warnings are underlined in Godot 4.8's new
  error and warning underline colors. Older versions don't have these
  settings, so errors use the brace mismatch color and warnings use the
  warning comment marker color.

  ![An error and a warning underlined in Godot 4.8's colors](docs/screenshots/diagnostics.png)
- Find in Files results opened in Godot's hidden script editor; they now
  open in Neovim at the match. Replace in Files now reloads the Neovim
  buffers of the files it changed. Buffers with unsaved changes keep them,
  with a warning.

- **Godot 4.8:** the Neovim screen stayed empty, because moving it into its
  dock stopped Neovim, and opening a script showed Godot's Script screen
  instead of Neovim. Neovim also no longer starts in a window too small for
  its messages while the editor lays out, and turning the plugin off no
  longer leaks its dock.

  ![Neovim screen in Godot 4.8-stable](docs/screenshots/godot-4.8.png)
- Tests now run on Godot 4.8 in CI as well as 4.7.1.
- **Neovim 0.13+:** the plugin failed to start with `Invalid 'event':
  'BufModifiedSet'`, because Neovim removed that event. It now uses
  `OptionSet` on `'modified'` where `BufModifiedSet` is gone, and keeps
  `BufModifiedSet` on older Neovim ([#63](https://github.com/gdey/godotnvim/issues/63)).
- Tests now also run on Neovim nightly in CI, as an early warning that
  doesn't block a PR.

## [0.6.1] - 2026-12-08

**Saving a script no longer fails on Godot 4.5 and 4.6.** Every `:w` on a
`.gd` file raised an error there, which also kept moved breakpoints and
override marks from following the edit. Godot 4.5 or newer and Neovim 0.10 or newer, unchanged.

### Fixed

- Saving a script with `:w` no longer fails on Godot 4.5 and 4.6 with
  "Nonexistent function 'reload_open_files'". The error also skipped the
  rest of the save handling, so breakpoints moved by the edit and override
  marks didn't follow it. `ScriptEditor.reload_open_files()` only exists
  from Godot 4.7, so the plugin now calls it only there.

## [0.6.0] - 2026-11-17

**Neovim 0.10 or newer is now required** (Godot 4.5 or newer, unchanged).
**Attach Script** stays in the Scene dock when a `-neovim` editor profile
hides the Script screen, and `:w` no longer leaves Neovim without the
keyboard on Linux.

### Fixed

- **Attach Script** stays in the Scene dock with a `-neovim` editor profile.
  Hiding the Script screen made Godot hide Attach, Extend and Detach Script
  too; the plugin now adds the toolbar buttons and right-click menu items
  back, and opens new scripts in Neovim
  ([#43](https://github.com/gdey/godotnvim/issues/43)).

  ![Attach, Extend and Detach Script in the Scene dock with Default-neovim](docs/screenshots/scene-dock-scripts.png)
- Every page now gives the same requirement: Neovim 0.10 or newer, with 0.11+
  recommended. The README and website said 0.9 and the Asset Store page
  0.11; Neovim 0.9 has no inline virtual text, so the color swatches and
  resource icons don't show there. Pull requests now run the tests on Neovim
  0.10.0 and 0.11.4.
- `:w` could leave Neovim without the keyboard on Linux. Saving reloads
  the file in Godot's hidden script editor, whose text editor took the focus
  and turned on the window's input method (IME); the view took the focus
  back but left the IME on. The view now takes the focus back from any hidden
  control and turns the IME off again. Thanks to
  [@MagnuStaltus](https://github.com/MagnuStaltus) for reporting it and testing
  the fix ([#43](https://github.com/gdey/godotnvim/issues/43)).

## [0.5.0] - 2026-10-28

`Color` literals get a swatch that opens Godot's color picker, and resource
paths get their file's icon, which opens the file or picks another.
`:GodotErrors` lists script errors from the whole project, and the language
server now connects reliably when Godot starts.

### Added

- Icons for resource paths, like the color swatches. Before each `preload`,
  `load` or `ResourceLoader.load` path (`res://`, `uid://` or relative) sits
  the file's FileSystem icon, or the image itself for textures.
  Double-clicking it or `:GodotOpenResource` opens the file: a scene in
  Godot's 2D or 3D editor, a script in Neovim, anything else in the
  Inspector. `:GodotPickResource` picks another file of the same kind in
  Godot's Quick Open dialog and replaces the path. Both are also in
  Neovim's right-click menu.

  ![Icons and image previews before preload calls in Neovim](docs/screenshots/resource-icons.png)

- A color picker for `Color` literals, like the script editor's. A swatch in
  the color sits before each literal; clicking it, `:GodotColor` or `gC`
  opens Godot's color picker there, and each pick rewrites the literal in
  the form you choose (`Color(r, g, b, a)`, a hex string, HSV, OKHSL, 8-bit
  or 0x hex). One `u` undoes the picks.

  ![The color picker on a Color literal in Neovim](docs/screenshots/color-picker.png)

- `:GodotErrors` checks every script in the project with Godot's language
  server and, if any have errors, lists them in the quickfix list and opens
  it. `:GodotErrors!` lists warnings too. The language server only reports
  errors for open files, so before this you only saw errors in scripts you
  had opened.

  ![:GodotErrors lists errors from scripts that aren't open](docs/screenshots/project-errors.png)

- The Signals dock's **Go to Method** (right-click a connection) and
  double-clicking a connection open the connected method in Neovim, where
  they used to open Godot's script editor. The method is found in Neovim's
  buffer, so unsaved edits that moved it count.

  ![Go to Method jumps to the connected method in Neovim](docs/screenshots/signals-go-to-method.gif)

- `vim.g.godot_nvim` is set before your config loads, so it can tell the
  Neovim inside Godot apart, for example to turn off lazy.nvim's update list
  there.
- A project website, [gdey.github.io/godotnvim](https://gdey.github.io/godotnvim/),
  with the features, install steps, the README as documentation and this
  changelog.

### Fixed

- `:GodotRunScene` with an image or other imported file ran it as a scene
  instead of warning that it is not one.
- Starting Godot showed `Could not connect to 127.0.0.1:6005, reason:
  "ECONNREFUSED"` in Neovim, and `.gd` files opened at startup got no
  language server. Godot starts its language server only once the editor has
  loaded, after Neovim opens the session's files; the plugin now waits for
  the server before attaching, and `:GodotErrors` waits for it too.
- The addon is no longer exported with your game. Its scripts were included
  in every export, though nothing loaded them; an export plugin now skips
  everything under `addons/godot_nvim/` while the plugin is enabled.
- `:bwipeout` or `:bdelete` on a buffer that was the only window of a scene's
  tab page closed the tab page and switched Godot to another scene. The tab
  page now stays and shows the next buffer, as Neovim does with a single tab
  page.

## [0.4.0] - 2026-10-26

Each scene open in Godot now gets its own Neovim tab page, and switching
scenes on either side switches the other. A new `start_clean` setting runs
Neovim without your config, to rule it out when something misbehaves.

### Added

- Editor Settings → `godot_nvim/start_clean` (off by default) starts Neovim
  with `--clean`, without your config, plugins and ShaDa, to rule them out
  when something misbehaves. The plugin's own features, including the
  session and format on save, keep working. Changing it restarts Neovim,
  or waits for `:qa` if there are unsaved changes.

  ![Neovim started clean: the message says your config and plugins were skipped](docs/screenshots/start-clean.png)

- Each scene open in Godot gets its own Neovim tab page. Switching scenes in
  Godot shows that scene's tab page, and switching tab pages in Neovim
  switches Godot's scene. Opening a scene makes its tab page; closing it
  closes the tab page and keeps its buffers. Scripts opened from Godot open
  in the current scene's tab page. The links are saved with the session.
  Editor Settings → `godot_nvim/link_scene_tabs` turns it off.

  ![Switching scene tabs in Godot switches Neovim's tab page](docs/screenshots/scene-tabs.gif)

## [0.3.0] - 2026-10-25

Neovim now restores your open files, splits and tabs when the project
reopens, and Inspector properties can be dragged in as node paths.
`:GodotRunFile` runs an `EditorScript` from Neovim, and each release now
carries vim2godot, a tool that turns Vim colorschemes into Godot themes.

### Added

- `colorscheme/`: vim2godot, a Go tool that converts a Vim or Neovim
  colorscheme (any on vimcolorschemes.com) into a Godot editor theme, a `.tet`
  for the script editor plus an EditorScript for the interface colors. It is
  not part of the addon download. cendre is included as an example.

  ![cendre, converted from Vim, in the Godot script editor](docs/screenshots/colorscheme-cendre.png)

- Releases now also carry vim2godot prebuilt for Linux, macOS and Windows
  (amd64 and arm64) as `colorscheme-<version>-<os>-<arch>` archives, with the
  addon's version number, plus `SHA256SUMS.txt`. `vim2godot -version` prints
  the version.
- `:GodotRunFile [file]` runs a `@tool` script that extends `EditorScript`,
  as the script editor's File → Run does. Without a file it runs the current
  buffer, writing it first if it has unsaved changes. Files outside the
  project run after a confirmation.

  ![:GodotRunFile runs an EditorScript; its output shows in the Output panel](docs/screenshots/run-file.png)

- Dragging a property from the Inspector into Neovim inserts it with its
  node path, `$Path/To/Node.property`, or with Ctrl/Cmd held, the NodePath
  string `"Path/To/Node:property"`.

  ![Dropping the Score label's Text property inserts %Score.text, and with Ctrl, "../HUD/Score:text"](docs/screenshots/inspector-drop.gif)

- Open files, cursor positions, splits and tabs are saved when the editor
  closes (or Neovim quits) and restored when the project opens again. The
  session lives in `.godot/godot_nvim/session.vim`. Editor Settings →
  `godot_nvim/restore_session` turns it off.

  ![The Neovim tab after reopening the project: two splits and a second tab](docs/store/session-restore.webp)

### Fixed

- A file opened from Godot while Neovim was still starting lost its line:
  Godot now holds files back until Neovim has started.
- The plugin failed to load on Godot 4.5, which lacks
  `EditorSettings.get_shortcut()`. There, the run shortcuts that work while
  typing are taken from the editor's run bar.

## [0.2.0] - 2026-10-25

GDScript files are now formatted on save, and `:GodotFunc` jumps to any
function in the project by name. A new Tools menu entry makes editor
profiles that hide Godot's Script tab, so Neovim is the only script editor.

### Added

- `:GodotFunc <name>` opens a GDScript function by name from anywhere in the
  project, with name completion. Several matches, or partial ones, go to the
  quickfix list. Godot's language server has no workspace symbol search.

  ![:GodotFunc with name completion](docs/store/function-search.webp)

- Project → Tools → Create Neovim Editor Profiles: copies each editor feature
  profile to `<name>-neovim` with the Script screen hidden, and offers to
  switch to one. The README now recommends hiding the Script screen.

  ![The main screen tabs with no profile, and with Default-neovim](docs/screenshots/profiles-main-screens.png)

- GDScript formatting on save, on by default. It uses GDQuest's
  `gdscript-formatter` (including the copy its Godot add-on installs) or
  gdtoolkit's `gdformat`, whichever is found, and does nothing if neither is
  installed. Editor Settings → `godot_nvim/format_on_save` turns it off and
  `godot_nvim/formatter_command` picks another command. `:GodotFormat`
  formats on demand.

  ![A script before and after :w with format on save](docs/screenshots/format-on-save.png)

## [0.1.0] - 2026-10-25

The first release: Neovim embedded in the Godot editor as its script editor.
It keeps drag-and-drop, the GDScript language server, debugger breakpoints,
signal and override signs, the editor's colors and the run shortcuts.

### Added

- Neovim embedded in a main-screen tab through the UI protocol (ext_linegrid).
  GDScript, shaders and other text files open there instead of Godot's script
  editor.

  ![Neovim tab with breakpoint, override and signal signs in the editor's colors](docs/screenshots/overview.png)

- Drag-and-drop of scene nodes and files from the Scene and FileSystem docks.
  The inserted text matches Godot's script editor (`$Node`, `$"../Path"`,
  `%Unique`, `preload(...)`, `@onready var` with Ctrl/Cmd).

  ![Ctrl-dropping two nodes inserts @onready vars](docs/screenshots/drag-and-drop.png)

- The GDScript language server, connected automatically.

  ![Hover docs from Godot's language server](docs/screenshots/lsp-hover.png)

- Debugger breakpoints as signs. Toggle them with F9 or a double-click on the
  gutter. They sync both ways with Godot's debugger, follow its go-to-line,
  and grey out while Skip Breakpoints is on.
- Signs for methods connected to signals (`⇠`) and for overridden virtual or
  inherited methods (`↱`). `:GodotConnections` lists both for the method
  under the cursor.
- A `godot` colorscheme built from the editor's text editor colors, updated
  when the editor theme changes (setting `godot_nvim/use_editor_colors`).
- The editor's run shortcuts work inside Neovim (Run Project, Run Current
  Scene, Run Specific Scene, Pause, Stop), plus `:GodotRun`,
  `:GodotRunCurrent`, `:GodotRunScene`, `:GodotPause` and `:GodotStop`.
- `:w` saves without moving focus out of Neovim. `:q` closes the buffer
  instead of Neovim, and `:wq` saves then closes it.
- Asset Library packaging, and a release workflow that publishes the addon
  zip when a version tag is pushed.

[0.6.1]: https://github.com/gdey/godotnvim/releases/tag/v0.6.1
[0.6.0]: https://github.com/gdey/godotnvim/releases/tag/v0.6.0
[0.5.0]: https://github.com/gdey/godotnvim/releases/tag/v0.5.0
[0.4.0]: https://github.com/gdey/godotnvim/releases/tag/v0.4.0
[0.3.0]: https://github.com/gdey/godotnvim/releases/tag/v0.3.0
[0.2.0]: https://github.com/gdey/godotnvim/releases/tag/v0.2.0
[0.1.0]: https://github.com/gdey/godotnvim/releases/tag/v0.1.0
