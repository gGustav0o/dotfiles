# ----- Unix-like ls via eza -----
if (Get-Command eza -ErrorAction SilentlyContinue) {
    Remove-Item Alias:ls -ErrorAction SilentlyContinue -Force

    function global:ls {
        eza --icons=auto --group-directories-first @args
    }

    function global:ll {
        eza -l --icons=auto --group-directories-first @args
    }

    function global:la {
        eza -la --icons=auto --group-directories-first @args
    }

    function global:lt {
        eza --tree --level=2 --icons=auto --group-directories-first @args
    }
}
else {
    function global:ll {
        Get-ChildItem @args
    }

    function global:la {
        Get-ChildItem -Force @args
    }
}

function mkcd {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    New-Item -ItemType Directory -Path $Path -Force | Out-Null
    Set-Location $Path
}

function touch {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    if (Test-Path $Path) {
        (Get-Item $Path).LastWriteTime = Get-Date
    }
    else {
        New-Item -ItemType File -Path $Path | Out-Null
    }
}

function which {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    Get-Command $Name | Select-Object Name, CommandType, Source, Version
}

function grep {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Pattern,

        [string] $Path = "."
    )

    if (Get-Command rg -ErrorAction SilentlyContinue) {
        rg --hidden --glob '!.git' --line-number --column --smart-case $Pattern $Path
    }
    else {
        Select-String -Path $Path -Pattern $Pattern
    }
}

