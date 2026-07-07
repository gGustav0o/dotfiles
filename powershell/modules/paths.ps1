# ----- Dotfiles paths -----
$script:DotfilesPowerShellRoot = Split-Path -Parent $PSScriptRoot
$script:DotfilesRoot = Split-Path -Parent $script:DotfilesPowerShellRoot
$script:DotfilesPathContractLibrary = Join-Path $script:DotfilesRoot 'scripts\lib\path-contract.ps1'

. $script:DotfilesPathContractLibrary

$global:DotfilesPaths = Get-DotfilesSourcePathsFromContract -RepositoryRoot $script:DotfilesRoot
