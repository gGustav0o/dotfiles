# Dotfiles

Windows terminal dotfiles for PowerShell 7, WezTerm, and Oh My Posh.

## What's Included

- PowerShell profile and runtime modules
- WezTerm configuration and Lua modules
- Oh My Posh theme
- Install, bootstrap, uninstall, inventory, and check scripts
- Extension manifest for CLI tools and PowerShell modules
- Configurable command aliases in `powershell\aliases.json`
- Terminal UI and ASCII art assets

## Quick Start

Preview the dotfiles install plan:

```powershell
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -WhatIf
```

Run the full setup on a clean machine with `git` and `winget` available:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 -WhatIf
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1
```

Validate the repository and current install state:

```powershell
pwsh -NoLogo -NoProfile -File scripts\check.ps1
```

Inspect known extensions and detected dependencies:

```powershell
pwsh -NoLogo -NoProfile -File scripts\inventory.ps1
```

Use `-NoProfile` for maintenance commands so the current user profile does not affect script behavior.

## Command Aliases

Short daily commands are configured in `powershell\aliases.json`.
Each entry maps a `Name` to a PowerShell command plus optional fixed
`Arguments`. Extra arguments typed after the alias are forwarded to the command.

Example:

```json
{
  "Name": "dev",
  "Command": "Set-Location",
  "Arguments": ["D:/Development/projects"]
}
```

The profile registers these as functions instead of plain PowerShell aliases
because functions can carry arguments. Supported path tokens in arguments:
`{DotfilesRoot}`, `{PowerShell}`, `{Scripts}`, `{WezTerm}`, `{OhMyPosh}`,
and `{Home}`.

## Installation

The scripts have separate responsibilities:

| Script | Purpose |
| --- | --- |
| `scripts\setup.ps1` | Full clean-machine flow: prerequisites, bootstrap, install, validation. |
| `scripts\bootstrap.ps1` | Installs external tools and PowerShell modules from `dotfiles.extensions.json`. |
| `scripts\install.ps1` | Links this repository into user config locations and writes managed loader blocks. |
| `scripts\uninstall.ps1` | Removes only artifacts that are proven to be managed by this repository. |
| `scripts\check.ps1` | Read-only validation for repository files, configs, and install state. |
| `scripts\inventory.ps1` | Read-only dependency and extension inventory. |

For script details and advanced options, see `scripts\README.md`.

## Install Targets

`install.ps1` installs live links and managed loader files instead of copying configs.

| Component | Source | Target |
| --- | --- | --- |
| WezTerm config directory | `wezterm` | `$HOME\.config\wezterm` |
| WezTerm active entrypoint | managed Lua loader | `$env:WEZTERM_CONFIG_FILE`, or `$HOME\.wezterm.lua` |
| Oh My Posh config directory | `oh-my-posh` | `$HOME\.config\oh-my-posh` |
| PowerShell profile loader | `powershell\Microsoft.PowerShell_profile.ps1` | `$PROFILE.CurrentUserCurrentHost` |

The WezTerm active entrypoint is part of the install contract. It sets the repository-backed config directory before loading `wezterm\wezterm.lua`.

## Extension Profiles

External components are declared in `dotfiles.extensions.json`.

| Profile | Contents |
| --- | --- |
| `Minimal` | Required terminal basics: PowerShell 7, WezTerm, Oh My Posh. |
| `Default` | Minimal plus daily CLI and PowerShell conveniences. |
| `Full` | Default plus additional development, archive, preview, and monitoring tools. |

Examples:

```powershell
pwsh -NoLogo -NoProfile -File scripts\setup.ps1 -Profile Minimal
pwsh -NoLogo -NoProfile -File scripts\setup.ps1 -Profile Full -ExcludeExtension temperature-monitor
```

## Repository Layout

```text
powershell/                 PowerShell profile and runtime modules
wezterm/                    WezTerm entrypoint and Lua modules
oh-my-posh/                 Oh My Posh theme files
scripts/                    Setup, install, bootstrap, check, and support scripts
ascii-arts/                 Terminal UI text assets
media/                      Media assets used by terminal configs
dotfiles.paths              Source path contract
dotfiles.extensions.json    Extension manifest
powershell/aliases.json     Configurable command aliases
```
