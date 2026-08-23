# ----- Java version switcher -----

function ConvertTo-DotfilesJavaMajorVersion {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Version
    )

    $match = [regex]::Match($Version.Trim(), '^(?:1\.)?(?<major>\d+)')

    if (-not $match.Success) {
        throw "Cannot determine Java major version from '$Version'."
    }

    return [int] $match.Groups['major'].Value
}

function Get-DotfilesJavaVersionSortKey {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Version
    )

    $parts = @(
        [regex]::Matches($Version, '\d+') |
            Select-Object -First 4 |
            ForEach-Object { [int64] $_.Value }
    )

    while ($parts.Count -lt 4) {
        $parts += 0
    }

    return '{0:D10}.{1:D10}.{2:D10}.{3:D10}' -f $parts[0], $parts[1], $parts[2], $parts[3]
}

function Resolve-DotfilesJavaComparablePath {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [string] $Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $null
    }

    $expanded = [Environment]::ExpandEnvironmentVariables($Path.Trim().Trim('"'))

    try {
        return [System.IO.Path]::GetFullPath($expanded).TrimEnd(
            [System.IO.Path]::DirectorySeparatorChar,
            [System.IO.Path]::AltDirectorySeparatorChar
        )
    }
    catch {
        return $expanded.TrimEnd('\', '/')
    }
}

function New-DotfilesJavaInstallation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Version,

        [Parameter(Mandatory = $true)]
        [string] $InstallationPath,

        [Parameter(Mandatory = $true)]
        [string] $Source
    )

    $resolvedHome = Resolve-DotfilesJavaComparablePath -Path $InstallationPath

    return [pscustomobject]@{
        Version      = $Version
        MajorVersion = ConvertTo-DotfilesJavaMajorVersion -Version $Version
        Home         = $resolvedHome
        JavaPath     = Join-Path $resolvedHome 'bin\java.exe'
        Source       = $Source
        SortKey      = Get-DotfilesJavaVersionSortKey -Version $Version
    }
}

function Get-DotfilesJavaRegistryCandidates {
    [CmdletBinding()]
    param()

    $roots = @(
        'HKLM:\SOFTWARE\JavaSoft\JDK'
        'HKLM:\SOFTWARE\Microsoft\JDK'
        'HKLM:\SOFTWARE\Eclipse Adoptium\JDK'
        'HKLM:\SOFTWARE\WOW6432Node\JavaSoft\JDK'
    )

    return @(
        foreach ($root in $roots) {
            if (-not (Test-Path -LiteralPath $root)) {
                continue
            }

            $keys = @(
                Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
                Get-ChildItem -LiteralPath $root -Recurse -ErrorAction SilentlyContinue
            )

            foreach ($key in $keys) {
                $properties = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue

                if ($null -eq $properties) {
                    continue
                }

                $candidatePath = @(
                    $properties.JavaHome
                    $properties.Path
                ) | Where-Object {
                    $_ -is [string] -and
                    -not [string]::IsNullOrWhiteSpace($_) -and
                    [System.IO.Path]::IsPathRooted([Environment]::ExpandEnvironmentVariables($_))
                } | Select-Object -First 1

                if ([string]::IsNullOrWhiteSpace([string] $candidatePath)) {
                    continue
                }

                $versionMatch = [regex]::Match($key.Name, '(?i)\\JDK\\(?<version>[^\\]+)')

                if (-not $versionMatch.Success) {
                    continue
                }

                New-DotfilesJavaInstallation `
                    -Version $versionMatch.Groups['version'].Value `
                    -InstallationPath ([string] $candidatePath) `
                    -Source $key.Name
            }
        }
    )
}

function Get-DotfilesJavaEnvironmentCandidates {
    [CmdletBinding()]
    param()

    return @(
        foreach ($target in @('Process', 'User', 'Machine')) {
            $environmentPath = [Environment]::GetEnvironmentVariable(
                'JAVA_HOME',
                [EnvironmentVariableTarget]::$target
            )

            if ([string]::IsNullOrWhiteSpace($environmentPath)) {
                continue
            }

            $name = Split-Path -Leaf (Resolve-DotfilesJavaComparablePath -Path $environmentPath)
            $match = [regex]::Match($name, '(?i)(?:jdk[-_ ]*)?(?<version>\d+(?:[._]\d+)*)')

            if ($match.Success) {
                New-DotfilesJavaInstallation `
                    -Version ($match.Groups['version'].Value -replace '_', '.') `
                    -InstallationPath $environmentPath `
                    -Source "$target environment"
            }
        }
    )
}

function Get-DotfilesJavaInstallations {
    [CmdletBinding()]
    param()

    $byHome = [System.Collections.Generic.Dictionary[string, object]]::new(
        [System.StringComparer]::OrdinalIgnoreCase
    )

    foreach ($candidate in @(
        Get-DotfilesJavaRegistryCandidates
        Get-DotfilesJavaEnvironmentCandidates
    )) {
        if ([string]::IsNullOrWhiteSpace($candidate.Home)) {
            continue
        }

        if (-not (Test-Path -LiteralPath $candidate.JavaPath -PathType Leaf)) {
            continue
        }

        if (-not $byHome.ContainsKey($candidate.Home)) {
            $byHome[$candidate.Home] = $candidate
        }
    }

    return @(
        $byHome.Values |
            Sort-Object -Property @{ Expression = 'SortKey'; Descending = $true }, Home
    )
}

function Resolve-DotfilesJavaInstallation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Version,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]] $Installations
    )

    $exact = @(
        $Installations |
            Where-Object { $_.Version -eq $Version } |
            Sort-Object -Property @{ Expression = 'SortKey'; Descending = $true }
    )

    if ($exact.Count -gt 0) {
        return $exact[0]
    }

    $major = ConvertTo-DotfilesJavaMajorVersion -Version $Version
    $matching = @(
        $Installations |
            Where-Object { $_.MajorVersion -eq $major } |
            Sort-Object -Property @{ Expression = 'SortKey'; Descending = $true }
    )

    if ($matching.Count -eq 0) {
        $available = @($Installations | ForEach-Object { $_.Version }) -join ', '
        $suffix = if ([string]::IsNullOrWhiteSpace($available)) {
            'No valid JDK installations were discovered.'
        }
        else {
            "Available versions: $available."
        }

        throw "Cannot find JDK $Version. $suffix"
    }

    return $matching[0]
}

function Get-DotfilesJavaSwitchRoot {
    [CmdletBinding()]
    param()

    if (-not [string]::IsNullOrWhiteSpace($env:DOTFILES_JAVA_SWITCH_ROOT)) {
        return Resolve-DotfilesJavaComparablePath -Path $env:DOTFILES_JAVA_SWITCH_ROOT
    }

    $localData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    return Join-Path $localData 'dotfiles\java'
}

function Split-DotfilesJavaPath {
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

function Test-DotfilesJavaPathEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Entry,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [string[]] $JavaHomes,

        [Parameter()]
        [string] $SwitchHome,

        [Parameter()]
        [switch] $IncludeOraclePath
    )

    $resolvedEntry = Resolve-DotfilesJavaComparablePath -Path $Entry

    if ($IncludeOraclePath -and $resolvedEntry -match '(?i)\\Common Files(?: \(x86\))?\\Oracle\\Java\\javapath$') {
        return $true
    }

    $homes = @($JavaHomes)

    if (-not [string]::IsNullOrWhiteSpace($SwitchHome)) {
        $homes += $SwitchHome
    }

    foreach ($installationPath in $homes) {
        if ([string]::IsNullOrWhiteSpace($installationPath)) {
            continue
        }

        $bin = Resolve-DotfilesJavaComparablePath -Path (Join-Path $installationPath 'bin')

        if ([string]::Equals($resolvedEntry, $bin, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }

    return $false
}

function Merge-DotfilesJavaPath {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [string] $CurrentValue,

        [Parameter(Mandatory = $true)]
        [string] $SelectedHome,

        [Parameter()]
        [AllowEmptyCollection()]
        [string[]] $JavaHomes = @(),

        [Parameter()]
        [string] $SwitchHome,

        [Parameter()]
        [switch] $IncludeOraclePath
    )

    $entries = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase
    )
    $selectedBin = Join-Path $SelectedHome 'bin'
    $entries.Add($selectedBin)
    [void] $seen.Add((Resolve-DotfilesJavaComparablePath -Path $selectedBin))

    foreach ($entry in Split-DotfilesJavaPath -Value $CurrentValue) {
        if (Test-DotfilesJavaPathEntry `
            -Entry $entry `
            -JavaHomes $JavaHomes `
            -SwitchHome $SwitchHome `
            -IncludeOraclePath:$IncludeOraclePath) {
            continue
        }

        $key = Resolve-DotfilesJavaComparablePath -Path $entry

        if ($seen.Add($key)) {
            $entries.Add($entry)
        }
    }

    return $entries.ToArray() -join [System.IO.Path]::PathSeparator
}

function Get-DotfilesJavaPathBlockers {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [string[]] $JavaHomes,

        [Parameter()]
        [string] $SwitchHome
    )

    return @(
        foreach ($entry in Split-DotfilesJavaPath -Value $Path) {
            if (Test-DotfilesJavaPathEntry `
                -Entry $entry `
                -JavaHomes $JavaHomes `
                -SwitchHome $SwitchHome `
                -IncludeOraclePath) {
                $entry
            }
        }
    )
}

function New-DotfilesJavaSwitchPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Installation,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]] $Installations,

        [Parameter(Mandatory = $true)]
        [string] $SwitchRoot,

        [Parameter()]
        [AllowNull()]
        [string] $ProcessPath,

        [Parameter()]
        [AllowNull()]
        [string] $UserPath,

        [Parameter()]
        [AllowNull()]
        [string] $MachinePath,

        [Parameter()]
        [AllowNull()]
        [string] $MachineJavaHome,

        [Parameter()]
        [switch] $SessionOnly
    )

    $resolvedSwitchRoot = Resolve-DotfilesJavaComparablePath -Path $SwitchRoot
    $switchHome = Join-Path $resolvedSwitchRoot 'current'
    $javaHomes = @($Installations | ForEach-Object { $_.Home })
    $selectedHome = if ($SessionOnly) { $Installation.Home } else { $switchHome }
    $processNextPath = Merge-DotfilesJavaPath `
        -CurrentValue $ProcessPath `
        -SelectedHome $selectedHome `
        -JavaHomes $javaHomes `
        -SwitchHome $switchHome `
        -IncludeOraclePath
    $userNextPath = if ($SessionOnly) {
        $UserPath
    }
    else {
        Merge-DotfilesJavaPath `
            -CurrentValue $UserPath `
            -SelectedHome $switchHome `
            -JavaHomes $javaHomes `
            -SwitchHome $switchHome `
            -IncludeOraclePath
    }

    return [pscustomobject]@{
        Version            = [string] $Installation.Version
        MajorVersion       = [int] $Installation.MajorVersion
        TargetHome         = [string] $Installation.Home
        SwitchRoot         = $resolvedSwitchRoot
        SwitchHome         = $switchHome
        SelectedHome       = $selectedHome
        ProcessPath        = $processNextPath
        UserPath           = $userNextPath
        Persistent         = -not [bool] $SessionOnly
        MachinePathBlockers = @(
            Get-DotfilesJavaPathBlockers `
                -Path $MachinePath `
                -JavaHomes $javaHomes `
                -SwitchHome $switchHome
        )
        MachineJavaHome    = $MachineJavaHome
    }
}

function Test-DotfilesJavaChildPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Parent,

        [Parameter(Mandatory = $true)]
        [string] $Child
    )

    $parentPath = Resolve-DotfilesJavaComparablePath -Path $Parent
    $childPath = Resolve-DotfilesJavaComparablePath -Path $Child
    $prefix = $parentPath + [System.IO.Path]::DirectorySeparatorChar
    return $childPath.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Set-DotfilesJavaJunction {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $SwitchRoot,

        [Parameter(Mandatory = $true)]
        [string] $TargetHome
    )

    $root = Resolve-DotfilesJavaComparablePath -Path $SwitchRoot
    $target = Resolve-DotfilesJavaComparablePath -Path $TargetHome
    $current = Join-Path $root 'current'

    if (-not (Test-Path -LiteralPath (Join-Path $target 'bin\java.exe') -PathType Leaf)) {
        throw "JDK home does not contain bin\java.exe: $target"
    }

    if (-not (Test-DotfilesJavaChildPath -Parent $root -Child $current)) {
        throw "Refusing to manage a Java junction outside switch root '$root': $current"
    }

    $existing = Get-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue

    if ($null -ne $existing) {
        if (-not ($existing.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
            throw "Java switch path exists and is not a link: $current"
        }

        $existingTarget = Resolve-DotfilesJavaComparablePath -Path (@($existing.Target) | Select-Object -First 1)

        if ([string]::Equals($existingTarget, $target, [System.StringComparison]::OrdinalIgnoreCase)) {
            return [pscustomobject]@{
                Status = 'unchanged'
                Path   = $current
                Target = $target
            }
        }
    }

    if (-not $PSCmdlet.ShouldProcess($current, "Point Java switch junction to '$target'")) {
        return [pscustomobject]@{
            Status = 'would-switch'
            Path   = $current
            Target = $target
        }
    }

    [void] (New-Item -ItemType Directory -Path $root -Force)
    $nonce = [guid]::NewGuid().ToString('N')
    $next = Join-Path $root "current.next.$nonce"
    $previous = Join-Path $root "current.previous.$nonce"

    if (-not (Test-DotfilesJavaChildPath -Parent $root -Child $next) -or
        -not (Test-DotfilesJavaChildPath -Parent $root -Child $previous)) {
        throw 'Refusing to create temporary Java junctions outside the switch root.'
    }

    try {
        [void] (New-Item -ItemType Junction -Path $next -Target $target -ErrorAction Stop)

        if ($null -ne $existing) {
            Move-Item -LiteralPath $current -Destination $previous -ErrorAction Stop
        }

        try {
            Move-Item -LiteralPath $next -Destination $current -ErrorAction Stop
        }
        catch {
            if (Test-Path -LiteralPath $previous) {
                Move-Item -LiteralPath $previous -Destination $current -ErrorAction SilentlyContinue
            }

            throw
        }

        if (Test-Path -LiteralPath $previous) {
            Remove-Item -LiteralPath $previous -Force -ErrorAction Stop
        }
    }
    finally {
        if (Test-Path -LiteralPath $next) {
            Remove-Item -LiteralPath $next -Force -ErrorAction SilentlyContinue
        }
    }

    return [pscustomobject]@{
        Status = 'switched'
        Path   = $current
        Target = $target
    }
}

function Invoke-DotfilesJavaSwitchPlan {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Plan
    )

    $junction = $null

    if ($Plan.Persistent) {
        $junction = Set-DotfilesJavaJunction `
            -SwitchRoot $Plan.SwitchRoot `
            -TargetHome $Plan.TargetHome `
            -WhatIf:$WhatIfPreference

        if ($PSCmdlet.ShouldProcess('current user environment', 'Persist Java switch variables')) {
            [Environment]::SetEnvironmentVariable(
                'JAVA_HOME',
                $Plan.SwitchHome,
                [EnvironmentVariableTarget]::User
            )
            [Environment]::SetEnvironmentVariable(
                'DOTFILES_JAVA_VERSION',
                [string] $Plan.MajorVersion,
                [EnvironmentVariableTarget]::User
            )
            [Environment]::SetEnvironmentVariable(
                'Path',
                $Plan.UserPath,
                [EnvironmentVariableTarget]::User
            )
        }
    }

    if ($PSCmdlet.ShouldProcess('current PowerShell process', "Activate JDK $($Plan.Version)")) {
        $env:JAVA_HOME = $Plan.SelectedHome
        $env:DOTFILES_JAVA_VERSION = [string] $Plan.MajorVersion
        $env:Path = $Plan.ProcessPath
    }

    return [pscustomobject]@{
        Version             = $Plan.Version
        MajorVersion        = $Plan.MajorVersion
        JavaHome            = $Plan.SelectedHome
        TargetHome          = $Plan.TargetHome
        Persistent          = $Plan.Persistent
        JunctionStatus      = if ($null -eq $junction) { 'not-used' } else { $junction.Status }
        MachinePathBlockers = @($Plan.MachinePathBlockers)
        MachineJavaHome     = $Plan.MachineJavaHome
    }
}

function Get-JavaInstallations {
    [CmdletBinding()]
    param()

    return @(Get-DotfilesJavaInstallations)
}

function Get-JavaVersion {
    [CmdletBinding()]
    param()

    $command = Get-Command java.exe -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    $installations = @(Get-DotfilesJavaInstallations)
    $switchHome = Join-Path (Get-DotfilesJavaSwitchRoot) 'current'
    $machinePathBlockers = @(
        Get-DotfilesJavaPathBlockers `
            -Path ([Environment]::GetEnvironmentVariable('Path', 'Machine')) `
            -JavaHomes @($installations | ForEach-Object { $_.Home }) `
            -SwitchHome $switchHome
    )

    return [pscustomobject]@{
        SelectedVersion    = $env:DOTFILES_JAVA_VERSION
        PersistedVersion   = [Environment]::GetEnvironmentVariable('DOTFILES_JAVA_VERSION', 'User')
        ProcessJavaHome    = $env:JAVA_HOME
        UserJavaHome       = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'User')
        MachineJavaHome    = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'Machine')
        JavaCommand        = if ($null -eq $command) { $null } else { $command.Source }
        GlobalPathReady    = $machinePathBlockers.Count -eq 0
        MachinePathBlockers = $machinePathBlockers
    }
}

function Use-Java {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidatePattern('^(?:1\.)?\d+(?:[._]\d+)*$')]
        [string] $Version,

        [Parameter()]
        [switch] $SessionOnly,

        [Parameter()]
        [switch] $PassThru
    )

    $installations = @(Get-DotfilesJavaInstallations)
    $installation = Resolve-DotfilesJavaInstallation `
        -Version ($Version -replace '_', '.') `
        -Installations $installations
    $plan = New-DotfilesJavaSwitchPlan `
        -Installation $installation `
        -Installations $installations `
        -SwitchRoot (Get-DotfilesJavaSwitchRoot) `
        -ProcessPath $env:Path `
        -UserPath ([Environment]::GetEnvironmentVariable('Path', 'User')) `
        -MachinePath ([Environment]::GetEnvironmentVariable('Path', 'Machine')) `
        -MachineJavaHome ([Environment]::GetEnvironmentVariable('JAVA_HOME', 'Machine')) `
        -SessionOnly:$SessionOnly
    $result = Invoke-DotfilesJavaSwitchPlan -Plan $plan -WhatIf:$WhatIfPreference

    if ($result.MachinePathBlockers.Count -gt 0 -and -not $SessionOnly) {
        Write-Warning (
            'System Path still contains Java entries that can shadow the user-level switch ' +
            'outside PowerShell: ' + ($result.MachinePathBlockers -join ', ')
        )
    }

    if (-not [string]::IsNullOrWhiteSpace($result.MachineJavaHome) -and -not $SessionOnly) {
        Write-Warning (
            "System JAVA_HOME remains '$($result.MachineJavaHome)'. " +
            'The user-level JAVA_HOME takes precedence for the current user.'
        )
    }

    if ($PassThru) {
        return $result
    }

    $scope = if ($SessionOnly) { 'current session' } else { 'current user' }
    Write-Host "Java $($result.Version) selected for ${scope}: $($result.JavaHome)"
}

function java11 {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter()]
        [switch] $SessionOnly,

        [Parameter()]
        [switch] $PassThru
    )

    Use-Java 11 `
        -SessionOnly:$SessionOnly `
        -PassThru:$PassThru `
        -WhatIf:$WhatIfPreference
}

function java25 {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter()]
        [switch] $SessionOnly,

        [Parameter()]
        [switch] $PassThru
    )

    Use-Java 25 `
        -SessionOnly:$SessionOnly `
        -PassThru:$PassThru `
        -WhatIf:$WhatIfPreference
}

function Initialize-DotfilesJavaSession {
    [CmdletBinding()]
    param()

    $selected = [Environment]::GetEnvironmentVariable('DOTFILES_JAVA_VERSION', 'User')
    $userJavaHome = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'User')

    if ([string]::IsNullOrWhiteSpace($selected) -or
        [string]::IsNullOrWhiteSpace($userJavaHome) -or
        -not (Test-Path -LiteralPath (Join-Path $userJavaHome 'bin\java.exe') -PathType Leaf)) {
        return
    }

    $installations = @(Get-DotfilesJavaInstallations)
    $env:JAVA_HOME = $userJavaHome
    $env:DOTFILES_JAVA_VERSION = $selected
    $env:Path = Merge-DotfilesJavaPath `
        -CurrentValue $env:Path `
        -SelectedHome $userJavaHome `
        -JavaHomes @($installations | ForEach-Object { $_.Home }) `
        -SwitchHome $userJavaHome `
        -IncludeOraclePath
}

Initialize-DotfilesJavaSession
