# ----- PSReadLine -----
if ((Test-DotfilesInteractiveSession) -and (Get-Module -ListAvailable -Name PSReadLine)) {
    Invoke-DotfilesOptional -Component 'psreadline' -Script {
        Import-Module PSReadLine -ErrorAction Stop

        Set-PSReadLineOption -EditMode Windows
        Set-PSReadLineOption -PredictionSource History
        Set-PSReadLineOption -PredictionViewStyle ListView

        Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
        Set-PSReadLineKeyHandler -Key Ctrl+d -Function DeleteCharOrExit
        Set-PSReadLineKeyHandler -Key Ctrl+Backspace -Function BackwardKillWord
    }
}
