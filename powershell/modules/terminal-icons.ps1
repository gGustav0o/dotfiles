# ----- File and folder icons -----
if ((Test-DotfilesInteractiveSession) -and (Get-Module -ListAvailable -Name Terminal-Icons)) {
    Invoke-DotfilesOptional -Component 'terminal-icons' -Script {
        Import-Module Terminal-Icons -ErrorAction Stop
    }
}
