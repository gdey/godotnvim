# Godot editor APIs that would replace our workarounds

godotnvim replaces Godot's script editor, and Godot doesn't expect a plugin to
do that. Some of what the plugin does goes through the editor's internals:
finding unexposed nodes by class name, pressing buttons, reading icons, or
opening scripts in the hidden script editor. This page lists each of those
workarounds, why it is there, and the API that would let us remove it.

Each item names its **Upstream** issue: the godot-proposals issue or Godot bug
that asks for the same thing, or **None yet** when nobody has asked. "Related"
links touch the same code or need, but don't ask for the same API. Links and
statuses were last checked on 2027-01-01, against Godot 4.8-stable and
4.9-dev1. See
[Getting movement upstream](#getting-movement-upstream) for how Godot takes
proposals, and [Keeping this page current](#keeping-this-page-current) for when
to re-check.

Godot doesn't accept AI-written proposals, issues or comments (see
[Getting movement upstream](#getting-movement-upstream)). The sections below
are research notes for a person to work from, not text to paste into a
proposal.

Each entry ends with **Security concerns** for both today's workaround and
the proposed API. Godot has no plugin sandbox: an enabled plugin, like the
Neovim it starts, already runs with the user's full rights. So the concerns
are mostly about content from an untrusted project (scene names, files in
`.godot/`) reaching code that runs, and about an API making a quiet takeover
easier, rather than about a plugin gaining rights it didn't have.

Godot source references are to `4.8-stable`. The internals we rely on are the
same from 4.5 to 4.8 unless a section says otherwise.

## What changed in January 2027

- **An open PR would give us item 10's file-open hook.**
  [godot#126529](https://github.com/godotengine/godot/pull/126529) "Add
  EditorFileOpenerPlugin to let plugins handle an open file request" (van800,
  opened 2026-12-15, milestone 4.x, no reviews yet) lets a plugin open files
  from the FileSystem dock and Output panel links before Godot does. It has a
  `context` argument, so the same API could later cover the script editor's
  other entry points (items 1, 2 and 17). This is the best chance for
  movement right now; see step 1 of [A plan](#a-plan).
- **Godot 4.9-dev1 solved none of the items.** Its editor API additions are
  `EditorInterface.get_class_icon()` and `get_object_icon()`. The 4.8 dock
  leak (item 15) is still unfixed there.
- **Corrected:** item 6's [godot#97257](https://github.com/godotengine/godot/pull/97257)
  was merged for 4.4; [proposals#3105](https://github.com/godotengine/godot-proposals/issues/3105)
  was reopened after it.
- No new workarounds in the addon since items 16 to 18.

## What changed since October 2026

- **Godot 4.8 solved none of the items.** Its editor API changes don't touch
  breakpoints, pausing, scene tabs, `EditorScript` or the script editor's
  hooks. Its big change is that main screens are now docks
  (`EditorDock.DOCK_SLOT_MAIN_SCREEN`, [godot#113051](https://github.com/godotengine/godot/pull/113051)),
  which broke our screen and added item 15.
- **Godot 4.7 solved part of item 9.** `ScriptEditor.reload_open_files()`
  closed [godot-proposals#13741](https://github.com/godotengine/godot-proposals/issues/13741).
  We use it from 4.7. The focus problem remains.
- **Item 7's PR was closed.** [godot#93274](https://github.com/godotengine/godot/pull/93274)
  ("Expose run() of EditorScript") was closed unmerged in August 2025, in
  favour of [godot#99318](https://github.com/godotengine/godot/pull/99318)
  (named EditorScripts in the command palette, merged for 4.5). Nothing open
  asks for `run()` now.
- **New items:** 13 (Attach Script vanishes with the Script screen off), 14
  (project-wide script errors), 15 (Godot 4.8's wrapper for old-style main
  screens), and 16 to 18 (signal methods, Find in Files and the debugger's
  current line, added on the godot-4.8 branch).
- **New upstream links:** [godot-proposals#6073](https://github.com/godotengine/godot-proposals/issues/6073)
  (global breakpoints) for item 3,
  [godot#59758](https://github.com/godotengine/godot/issues/59758) for item 13,
  [godot-proposals#12548](https://github.com/godotengine/godot-proposals/issues/12548)
  for item 14, and [godot#126050](https://github.com/godotengine/godot/issues/126050)
  for item 15. [godot-proposals#10271](https://github.com/godotengine/godot-proposals/issues/10271)
  was folded into [#909](https://github.com/godotengine/godot-proposals/issues/909).
- **4.8 may allow cleanups** that need no new API (not tried yet): see
  "Possible cleanup" in items 1, 13 and 15.

## Summary

| # | Workaround | Fragile because | Proposed API | Upstream |
| --- | --- | --- | --- | --- |
| 1 | Hide the Script screen with a feature profile, and follow Godot's script editor wherever it opens a script | Every new "open in script editor" path needs its own hook | `EditorPlugin._edit_script(script, line, column, method)` | Related only: [proposals#5759](https://github.com/godotengine/godot-proposals/issues/5759), [proposals#14924](https://github.com/godotengine/godot-proposals/issues/14924). A first step: [godot#126529](https://github.com/godotengine/godot/pull/126529) (file opens only). **None yet** for the script editor |
| 2 | Hook the Signals dock's tree and menus for Go to Method | Finds `ConnectionsDock` by class name, hard-codes a menu id | Covered by 1, or a `method_requested` signal | **None yet** |
| 3 | Set breakpoints by opening the script in the hidden script editor | Steals the main screen, needs a `CodeEdit` | `ScriptEditor.set_breakpoint()` and `breakpoint_toggled` | Close: [proposals#6073](https://github.com/godotengine/godot-proposals/issues/6073) (global breakpoints). **None yet** for a plugin API |
| 4 | Poll the breakpoint list every 0.5 s | Gutter clicks raise no signal | `breakpoint_toggled` (as in 3) | **None yet** |
| 5 | Read "Skip Breakpoints" off a button's icon | Matches a translated tooltip | `EditorDebuggerPlugin.is_skipping_breakpoints()` | **None yet** |
| 6 | Pause by pressing the run bar's button | Finds `EditorRunBar` by class name | `EditorInterface.set_playing_scene_paused()` | Related only: [proposals#3504](https://github.com/godotengine/godot-proposals/issues/3504). **None yet** for pause |
| 7 | Re-implement File → Run for `EditorScript` | Copies `EditorNode::run_editor_script` | `EditorScript.run()` | **None open.** [godot#93274](https://github.com/godotengine/godot/pull/93274) closed unmerged |
| 8 | Switch to an unsaved scene through the scene tab bar; poll for save-as and reordering | Finds `EditorSceneTabs` by class name | `EditorInterface.set_edited_scene()`, `scenes_changed` | Partial: [proposals#9619](https://github.com/godotengine/godot-proposals/issues/9619) (signal only) |
| 9 | Push saved text into loaded resources and re-grab focus | Script reload steals focus | `EditorInterface.reload_resource_from_disk()` | Reload: solved in 4.7 ([proposals#13741](https://github.com/godotengine/godot-proposals/issues/13741)). Focus: **None yet** |
| 10 | `_handles` checks the unexposed `TextFile` class; Godot's editors still load text files and shaders | Internal class name | Expose `TextFile`; a file-open hook | Open PR [godot#126529](https://github.com/godotengine/godot/pull/126529) (file-open hook, FileSystem dock and Output panel). **None yet** for exposing `TextFile` |
| 11 | Re-implement the script editor's drop text | Behaviour drifts with Godot | `ScriptEditor.get_drop_text()` | **None yet** |
| 12 | Re-implement the override and connection gutter lookups, and poll connections | Behaviour drifts with Godot | `ScriptEditor.get_method_markers()` and a change signal | **None yet** |
| 13 | Put Attach, Extend and Detach Script back in the Scene dock; poll the editor profile | Finds `SceneTreeDock`'s buttons by icon | Keep script attaching when only the Script screen is hidden; a `feature_profile_changed` signal | [godot#59758](https://github.com/godotengine/godot/issues/59758) |
| 14 | Open every project script in the language server to list errors | Slow, and depends on the LSP only checking open files | `GDScriptLanguage.validate()` or project-wide LSP diagnostics | [proposals#12548](https://github.com/godotengine/godot-proposals/issues/12548) |
| 15 | On 4.8, read Godot's `_dock` meta, survive a reparent, free the leaked dock | Relies on the 4.8 wrapper for old-style main screens | None needed: move to `EditorDock` main screens, or Godot fixes the wrapper | [godot#126050](https://github.com/godotengine/godot/issues/126050) (the leak) |
| 16 | Take over `script_add_function_request` by disconnecting Godot's handlers | Matches handler classes by name; copies `make_function` | Covered by 1, or a claimable `function_requested` | Related only: the external-editor issues in 2. **None yet** |
| 17 | Follow Find in Files results and Replace in Files into Neovim | Finds `FindInFilesContainer` by class name | Covered by 1, plus a `files_modified(paths)` signal | **None yet** |
| 18 | Mark the debugger's current line from `EditorDebuggerNode`'s signals | Finds `EditorDebuggerNode` by class name | `EditorDebuggerPlugin._set_execution(script, line)` | **None yet** |

Items 1 and 3 are the big ones. With a way to claim script editing, and a
breakpoint API that doesn't live in the script editor's tabs, most of the
rest becomes small.

---

## 1. Claiming script editing

**Where:** `plugin.gd` `_handles` / `_edit`, `_on_debugger_goto_line`,
`_driving_script_editor`; `editor_profiles.gd`; `debugger_bridge.gd`.

**What we do.** A main-screen plugin can say it handles `Script` resources,
and Godot then calls `_edit()`. But Godot's script editor still opens the
script too, and many editor features skip `_edit()` and call the script editor
directly: the Signals dock (see 2), the debugger's Errors, Stack Frames and
Breakpoints lists, and others. So:

- `editor_profiles.gd` writes `-neovim` editor feature profiles with the
  Script feature off, so the Script screen doesn't show, and the plugin offers
  to restart the editor into one. It edits the `.profile` JSON by hand.
- An `EditorDebuggerPlugin` (`debugger_bridge.gd`) hears
  `_goto_script_line` and moves Neovim's cursor after Godot has already
  opened the script in its own editor.
- `_driving_script_editor` guards against our own background use of the
  script editor (see 3) echoing back into Neovim.

**Why it's fragile.** Each new place in the editor that opens a script needs
its own hook, and the script editor keeps a second copy of every file open.

**Prior art in Godot.** Script languages can already do this:
`ScriptLanguage::overrides_external_editor()` and
`open_in_external_editor(script, line, column)` are how C# hands scripts to
Rider or VS Code, and `ScriptEditor::edit()` checks them first
(`editor/script/script_editor_plugin.cpp`). A plugin can't use that for
GDScript, because it doesn't own the language. The `text_editor/external/`
settings only launch a process.

**Proposed API.**

```gdscript
# EditorPlugin: return true to take the request; Godot's script editor then
# does nothing. method is set for "go to method" requests (line is -1).
func _edit_script(script: Script, line: int, column: int, method: StringName) -> bool
```

`ScriptEditor.edit()`, `script_goto_method()` and `focus_script_editor()`
would ask plugins before doing anything, the same way they ask the script
language now. A plugin that claims editing could also ask for the Script
screen to be hidden, which would replace the feature-profile step:

```gdscript
# EditorPlugin: hide this built-in main screen while the plugin is enabled.
func _get_replaced_main_screen() -> String  # e.g. "Script"
```

**Security concerns.**

- *Today:* the feature-profile step writes `.profile` files into the user's
  editor config folder. That folder is shared by every project, so a plugin
  enabled in one project changes the editor everywhere once the user picks
  the profile. We only add new `-neovim` files, never change existing ones,
  and the user has to choose the profile. The profile JSON we read is the
  user's own file; one we can't parse is skipped.
- *Proposed API:* `_edit_script` lets any enabled plugin take every script
  open, quietly. A malicious or buggy plugin could show text that isn't what's
  on disk, or send scripts somewhere else. Plugins already run with the
  editor's full rights, so this isn't a new capability, but it makes a
  takeover easier to miss. Godot should allow only one plugin to claim
  scripts, show which one it is (in Editor Settings or the Script screen's
  place), and give the user a way to turn it off. Built-in scripts (`::` in
  the path) should keep going to the internal editor. Hiding the Script
  screen through `_get_replaced_main_screen` should show up in Manage Editor
  Features, as a profile does today, so it can't be hidden silently.

**Upstream:** None yet asks for a plugin hook. The closest are
[godot-proposals#5759](https://github.com/godotengine/godot-proposals/issues/5759)
(open, 8 👍) and [godot-proposals#14924](https://github.com/godotengine/godot-proposals/issues/14924)
(open, 12 👍), which are about external programs, not plugins.

**Related upstream.**

- [godot-proposals#5759](https://github.com/godotengine/godot-proposals/issues/5759):
  use the embedded and an external editor at the same time (open).
- [godot-proposals#3659](https://github.com/godotengine/godot-proposals/issues/3659):
  a button to force a script into the internal editor.
- [godot-proposals#9806](https://github.com/godotengine/godot-proposals/issues/9806):
  let GDExtension classes provide source editing.
- [godot-proposals#2537](https://github.com/godotengine/godot-proposals/issues/2537):
  refactor the editor API for deep customizations.
- [godot-proposals#14924](https://github.com/godotengine/godot-proposals/issues/14924):
  one external editor configuration for all file types.
- [godot-proposals#8819](https://github.com/godotengine/godot-proposals/issues/8819)
  and [discussion #14541](https://github.com/godotengine/godot-proposals/discussions/14541):
  how `_make_visible`, `_edit` and `_handles` interact with the Script screen.
- [godot#65554](https://github.com/godotengine/godot/issues/65554),
  [godot#19838](https://github.com/godotengine/godot/issues/19838),
  [godot#84294](https://github.com/godotengine/godot/issues/84294): debugger
  lists not opening the external editor. External-editor users hit the same
  gaps we do.

**Possible cleanup today.** `EditorFeatureProfile` and
`EditorInterface.set_current_feature_profile()` are exposed in 4.5. Using them
instead of writing JSON, and switching profiles without a restart, may work.
Not yet tried.

**Possible cleanup on 4.8.** The script editor is now an `EditorDock`
(`EditorInterface.get_dock_by_name("Script")`). Closing that dock instead of
turning off the Script feature might hide the screen without the side effects
in item 13; a comment on [godot#59758](https://github.com/godotengine/godot/issues/59758)
suggests it. We don't know yet whether Godot reopens the dock when it opens a
script. Not yet tried.

## 2. Signals dock "Go to Method"

**Where:** `plugin.gd` `_hook_signals_dock` (added in
[#26](https://github.com/gdey/godotnvim/pull/26)).

**What we do.** `ConnectionsDock::_go_to_method` calls
`ScriptEditor::script_goto_method()` and `focus_script_editor()` directly, so
no plugin hears it. We find the dock with
`find_children("*", "ConnectionsDock")`, connect to its `Tree.item_activated`
and its `PopupMenu.id_pressed`, match the menu id against a hard-coded
`SLOT_MENU_GO_TO_METHOD` (1), read the connection off the tree item's
metadata, then switch the main screen back to Neovim after Godot has switched
to the Script screen.

**Why it's fragile.** It depends on the dock's class name, its child layout,
an enum value, and the shape of the tree item's metadata. Godot's script
editor still opens the method.

**Proposed API.** 1 covers it. Short of that, an editor-wide signal:

```gdscript
# EditorInterface (or ScriptEditor): emitted before the script editor opens
# a method for the Signals dock, the connect dialog, or "Go to Method".
signal method_requested(script: Script, method: StringName)
```

**Security concerns.**

- *Today:* we read the connection from tree-item metadata and only use the
  target's script path and method name. If a Godot change moved the menu id
  or the metadata, the worst case is opening the wrong method or nothing.
  The method name goes to Neovim as an RPC argument, not spliced into a Vim
  command.
- *Proposed API:* a read-only signal carrying a script and a method name.
  Low risk. Listeners should treat the method name as data, as we do.

**Upstream:** None yet.

**Related upstream.** Connecting a signal with an external editor has the same
root cause: the method stub is written through the script editor
([godot#36459](https://github.com/godotengine/godot/issues/36459),
[godot#39642](https://github.com/godotengine/godot/issues/39642),
[godot#91101](https://github.com/godotengine/godot/issues/91101),
[godot#43546](https://github.com/godotengine/godot/issues/43546)). No upstream
item asks for a Go to Method hook. A workaround for the FileSystem dock in
[godot-proposals#13867](https://github.com/godotengine/godot-proposals/issues/13867)
goes one step further and disconnects Godot's own handler from the dock's
tree. We don't do that yet.

## 3. Setting breakpoints

**Where:** `plugin.gd` `_set_breakpoint`, `_godot_breakpoints`,
`_on_file_saved`.

**What we do.** Godot keeps breakpoints in the gutters of the script editor's
open tabs (`DocumentEditorContainer::get_breakpoints`), and
`ScriptEditor.get_breakpoints()` only lists open scripts. To set one from
Neovim we call `EditorInterface.edit_script()` to open the script in the
hidden script editor, take its `CodeEdit` from `get_current_editor()`, call
`set_line_as_breakpoint()`, then switch the main screen back to Neovim. The
README lists the side effect under Known gaps: scripts with breakpoints stay
open in the background.

`EditorDebuggerSession.set_breakpoint()` exists, but it only tells a running
session and the Breakpoints list. It needs a session, and the script editor's
list, which new runs start from, doesn't change.

**Proposed API.**

```gdscript
# ScriptEditor: the editor's breakpoint list, independent of open tabs.
func set_breakpoint(path: String, line: int, enabled: bool) -> void
func get_breakpoints_for(path: String) -> PackedInt32Array
signal breakpoint_toggled(path: String, line: int, enabled: bool)
```

**Security concerns.**

- *Today:* breakpoint requests come from Neovim. `_set_breakpoint` only
  accepts `res://` paths ending in `.gd`, so Neovim (or a Neovim plugin)
  can't make the editor open arbitrary files this way. Opening the script in
  the background script editor loads it the same way clicking it would.
- *Proposed API:* `set_breakpoint(path, ...)` should only accept scripts
  inside the project and fail on anything else. A breakpoint pauses the
  running game and shows its locals in the debugger; that's the point, and
  it stays within the user's own game. Breakpoints can already be set over
  the Debug Adapter Protocol, which listens on a local port, so the new API
  shouldn't add a way to reach it from the network that DAP doesn't already
  have.

**Upstream:** None yet asks for a plugin API. Closest:
[godot-proposals#6073](https://github.com/godotengine/godot-proposals/issues/6073)
"Make breakpoints/bookmarks global, move to bottom tab and provide a disable
option" (open, 12 👍, no PR). A project-wide breakpoint list is the model
change this API needs, so a proposal for the API should build on it.

**Related upstream.**
[godot#89039](https://github.com/godotengine/godot/issues/89039) (closed as a
duplicate of [godot#83614](https://github.com/godotengine/godot/issues/83614)):
breakpoints set over DAP failed for scripts not open in the editor, the same
coupling. [godot#100516](https://github.com/godotengine/godot/pull/100516)
(conditional and disabled breakpoints, still open) and
[godot-proposals#909](https://github.com/godotengine/godot-proposals/issues/909)
(conditional breakpoints, open, 39 👍; it absorbed
[#10271](https://github.com/godotengine/godot-proposals/issues/10271))
would extend the breakpoint model; an API here should leave room for them.
[godot-proposals#8777](https://github.com/godotengine/godot-proposals/issues/8777)
(debugger tooling for GDExtension) was closed in June 2024.

## 4. Watching for breakpoint changes

**Where:** `plugin.gd` `_bp_timer` (0.5 s) → `_sync_breakpoints`.

**What we do.** Clicking Godot's gutter raises nothing a plugin can hear.
`EditorDebuggerNode` emits `breakpoint_toggled`, but that class isn't exposed,
and `EditorDebuggerPlugin` only gets `_breakpoint_set_in_tree` and
`_breakpoints_cleared_in_tree` for the Breakpoints list. So we poll.

**Proposed API.** `ScriptEditor.breakpoint_toggled` from 3, or a virtual on
`EditorDebuggerPlugin`:

```gdscript
func _breakpoint_toggled(path: String, line: int, enabled: bool) -> void
```

**Security concerns.**

- *Today:* none beyond correctness. The poll is cheap and reads the
  editor's own list.
- *Proposed API:* none. A notification carrying a path and line.

**Upstream:** None yet.

## 5. Reading "Skip Breakpoints"

**Where:** `plugin.gd` `_is_skipping_breakpoints`, `_find_skip_buttons`.

**What we do.** We find each `ScriptEditorDebugger` by class name, pick the
`Button` whose tooltip is "Skip Breakpoints", and compare its icon with
`DebugSkipBreakpointsOn`. With several sessions we use the visible one, as
`EditorDebuggerNode::is_skip_breakpoints()` does.

**Why it's fragile.** The tooltip is translated, so this fails in other
editor languages, and it depends on the icon name.

**Proposed API.**

```gdscript
# EditorDebuggerPlugin, or EditorDebuggerSession per session.
func is_skipping_breakpoints() -> bool
func set_skipping_breakpoints(skip: bool) -> void
signal skip_breakpoints_changed(skip: bool)
```

**Security concerns.**

- *Today:* this is a correctness risk rather than a security one, but it
  can mislead. When the tooltip is translated, or the icon changes, we
  report "not skipping" while Godot is skipping, so the user may trust a
  breakpoint that won't stop.
- *Proposed API:* a setter lets a plugin turn breakpoints off. The toggle
  button already shows the state, so the user can see it; keep it that way.

**Upstream:** None yet.

**Related upstream.** The toggle came from
[godot#30982](https://github.com/godotengine/godot/pull/30982).

## 6. Pausing the running project

**Where:** `plugin.gd` `_run` (`"pause"`), `_run_bar_buttons`,
`_find_shortcut_button`.

**What we do.** `EditorInterface` can play and stop but not pause. We find the
run bar's pause button by its `editor/pause_running_project` shortcut, or on
4.5, by its `Pause` icon inside the `EditorRunBar` node, and press it. 4.5
also lacks `EditorSettings.get_shortcut()`, so the shortcuts that work while
typing come from the run bar's buttons too.

**Proposed API.**

```gdscript
# EditorInterface
func set_playing_scene_paused(paused: bool) -> void
func is_playing_scene_paused() -> bool
```

**Security concerns.**

- *Today:* we press a button we found by shortcut or icon. If the 4.5 icon
  fallback ever matched the wrong button, we'd press that one instead; we do
  check it isn't disabled. It only acts on the user's own running game.
- *Proposed API:* low risk. Pausing the user's own game from a plugin.

**Upstream:** None yet asks for a pause API.

**Related upstream.**
[godot-proposals#3105](https://github.com/godotengine/godot-proposals/issues/3105)
(pause and frame stepping shortcut; open, 40 👍; reopened after
[godot#97257](https://github.com/godotengine/godot/pull/97257) was merged
for 4.4),
[godot-proposals#11875](https://github.com/godotengine/godot-proposals/issues/11875)
(pause shortcut from the running game; PR
[godot#103411](https://github.com/godotengine/godot/pull/103411) open),
[discussion #13794](https://github.com/godotengine/godot-proposals/discussions/13794)
(syncing the run bar and embedded game pause),
[godot-proposals#3504](https://github.com/godotengine/godot-proposals/issues/3504)
(`scene_started` and `scene_stopped` signals; PR
[godot#103056](https://github.com/godotengine/godot/pull/103056) open). A
pause API would fit beside those signals, so a proposal could reference it.

**Cleanup available now.** Raising the minimum to 4.6 would drop the icon and
run-bar fallbacks; only the button press would remain.

## 7. Running an EditorScript

**Where:** `plugin.gd` `run_editor_script` (`:GodotRunFile`).

**What we do.** `EditorNode::run_editor_script` isn't exposed, so we copy it:
reload the script from disk, check it is a `@tool` `EditorScript`, create it
and call `_run()`.

**Proposed API.** `EditorScript.run()`, or
`EditorInterface.run_editor_script(path)`.

**Security concerns.** This is the item with real exposure.

- *Today:* `:GodotRunFile` runs code with the editor's full rights: it can
  read and write any file the user can, and run programs. Anything that can
  send commands to the embedded Neovim can trigger it: Neovim plugins, and
  any program that can reach Neovim's socket if the user's `nvim_args` add
  `--listen`. Those already run code as the user, so this doesn't raise
  privileges, but it is a new way to run code *inside the editor*. We check
  the script is `@tool` and extends `EditorScript`, and we reload it from
  disk so what runs is what's on disk. Files outside the project need a
  confirmation, on the Neovim side. A Neovim plugin could skip that prompt
  by sending the run notification itself, but that gains it nothing: it can
  already write a script inside the project and run that with no prompt, or
  just run its own code. So the prompt guards against mistakes, not against
  Neovim plugins, and moving it into Godot wouldn't change that.
- *Proposed API:* `EditorScript.run()` adds no new capability: plugins can
  already create the script and call `_run()`. Godot's version should keep
  the `@tool` check and guard against recursion (godot#93274 adds a
  stack-overflow guard). An `EditorInterface.run_editor_script(path)` form
  should refuse paths outside the project unless the caller asks for them
  explicitly.

**Upstream:** None open.
[godot#93274](https://github.com/godotengine/godot/pull/93274) "Expose run()
method of EditorScript" (KoBeWi) was closed unmerged in August 2025, because
[godot#99318](https://github.com/godotengine/godot/pull/99318) (named
EditorScripts in the command palette, merged for 4.5) covered the use case
its author had. In that PR's discussion, KoBeWi noted that calling `_run()`
by hand already works, so `run()` mostly adds a recursion guard. That makes
this a hard sell on its own; it is the lowest priority here.
`EditorScript` in 4.8 still only has `_run`.

**Related upstream.**
[godot-proposals#8923](https://github.com/godotengine/godot-proposals/issues/8923)
(run an EditorScript from the menu bar) and
[godot-proposals#14772](https://github.com/godotengine/godot-proposals/issues/14772)
(run a single script without a scene), both open.

## 8. Scene tabs

**Where:** `plugin.gd` `_show_scene`, `_scene_tab_bar`, `_sync_scenes`,
`_bp_timer`.

**What we do.** Switching Godot to a saved scene works with
`EditorInterface.open_scene_from_path()`. A new scene that hasn't been saved
has no path, so we find the `TabBar` inside the `EditorSceneTabs` node and set
`current_tab`. Saving a scene under a new path and reordering tabs raise no
signal that ties the change to the scene, so we poll
`get_open_scene_roots()` on the 0.5 s timer and track roots by instance id.

**Proposed API.**

```gdscript
# EditorInterface
func set_edited_scene(root: Node) -> void  # or by index into get_open_scene_roots()
# EditorPlugin: open scenes were added, removed, reordered or renamed.
signal scenes_changed
signal scene_path_changed(scene_root: Node, old_path: String, new_path: String)
```

**Security concerns.**

- *Today:* scene keys from Neovim are only matched against scenes Godot has
  open; unknown ones are dropped, so Neovim can't make Godot open a scene
  that way. A separate concern the scene links live next to: the Neovim
  session is `res://.godot/godot_nvim/session.vim`, and Neovim *runs* it on
  start (`:source`). Someone who hands over a project with a crafted
  `.godot/` folder can run Vim commands, and through them shell commands,
  when the user opens it. This doesn't add a way in: the addon lives in the
  project's own `addons/` folder, so whoever ships the `.godot/` folder also
  ships the plugin code and any `@tool` scripts, which Godot runs on open.
  An untrusted project is unsafe to open either way. `.godot/` is normally
  kept out of version control, so a cloned project doesn't bring a session.
  Keeping the session in the user's data folder instead would only matter
  if Godot gains a way to open a project without running its code.
- *Proposed API:* `set_edited_scene(root)` only takes scenes that are
  already open. Low risk.

**Upstream:** Partial.
[godot-proposals#9619](https://github.com/godotengine/godot-proposals/issues/9619)
(a signal before a scene change; open, 10 👍; its author also had to reach
into editor internals) covers the signal side. None yet for
`set_edited_scene`.

**Related upstream.**
[godot-proposals#3215](https://github.com/godotengine/godot-proposals/issues/3215)
(tabs control 2D, 3D and scripts),
[godot-proposals#6880](https://github.com/godotengine/godot-proposals/issues/6880)
(`set_state` order around scene changes).

## 9. Reloading after Neovim saves

**Where:** `plugin.gd` `_on_file_saved`, `_keep_focus`.

**What we do.** After `:w` we call `update_file()`, then put the new text into
the cached resource ourselves (`source_code` and `reload(true)` for scripts,
`code` for shaders, `parse()` for JSON) and, on 4.7 and later, call
`ScriptEditor.reload_open_files()`. Reloading hands keyboard focus to the
hidden script editor, so we grab it back on the next frame. On Linux that also
turned on the window's input method, so since 0.6.0 we take focus back from
any hidden control and turn the IME off again (`nvim_view.gd`).

**Proposed API.**

```gdscript
# EditorInterface: reload a file-backed resource that changed on disk, in
# place, and refresh any editor showing it, without moving focus.
func reload_resource_from_disk(path: String) -> Error
```

**Security concerns.**

- *Today:* reloading a `@tool` script runs its new code in the editor right
  away, so every `:w` runs whatever was saved, including text a formatter
  wrote. That matches Godot's own behaviour when it notices a change. We
  only reload `res://` paths.
- *Proposed API:* `reload_resource_from_disk(path)` should be limited to
  project files, and its docs should say that reloading a tool script runs
  it.

**Upstream:** The reload half is done:
[godot-proposals#13741](https://github.com/godotengine/godot-proposals/issues/13741)
"Add a way to update the script editor for external changes" was closed as
completed in October 2026 by `ScriptEditor.reload_open_files()` in 4.7
([godot#116187](https://github.com/godotengine/godot/pull/116187)). A comment
there notes that other resource editors (shaders, text) still don't refresh.
The focus half has **None yet**: nothing asks that a hidden script editor not
take focus on reload. Once 4.7 is our minimum, `reload_resource_from_disk`
shrinks to "reload without stealing focus".

**Related upstream.**
[godot#89645](https://github.com/godotengine/godot/issues/89645) (the script
editor overwriting externally edited scripts).

## 10. Text files and shaders

**Where:** `plugin.gd` `_TEXT_CLASSES`, `_handles`; README Known gaps.

**What we do.** Plain text files opened from the FileSystem dock are the
internal `TextFile` class, which scripts can't name, so `_handles` uses
`is_class("TextFile")`. And Godot's own editors load the file before any plugin
sees it: text files get a tab in the script editor, and shaders may open the
shader panel.

**Proposed API.** Expose `TextFile`, and give plugins a say before the
FileSystem dock opens a file:

```gdscript
# EditorPlugin: return true to open the file yourself.
func _open_file(path: String) -> bool
```

**Security concerns.**

- *Today:* `_handles` only takes file-backed resources. The data risk is
  that two editors hold the same file and can overwrite each other's
  changes. That's integrity, not security.
- *Proposed API:* an `_open_file` hook lets a plugin catch every file the
  user opens. Plugins that send files to an outside program should start it
  with an argument list (`OS.create_process(path, args)`), never a shell
  string, so a file name can't become a command. Godot could show which
  plugin handled a file, as with 1.

**Upstream:** For the file-open hook, the open PR
[godot#126529](https://github.com/godotengine/godot/pull/126529) (van800,
2026-12-15, milestone 4.x, no reviews yet) adds almost exactly the proposed
API, as a separate class:

```gdscript
# EditorFileOpenerPlugin, registered with EditorPlugin.add_file_opener_plugin()
func _handles(path: String, context: OpenContext) -> bool
func _open_file(path: String, line: int, column: int, context: OpenContext) -> bool
# OPEN_CONTEXT_FILESYSTEM, OPEN_CONTEXT_LOG (Output panel links)
```

It only covers the FileSystem dock and the Output panel, so the script
editor still opens scripts from everywhere else (item 1). The `context` enum
is where more entry points could go: the debugger, the Signals dock, Find in
Files and `ScriptEditor.edit()`. It implements
[godot-proposals#14924](https://github.com/godotengine/godot-proposals/issues/14924)
(one external editor setting for all file types; open, 12 👍), which absorbed
[godot-proposals#13867](https://github.com/godotengine/godot-proposals/issues/13867)
"Add an API for overriding Open file from the FileSystem dock behavior"
(closed May 2026). It is about external programs, so a plugin hook would need
saying there. None yet for exposing `TextFile`.

**Related upstream.**
[godot-proposals#14438](https://github.com/godotengine/godot-proposals/issues/14438)
(TextFile in Quick Open),
[godot-proposals#13731](https://github.com/godotengine/godot-proposals/issues/13731)
(get the text file being edited), both open.

## 11. Drop text

**Where:** `drop_text.gd`, `plugin.gd` `_build_drop`.

**What we do.** Dropping nodes, files and Inspector properties on a `Control`
works, but the text Godot's script editor would insert (`$Path`, `%Unique`,
`@onready var name: Type = $Path`, `preload(...)`, `"Path:property"`) is
built inside `ScriptTextEditor::drop_data_fw`. We rebuild it, including the
quoting rules and the `add_type_hints` setting, and it can drift as Godot
changes the format.

**Proposed API.**

```gdscript
# ScriptEditor, or the ScriptLanguage so C# gets C# text: the text the script
# editor would insert for this drag data, in this script.
func get_drop_text(data: Variant, script: Script, modifier: bool) -> String
```

**Security concerns.**

- *Today:* we turn node names, file paths and property names into code. A
  scene from someone else can have node names with quotes, backslashes or
  newlines. `drop_text.gd` quotes and escapes them (`c_escape`,
  `identifier()`, quoting non-identifier paths), so a name can't break out
  of the string and become code. The text goes to Neovim as an RPC argument
  and is inserted as text, not run as a Vim command. Any change to the
  escaping needs a test with hostile names.
- *Proposed API:* better, because the escaping lives in one place, in
  Godot, and is tested with the script editor. Callers must insert the
  result as text and never evaluate it.

**Upstream:** None yet.

**Related upstream.** Ideas that would change the text we copy:
[godot-proposals#4482](https://github.com/godotengine/godot-proposals/issues/4482)
(Ctrl-drop makes `@onready` vars, implemented),
[godot-proposals#9966](https://github.com/godotengine/godot-proposals/issues/9966)
(a cast option),
[godot-proposals#12394](https://github.com/godotengine/godot-proposals/issues/12394)
(drop as `@export`),
[godot-proposals#12900](https://github.com/godotengine/godot-proposals/issues/12900)
(drop a node to connect its signal),
[godot#91295](https://github.com/godotengine/godot/issues/91295) (C# files get
GDScript text, which this API would fix too; open, fix
[godot#91297](https://github.com/godotengine/godot/pull/91297) open).

## 12. Override and connection markers

**Where:** `plugin.gd` `overridable_methods`, `_connections_for`,
`_script_has_method`, `_bp_timer` → `_sync_connections`.

**What we do.** Godot's script editor marks methods that override a base
class and methods that signals connect to. We copy its lookups: walk base
scripts and `ClassDB` for overrides, and walk the edited scene for nodes
using the script and their persistent incoming connections, skipping deleted
nodes kept for undo. Connections made in the Signals dock raise nothing, so
we poll.

**Proposed API.**

```gdscript
# ScriptEditor: what the gutter shows, per method.
func get_method_markers(script: Script) -> Dictionary  # method -> {overrides, connections}
# EditorPlugin: a connection in the edited scene was made or removed.
signal scene_connections_changed
```

**Security concerns.**

- *Today:* we send method, signal and node names from the edited scene to
  Neovim as RPC arguments; the Lua side places signs with them and doesn't
  build Vim commands from them. A crafted scene can't run commands this way.
- *Proposed API:* read-only. Low risk.

**Upstream:** None yet.

## 13. Attach Script with the Script screen off

**Where:** `script_actions.gd` (added in 0.6.0 for
[#43](https://github.com/gdey/godotnvim/issues/43)).

**What we do.** Turning off the Script feature in an editor profile (item 1)
also makes `SceneTreeDock` hide Attach, Extend and Detach Script: the toolbar
buttons, the right-click items and their shortcuts. So we put them back. We
find the Scene dock with `find_children("*", "SceneTreeDock")`, find Godot's
hidden buttons by comparing their icons with `ScriptCreate`, `ScriptExtend`
and `ScriptRemove`, copy their shortcuts and add our own buttons beside them.
The right-click items come from an `EditorContextMenuPlugin`. We rebuild
Godot's rules for which action applies, open
`EditorPlugin.get_script_create_dialog()` ourselves and do the undo/redo
steps it would. Godot reads the current profile at startup and on "Make
Current" without a signal, so we read the profile file and poll it every
second.

**Why it's fragile.** It depends on the dock's class name, its icons, and
Godot's attach rules, which we copy. The profile poll reads a private editor
setting (`_default_feature_profile`).

**Proposed API.** Two separate fixes:

- Hiding the Script screen shouldn't turn off attaching scripts. Either split
  `FEATURE_SCRIPT` into "Script screen" and "Script actions", or keep the
  Scene dock's script actions when a plugin claims script editing (item 1).
- A signal when the current feature profile changes:

```gdscript
# EditorInterface
signal feature_profile_changed(profile: String)
```

**Security concerns.**

- *Today:* we only add buttons and menu items that do what Godot's own do,
  through the same dialog and undo/redo. The profile file we read is the
  user's own. A wrong icon match would put our buttons in the wrong place,
  not run anything.
- *Proposed API:* none. A read-only signal, and a change to what the profile
  hides.

**Upstream:** [godot#59758](https://github.com/godotengine/godot/issues/59758)
"Disabling the Script tab in editor features breaks script features such as
external editor integration" (open, 13 👍, no milestone; two duplicates
closed into it). It describes the same loss of attach and detach. A comment
from August 2026 suggests closing the Script dock on 4.8 instead (see item 1's
"Possible cleanup on 4.8"). None yet for the profile signal.

## 14. Listing the project's script errors

**Where:** `godot_nvim.lua` `check_project` (`:GodotErrors`, added in 0.5.0).

**What we do.** Godot's language server only reports diagnostics for files a
client has open. To list every script error in the project, we send
`didOpen` for each project script Neovim doesn't already have, wait for a
reply so Godot has checked them all, then close them again.

**Why it's fragile.** It is slow on big projects and depends on how the
language server orders its replies. It needs the language server, so it
doesn't work if the user turned it off.

**Proposed API.** Either the LSP's pull diagnostics
(`workspace/diagnostic`), or a script-side check the plugin could run:

```gdscript
# GDScriptLanguage, or Script: the errors and warnings Godot would show.
static func validate(source: String, path: String) -> Dictionary  # {errors, warnings}
```

**Security concerns.**

- *Today:* we only open files under `res://` that end in `.gd`, and only ask
  the language server, which already reads them. Checking a script parses it
  but doesn't run it.
- *Proposed API:* the same. `validate` must not run the script or its
  `@tool` code.

**Upstream:** [godot-proposals#12548](https://github.com/godotengine/godot-proposals/issues/12548)
"Expose `GDScriptLanguage::validate()` to GDScript to get script diagnostics"
(open, 1 👍, no PR). None yet for workspace diagnostics in the language
server.

## 15. Godot 4.8's wrapper for old-style main screens

**Where:** `plugin.gd` `_main_dock`, `_make_visible`, `_exit_tree`;
`nvim_view.gd` `_exit_tree` (the `godot-4.8` branch).

**What we do.** Godot 4.8 turned main screens into docks
([godot#113051](https://github.com/godotengine/godot/pull/113051)). For
plugins that still use `_has_main_screen()` and add their control to
`get_editor_main_screen()`, a compatibility wrapper
(`LegacyMainScreenContainer` in `editor/editor_main_screen.cpp`) makes an
`EditorDock`, stores it on the plugin as the `_dock` meta, and moves our
control into it on the next frame. That move takes the view out of the tree,
which used to stop Neovim, so the view now waits a frame before deciding it
was removed. We read `_dock` to know we're on 4.8 and to show our screen.
When the plugin is turned off, Godot removes the dock but doesn't free it, so
we free it ourselves. And `_make_visible` is now only called when Godot hands
us a file, so we bring our screen to the front then.

**Why it's fragile.** `_dock` is an internal meta, and the wrapper is
deprecated: it will go away.

**Proposed API.** None needed. 4.8 already has the replacement:
`EditorPlugin.add_dock()` with an `EditorDock` whose `default_slot` is
`DOCK_SLOT_MAIN_SCREEN`. Moving to it removes this item, but it only exists
from 4.8, so we'd either keep both paths or raise the minimum Godot version to
4.8. The leak is Godot's bug.

**Security concerns.**

- *Today:* none. We free a dock Godot made for our own plugin, and only once
  it's out of the tree.
- *Proposed API:* none.

**Upstream:** [godot#126050](https://github.com/godotengine/godot/issues/126050)
"Legacy main-screen editor plugin leaks an EditorDock on shutdown" (open,
filed 2026-12-03 by someone else, milestone 4.9). KoBeWi agreed the wrapper
should free the dock; the reporter has a local patch. No fix PR yet, and
still not fixed in 4.9-dev1. None yet for the view
leaving the tree during the move, which is probably by design.

**Possible cleanup on 4.8.** Use a native main-screen `EditorDock` when
`EditorDock.DOCK_SLOT_MAIN_SCREEN` exists, and the legacy path before. Also
on 4.8: `EditorInterface.set_main_screen_editor()` is deprecated in favour of
`get_dock_by_name(...).make_visible()`, and
`EditorContextMenuPlugin._popup_menu` (item 13) in favour of
`_get_menu_options`.

## 16. Adding a signal's method

**Where:** `plugin.gd` `_hook_add_function`, `make_function`.

**What we do.** Connecting a signal in the Node dock emits EditorNode's
`script_add_function_request`. Godot's script editor (`ScriptEditor`, or
`DocumentEditorContainer` from 4.8) answers by adding the method to its own
copy of the script and saving the file; the language server
(`GDScriptWorkspace`) sends the same method to its client as a workspace
edit. With Neovim editing the file, the first writes under Neovim's buffer,
and the next `:w` drops the method. We disconnect those handlers by class
name, add the method in Neovim ourselves with a copy of
`GDScriptLanguage::make_function`, and call Godot's handlers for built-in
scripts and other languages. The handlers are reconnected when the plugin
is turned off.

**Why it's fragile.** It depends on the handlers' class names, and the
method text can drift from Godot's.

**Proposed API.** 1 covers it, if a claimed script also claims this request.
Short of that, let a plugin take the request, and expose the language's
template:

```gdscript
# EditorPlugin: return true to add the method yourself.
func _add_script_function(script: Script, function: StringName, args: PackedStringArray) -> bool
# ScriptLanguage (exposed): the method text the script editor would add.
func make_function(class_name: String, function: String, args: PackedStringArray) -> String
```

**Security concerns.**

- *Today:* the method and argument names come from the edited scene and go
  to Neovim as RPC arguments, inserted as buffer text; no Vim command is
  built from them.
- *Proposed API:* the same data, through a hook only enabled plugins get.
  Low risk.

**Upstream:** None yet.

**Related upstream.** The external-editor issues in 2.

## 17. Find and Replace in Files

**Where:** `plugin.gd` `_hook_find_in_files`.

**What we do.** Clicking a Find in Files result calls
`ScriptEditor::_on_find_in_files_result_selected`, which opens the file in
the script editor directly. Replace in Files writes the files on disk and
reloads only the script editor's tabs. We find the results panel by class
name (`FindInFilesContainer` on 4.7 and 4.8, `FindInFilesPanel` on 4.5),
follow `result_selected` into Neovim, and on `files_modified` reload the
Neovim buffers that have no unsaved changes. 4.7 and 4.8 don't say which
files changed, so every buffer is checked.

**Why it's fragile.** Internal class names that already changed once, and
signal arguments that changed between 4.5 and 4.7.

**Proposed API.** 1 covers opening results. For replacing, a signal with the
changed paths:

```gdscript
# EditorInterface: Godot changed these files on disk itself.
signal files_modified(paths: PackedStringArray)
```

**Security concerns.**

- *Today:* paths and positions come from Godot's own search results. Reload
  only rereads files Neovim already has open.
- *Proposed API:* read-only. Low risk.

**Upstream:** None yet.

## 18. The debugger's current line

**Where:** `plugin.gd` `_hook_debugger_node`.

**What we do.** `EditorDebuggerNode` tells the script editor where the
debugger stopped with its `set_execution(script, line)` and
`clear_execution(script)` signals. `EditorDebuggerPlugin` gets
`_goto_script_line` but nothing that says "this is the current line", nor
when it stops being one. We find `EditorDebuggerNode` by class name and
connect to both signals (the same from 4.5 to 4.8).

**Why it's fragile.** An internal class and its signals.

**Proposed API.**

```gdscript
# EditorDebuggerPlugin: the debugger stopped at, or left, a line.
func _set_execution(script: Script, line: int) -> void
func _clear_execution(script: Script) -> void
```

**Security concerns.**

- *Today:* read-only; a script path and a line number go to Neovim as RPC
  arguments.
- *Proposed API:* read-only. Low risk.

**Upstream:** None yet.

---

## Getting movement upstream

This is how Godot says it takes ideas, from the
[godot-proposals README](https://github.com/godotengine/godot-proposals/blob/master/README.md),
its [proposal template](https://github.com/godotengine/godot-proposals/blob/master/.github/ISSUE_TEMPLATE/feature_proposal.yml)
and the [contributing docs](https://github.com/godotengine/godot-contributing-docs)
(`development/contribution_rules.rst`, `feedback/ideas.rst`,
`development/workflows/areas.rst`), read on 2026-12-10.

### The rules that matter for us

- **Features go to godot-proposals, bugs to godotengine/godot.** Items 13 and
  15 are bugs (and already filed). Everything else is a proposal.
- **No AI-written text.** Godot's
  [AI policy](https://github.com/godotengine/godot-contributing-docs/blob/main/development/contribution_rules.rst#ai-assisted-contributions)
  bans AI-generated text in "all interactions on GitHub, RocketChat, and in
  official Godot communities", AI agents opening PRs, and AI-authored
  "substantial" code (more than about 15 lines). The proposals README says
  the same and closes AI-written proposals. So a proposal must be written by
  you. This page can be your notes; don't paste from it.
- **No features from new contributors without permission.** Someone with 3
  or fewer merged PRs in godotengine/godot needs a maintainer's go-ahead
  before opening a feature PR. You have none yet, so the route is "proposal
  first, ask before coding".
- **One proposal per issue**, specific enough to implement without guessing.
  The template has two required fields, *Problem or limitation* (with the
  workarounds you tried and related proposals) and *Proposed improvement*
  (the design decisions, with code), and a required box saying the proposal
  is "highly specific and actionable". Vague ones are closed; unformed ideas
  go to Discussions instead.
- **Search first.** Duplicates are closed. Where a proposal exists, support
  it (👍, and a comment with a new use case) instead of filing another, or
  file a new one that links it if our solution differs.

### What maintainers weigh

The README lists: community support over time; whether it could be an addon
instead (less likely to be accepted); whether it helps most users; whether it
can be done robustly; whether it removes a real limitation; how contained the
change is; and whether the workaround is easy. Proposals that save a few lines
rarely get in.

That favours our asks: each one exists because the workaround is not a few
lines, and none can be an addon, because the addon is what's blocked. The
weak spots are "helps most users" (few people replace the script editor) and
item 7 (the workaround is easy). Framing helps: external-editor users (VS Code,
Rider, Neovim over LSP) hit items 1 to 5 too, and the debugger issues linked
under item 1 show it.

### Who to talk to

From `areas.rst`: the **Editor** team (label `topic:plugin`, chat `#editor`)
owns items 1, 2, 6 to 10 and 13 to 15; maintainers include KoBeWi, Calinou
and kitbdev. **Script Editor** and **Debugger** (chat `#gui`; Paulb23,
kitbdev; Faless, vnen) own items 3 to 5, 11 and 12. **GDScript** (`#gdscript`;
vnen, adamscott, HolonProduction) owns item 14. The chat is
[chat.godotengine.org](https://chat.godotengine.org); the docs suggest
talking an idea through there before writing a proposal. A proposal is
"accepted" when it is added to a triage project and marked *Up for grabs*;
most simple ones are just implemented without that.

### A plan

1. **Review or support [godot#126529](https://github.com/godotengine/godot/pull/126529) now.**
   It is new, has no reviews, and is labelled `topic:plugin`. A comment from
   a real plugin that would use it (in your own words) helps it get
   reviewed. It's also the natural place to ask whether its `context` enum
   could grow to cover scripts the script editor opens itself, which is
   most of item 1. Testing it with the plugin and reporting back counts as
   a review.
2. **Pick two.** Items 1 (claim script editing) and 3 (breakpoint API)
   remove the most code. Item 3 can build on
   [#6073](https://github.com/godotengine/godot-proposals/issues/6073);
   item 1 is new.
3. **Ask in `#editor` first**, in your own words: describe the plugin and the
   workaround, and ask whether a hook like `_edit_script` would be welcome
   and where it should live. This tells us if the shape is wrong before
   anyone writes a proposal.
4. **Write the proposal yourself** from the problem, workaround and design in
   that item, linking the plugin as the use case and the related issues.
5. **Support the ones that exist**: a 👍 and a use-case comment on
   [#6073](https://github.com/godotengine/godot-proposals/issues/6073),
   [#59758](https://github.com/godotengine/godot/issues/59758),
   [#12548](https://github.com/godotengine/godot-proposals/issues/12548) and
   [#9619](https://github.com/godotengine/godot-proposals/issues/9619); a
   "can reproduce" on [#126050](https://github.com/godotengine/godot/issues/126050).
6. **Build trust with small fixes** (bugs, docs) to get past the 3-PR mark,
   then offer to implement an accepted proposal yourself. Your
   [fork](https://github.com/gdey/godot) is ready for that, but Godot's AI
   rules mean the code has to be yours, not mine.

## Keeping this page current

Re-check this page when a Godot stable or beta comes out, and when the plugin
adds a workaround:

- Diff `doc/classes/Editor*.xml` and `Script*.xml` between the last checked
  tag and the new one, and look for each item's proposed API.
- Open every **Upstream** link and update its status. Search godot-proposals
  and godotengine/godot for each item marked **None yet**.
- Grep the addon for new `find_children`, `is_class`, `get_meta`, `has_method`
  and tooltip or icon matches, and add an item for each new one.
- Update the "last checked" date at the top and the "What changed" section.
