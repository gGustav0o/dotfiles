# ----- Oh My Posh -----
if ((Test-DotfilesInteractiveSession) -and (Test-DotfilesCommandAvailable -Name 'oh-my-posh')) {
    if (Test-Path -LiteralPath $global:DotfilesPaths.OhMyPoshConfig) {
        try {
            oh-my-posh init pwsh --config $global:DotfilesPaths.OhMyPoshConfig | Invoke-Expression
        }
        catch {
        }
    }
}
