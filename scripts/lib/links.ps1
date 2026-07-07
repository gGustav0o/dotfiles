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

function Get-DotfilesPathState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path

    try {
        $item = Get-Item -LiteralPath $fullPath -Force -ErrorAction Stop

        return [pscustomobject]@{
            Path    = $item.FullName
            Exists  = $true
            Item    = $item
            Error   = $null
            ErrorId = $null
        }
    }
    catch [System.Management.Automation.ItemNotFoundException] {
        return [pscustomobject]@{
            Path    = $fullPath
            Exists  = $false
            Item    = $null
            Error   = $null
            ErrorId = $null
        }
    }
    catch {
        return [pscustomobject]@{
            Path    = $fullPath
            Exists  = $false
            Item    = $null
            Error   = $_.Exception.Message
            ErrorId = $_.FullyQualifiedErrorId
        }
    }
}

function New-DotfilesDirectoryResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Status,

        [Parameter(Mandatory = $true)]
        [string] $Path,

        [string] $Detail
    )

    return [pscustomobject]@{
        Name   = $Name
        Status = $Status
        Target = $Path
        Detail = $Detail
    }
}

function New-DotfilesDirectory {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter()]
        [string] $Name = 'Directory'
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path
    $pathState = Get-DotfilesPathState -Path $fullPath

    if ($null -ne $pathState.Error) {
        return New-DotfilesDirectoryResult -Name $Name -Status 'error' -Path $fullPath -Detail "Cannot inspect directory: $($pathState.Error)"
    }

    if ($pathState.Exists) {
        if (-not $pathState.Item.PSIsContainer) {
            return New-DotfilesDirectoryResult -Name $Name -Status 'error' -Path $fullPath -Detail 'Path exists but is not a directory.'
        }

        return New-DotfilesDirectoryResult -Name $Name -Status 'exists' -Path $fullPath -Detail 'Directory already exists.'
    }

    if ($PSCmdlet.ShouldProcess($fullPath, 'Create directory')) {
        try {
            New-Item -ItemType Directory -Path $fullPath -Force -ErrorAction Stop | Out-Null
            return New-DotfilesDirectoryResult -Name $Name -Status 'created' -Path $fullPath -Detail 'Created directory.'
        }
        catch {
            return New-DotfilesDirectoryResult -Name $Name -Status 'error' -Path $fullPath -Detail "Cannot create directory: $($_.Exception.Message)"
        }
    }

    $status = if ($WhatIfPreference) { 'would-create' } else { 'skipped' }
    return New-DotfilesDirectoryResult -Name $Name -Status $status -Path $fullPath -Detail 'Directory creation was not performed.'
}

function New-DotfilesParentDirectory {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter()]
        [string] $Name = 'Parent directory'
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path
    $parent = Split-Path -Parent $fullPath

    if ([string]::IsNullOrWhiteSpace($parent)) {
        return New-DotfilesDirectoryResult -Name $Name -Status 'skipped' -Path $fullPath -Detail 'Path has no parent directory.'
    }

    return New-DotfilesDirectory -Name $Name -Path $parent -WhatIf:$WhatIfPreference
}

function Get-DotfilesLinkInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path
    $pathState = Get-DotfilesPathState -Path $fullPath

    if ($null -ne $pathState.Error) {
        return [pscustomobject]@{
            Path        = $fullPath
            Exists      = $false
            IsLink      = $false
            IsDirectory = $false
            LinkType    = $null
            Target      = @()
            Error       = $pathState.Error
            ErrorId     = $pathState.ErrorId
        }
    }

    if (-not $pathState.Exists) {
        return [pscustomobject]@{
            Path        = $fullPath
            Exists      = $false
            IsLink      = $false
            IsDirectory = $false
            LinkType    = $null
            Target      = @()
            Error       = $null
            ErrorId     = $null
        }
    }

    $item = $pathState.Item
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
        Error       = $null
        ErrorId     = $null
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

    if ($null -ne $linkInfo.Error) {
        return $false
    }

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

    while ($true) {
        $candidateState = Get-DotfilesPathState -Path $candidate

        if ($null -ne $candidateState.Error) {
            throw "Cannot inspect backup path candidate '$candidate': $($candidateState.Error)"
        }

        if (-not $candidateState.Exists) {
            return $candidate
        }

        $candidate = "$fullPath.backup-$timestamp-$index"
        $index++
    }
}

function Backup-DotfilesPath {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = Resolve-DotfilesFullPath -Path $Path
    $pathState = Get-DotfilesPathState -Path $fullPath

    if ($null -ne $pathState.Error) {
        throw "Cannot inspect path before backup '$fullPath': $($pathState.Error)"
    }

    if (-not $pathState.Exists) {
        return $null
    }

    $backupPath = New-DotfilesBackupPath -Path $fullPath

    if ($PSCmdlet.ShouldProcess($fullPath, "Move to $backupPath")) {
        Move-Item -LiteralPath $fullPath -Destination $backupPath -Force -ErrorAction Stop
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
    $pathState = Get-DotfilesPathState -Path $fullPath

    if ($null -ne $pathState.Error) {
        throw "Cannot inspect file before backup '$fullPath': $($pathState.Error)"
    }

    if (-not $pathState.Exists) {
        return $null
    }

    $item = $pathState.Item

    if ($item.PSIsContainer) {
        throw "Cannot create a file backup for directory '$fullPath'."
    }

    $backupPath = New-DotfilesBackupPath -Path $fullPath

    if ($PSCmdlet.ShouldProcess($fullPath, "Copy to $backupPath")) {
        Copy-Item -LiteralPath $fullPath -Destination $backupPath -Force -ErrorAction Stop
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
    $sourceState = Get-DotfilesPathState -Path $sourceFull

    if ($null -ne $sourceState.Error) {
        return New-DotfilesLinkResult -Name $Name -Status 'error' -Source $sourceFull -Target $targetFull -Detail "Cannot inspect source path: $($sourceState.Error)"
    }

    if (-not $sourceState.Exists) {
        return New-DotfilesLinkResult -Name $Name -Status 'missing-source' -Source $sourceFull -Target $targetFull -Detail 'Source path does not exist.'
    }

    $sourceItem = $sourceState.Item

    if ($Kind -eq 'Directory' -and -not $sourceItem.PSIsContainer) {
        return New-DotfilesLinkResult -Name $Name -Status 'invalid-source' -Source $sourceFull -Target $targetFull -Detail 'Source is not a directory.'
    }

    if ($Kind -eq 'File' -and $sourceItem.PSIsContainer) {
        return New-DotfilesLinkResult -Name $Name -Status 'invalid-source' -Source $sourceFull -Target $targetFull -Detail 'Source is not a file.'
    }

    $linkInfo = Get-DotfilesLinkInfo -Path $targetFull

    if ($null -ne $linkInfo.Error) {
        return New-DotfilesLinkResult -Name $Name -Status 'error' -Source $sourceFull -Target $targetFull -Detail "Cannot inspect target path: $($linkInfo.Error)"
    }

    if ($linkInfo.Exists) {
        if (Test-DotfilesLinkTarget -Path $targetFull -ExpectedTarget $sourceFull) {
            return New-DotfilesLinkResult -Name $Name -Status 'exists' -Source $sourceFull -Target $targetFull -Detail 'Already linked.'
        }

        if (-not $Force) {
            return New-DotfilesLinkResult -Name $Name -Status 'conflict' -Source $sourceFull -Target $targetFull -Detail 'Target exists. Re-run with -Force to back it up and replace it.'
        }

        try {
            $backupPath = Backup-DotfilesPath -Path $targetFull -WhatIf:$WhatIfPreference
        }
        catch {
            return New-DotfilesLinkResult -Name $Name -Status 'error' -Source $sourceFull -Target $targetFull -Detail $_.Exception.Message
        }

        $detail = if ($backupPath) { "Backed up existing target to $backupPath." } else { 'Existing target handled.' }
    }
    else {
        $detail = $null
    }

    $parentResult = New-DotfilesParentDirectory -Name "$Name parent" -Path $targetFull -WhatIf:$WhatIfPreference

    if ($parentResult.Status -eq 'error') {
        return New-DotfilesLinkResult -Name $Name -Status 'error' -Source $sourceFull -Target $targetFull -Detail "Cannot prepare parent directory: $($parentResult.Detail)"
    }

    $created = $false

    if ($PSCmdlet.ShouldProcess($targetFull, "Create link to $sourceFull")) {
        try {
            if ($Kind -eq 'Directory' -and $env:OS -eq 'Windows_NT') {
                New-Item -ItemType Junction -Path $targetFull -Target $sourceFull -ErrorAction Stop | Out-Null
            }
            else {
                New-Item -ItemType SymbolicLink -Path $targetFull -Target $sourceFull -ErrorAction Stop | Out-Null
            }

            $created = $true
        }
        catch {
            return New-DotfilesLinkResult -Name $Name -Status 'error' -Source $sourceFull -Target $targetFull -Detail "Cannot create link: $($_.Exception.Message)"
        }
    }

    $status = if ($created) { 'linked' } elseif ($WhatIfPreference) { 'would-link' } else { 'skipped' }

    return New-DotfilesLinkResult -Name $Name -Status $status -Source $sourceFull -Target $targetFull -Detail $detail
}
