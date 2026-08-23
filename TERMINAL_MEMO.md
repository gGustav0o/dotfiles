# Terminal Memo

This setup uses WezTerm as the terminal emulator and PowerShell 7 as the default shell.

## Custom Commands

These commands are loaded by the PowerShell profile:

| Command | Purpose |
| --- | --- |
| `c` | Clear the terminal screen. |
| `reload-profile` | Reload the active PowerShell profile. |
| `reload-env` / `reload-terminal` | Reload persisted Machine/User environment variables in the current shell while preserving process-local changes. Use `-Force` to discard local environment overrides. |
| `edit-profile` | Open the active PowerShell profile in `$env:EDITOR`, `$env:VISUAL`, `nano`, or `notepad`. |
| `edit-wezterm` | Open the active WezTerm config in the same editor lookup order. |
| `ritual [-TickMs <25-2000>] [-Force] [-FrameLimit <0-100000>]` | Run the terminal ritual animation. |
| `mkcd <path>` | Create a directory and switch into it. |
| `touch <path>` | Create a file, or update its modification time if it already exists. |
| `which <name>` | Show command resolution details: name, command type, source, and version. |
| `grep <pattern> [path]` | Search with `rg` when available; falls back to `Select-String`. |
| `ls`, `ll`, `la`, `lt` | Use `eza` when available; `ll` and `la` fall back to `Get-ChildItem`. |
| `vsdev [-Arch x64] [-HostArch x64]` | Enter Visual Studio Developer PowerShell in the current shell without changing directory. |
| `Get-JavaInstallations` / `Get-JavaVersion` | List discovered JDKs or inspect the active Java environment. |
| `Use-Java <version> [-SessionOnly] [-WhatIf]` | Select a JDK persistently for the current user; use `-SessionOnly` for the current shell. |
| `java11` / `java25` | Thin persistent shortcuts for `Use-Java 11` and `Use-Java 25`. |
| `pet [status/on/off/toggle/wake/happy/eat/fire/spark/panic]` | Inspect, enable, disable, toggle, or trigger the WezTerm dragon pet. |
| `pet-on`, `pet-off`, `pet-toggle` | Short aliases for the common dragon pet toggles. |

## Check Active Key Bindings

The config does not disable WezTerm's default key bindings and only adds the custom `Ctrl+Alt+G` binding.
Use these commands to inspect the effective key table for the current WezTerm version:

```powershell
wezterm show-keys
wezterm show-keys --lua
wezterm show-keys --lua --key-table copy_mode
wezterm show-keys --lua --key-table search_mode
```

## Main WezTerm Keys

| Key | Action |
| --- | --- |
| `Ctrl+N` or `Ctrl+Shift+N` | New window. |
| `Ctrl+T` or `Ctrl+Shift+T` | New tab. |
| `Ctrl+W` or `Ctrl+Shift+W` | Close the current tab with confirmation. |
| `Ctrl+Tab` / `Ctrl+PageDown` | Next tab. |
| `Ctrl+Shift+Tab` / `Ctrl+PageUp` | Previous tab. |
| `Ctrl+Shift+1` ... `Ctrl+Shift+8` | Switch to tab 1 ... 8. |
| `Ctrl+Shift+9` | Switch to the last tab. |
| `Ctrl+Shift+PageUp` / `Ctrl+Shift+PageDown` | Move the tab left/right. |
| `Alt+Enter` | Toggle fullscreen. |
| `Ctrl+P` or `Ctrl+Shift+P` | WezTerm command palette. |
| `Ctrl+R` or `Ctrl+Shift+R` | Reload configuration. |
| `Ctrl+L` or `Ctrl+Shift+L` | WezTerm debug overlay. |
| `Ctrl+M` or `Ctrl+Shift+M` | Hide window. |
| `Ctrl+Alt+G` | Start `ritual`; if `ritual` is active, send `Ctrl+C`. |

## Panes

| Key | Action |
| --- | --- |
| `Ctrl+Alt+Shift+'` | Split the current pane vertically. |
| `Ctrl+Alt+Shift+5` | Split the current pane horizontally. |
| `Ctrl+Shift+Left/Right/Up/Down` | Move to the neighboring pane. |
| `Ctrl+Alt+Shift+Left/Right/Up/Down` | Resize the pane. |
| `Ctrl+Shift+Z` | Zoom the current pane to the full window, or restore it. |

## Buffer, Search, and Scrolling

| Key | Action |
| --- | --- |
| `Ctrl+C` or `Ctrl+Shift+C` | Copy to Clipboard. |
| `Shift+Insert` | Paste from PrimarySelection; this is the verified working paste method in the current environment. |
| `Ctrl+V` or `Ctrl+Shift+V` | WezTerm default binding for pasting from Clipboard; if the shell or system intercepts it, use `Shift+Insert`. |
| `Ctrl+Insert` | Copy to PrimarySelection. |
| `Ctrl+X` or `Ctrl+Shift+X` | Copy mode: navigate scrollback and copy text. |
| `Ctrl+F` or `Ctrl+Shift+F` | Search scrollback. |
| `Ctrl+Shift+Space` | Quick select. |
| `Ctrl+U` or `Ctrl+Shift+U` | Unicode character picker. |
| `Shift+PageUp` / `Shift+PageDown` | Scroll one page through scrollback. |
| `Ctrl+K` or `Ctrl+Shift+K` | Clear scrollback. |
| `Ctrl+=`, `Ctrl++`, or `Ctrl+Shift++` | Increase font size. |
| `Ctrl+-` or `Ctrl+Shift+-` | Decrease font size. |
| `Ctrl+0` or `Ctrl+Shift+0` | Reset font size. |

WezTerm distinguishes `Clipboard` from `PrimarySelection`.
Normal mouse selection completes into both stores, so `Shift+Insert` often pastes the text that was just selected.
System Clipboard paste is also present in the default key table, but `Shift+Insert` is more reliable on this machine.

In copy mode, useful keys include `h/j/k/l` or arrow keys for movement, `Space` to start a selection, `v` for normal selection, `Ctrl+v` for block selection, `y` to copy and exit, and `q` or `Esc` to exit.

In search mode, useful keys include `Ctrl+n` for the next match, `Ctrl+p` for the previous match, `Ctrl+r` to change the search type, `Ctrl+u` to clear the search field, and `Esc` to exit.

## Mouse

| Action | Result |
| --- | --- |
| Drag left mouse | Select text. |
| Double click | Select word. |
| Triple click | Select line. |
| `Alt` + drag | Block selection. |
| `Shift` + click/drag | Extend selection. |
| `Shift+Ctrl` + drag | Drag the window. |
| Middle click | Paste from PrimarySelection. |

## PowerShell Input Keys

These bindings belong to PSReadLine inside PowerShell, not to the WezTerm window:

| Key | Action |
| --- | --- |
| `Tab` | Completion menu. |
| `Ctrl+D` | Delete the character under the cursor, or exit from an empty prompt. |
| `Ctrl+Backspace` | Delete the word to the left. |
