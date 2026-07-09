# ==============================
# PowerShell profile
# ==============================

$profileRoot = $PSScriptRoot

. (Join-Path $profileRoot 'modules\profile-loader.ps1')
$profileLoadScript = New-DotfilesProfileLoadScriptBlock
. $profileLoadScript -ProfileRoot $profileRoot
