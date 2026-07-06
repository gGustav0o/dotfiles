# ----- Dotfiles paths -----
$script:DotfilesPowerShellRoot = Split-Path -Parent $PSScriptRoot
$script:DotfilesRoot = Split-Path -Parent $script:DotfilesPowerShellRoot

$global:DotfilesPaths = [pscustomobject]@{
    Root              = $script:DotfilesRoot
    PowerShell        = $script:DotfilesPowerShellRoot
    PowerShellModules = $PSScriptRoot
    WezTerm           = Join-Path $script:DotfilesRoot 'wezterm'
    WezTermConfig     = Join-Path $script:DotfilesRoot 'wezterm\wezterm.lua'
    OhMyPosh          = Join-Path $script:DotfilesRoot 'oh-my-posh'
    OhMyPoshConfig    = Join-Path $script:DotfilesRoot 'oh-my-posh\obsidian-violet-compact.omp.json'
    Media             = Join-Path $script:DotfilesRoot 'media'
    TerminalTheme     = Join-Path $script:DotfilesRoot 'media\terminal-themes\nagatoro_dark.png'
}
