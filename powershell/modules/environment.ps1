# ----- Environment reload -----

function New-DotfilesEnvironmentMap {
    [CmdletBinding()]
    param()

    return , ([System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase))
}

function Import-DotfilesEnvironmentMap {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Variables
    )

    $map = New-DotfilesEnvironmentMap

    if ($Variables -is [System.Collections.IDictionary]) {
        foreach ($entry in $Variables.GetEnumerator()) {
            if ($null -eq $entry.Key -or $null -eq $entry.Value) {
                continue
            }

            $map[[string] $entry.Key] = [string] $entry.Value
        }

        return , $map
    }

    foreach ($entry in @($Variables)) {
        if ($entry -isnot [System.Collections.DictionaryEntry]) {
            throw "Unsupported environment map entry type: $($entry.GetType().FullName)"
        }

        if ($null -ne $entry.Value) {
            $map[[string] $entry.Key] = [string] $entry.Value
        }
    }

    return , $map
}

function Get-DotfilesProcessEnvironmentMap {
    [CmdletBinding()]
    param()

    $map = New-DotfilesEnvironmentMap

    foreach ($item in Get-ChildItem Env:) {
        $map[$item.Name] = [string] $item.Value
    }

    return , $map
}

function Join-DotfilesEnvironmentPath {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [string[]] $Values = @()
    )

    $separator = [System.IO.Path]::PathSeparator
    $parts = @(
        foreach ($value in $Values) {
            if (-not [string]::IsNullOrWhiteSpace($value)) {
                $value.Trim($separator)
            }
        }
    )

    return $parts -join $separator
}

function Get-DotfilesEnvironmentMapValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.Dictionary[string, string]] $Map,

        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    if ($Map.ContainsKey($Name)) {
        return $Map[$Name]
    }

    return $null
}

function Get-DotfilesPersistedEnvironmentMap {
    [CmdletBinding()]
    param()

    $machineVariables = [Environment]::GetEnvironmentVariables([EnvironmentVariableTarget]::Machine)
    $userVariables = [Environment]::GetEnvironmentVariables([EnvironmentVariableTarget]::User)
    $machine = Import-DotfilesEnvironmentMap -Variables $machineVariables
    $user = Import-DotfilesEnvironmentMap -Variables $userVariables
    $map = New-DotfilesEnvironmentMap

    foreach ($key in $machine.Keys) {
        if ([string]::Equals($key, 'Path', [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $map[$key] = $machine[$key]
    }

    foreach ($key in $user.Keys) {
        if ([string]::Equals($key, 'Path', [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $map[$key] = $user[$key]
    }

    $path = Join-DotfilesEnvironmentPath -Values @(
        Get-DotfilesEnvironmentMapValue -Map $machine -Name 'Path'
        Get-DotfilesEnvironmentMapValue -Map $user -Name 'Path'
    )

    if (-not [string]::IsNullOrWhiteSpace($path)) {
        $map['Path'] = $path
    }

    return , $map
}

function Initialize-DotfilesEnvironmentBaseline {
    [CmdletBinding()]
    param()

    if ($null -ne $global:DotfilesEnvironmentBaseline) {
        return
    }

    $global:DotfilesEnvironmentBaseline = [pscustomobject]@{
        Managed       = Get-DotfilesPersistedEnvironmentMap
        PathLikeNames = @('Path', 'PSModulePath')
    }
}

function Split-DotfilesEnvironmentPath {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [string] $Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return @()
    }

    $separator = [regex]::Escape([string] [System.IO.Path]::PathSeparator)
    return @(
        $Value -split $separator |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    )
}

function Add-DotfilesPathEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]] $Entries,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.HashSet[string]] $Seen,

        [Parameter(Mandatory = $true)]
        [string] $Entry
    )

    if ([string]::IsNullOrWhiteSpace($Entry)) {
        return
    }

    if ($Seen.Add($Entry)) {
        $Entries.Add($Entry)
    }
}

function New-DotfilesPathEntrySet {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [string[]] $Entries = @()
    )

    $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($entry in $Entries) {
        if (-not [string]::IsNullOrWhiteSpace($entry)) {
            [void] $set.Add($entry)
        }
    }

    return , $set
}

function Merge-DotfilesEnvironmentPath {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [string] $CurrentValue,

        [Parameter()]
        [AllowNull()]
        [string] $ManagedValue,

        [Parameter()]
        [AllowNull()]
        [string] $TargetValue,

        [Parameter()]
        [switch] $Force
    )

    if ($Force) {
        return [string] $TargetValue
    }

    $currentEntries = @(Split-DotfilesEnvironmentPath -Value $CurrentValue)
    $managedEntries = @(Split-DotfilesEnvironmentPath -Value $ManagedValue)
    $targetEntries = @(Split-DotfilesEnvironmentPath -Value $TargetValue)
    $currentSet = New-DotfilesPathEntrySet -Entries $currentEntries
    $managedSet = New-DotfilesPathEntrySet -Entries $managedEntries
    $merged = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($entry in $targetEntries) {
        if ($managedSet.Contains($entry) -and -not $currentSet.Contains($entry)) {
            continue
        }

        Add-DotfilesPathEntry -Entries $merged -Seen $seen -Entry $entry
    }

    foreach ($entry in $currentEntries) {
        if ($managedSet.Contains($entry)) {
            continue
        }

        Add-DotfilesPathEntry -Entries $merged -Seen $seen -Entry $entry
    }

    return ($merged.ToArray() -join [System.IO.Path]::PathSeparator)
}

function Set-DotfilesProcessEnvironmentVariable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter()]
        [AllowNull()]
        [string] $Value
    )

    if ($null -eq $Value) {
        Remove-Item -LiteralPath "Env:$Name" -ErrorAction SilentlyContinue
        return
    }

    Set-Item -LiteralPath "Env:$Name" -Value $Value
}

function Sync-DotfilesEnvironment {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter()]
        [switch] $Force,

        [Parameter()]
        [switch] $PassThru
    )

    Initialize-DotfilesEnvironmentBaseline

    $managed = $global:DotfilesEnvironmentBaseline.Managed
    $target = Get-DotfilesPersistedEnvironmentMap
    $current = Get-DotfilesProcessEnvironmentMap
    $pathLikeNames = @($global:DotfilesEnvironmentBaseline.PathLikeNames)
    $updated = 0
    $removed = 0
    $preserved = 0

    if (-not $PSCmdlet.ShouldProcess('current PowerShell process', 'reload persisted environment variables')) {
        return
    }

    foreach ($name in $pathLikeNames) {
        $currentValue = Get-DotfilesEnvironmentMapValue -Map $current -Name $name
        $managedValue = Get-DotfilesEnvironmentMapValue -Map $managed -Name $name
        $targetValue = Get-DotfilesEnvironmentMapValue -Map $target -Name $name
        $nextValue = Merge-DotfilesEnvironmentPath `
            -CurrentValue $currentValue `
            -ManagedValue $managedValue `
            -TargetValue $targetValue `
            -Force:$Force

        if ($currentValue -ne $nextValue) {
            Set-DotfilesProcessEnvironmentVariable -Name $name -Value $nextValue
            $updated++
        }

        if ($target.ContainsKey($name)) {
            $managed[$name] = $target[$name]
        }
        else {
            [void] $managed.Remove($name)
        }
    }

    $names = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($key in $managed.Keys) {
        [void] $names.Add($key)
    }

    foreach ($key in $target.Keys) {
        [void] $names.Add($key)
    }

    foreach ($name in $names) {
        if ($pathLikeNames -contains $name) {
            continue
        }

        $currentHasValue = $current.ContainsKey($name)
        $managedHasValue = $managed.ContainsKey($name)
        $targetHasValue = $target.ContainsKey($name)
        $isLocallyChanged = $false

        if (-not $Force) {
            if ($currentHasValue -and $managedHasValue) {
                $isLocallyChanged = $current[$name] -ne $managed[$name]
            }
            elseif ($currentHasValue -and -not $managedHasValue -and $targetHasValue) {
                $isLocallyChanged = $true
            }
            elseif (-not $currentHasValue -and $managedHasValue -and $targetHasValue) {
                $isLocallyChanged = $true
            }
        }

        if ($isLocallyChanged) {
            $preserved++
        }
        elseif ($targetHasValue) {
            if (-not $currentHasValue -or $current[$name] -ne $target[$name]) {
                Set-DotfilesProcessEnvironmentVariable -Name $name -Value $target[$name]
                $updated++
            }
        }
        elseif ($currentHasValue) {
            Set-DotfilesProcessEnvironmentVariable -Name $name -Value $null
            $removed++
        }

        if ($targetHasValue) {
            $managed[$name] = $target[$name]
        }
        else {
            [void] $managed.Remove($name)
        }
    }

    $summary = [pscustomobject]@{
        Updated   = $updated
        Removed   = $removed
        Preserved = $preserved
        Forced    = [bool] $Force
    }

    if ($PassThru) {
        return $summary
    }

    Write-Host "Environment reloaded: $updated updated, $removed removed, $preserved local preserved."
}

function reload-env {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter()]
        [switch] $Force,

        [Parameter()]
        [switch] $PassThru
    )

    Sync-DotfilesEnvironment -Force:$Force -PassThru:$PassThru -WhatIf:$WhatIfPreference
}

function reload-terminal {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter()]
        [switch] $Force,

        [Parameter()]
        [switch] $PassThru
    )

    Sync-DotfilesEnvironment -Force:$Force -PassThru:$PassThru -WhatIf:$WhatIfPreference
}

Initialize-DotfilesEnvironmentBaseline
