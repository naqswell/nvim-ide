# Tessera Neovim

A mouse-friendly Neovim setup for macOS with a VS Code / IntelliJ IDEA-inspired layout.
The same configuration adapts to desktop windows and phone terminals.

## Features

- A labeled activity bar, file tabs, project search, context menus, and a persistent terminal.
- An Explorer with file previews, path copying, file operations, and a visible selection. Closing a file opened from mobile Files returns to its place in the tree.
- Git reviews with single-click files and folders, branch comparison, file history, and Columns / Stack / Inline views.
- Adaptive tree indentation and a mouse-resizable Changes panel. Review state survives layout changes.
- An optional browser review button: enable Plannotator. It follows the current working, staged, branch, or history comparison and hides when empty.
- Large phone controls and file cards, with Up in Files and Editor in Terminal / Changes kept in a separate fixed navigation bar.
- Image and PDF tabs, rendered Markdown, and the terminal's ANSI color palette.
- Codex and Claude usage reports using your own account data.

See the [user guide](nvim/.config/nvim/README.md) for controls and feature limitations.

## Requirements

The installer supports **macOS**. It handles Homebrew prefixes on Apple Silicon and Intel; automated checks have been run on Apple Silicon with Neovim 0.12.7. Linux and Windows installation are not currently covered.

Before installing, you need:

- [Homebrew](https://brew.sh).
- Xcode Command Line Tools, including Git and a C compiler. Run `xcode-select --install` if needed and finish the system installation.
- Internet access to download packages, plugins, and Markdown parsers.
- A terminal with mouse support. Image and PDF display additionally require Kitty Graphics Protocol support.

Rex and AI accounts are optional integrations. Nerd Fonts are not required.

## Installation

```sh
git clone https://github.com/naqswell/tessera-nvim.git "$HOME/tessera-nvim"
cd "$HOME/tessera-nvim"
bash scripts/setup-nvim
```

When the installer reports success, restart Neovim and open a project:

```sh
nvim /path/to/project
```

Keep the checkout in place. The installed configuration links to its files through GNU Stow.

### What the installer changes

Tessera Neovim is an independent editor module. Browser review and Rex are selected separately; neither requires installing an agent harness. The bundled editor currently includes media and usage-report dependencies; these are not separate installation profiles yet.

- Installs missing Homebrew packages from [Brewfile.nvim](Brewfile.nvim). Homebrew may also upgrade packages when the bundle needs updating.
- Installs the global npm CLI `ccusage` if it is missing, using the Homebrew prefix. Optional Plannotator setup belongs to the independent Tessera Review module (`pln`).
- Links the configuration into `$XDG_CONFIG_HOME/nvim`, or `~/.config/nvim` by default.
- Moves a conflicting configuration aside as `nvim.backup-<timestamp>-<pid>` and prints its path.
- Downloads plugins at the locked revisions, builds Markdown parsers, and checks the first startup.
- Uses the standard Neovim data, state, and cache locations. These directories are not backed up; backups cover conflicting configuration directories. Account credentials and AI histories are not copied.

The default command configures Neovim only. Rex settings are linked and reloaded only with `--with-rex`.

### Dependencies by purpose

| Purpose | Tools | Installation |
| --- | --- | --- |
| Editor, search, Git reviews | Neovim 0.12+, ripgrep, Git | Neovim and ripgrep through Homebrew; Git through Command Line Tools |
| Configuration links | GNU Stow | Homebrew |
| Markdown parsers | Tree-sitter CLI and a C compiler | CLI through Homebrew; compiler through Command Line Tools |
| Image and PDF display | ImageMagick, Ghostscript, Poppler | Homebrew |
| Browser diffs (optional) | Tessera Review / Plannotator | Select the provider explicitly; see below |
| Usage reports | Node.js and ccusage | Node through Homebrew; ccusage through npm |
| Rex shortcuts and browser routing | Rex app and CLI | Install separately; optional |
| Archive export and installer checks | Python 3 | Needed when using the export/check commands |

A feature-specific dependency is not a requirement of Neovim itself. The installer still includes the bundled media and usage-report dependencies. Browser review defaults to none on a new installation; a repeat installation preserves the saved provider unless changed explicitly.

### Install with an AI agent

Give your agent this instruction:

> Install https://github.com/naqswell/tessera-nvim on this Mac. Read the repository's AGENTS.md, preserve my existing configuration, run the installer, and verify that the first-startup check passes.

For Rex shortcuts, add: "Include Rex integration." For browser review, select Plannotator; otherwise no provider is installed on a fresh setup.

[AGENTS.md](AGENTS.md) contains the installation and verification workflow.

## Optional integrations

### Optional Plannotator browser review

Recommended composition: Changes / Diffview inside Neovim, Plannotator in the browser for annotations and native agent feedback.

The editor works on its own. To add browser review, install the review module first, load its PATH in the current zsh, then select it in the editor:

```sh
git clone https://github.com/naqswell/tessera-review.git "$HOME/tessera-review"
sh "$HOME/tessera-review/scripts/install.sh"
source "${ZDOTDIR:-$HOME}/.zshenv"
cd "$HOME/tessera-nvim"
bash scripts/setup-nvim --browser-review plannotator
```

Keep both checkouts in place. If Tessera Review is already installed, reuse its checkout and verify `pln --help` instead of cloning it again. For Rex, explicitly run its installer with --with-rex to select browser routing, and the editor installer with --with-rex to select editor shortcuts. These are separate opt-ins.

To disable browser review while retaining the editor:

```sh
bash scripts/setup-nvim --browser-review none
```

Plannotator requires the independently installed [Tessera Review](https://github.com/naqswell/tessera-review) command; the editor installer never clones another repository or installs agent hooks. The editor remains usable without browser review. GNU Stow restow removes obsolete owned links during upgrades and keeps unrelated user files.

On phones, Plannotator's selected-comparison action is labeled **Review** and the Inbox action **Agent review**. The existing three-row controls keep their touch area; desktop retains the full provider name.

Select **Compare branches** in Neovim, choose the comparison, then press the selected provider's button. Plannotator receives an exact static patch of the current editor comparison, so it never assumes main/master/develop. This action includes tracked changes only and preserves the real Git index, HEAD and worktree. Save buffers first.

Provider selection is stored outside the checkout in `$XDG_CONFIG_HOME/tessera/nvim-review` (default `~/.config/tessera/nvim-review`). Its content is one word: none or plannotator. `TESSERA_NVIM_REVIEW` overrides it for a launch. A missing or invalid setting leaves browser review disabled. If an older installation saved difit, rerun setup with --browser-review plannotator or none; the changed settings file is backed up. Failed startup checks leave the saved choice intact.

For manually written comments with an agent picker, use **More → General → Agent review** (desktop: Git menu). In native Inbox choose Reviews → On this computer, open the intended changes, add line comments, press Send to an agent, verify To and Your review: N comments, then Start review. The agent must be connected through the selected official integration. Enable native Settings → Capabilities → Code review if Reviews is hidden. Neovim may run in a normal terminal; !nvim is not needed. See [Tessera's manual-feedback guide](https://github.com/naqswell/tessera-review/blob/main/docs/manual-feedback.md) for the exact evidence and limits.

**Feedback ownership:** the editor's standalone patch review returns feedback to Neovim (`:BrowserReviewResult`), not an automatically selected agent. `:ReviewInbox` opens the native Inbox; `:ReviewInbox THREAD_ID` opens a known discussion. Comments in an agent-published native review use that agent's supported integration. Publishing a new editor-selected diff into an agent-owned review is not implemented; choosing an existing thread alone does not establish the author of a new review. Never choose a session by terminal recency.

Rex browser opening for Plannotator uses Tessera Review's opt-in Rex browser setup. The editor's `--with-rex` flag installs editor shortcuts only. A normal patch review is a foreground child of this Neovim process; editor-exit recovery is not guaranteed. Repeated clicks while the same comparison is open are refused; close it before capturing updated content. Native Inbox has its own lifecycle.

### Rex

Install Rex and its CLI separately, then run:

```sh
bash scripts/setup-nvim --with-rex
```

This adds macOS key forwarding for Neovim, backs up a conflicting Rex configuration, and runs `rex config reload`.

When Neovim runs inside Rex, browser links use `rex open` to reach the device that owns the terminal pane. Enable Remote Control on that device. The routing does not depend on the selected Desktop / Mobile layout.

Plannotator respects its native browser settings. In a plain SSH session, use its documented forwarding/publication mechanism.

### Images and PDF

Use a terminal supporting Kitty Graphics Protocol. PDF pages are rendered as images, so text selection and document search are unavailable. Markdown rendering also works without image support.

### AI usage reports

Reports require your own Codex or Claude data. Installing this configuration does not install those applications, create accounts, or provide authentication. Usage totals do not represent an exact remaining subscription allowance.

## Updates and versions

```sh
cd "$HOME/tessera-nvim"
git pull --ff-only
bash scripts/setup-nvim
```

If --ff-only refuses an older checkout after a history replacement, preserve that checkout and any local changes, clone into a new persistent directory, and rerun setup there. Do not delete the old checkout until the new installation passes.

The saved browser provider is preserved; use `--browser-review` to change it. Use `--with-rex` again if you installed the Rex configuration. Preserve local edits before updating.

| Component | Version policy |
| --- | --- |
| Neovim plugins | Revisions recorded in [nvim-pack-lock.json](nvim/.config/nvim/nvim-pack-lock.json) |
| Plannotator (optional) | Tessera Review owns dependency setup and tested versions |
| Homebrew packages | Use Homebrew's available versions; no exact package-version lock |
| ccusage CLI | Installed when missing; an existing installation is kept |
| Markdown parsers | Built during setup; update with `:TSUpdate markdown markdown_inline` after plugin changes |

The whole toolchain is not fully version-locked. Plugin updates are explicit through `:lua vim.pack.update()`; review their changes and validate the setup afterward.

## Restore a previous configuration

Close Neovim. Move the currently installed configuration aside, then restore the backup path printed by the installer to `$XDG_CONFIG_HOME/nvim`, or `~/.config/nvim`.

If you installed Rex settings, restore its configuration backup in the same way and run `rex config reload`.

Restore or remove the separate tessera/nvim-review settings file if needed. Restoring a config does not remove Homebrew or npm packages. There is no automatic package uninstaller.

## Install from an archive

To share the setup without a Git checkout:

```sh
python3 scripts/export-nvim "$HOME/tessera-nvim.tar.gz"
```

Extract the archive, enter `tessera-nvim`, and run `bash scripts/setup-nvim`. The same prerequisites apply. Keep the extracted directory in place because Stow links to it.

The archive contains the configuration, dependency manifest, installer, documentation, checks, and optional Rex settings. It does not include installed dependency binaries or downloaded plugins.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Installer cannot find Homebrew or a compiler | Complete the prerequisites, then rerun setup |
| Startup or plugin error | Keep the installer output and run `:checkhealth` |
| Images are missing | Check terminal graphics support and `:checkhealth snacks` |
| Plannotator does not open on the viewing device | Check `rex open` support and Remote Control on the client |
| A desktop window opens in Mobile layout | Auto also reacts to short windows; select Layout → Desktop |
| An edit is missing from a Git diff | Save the file first; Git reads the files on disk |

For help, [open an issue](https://github.com/naqswell/tessera-nvim/issues). Include macOS and Neovim versions, the terminal/client, terminal dimensions, reproduction steps, and relevant error output. Remove account data and credentials from reports.

Maintained by [@naqswell](https://github.com/naqswell).

## Development checks

```sh
python3 nvim/.config/nvim/tests/check_portable.py
cd nvim/.config/nvim
nvim --headless -u NONE -i NONE -l tests/check_mobile.lua
nvim --headless -u NONE -i NONE -l tests/check_review_ui.lua
```

The installer check uses temporary directories and substitutes Homebrew, npm, and Rex commands. The opt-in `nvim --headless -u NONE -i NONE -l tests/check_plannotator.lua` check needs Tessera Review and runs native patch reviews without a browser or agent.

UI checks load the installed configuration. See [AGENTS.md](AGENTS.md) for selecting an isolated profile when testing another checkout.

## License and contributions

[MIT](LICENSE) for Tessera code. Dependencies retain their own licenses. See [contributing](CONTRIBUTING.md) and [security reports](SECURITY.md). Historical research is included as dated evidence; Unicode test fixtures intentionally cover non-English filenames.
