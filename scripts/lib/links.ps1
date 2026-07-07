Set-StrictMode -Version Latest

function Resolve-DotfilesFullPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

function Normalize-DotfilesPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path
    return $fullPath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
}

function Test-DotfilesSamePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Left,

        [Parameter(Mandatory = $true)]
        [string] $Right
    )

    $normalizedLeft = Normalize-DotfilesPath -Path $Left
    $normalizedRight = Normalize-DotfilesPath -Path $Right

    return [string]::Equals($normalizedLeft, $normalizedRight, [System.StringComparison]::OrdinalIgnoreCase)
}

function New-DotfilesDirectory {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path

    if (Test-Path -LiteralPath $fullPath) {
        return
    }

    if ($PSCmdlet.ShouldProcess($fullPath, 'Create directory')) {
        New-Item -ItemType Directory -Path $fullPath -Force | Out-Null
    }
}

function New-DotfilesParentDirectory {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path
    $parent = Split-Path -Parent $fullPath

    if ([string]::IsNullOrWhiteSpace($parent)) {
        return
    }

    New-DotfilesDirectory -Path $parent -WhatIf:$WhatIfPreference
}

function Get-DotfilesLinkInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path
    $item = Get-Item -LiteralPath $fullPath -Force -ErrorAction SilentlyContinue

    if ($null -eq $item) {
        return [pscustomobject]@{
            Path        = $fullPath
            Exists      = $false
            IsLink      = $false
            IsDirectory = $false
            LinkType    = $null
            Target      = @()
        }
    }

    $isLink = (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
    $target = @()

    if ($isLink -and $item.PSObject.Properties.Name -contains 'Target' -and $null -ne $item.Target) {
        $target = @($item.Target)
    }

    return [pscustomobject]@{
        Path        = $item.FullName
        Exists      = $true
        IsLink      = $isLink
        IsDirectory = [bool] $item.PSIsContainer
        LinkType    = $item.LinkType
        Target      = $target
    }
}

function Get-DotfilesResolvedLinkTargets {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject] $LinkInfo
    )

    if (-not $LinkInfo.IsLink) {
        return @()
    }

    $parent = Split-Path -Parent $LinkInfo.Path
    $resolved = foreach ($target in @($LinkInfo.Target)) {
        if ([string]::IsNullOrWhiteSpace($target)) {
            continue
        }

        if ([System.IO.Path]::IsPathRooted($target)) {
            Resolve-DotfilesFullPath -Path $target
        }
        else {
            Resolve-DotfilesFullPath -Path (Join-Path $parent $target)
        }
    }

    return @($resolved)
}

function Test-DotfilesLinkTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [string] $ExpectedTarget
    )

    $linkInfo = Get-DotfilesLinkInfo -Path $Path

    if (-not $linkInfo.Exists -or -not $linkInfo.IsLink) {
        return $false
    }

    foreach ($target in Get-DotfilesResolvedLinkTargets -LinkInfo $linkInfo) {
        if (Test-DotfilesSamePath -Left $target -Right $ExpectedTarget) {
            return $true
        }
    }

    return $false
}

function New-DotfilesBackupPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path
    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $candidate = "$fullPath.backup-$timestamp"
    $index = 1

    while (Test-Path -LiteralPath $candidate) {
        $candidate = "$fullPath.backup-$timestamp-$index"
        $index++
    }

    return $candidate
}

function Backup-DotfilesPath {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path

    if (-not (Test-Path -LiteralPath $fullPath)) {
        return $null
    }

    $backupPath = New-DotfilesBackupPath -Path $fullPath

    if ($PSCmdlet.ShouldProcess($fullPath, "Move to $backupPath")) {
        Move-Item -LiteralPath $fullPath -Destination $backupPath -Force
    }

    return $backupPath
}

function Copy-DotfilesFileBackup {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path

    if (-not (Test-Path -LiteralPath $fullPath)) {
        return $null
    }

    $item = Get-Item -LiteralPath $fullPath -Force

    if ($item.PSIsContainer) {
        throw "Cannot create a file backup for directory '$fullPath'."
    }

    $backupPath = New-DotfilesBackupPath -Path $fullPath

    if ($PSCmdlet.ShouldProcess($fullPath, "Copy to $backupPath")) {
        Copy-Item -LiteralPath $fullPath -Destination $backupPath -Force
    }

    return $backupPath
}

function New-DotfilesLinkResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Status,

        [Parameter(Mandatory = $true)]
        [string] $Source,

        [Parameter(Mandatory = $true)]
        [string] $Target,

        [string] $Detail
    )

    return [pscustomobject]@{
        Name   = $Name
        Status = $Status
        Source = $Source
        Target = $Target
        Detail = $Detail
    }
}

function New-DotfilesLink {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Source,

        [Parameter(Mandatory = $true)]
        [string] $Target,

        [Parameter()]
        [ValidateSet('File', 'Directory')]
        [string] $Kind = 'Directory',

        [Parameter()]
        [switch] $Force
    )

    $sourceFull = Resolve-DotfilesFullPath -Path $Source
    $targetFull = Resolve-DotfilesFullPath -Path $Target

    if (-not (Test-Path -LiteralPath $sourceFull)) {
        return New-DotfilesLinkResult -Name $Name -Status 'missing-source' -Source $sourceFull -Target $targetFull -Detail 'Source path does not exist.'
    }

    $sourceItem = Get-Item -LiteralPath $sourceFull -Force

    if ($Kind -eq 'Directory' -and -not $sourceItem.PSIsContainer) {
        return New-DotfilesLinkResult -Name $Name -Status 'invalid-source' -Source $sourceFull -Target $targetFull -Detail 'Source is not a directory.'
    }

    if ($Kind -eq 'File' -and $sourceItem.PSIsContainer) {
        return New-DotfilesLinkResult -Name $Name -Status 'invalid-source' -Source $sourceFull -Target $targetFull -Detail 'Source is not a file.'
    }

    $linkInfo = Get-DotfilesLinkInfo -Path $targetFull

    if ($linkInfo.Exists) {
        if (Test-DotfilesLinkTarget -Path $targetFull -ExpectedTarget $sourceFull) {
            return New-DotfilesLinkResult -Name $Name -Status 'exists' -Source $sourceFull -Target $targetFull -Detail 'Already linked.'
        }

        if (-not $Force) {
            return New-DotfilesLinkResult -Name $Name -Status 'conflict' -Source $sourceFull -Target $targetFull -Detail 'Target exists. Re-run with -Force to back it up and replace it.'
        }

        $backupPath = Backup-DotfilesPath -Path $targetFull -WhatIf:$WhatIfPreference
        $detail = if ($backupPath) { "Backed up existing target to $backupPath." } else { 'Existing target handled.' }
    }
    else {
        $detail = $null
    }

    New-DotfilesParentDirectory -Path $targetFull -WhatIf:$WhatIfPreference

    $created = $false

    if ($PSCmdlet.ShouldProcess($targetFull, "Create link to $sourceFull")) {
        if ($Kind -eq 'Directory' -and $env:OS -eq 'Windows_NT') {
            New-Item -ItemType Junction -Path $targetFull -Target $sourceFull | Out-Null
        }
        else {
            New-Item -ItemType SymbolicLink -Path $targetFull -Target $sourceFull | Out-Null
        }

        $created = $true
    }

    $status = if ($created) { 'linked' } elseif ($WhatIfPreference) { 'would-link' } else { 'skipped' }

    return New-DotfilesLinkResult -Name $Name -Status $status -Source $sourceFull -Target $targetFull -Detail $detail
}
