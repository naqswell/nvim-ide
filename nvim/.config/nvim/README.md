# User guide

For prerequisites, installation, dependencies, updates, and restoring backups, see the [project README](../../../README.md).
Launch a project with `nvim /path/to/project`.

## Desktop layout

The left activity bar contains Files, Search, Changes, Inbox, Terminal, Usage, and More. Review lives in the file/Changes bar and in More, not as a duplicate rail entry.
Explorer sits beside it, file tabs sit above the editor, and the terminal docks below the editor.
Drag panel borders to resize them.

[Bufferline](https://github.com/akinsho/bufferline.nvim) provides file tabs. The editor uses the terminal's background, text, and 16 ANSI colors.
Selection and buttons use inverse colors and text styles. Changing the terminal palette also changes the running editor.

## Files, search, and editing

| Action | Behavior |
| --- | --- |
| Click a folder | Expand or collapse it |
| Click a file in Explorer | Open a temporary preview marked `◦` in its tab |
| Double-click a file or its tab | Pin the preview so another selection does not replace it |
| Edit or save a preview | Pin it |
| Click editor text | Place the cursor and enter Insert mode |
| Drag over text | Select it |
| Click a file tab | Switch to that file |
| Click a tab's `×` | Close the file, with a prompt for unsaved changes |
| Right-click a file or folder | Open its context menu |
| Right-click editor text or a tab | Open the relevant actions |

The selected Explorer row stays highlighted when focus moves to the editor.
Explorer ignores horizontal mouse/trackpad scrolling. Vertical scrolling remains enabled.

The Explorer header has Find, New file, and Refresh controls. Its context menu includes New file, New folder, Rename, Copy, Cut, Paste, Delete, and Refresh, using Neo-tree's file operations.

Find searches file names; Search searches file contents. Both include hidden files, exclude `.git`, and respect `.gitignore`.
Desktop Find supports previewing a selection, opening it with Enter, and pinning it with a double click.
On a phone, tapping a result opens it directly.

Find and Search share an upper-right framed Close / × control for the whole picker, including its input, results, and preview.
Other popups also have framed close buttons. Clicking outside dismisses them.
On mobile, the first outside tap only dismisses the popup; desktop clicks can continue to the panel underneath.
Dismissing a file dialog cancels the operation.

Unmodified buffers reload after changes on disk. Modified buffers retain conflict checks when an external tool edits the same file.

## Phone and small-window layout

Auto selects Mobile when the terminal is narrower than 100 columns or shorter than 22 rows.
It returns to Desktop at 112 columns or more and 26 rows or more.
The different thresholds prevent repeated switching near the boundary. An open search or dialog delays the return to Desktop until it closes.

The layout uses terminal dimensions, so it adapts to different phones, rotation, zoom, and keyboard-driven resizing. While a menu is open, Left/Right move focus between the menu, toolbar, tabs, bottom navigation and status without closing it; Up/Down move through the focused menu, and Enter activates the focused control. In the toolbar, tabs and bottom navigation, Left/Right move between their controls and Up/Down switch interface elements.
It does not identify a phone model. A short desktop terminal can also trigger Mobile.

In Mobile, one main panel takes the full width:

- Files opens a tree with large three-row file cards. Tapping a file returns to the editor.
- Search opens without a side-by-side preview.
- Terminal uses the same main area and keeps its shell process when you switch away.
- Git reviews use a single diff buffer with file names.

Closing the current file opened from Files returns to that directory, selection, and scroll position.
Cancelling a close with unsaved changes keeps the editor open. Closing a background tab does not change the active panel.

File tabs are three rows tall with a separate close target up to six columns wide.
Below 11 terminal rows, tabs use two rows. Paging arrows move through tabs, duplicate names include a parent folder, and shortened labels keep the extension.
`●` marks unsaved changes. Closing an unsaved file requires confirmation.

### Actions and navigation

Files and, when changes are available, browser review are the first actions in the top toolbar.
Editor and Up live in a separate bottom navigation bar above the status line:

- Editor stays on the left in Terminal and Git reviews and returns to the editor. Very narrow windows label it Code.
- Files has no separate Editor button. Tap Files again to return. When the toolbar is hidden, a single Files toggle appears in the bottom bar; More → General → Files also works.
- Up appears beside it in Files and opens/selects the parent directory.
- The navigation bar is hidden in the editor.
- It remains visible in low windows where there is room for its three-row buttons.
- In an extremely short window, navigation falls back to the menus.

On low screens, Files and Terminal hide their tabs and top action toolbar.
Git reviews keep their Branch and browser review actions available even in a low window.
The editor can also collapse its action toolbar to leave room for content.
More stays reachable from the file-tab area or status line. More → General → Show toolbar temporarily restores the editor's toolbar; typing hides it again.

Files starts in the current file's directory, or the session's working directory for an empty editor.
If the working directory is `/`, it uses the user's home directory.
The browsed directory, expanded folders, selection, and scroll position are preserved within the project.
Project root in the File section explicitly returns to the repository root.

File scrolling moves whole three-row cards and keeps the selected card fully visible.
The remaining space can show the current directory path. Use j/k or arrow keys to move between cards.
Desktop Explorer keeps ordinary single-row entries.

### More

More has File and General sections; File is selected initially.

In the editor, File starts with Save, Copy full path, and Copy relative path, followed by reopening a closed file, Save as, New file, and Close file.
Image/PDF files show viewing actions instead of an editable-file Save action.

In Files, path copying comes first, followed by file creation, rename, delete, and refresh.
File Copy/Cut/Paste operations have their own Clipboard submenu.

General contains Files, Find, Search, Terminal, Changes, Compare branches, Browser review, Git actions, Layout, and Usage.
Navigation is kept out of these action lists when the dedicated navigation bar is available.
Nested-menu Back appears at the left of the popup header; Next shows the page number.
Menu items and header controls are clickable across their full frames.

### Switching layout

Click the status-line Layout control to choose Auto, Mobile, or Desktop directly.
Narrow windows abbreviate the label to something like `[ Auto:M ]`.

You can also use:

```sh
NVIM_UI=mobile nvim .
NVIM_UI=desktop nvim .
```

Inside Neovim, use `:UIMode auto`, `:UIMode mobile`, or `:UIMode desktop`.
Cmd-Shift-M or `<leader>ul` opens the layout chooser.
The command affects the current process; the environment variable sets the startup preference.

Switching Desktop / Mobile preserves the selected panel, file, and view position.
Changes retains the comparison, selected history commit, file-list width, cursor, scrolling, and fold settings.
Inline restores its selected file and view as well.

Automated checks exercise terminal grids and Neovim mouse events.
Physical touch, selection, and Rex keyboard behavior still require verification on the device.

## Copying file paths

Use Path in the Files toolbar, the first path-copy actions in More → File, or the desktop Explorer context menu.
`<leader>yp` copies the full path; `<leader>yr` copies the path relative to the project.

Paths outside the project can include `../`.
The value is written to the system clipboard and the regular register.
Inside Rex or SSH, the configuration also sends OSC 52 for the viewing terminal's clipboard.
Clipboard permissions and OSC 52 support depend on the client.

## Changes and branch comparison

Changes opens working-tree changes. Use **Scope → Last Turn / Unpushed / Uncommitted / Working / Staged / Branch / Commits** to switch comparisons within Changes. Entries ending in **· editor** open in Neovim; entries ending in **· web** open stock Plannotator. The browser action is named **Review · web**. On phones, the same list is under **More → Review scope**; More → General groups navigation, Review, Notes and tools instead of repeating each scope.
Git versions are read-only; editing the working file is a separate action.

From Neovim:

- `:Changes` or `Space g d` opens the working diff.
- `:ReviewScope` or the Scope control opens the comparison list.
- `:LastTurn` opens the latest captured agent turn.
- `:ReviewUnpushed` / `:ReviewUncommitted` open the corresponding browser review directly.
- `:Review` opens browser review for the current Changes scope.
- `:BrowserReviewResult` shows the last Plannotator output if a review exits unexpectedly.

| Control | Action |
| --- | --- |
| Click a file in the Changes tree | Open its diff |
| Click a folder | Expand or collapse it |
| Branch | Choose a different branch with the mouse |
| Columns | Put the two versions side by side |
| Stack | Put one version above the other |
| Inline | Show removed and added lines in one view |
| Edit file | Open the selected working-tree file in the editor |
| Back on desktop | Leave the review and return to the editor |
| Editor in mobile navigation | Return to the editor |

A double click does not toggle a folder twice.
Thin lines separate files in the native tree; Inline underlines its list rows.

Tree indentation adapts to visible depth and panel width.
It uses two spaces per level when there is room, and one when the tree becomes too deeply indented.
The step is uniform across the tree and recalculates after resizing or folding.
Folder arrows use ordinary `▸` / `▾` characters.

Drag the right edge of the Changes list to see longer paths.
The width survives Columns / Stack / Inline and Desktop / Mobile changes.
The activity bar stays at the far left after Diffview rebuilds its windows.

To compare branches, use **Changes → Scope → Branch** (mobile: **More → Review scope → Branch**) or desktop More → Compare branches.
Choose a local or remote branch. The comparison uses that branch's tip and the current HEAD; uncommitted and unsaved edits are excluded.
It does not check out a branch or change working files.

Desktop has a file list and two diff sides; Mobile shows one diff with file names.
The default desktop arrangement follows the available width.
An explicit Columns / Stack choice survives resizing until Neovim exits.
Empty or still-loading diffs do not offer unsafe layout switches.

Inline selects a file with one click. Switching back to Columns / Stack retains that selection.
Its close button exits the Inline view.

In **Changes → Scope → Commits**, select a commit to see its changed files and diff. The list follows the current HEAD history, with Older/Newer commits for additional pages; selecting a commit never checks it out. Initial commits compare against the empty tree; merge commits compare against their first parent. **Review** opens that exact comparison in Plannotator.

Desktop More → File history remains available for history limited to the current file.
Tab / Shift-Tab and More → Prev file / Next file move between review entries.
Other Git actions include Preview hunk, Stage hunk, and Blame line.

Keyboard shortcuts include `Space g d` for Changes, `Space g s` for Staged, `Space g h` for history, `Space g p` for a hunk, and `[c` / `]c` for previous / next change.

The project root comes from the working file and its directory.
Viewing an unrelated temporary file does not replace the saved project root.
Use `:cd /path/to/repository` to select a project when starting from a file outside Git.

## Browser review: Plannotator

Select the optional provider during setup: `--browser-review none|plannotator`. Plannotator requires the independent Tessera Review command (`pln`). The primary desktop action is **Review** in the file/Changes bar; **Inbox** stays in the activity bar and opens the worktree discussion. On the phone, Inbox moves to More so the first row stays readable: 24 columns show **Review**, **Drafts N**, **More**; 32/40 columns add **Files**.

Save files, choose the intended comparison, then press **Review**. On an ordinary file, Review opens the explicit **Review scope** list instead of guessing a range or opening Plannotator immediately. `Last Turn · editor` is first, then `Unpushed · web` (local commits plus staged, unstaged and untracked work not on upstream from `merge-base HEAD @{upstream}` or `@{push}`), `Uncommitted · web`, and the native `Working · editor`, `Staged · editor`, `Branch · editor` and `Commits · editor` ranges. Inside an explicit Changes range, Review opens Plannotator for that exact range. An explicit comparison selected in Changes is never overridden. If Unpushed has no upstream, Last Turn has no captured turn, or another range is empty, Review opens a sheet explaining why and offering one relevant next action plus Close. If the remembered agent is disconnected, Review opens **Assigned agent not connected** with **Inspect only** and **Cancel** instead of launching a failing `pln`. Working remains the narrower native unstaged comparison including untracked files. Staged, base-to-HEAD and the last HEAD commit also use native Git-backed modes. No branch name is assumed, and capture does not change Git state. Repeated clicks on an active comparison are refused. Close it before opening another capture; survival after editor closure is not certified.

On first Review, choose an explicitly connected agent in the large-target picker or Inspect only. `:ReviewAgent` changes the worktree assignment; `pln agent` is the terminal equivalent. Each intended agent must already be connected through its native integration. A normal terminal works; `!nvim` does not create a binding.

Use the usual native **Send Feedback** button. Global/file/line notes go to the selected session through the final-result adapter and native Inbox. Threads is not required. Arbitrary history keeps its exact static patch and can use the same delivery. Native Approve notifies the recipient; Dismiss/empty feedback send nothing. Without an assignment final output stays local. Acceptance is shown in Neovim; `:BrowserReviewResult` retains the output and any retry receipt. Native Inbox handles subsequent delivery; acceptance is not proof of a fix.

Native browser settings apply. Use Tessera Review's optional Rex handler to open on the viewing client. See the root installation guide for independent/combined setup, configuration and removal.

## Editor notes

Editor notes work in ordinary files and both sides of a Changes diff, including deleted lines, branch comparisons and selected commits. Save the file first. Select a line or range and press **Add note** (`:ReviewNote`, `Space n c`) or use the Add note control in the Changes/desktop bar. The form shows the file, line range and original code excerpt. **Send note** saves and opens the confirmation for exactly that comment; **Save draft** stores it locally and sends nothing.

**Drafts N** (`:ReviewNotes`, `Space n n`, More → Drafts) opens the send sheet with the saved selection for this worktree and shows `Drafts 0` when empty, so it is not confused with **Add note**. A newly saved draft starts included; toggling `[x]`/`[ ]` persists the choice. The sheet always shows the exact recipient (`host · session prefix`) and `N of M included`; `[x]`/`[ ]` includes or excludes a draft, and **Edit drafts** handles text, removal and selection with **Save changes** (no Send). **Send N notes** is the only delivery action; `Space n S` / `:ReviewSend` opens the same sheet with the previously selected drafts. The recipient is always the explicit worktree assignment. Without an assignment the sheet offers **Assign agent…** and no Send. If the assigned session cannot be verified, the sheet warns and requires **Send anyway**; **Reassign…** opens the picker. After a save, a persistent `Draft saved · Send all N` bar remains visible; **Drafts N** opens the same sheet.

The phone form uses the full width and keeps **Cancel**, **Save draft** and **Send note** in a top strip so the software keyboard cannot hide them. Drafts and Send use the existing three-row action cards; no keyboard is required. If delivery is unconfirmed, a pending card offers **Retry**, which reuses the same native receipt and idempotency key, or **Discard…**, which returns the drafts unselected. Saving never sends, drafts survive Neovim closure, and the original anchor is never moved silently. Plannotator drafts remain separate.

Editor notes require Tessera Review (`pln`) but not browser review or a running browser. Last Turn iteration capture is separate and is not implied by these controls.

## Last Turn

Connect one supported harness adapter explicitly; the hooks are not installed by
the editor installer. Codex uses `adapters/codex/hooks.json` from Tessera
Review. OpenCode uses `adapters/opencode/tessera-last-turn.js` in its local
plugin directory. The adapter captures only when the hook/session id exactly
matches this worktree's Tessera assignment.

**Changes → Last Turn** opens the current or latest iteration. While it runs,
the patch refreshes and keeps the cursor/view position; completion freezes the
result. **Files** jumps to a changed file's patch section; **Note** drafts an
editor note against the saved patch lines (the iteration is retained); **History**
lists retained iterations. A following iteration appears as **New changes** and does
not replace the open review. On the phone the patch uses the full-width Changes
area and large More/toolbar controls. If no turn exists, Last Turn explains
whether this worktree has no assignment or whether the latest hook came from a
different session. `pln agent --bind HOST SESSION` assigns an exact OpenCode
session without the native connected-session list; feedback delivery still
depends on that host being a supported Inbox recipient.

Snapshots use a throwaway Git index and are stored as self-contained patches
outside the repository. The real index, HEAD, branch, refs and worktree files
are not changed, and no commit is created. States are Running, Completed,
Stopping, Interrupted, Failed and Incomplete. `boundary: unverified` means the
selected harness sequence has not been certified for every path; it does not
imply exactly-once processing or immutable Git protection. See [Last Turn](https://github.com/naqswell/tessera-review/blob/main/docs/last-turn.md).

## Images, PDF, and Markdown

Open files through Explorer or Find.
[Snacks.image](https://github.com/folke/snacks.nvim/blob/main/docs/image.md) displays images and PDF pages in ordinary file tabs.
PDF header arrows move between pages. The image stays within the content area, leaving tabs and controls visible.
Close it with the file tab's close button. Mobile Files restores its tree when the image was opened from there;
other opening paths retain the regular file-tab behavior.

Opening More, search, or a dialog hides graphics until the popup closes.
Switching to Files or Terminal removes the graphics until the image tab is shown again.

[render-markdown](https://github.com/MeanderingProgrammer/render-markdown.nvim) formats Markdown in the editor.
The MD preview header button switches between rendered formatting and source.
Text remains editable, and markup is visible on the cursor line.
An image link can show an inline preview.

Image display requires Kitty Graphics Protocol support. The configuration uses regular image placements to retain the terminal's ANSI palette.
Without compatible graphics support, Markdown text still works and image viewing reports the limitation.

PDF viewing renders pages as images, without text selection or document search.
Check image dependencies and `:checkhealth snacks` if rendering fails.
The installer builds `markdown` and `markdown_inline` parsers. After plugin changes, run `:TSUpdate markdown markdown_inline`.

## Terminal

Terminal opens or hides the integrated shell while keeping its process alive.
On desktop it docks below the editor; on mobile it occupies the main area.
Terminal buffers do not appear as file tabs.

Click the terminal to type. Double Escape leaves terminal input mode.
Cmd-V pastes the clipboard where key forwarding is configured; Ctrl-C interrupts the foreground command.
On mobile, More provides Paste and Ctrl-C. Pasting does not execute text until you press Enter.

## Mouse and trackpad scrolling

Vertical mouse-wheel movement uses a one-line step and horizontal scrolling uses two columns.
Mobile Files scrolls one complete card at a time and ignores horizontal gestures.

Neovim's `smoothscroll` is enabled for wrapped lines.
This reduces the scroll step; it does not animate trackpad input.

## Usage reports

The Usage activity opens [ccusage.nvim](https://github.com/S1M0N38/ccusage.nvim) reports.
Codex usage shows the last seven days through the CLI. Claude usage uses the plugin's current-block data.
Node.js and the ccusage CLI are installed by the full setup.

Reports load asynchronously and show errors in their own window.
Close them using the close button, q, Escape, or Cmd-W.
`:CCUsage` and `:checkhealth ccusage` are available directly.

The report uses your own data and does not give an exact remaining subscription balance.

## macOS shortcuts in Rex

The optional Rex configuration forwards these keys while the foreground program is `nvim`.
Other programs retain Rex's normal actions. System quit/hide/minimize and window-management keys remain with macOS / Rex.

| Shortcut | Action |
| --- | --- |
| Cmd-C, Ctrl-C with a selection | Copy to the system clipboard |
| Cmd-X / Cmd-V / Cmd-A | Cut / paste / select the whole file |
| Cmd-S / Cmd-Shift-S | Save / Save as |
| Cmd-Z / Cmd-Shift-Z | Undo / redo |
| Cmd-P / Cmd-O | Find and open a project file |
| Cmd-F | Search in the current file; press Enter to search |
| Cmd-G / Cmd-Shift-G | Next / previous match |
| Cmd-Shift-F | Search project contents |
| Cmd-B | Toggle Explorer |
| Cmd-N / Cmd-T | New file |
| Cmd-W | Close the file with an unsaved-change check |
| Cmd-Shift-T | Reopen a closed file |
| Cmd-[ / Cmd-] | Previous / next open file |
| Cmd-Left / Cmd-Right | Start / end of line |
| Cmd-Up / Cmd-Down | Start / end of file |
| Option-Left / Option-Right | Move by word |
| Shift with the movement keys above | Select text |
| Option-Backspace / Cmd-Backspace | Delete a word / delete to start of line in Insert mode |

Standard Vim commands remain available. `i` enters Insert mode; Escape returns to Normal mode.
Ctrl-C without a selection retains its cancel behavior and interrupts commands in the terminal.
Other terminal apps need their own key-forwarding configuration for macOS shortcuts.

## Development and verification

See [AGENTS.md](../../../AGENTS.md) for running checks against the correct installed or isolated configuration.
Tests create temporary projects and exercise real Neovim UI mouse events.
The installer check uses temporary XDG directories and substituted package-manager commands.

The original research notes are available in Russian: [community setups](community-setups.md), [mobile layout](mobile-layout.md), and [mobile-ready solutions](mobile-ready-solutions.md).
