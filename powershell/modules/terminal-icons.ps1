# ----- File and folder icons -----
if ((Test-DotfilesInteractiveSession) -and (Get-Module -ListAvailable -Name Terminal-Icons)) {
    try {
        Import-Module Terminal-Icons -ErrorAction Stop
    }
    catch {
    }
}
