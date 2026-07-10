# Dotfiles Extensions Memo

## Management Commands

| Task | Command |
| --- | --- |
| Show current extension status | `pwsh -NoLogo -NoProfile -File scripts\inventory.ps1` |
| Show full profile status | `pwsh -NoLogo -NoProfile -File scripts\inventory.ps1 -Profile Full` |
| Install a selected profile | `pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -Profile Default` |
| Full machine setup | `powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 -Profile Default` |
| Dry-run installation | `pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -Profile Full -WhatIf` |
| Add one extension to a profile | `pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -Profile Minimal -IncludeExtension rg` |
| Exclude one extension from a profile | `pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -Profile Full -ExcludeExtension temperature-monitor` |
| Check repo and install state | `pwsh -NoLogo -NoProfile -File scripts\check.ps1` |

Most CLI tools are installed through `winget`. PowerShell modules are installed through `Install-Module -Scope CurrentUser`.
`ouch` is marked as a manual install because the manifest does not define an automatic winget package for it.

## Profiles

| Profile | Contents |
| --- | --- |
| `Minimal` | Terminal base: `pwsh`, `wezterm`, `oh-my-posh`. |
| `Default` | `Minimal` plus daily CLI tools: `rg`, `eza`, `nano`, `psreadline`, `terminal-icons`, `bat`, `fd`, `fzf`, `zoxide`, `delta`, `jq`. |
| `Full` | `Default` plus the dev/archive/monitoring set: `7zip`, `yazi`, `broot`, `gh`, `lazygit`, `yq`, `just`, `hyperfine`, `tokei`, `dust`, `bottom`, `sd`, `ouch`, `temperature-monitor`. |

## Terminal Base

| ID | What it is | Check | Install |
| --- | --- | --- | --- |
| `pwsh` | PowerShell 7, the main shell. | `pwsh` | `winget install Microsoft.PowerShell` |
| `wezterm` | Terminal emulator and Lua config. | `wezterm` | `winget install wez.wezterm` |
| `oh-my-posh` | PowerShell prompt/theme engine. | `oh-my-posh` | `winget install JanDeDobbeleer.OhMyPosh` |

## Daily Tools

| ID | Command | Purpose | Example |
| --- | --- | --- | --- |
| `rg` | `rg` | Fast text search; used by the `grep` helper. | `rg "TODO" .` |
| `eza` | `eza` | Friendlier `ls`; the profile creates `ls`, `ll`, `la`, and `lt`. | `ll`, `la`, `lt` |
| `nano` | `nano` | Fallback editor for `edit-profile` and `edit-wezterm`. | `nano README.md` |
| `psreadline` | module `PSReadLine` | Completion, history, and ListView predictions. | `Tab`, `Ctrl+D`, `Ctrl+Backspace` |
| `terminal-icons` | module `Terminal-Icons` | File and folder icons in PowerShell. | `Import-Module Terminal-Icons` |
| `bat` | `bat` | File viewer with syntax highlighting. | `bat .\README.md` |
| `fd` | `fd` | Fast file search; useful as an input source for `fzf`. | `fd profile` |
| `fzf` | `fzf` | Fuzzy finder for interactive line/file selection. | `fd . \| fzf` |
| `zoxide` | `zoxide` | Smart jumps to frequently used directories. | `zoxide query dotfiles` |
| `delta` | `delta` | Better pager for `git diff` and `git show`. | `git diff \| delta` |
| `jq` | `jq` | Read and transform JSON. | `jq '.profiles.Full' dotfiles.extensions.json` |

## Full Set

| ID | Command | Purpose | Example |
| --- | --- | --- | --- |
| `7zip` | `7z` | Work with archives through 7-Zip. | `7z x archive.zip` |
| `yazi` | `yazi` | Terminal file manager. | `yazi` |
| `broot` | `broot` | Navigate directory trees. | `broot` |
| `gh` | `gh` | GitHub CLI: auth, repos, PRs, issues. | `gh auth status` |
| `lazygit` | `lazygit` | Interactive Git UI in the terminal. | `lazygit` |
| `yq` | `yq` | Read and transform YAML. | `yq '.name' file.yml` |
| `just` | `just` | Project command runner from a `justfile`. | `just --list` |
| `hyperfine` | `hyperfine` | Command benchmarking. | `hyperfine "rg TODO"` |
| `tokei` | `tokei` | Code statistics. | `tokei .` |
| `dust` | `dust` | Disk usage analysis. | `dust .` |
| `bottom` | `btm` | CPU/RAM/process monitoring. | `btm` |
| `sd` | `sd` | Simple text replacement, a convenient `sed` alternative. | `sd old new file.txt` |
| `ouch` | `ouch` | Universal archive tool. | `ouch decompress archive.tar.gz` |
| `temperature-monitor` | capability | CPU temperature provider for the WezTerm right status line. | LibreHardwareMonitor/OpenHardwareMonitor |

## Special Notes

`eza` is picked up automatically by the PowerShell profile. If the command is available, `ls`, `ll`, `la`, and `lt` use `eza --icons=auto --group-directories-first`; otherwise, `ll` and `la` fall back to `Get-ChildItem`.

`rg` is used by the `grep` helper. When `rg` is available, search uses `--hidden`, excludes `.git`, includes line numbers, and enables smart case; without `rg`, it falls back to `Select-String`.

`PSReadLine` and `Terminal-Icons` are imported only in interactive sessions and only when the module is installed.

`temperature-monitor` requires not only the `LibreHardwareMonitor.LibreHardwareMonitor` package, but also a running LibreHardwareMonitor or OpenHardwareMonitor instance. For the WezTerm status line, enable WMI or the Remote Web Server on `127.0.0.1:8085`.

`ouch` must be installed manually, for example from the upstream project or through `cargo`, because the manifest has no current winget install rule.
