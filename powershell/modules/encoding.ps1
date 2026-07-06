# ----- Encoding -----
# Keep native terminal tools, Git/MSYS tools, and PowerShell on UTF-8.
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

try {
    [Console]::InputEncoding = $utf8NoBom
    [Console]::OutputEncoding = $utf8NoBom
}
catch {
}

$OutputEncoding = $utf8NoBom

if ([string]::IsNullOrWhiteSpace($env:LANG)) {
    $env:LANG = 'C.UTF-8'
}

if ([string]::IsNullOrWhiteSpace($env:LC_CTYPE)) {
    $env:LC_CTYPE = 'C.UTF-8'
}

if ($env:OS -eq 'Windows_NT' -and (Test-DotfilesCommandAvailable -Name 'chcp.com')) {
    try {
        chcp.com 65001 *> $null
    }
    catch {
    }
}
