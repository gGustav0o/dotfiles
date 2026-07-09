# ==============================
# PowerShell profile
# ==============================

$profileRoot = $PSScriptRoot

. (Join-Path $profileRoot 'modules\session.ps1')
. (Join-Path $profileRoot 'modules\paths.ps1')
. (Join-Path $profileRoot 'modules\system-status.ps1')
. (Join-Path $profileRoot 'modules\encoding.ps1')
. (Join-Path $profileRoot 'modules\psreadline.ps1')
. (Join-Path $profileRoot 'modules\terminal-icons.ps1')
. (Join-Path $profileRoot 'modules\convenience.ps1')
. (Join-Path $profileRoot 'modules\unix-like.ps1')
. (Join-Path $profileRoot 'modules\oh-my-posh.ps1')
. (Join-Path $profileRoot 'modules\dragon-pet-events.ps1')
. (Join-Path $profileRoot 'modules\dragon-pet-control.ps1')
. (Join-Path $profileRoot 'modules\splash.ps1')
