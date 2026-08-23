Set-StrictMode -Version Latest

function ConvertTo-DotfilesArray {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        $Value
    )

    if ($null -eq $Value) {
        return @()
    }

    if ($Value -is [System.Array]) {
        return @($Value)
    }

    return @($Value)
}

function Get-DotfilesObjectPropertyValue {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        $Object,

        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    if ($null -eq $Object) {
        return $null
    }

    $property = $Object.PSObject.Properties[$Name]

    if ($null -eq $property) {
        return $null
    }

    return $property.Value
}

function Read-DotfilesExtensionManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

    if (-not (Test-Path -LiteralPath $fullPath)) {
        throw "Dotfiles extension manifest is missing: $fullPath"
    }

    try {
        $manifest = Get-Content -LiteralPath $fullPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Unable to read dotfiles extension manifest '$fullPath': $($_.Exception.Message)"
    }

    return $manifest
}

function New-DotfilesExtensionManifestDiagnostic {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('error', 'warn')]
        [string] $Severity,

        [Parameter(Mandatory = $true)]
        [string] $Code,

        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [string] $Detail
    )

    return [pscustomobject]@{
        Severity = $Severity
        Code     = $Code
        Path     = $Path
        Detail   = $Detail
    }
}

function Add-DotfilesExtensionManifestDiagnostic {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Diagnostics,

        [Parameter(Mandatory = $true)]
        [ValidateSet('error', 'warn')]
        [string] $Severity,

        [Parameter(Mandatory = $true)]
        [string] $Code,

        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [string] $Detail
    )

    $Diagnostics.Add((New-DotfilesExtensionManifestDiagnostic -Severity $Severity -Code $Code -Path $Path -Detail $Detail))
}

function Test-DotfilesManifestObject {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        $Value
    )

    return $null -ne $Value -and $Value -is [pscustomobject]
}

function Test-DotfilesManifestArray {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        $Value
    )

    return $null -ne $Value -and $Value -is [System.Array]
}

function Test-DotfilesManifestNonEmptyString {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        $Value
    )

    return $Value -is [string] -and -not [string]::IsNullOrWhiteSpace($Value)
}

function Test-DotfilesManifestStringArray {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        $Value,

        [Parameter()]
        [switch] $RequireNonEmpty
    )

    if ($null -eq $Value -or (Test-DotfilesManifestObject -Value $Value)) {
        return $false
    }

    $items = @(ConvertTo-DotfilesArray -Value $Value)

    if ($RequireNonEmpty -and $items.Count -eq 0) {
        return $false
    }

    foreach ($item in $items) {
        if (-not (Test-DotfilesManifestNonEmptyString -Value $item)) {
            return $false
        }
    }

    return $true
}

function Get-DotfilesManifestPropertyNames {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        $Object
    )

    if (-not (Test-DotfilesManifestObject -Value $Object)) {
        return @()
    }

    return @($Object.PSObject.Properties | Select-Object -ExpandProperty Name)
}

function Get-DotfilesExtensionManifestDiagnostics {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Manifest,

        [Parameter()]
        [string] $Path = 'dotfiles.extensions.json'
    )

    $diagnostics = New-Object System.Collections.Generic.List[object]

    if (-not (Test-DotfilesManifestObject -Value $Manifest)) {
        Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'manifest-not-object' -Path '$' -Detail "Extension manifest must be a JSON object: $Path"
        return @($diagnostics.ToArray())
    }

    if ($Manifest.version -ne 1) {
        Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'invalid-version' -Path 'version' -Detail 'Manifest version must be 1.'
    }

    $profiles = Get-DotfilesObjectPropertyValue -Object $Manifest -Name 'profiles'
    $extensions = Get-DotfilesObjectPropertyValue -Object $Manifest -Name 'extensions'
    $extensionIds = [ordered]@{}
    $extensionProfileCounts = @{}

    if (-not (Test-DotfilesManifestObject -Value $profiles)) {
        Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'profiles-not-object' -Path 'profiles' -Detail 'Manifest must contain a profiles object.'
    }

    if (-not (Test-DotfilesManifestArray -Value $extensions)) {
        Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'extensions-not-array' -Path 'extensions' -Detail 'Manifest must contain an extensions array.'
    }
    else {
        $extensionIndex = 0

        foreach ($extension in @($extensions)) {
            $extensionPath = "extensions[$extensionIndex]"

            if (-not (Test-DotfilesManifestObject -Value $extension)) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'extension-not-object' -Path $extensionPath -Detail 'Extension entry must be an object.'
                $extensionIndex++
                continue
            }

            $id = Get-DotfilesObjectPropertyValue -Object $extension -Name 'id'
            $name = Get-DotfilesObjectPropertyValue -Object $extension -Name 'name'
            $kind = Get-DotfilesObjectPropertyValue -Object $extension -Name 'kind'
            $role = Get-DotfilesObjectPropertyValue -Object $extension -Name 'role'
            $usedBy = Get-DotfilesObjectPropertyValue -Object $extension -Name 'usedBy'
            $detect = Get-DotfilesObjectPropertyValue -Object $extension -Name 'detect'
            $install = Get-DotfilesObjectPropertyValue -Object $extension -Name 'install'
            $postInstall = Get-DotfilesObjectPropertyValue -Object $extension -Name 'postInstall'

            if (-not (Test-DotfilesManifestNonEmptyString -Value $id)) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'missing-extension-id' -Path "$extensionPath.id" -Detail 'Extension id must be a non-empty string.'
            }
            elseif ($id -notmatch '^[a-z0-9][a-z0-9-]*$') {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'invalid-extension-id' -Path "$extensionPath.id" -Detail "Extension id '$id' must match ^[a-z0-9][a-z0-9-]*$."
            }
            elseif ($extensionIds.Contains($id)) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'duplicate-extension-id' -Path "$extensionPath.id" -Detail "Duplicate extension id '$id'."
            }
            else {
                $extensionIds[$id] = $extension
                $extensionProfileCounts[$id] = 0
            }

            if (-not (Test-DotfilesManifestNonEmptyString -Value $name)) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'missing-extension-name' -Path "$extensionPath.name" -Detail 'Extension name must be a non-empty string.'
            }

            if ($kind -notin @('cli', 'powershell-module', 'capability')) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'invalid-extension-kind' -Path "$extensionPath.kind" -Detail "Extension kind must be one of: cli, powershell-module, capability."
            }

            if ($role -notin @('required', 'optional')) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'invalid-extension-role' -Path "$extensionPath.role" -Detail "Extension role must be one of: required, optional."
            }

            if (-not (Test-DotfilesManifestStringArray -Value $usedBy -RequireNonEmpty)) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'invalid-used-by' -Path "$extensionPath.usedBy" -Detail 'usedBy must be a non-empty array of non-empty strings.'
            }

            if (-not (Test-DotfilesManifestObject -Value $detect)) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'detect-not-object' -Path "$extensionPath.detect" -Detail 'detect must be an object.'
            }
            else {
                $detectCommand = Get-DotfilesObjectPropertyValue -Object $detect -Name 'command'
                $detectModule = Get-DotfilesObjectPropertyValue -Object $detect -Name 'module'
                $detectProbe = Get-DotfilesObjectPropertyValue -Object $detect -Name 'probe'
                $detectWingetPackage = Get-DotfilesObjectPropertyValue -Object $detect -Name 'wingetPackage'
                $detectMethods = @(
                    if (Test-DotfilesManifestNonEmptyString -Value $detectCommand) { 'command' }
                    if (Test-DotfilesManifestNonEmptyString -Value $detectModule) { 'module' }
                    if (Test-DotfilesManifestNonEmptyString -Value $detectProbe) { 'probe' }
                )

                if ($detectMethods.Count -ne 1) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'invalid-detect-methods' -Path "$extensionPath.detect" -Detail 'detect must define exactly one non-empty primary method: command, module, or probe.'
                }

                if ($kind -eq 'cli' -and -not (Test-DotfilesManifestNonEmptyString -Value $detectCommand)) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'cli-detect-command-required' -Path "$extensionPath.detect.command" -Detail 'CLI extensions must use detect.command.'
                }

                if ($kind -eq 'powershell-module' -and -not (Test-DotfilesManifestNonEmptyString -Value $detectModule)) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'module-detect-module-required' -Path "$extensionPath.detect.module" -Detail 'PowerShell module extensions must use detect.module.'
                }

                if ($kind -eq 'capability' -and -not (Test-DotfilesManifestNonEmptyString -Value $detectProbe)) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'capability-detect-probe-required' -Path "$extensionPath.detect.probe" -Detail 'Capability extensions must use detect.probe.'
                }

                if ($null -ne $detectWingetPackage -and $detectWingetPackage -isnot [bool]) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'invalid-winget-package-detect' -Path "$extensionPath.detect.wingetPackage" -Detail 'detect.wingetPackage must be a boolean when present.'
                }
            }

            if ($null -eq $install) {
                if ($null -eq $postInstall) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'warn' -Code 'manual-extension-without-postinstall' -Path $extensionPath -Detail 'Extension has no install rule and no postInstall guidance.'
                }
            }
            elseif (-not (Test-DotfilesManifestObject -Value $install)) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'install-not-object' -Path "$extensionPath.install" -Detail 'install must be an object when present.'
            }
            else {
                $installMethod = Get-DotfilesObjectPropertyValue -Object $install -Name 'method'
                $installId = Get-DotfilesObjectPropertyValue -Object $install -Name 'id'
                $installName = Get-DotfilesObjectPropertyValue -Object $install -Name 'name'

                if ($installMethod -notin @('winget', 'powershell-module')) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'invalid-install-method' -Path "$extensionPath.install.method" -Detail "install.method must be one of: winget, powershell-module."
                }

                if ($installMethod -eq 'winget' -and -not (Test-DotfilesManifestNonEmptyString -Value $installId)) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'winget-install-id-required' -Path "$extensionPath.install.id" -Detail 'winget install rules must define a non-empty id.'
                }

                if ($installMethod -eq 'powershell-module' -and -not (Test-DotfilesManifestNonEmptyString -Value $installName)) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'powershell-module-install-name-required' -Path "$extensionPath.install.name" -Detail 'powershell-module install rules must define a non-empty name.'
                }

                if (
                    (Test-DotfilesManifestObject -Value $detect) -and
                    (Get-DotfilesObjectPropertyValue -Object $detect -Name 'wingetPackage') -eq $true -and
                    -not ($kind -eq 'cli' -and $installMethod -eq 'winget')
                ) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'winget-package-detect-not-supported' -Path "$extensionPath.detect.wingetPackage" -Detail 'detect.wingetPackage is only valid for CLI extensions installed through winget.'
                }
            }

            if ($null -ne $postInstall -and -not (Test-DotfilesManifestStringArray -Value $postInstall -RequireNonEmpty)) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'invalid-postinstall' -Path "$extensionPath.postInstall" -Detail 'postInstall must be a non-empty array of non-empty strings when present.'
            }

            $extensionIndex++
        }
    }

    if (Test-DotfilesManifestObject -Value $profiles) {
        foreach ($profileName in Get-DotfilesManifestPropertyNames -Object $profiles) {
            $profilePath = "profiles.$profileName"
            $profileIds = Get-DotfilesObjectPropertyValue -Object $profiles -Name $profileName

            if (-not (Test-DotfilesManifestStringArray -Value $profileIds -RequireNonEmpty)) {
                Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'invalid-profile' -Path $profilePath -Detail 'Profile must be a non-empty array of non-empty extension ids.'
                continue
            }

            $seenProfileIds = @{}

            foreach ($profileId in @($profileIds)) {
                if (-not $extensionIds.Contains($profileId)) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'error' -Code 'unknown-profile-extension' -Path $profilePath -Detail "Profile '$profileName' references unknown extension '$profileId'."
                    continue
                }

                if ($seenProfileIds.ContainsKey($profileId)) {
                    Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'warn' -Code 'duplicate-profile-extension' -Path $profilePath -Detail "Profile '$profileName' contains duplicate extension '$profileId'."
                }
                else {
                    $seenProfileIds[$profileId] = $true
                    $extensionProfileCounts[$profileId] = [int] $extensionProfileCounts[$profileId] + 1
                }
            }
        }
    }

    foreach ($extensionId in @($extensionIds.Keys)) {
        if ([int] $extensionProfileCounts[$extensionId] -eq 0) {
            Add-DotfilesExtensionManifestDiagnostic -Diagnostics $diagnostics -Severity 'warn' -Code 'extension-not-in-profile' -Path "extensions.$extensionId" -Detail "Extension '$extensionId' is not included in any profile."
        }
    }

    return @($diagnostics.ToArray())
}

function Assert-DotfilesExtensionManifestValid {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Manifest,

        [Parameter()]
        [string] $Path = 'dotfiles.extensions.json'
    )

    $diagnostics = @(Get-DotfilesExtensionManifestDiagnostics -Manifest $Manifest -Path $Path)
    $errors = @($diagnostics | Where-Object { $_.Severity -eq 'error' })

    if ($errors.Count -gt 0) {
        $details = @($errors | Select-Object -First 8 | ForEach-Object { "$($_.Path): $($_.Detail)" })
        throw "Dotfiles extension manifest is invalid: $($details -join ' | ')"
    }

    return $diagnostics
}

function Get-DotfilesExtensionCatalog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RepositoryRoot)
    $manifestPath = Join-Path $root 'dotfiles.extensions.json'
    $manifest = Read-DotfilesExtensionManifest -Path $manifestPath
    Assert-DotfilesExtensionManifestValid -Manifest $manifest -Path $manifestPath | Out-Null
    $byId = @{}

    foreach ($extension in @(ConvertTo-DotfilesArray -Value $manifest.extensions)) {
        $byId[$extension.id] = $extension
    }

    return [pscustomobject]@{
        Root     = $root
        Path     = $manifestPath
        Manifest = $manifest
        ById     = $byId
    }
}

function Get-DotfilesExtensionProfileNames {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Catalog
    )

    if ($null -eq $Catalog.Manifest.profiles) {
        return @()
    }

    return @($Catalog.Manifest.profiles.PSObject.Properties | Select-Object -ExpandProperty Name)
}

function Get-DotfilesExtensionProfileIds {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Catalog,

        [Parameter()]
        [string] $Profile = 'Default'
    )

    $profileProperty = $Catalog.Manifest.profiles.PSObject.Properties[$Profile]

    if ($null -eq $profileProperty) {
        $knownProfiles = (Get-DotfilesExtensionProfileNames -Catalog $Catalog) -join ', '
        throw "Unknown dotfiles extension profile '$Profile'. Known profiles: $knownProfiles"
    }

    return @(ConvertTo-DotfilesArray -Value $profileProperty.Value)
}

function Resolve-DotfilesExtensionSelection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Catalog,

        [Parameter()]
        [string] $Profile = 'Default',

        [Parameter()]
        [string[]] $IncludeExtension = @(),

        [Parameter()]
        [string[]] $ExcludeExtension = @()
    )

    $selected = [ordered]@{}
    $disabled = [ordered]@{}

    foreach ($id in Get-DotfilesExtensionProfileIds -Catalog $Catalog -Profile $Profile) {
        if (-not $Catalog.ById.ContainsKey($id)) {
            throw "Profile '$Profile' references unknown extension '$id'."
        }

        $selected[$id] = $true
    }

    foreach ($id in @(ConvertTo-DotfilesArray -Value $IncludeExtension)) {
        if ([string]::IsNullOrWhiteSpace($id)) {
            continue
        }

        if (-not $Catalog.ById.ContainsKey($id)) {
            throw "Unknown extension in -IncludeExtension: $id"
        }

        $selected[$id] = $true
    }

    foreach ($id in @(ConvertTo-DotfilesArray -Value $ExcludeExtension)) {
        if ([string]::IsNullOrWhiteSpace($id)) {
            continue
        }

        if (-not $Catalog.ById.ContainsKey($id)) {
            throw "Unknown extension in -ExcludeExtension: $id"
        }

        if ($selected.Contains($id)) {
            $selected.Remove($id)
        }

        $disabled[$id] = $true
    }

    return [pscustomobject]@{
        Profile     = $Profile
        SelectedIds = @($selected.Keys)
        DisabledIds = @($disabled.Keys)
    }
}

function Get-DotfilesExtensionById {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Catalog,

        [Parameter(Mandatory = $true)]
        [string] $Id
    )

    if (-not $Catalog.ById.ContainsKey($Id)) {
        throw "Unknown extension: $Id"
    }

    return $Catalog.ById[$Id]
}

function Invoke-DotfilesTemperatureProbe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Catalog
    )

    $probeScript = Join-Path $Catalog.Root 'scripts\runtime\get-cpu-temperature.ps1'

    if (-not (Test-Path -LiteralPath $probeScript)) {
        return $null
    }

    $runner = Get-Command pwsh -ErrorAction SilentlyContinue

    if ($null -eq $runner) {
        $runner = Get-Command powershell.exe -ErrorAction SilentlyContinue
    }

    if ($null -eq $runner) {
        return $null
    }

    $commandResult = Invoke-DotfilesExternalCommand `
        -FilePath $runner.Source `
        -ArgumentList @(
            '-NoLogo',
            '-NoProfile',
            '-NonInteractive',
            '-File', $probeScript
        ) `
        -OutputMode Capture `
        -TimeoutSeconds 15

    if ($commandResult.TimedOut -or $commandResult.ExitCode -ne 0) {
        return $null
    }

    $temperature = 0
    $rawValue = [string]($commandResult.StdOutTail | Select-Object -First 1)

    if (-not [int]::TryParse($rawValue, [ref] $temperature)) {
        return $null
    }

    if ($temperature -le 0 -or $temperature -ge 130) {
        return $null
    }

    return $temperature
}

function Get-DotfilesWingetPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id
    )

    $winget = Get-Command winget -ErrorAction SilentlyContinue

    if ($null -eq $winget) {
        return $null
    }

    $commandResult = Invoke-DotfilesExternalCommand `
        -FilePath $winget.Source `
        -ArgumentList @(
            'list',
            '--id', $Id,
            '--exact',
            '--source', 'winget',
            '--accept-source-agreements',
            '--disable-interactivity'
        ) `
        -OutputMode Capture `
        -TimeoutSeconds 30

    if ($commandResult.TimedOut -or $commandResult.ExitCode -ne 0) {
        return $null
    }

    $matchingLine = @(
        @($commandResult.StdOutTail + $commandResult.StdErrTail) |
            Where-Object { [string] $_ -match [regex]::Escape($Id) } |
            Select-Object -First 1
    )

    if ($matchingLine.Count -eq 0) {
        return $null
    }

    return [pscustomobject]@{
        Id     = $Id
        Source = 'winget'
        Detail = [string] $matchingLine[0]
    }
}

function Get-DotfilesExtensionDetection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Catalog,

        [Parameter(Mandatory = $true)]
        [object] $Extension
    )

    $detect = Get-DotfilesObjectPropertyValue -Object $Extension -Name 'detect'

    if ($null -eq $detect) {
        return [pscustomobject]@{
            Found  = $false
            Source = $null
            Detail = 'No detection rule is defined.'
        }
    }

    $detectCommand = Get-DotfilesObjectPropertyValue -Object $detect -Name 'command'
    $detectModule = Get-DotfilesObjectPropertyValue -Object $detect -Name 'module'
    $detectProbe = Get-DotfilesObjectPropertyValue -Object $detect -Name 'probe'
    $detectWingetPackage = Get-DotfilesObjectPropertyValue -Object $detect -Name 'wingetPackage'
    $install = Get-DotfilesObjectPropertyValue -Object $Extension -Name 'install'
    $installMethod = Get-DotfilesObjectPropertyValue -Object $install -Name 'method'
    $wingetPackageId = Get-DotfilesObjectPropertyValue -Object $install -Name 'id'

    if (-not [string]::IsNullOrWhiteSpace($detectCommand)) {
        $command = Resolve-DotfilesExternalCommand -Name $detectCommand

        if ($command.Found) {
            return [pscustomobject]@{
                Found  = $true
                Source = $command.Source
                Detail = $command.Detail
            }
        }

        if ($detectWingetPackage -and $installMethod -eq 'winget' -and -not [string]::IsNullOrWhiteSpace($wingetPackageId)) {
            $package = Get-DotfilesWingetPackage -Id $wingetPackageId

            if ($null -ne $package) {
                return [pscustomobject]@{
                    Found  = $true
                    Source = $package.Id
                    Detail = "winget package '$($package.Id)' is installed, but command '$detectCommand' is not available on PATH."
                }
            }
        }

        return [pscustomobject]@{
            Found  = $false
            Source = $null
            Detail = $command.Detail
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($detectModule)) {
        $module = Get-Module -ListAvailable -Name $detectModule | Select-Object -First 1

        return [pscustomobject]@{
            Found  = $null -ne $module
            Source = if ($null -eq $module) { $null } else { $module.Path }
            Detail = if ($null -eq $module) { "PowerShell module '$detectModule' is not installed." } else { $module.Path }
        }
    }

    if ($detectProbe -eq 'CpuTemperatureProbe') {
        $temperature = Invoke-DotfilesTemperatureProbe -Catalog $Catalog

        return [pscustomobject]@{
            Found  = $null -ne $temperature
            Source = $null
            Detail = if ($null -eq $temperature) { 'No supported CPU temperature provider is available.' } else { "Current CPU temperature sample: ${temperature}C" }
        }
    }

    return [pscustomobject]@{
        Found  = $false
        Source = $null
        Detail = 'Unsupported detection rule.'
    }
}

function New-DotfilesExtensionResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Extension,

        [Parameter(Mandatory = $true)]
        [string] $Status,

        [Parameter()]
        [string] $Detail,

        [Parameter()]
        [string] $Source
    )

    return [pscustomobject]@{
        Id     = $Extension.id
        Name   = $Extension.name
        Kind   = $Extension.kind
        Role   = $Extension.role
        Status = $Status
        Source = $Source
        Detail = $Detail
    }
}

function Get-DotfilesExtensionInventory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Catalog,

        [Parameter(Mandatory = $true)]
        [object] $Selection
    )

    foreach ($id in $Selection.SelectedIds) {
        $extension = Get-DotfilesExtensionById -Catalog $Catalog -Id $id
        $detection = Get-DotfilesExtensionDetection -Catalog $Catalog -Extension $extension
        $status = if ($detection.Found) { 'found' } elseif ($extension.role -eq 'required') { 'missing' } else { 'optional-missing' }

        New-DotfilesExtensionResult -Extension $extension -Status $status -Source $detection.Source -Detail $detection.Detail
    }

    foreach ($id in $Selection.DisabledIds) {
        $extension = Get-DotfilesExtensionById -Catalog $Catalog -Id $id
        New-DotfilesExtensionResult -Extension $extension -Status 'disabled' -Detail 'Disabled by selection.'
    }
}

function Get-DotfilesExtensionDependencyResults {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Catalog,

        [Parameter(Mandatory = $true)]
        [object] $Selection
    )

    foreach ($item in Get-DotfilesExtensionInventory -Catalog $Catalog -Selection $Selection) {
        [pscustomobject]@{
            Name   = $item.Id
            Status = $item.Status
            Detail = $item.Detail
        }
    }
}

function Get-DotfilesOutputTail {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [string] $Text,

        [Parameter()]
        [ValidateRange(1, 200)]
        [int] $LineLimit = 40
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return @()
    }

    $lines = @($Text -split '\r?\n' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    if ($lines.Count -le $LineLimit) {
        return $lines
    }

    return @($lines | Select-Object -Last $LineLimit)
}

function Test-DotfilesWindowsAppsCommandPath {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [string] $Path
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        return $false
    }

    $windowsApps = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps'

    try {
        $fullPath = [System.IO.Path]::GetFullPath($Path)
        $windowsAppsPath = [System.IO.Path]::GetFullPath($windowsApps)
    }
    catch {
        return $false
    }

    return $fullPath.StartsWith($windowsAppsPath.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function Resolve-DotfilesExternalCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter()]
        [string[]] $AdditionalPath = @()
    )

    $skippedWindowsAppsShims = New-Object System.Collections.Generic.List[string]
    $candidates = @(Get-Command -All $Name -ErrorAction SilentlyContinue)

    foreach ($candidate in $candidates) {
        if ($candidate.CommandType -notin @(
            [System.Management.Automation.CommandTypes]::Application,
            [System.Management.Automation.CommandTypes]::ExternalScript
        )) {
            continue
        }

        $source = [string] $candidate.Source

        if (Test-DotfilesWindowsAppsCommandPath -Path $source) {
            $skippedWindowsAppsShims.Add($source)
            continue
        }

        return [pscustomobject]@{
            Found = $true
            Command = $candidate
            Source = $source
            IsAdditionalPath = $false
            SkippedWindowsAppsShims = @($skippedWindowsAppsShims.ToArray())
            Detail = $source
        }
    }

    foreach ($path in @($AdditionalPath)) {
        if ([string]::IsNullOrWhiteSpace($path)) {
            continue
        }

        $resolvedPath = Resolve-DotfilesFullPath -Path $path

        if (Test-DotfilesWindowsAppsCommandPath -Path $resolvedPath) {
            $skippedWindowsAppsShims.Add($resolvedPath)
            continue
        }

        if (Test-Path -LiteralPath $resolvedPath -PathType Leaf) {
            return [pscustomobject]@{
                Found = $true
                Command = $null
                Source = $resolvedPath
                IsAdditionalPath = $true
                SkippedWindowsAppsShims = @($skippedWindowsAppsShims.ToArray())
                Detail = $resolvedPath
            }
        }
    }

    $detail = if ($skippedWindowsAppsShims.Count -gt 0) {
        "Only WindowsApps app execution aliases were found for '$Name'; install a launchable executable or fix PATH. Skipped: $((@($skippedWindowsAppsShims.ToArray())) -join ', ')"
    }
    else {
        "Command '$Name' is not available on PATH."
    }

    return [pscustomobject]@{
        Found = $false
        Command = $null
        Source = ''
        IsAdditionalPath = $false
        SkippedWindowsAppsShims = @($skippedWindowsAppsShims.ToArray())
        Detail = $detail
    }
}

function New-DotfilesExternalCommandResult {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [Nullable[int]] $ExitCode,

        [Parameter()]
        [bool] $TimedOut = $false,

        [Parameter()]
        [bool] $StartFailed = $false,

        [Parameter()]
        [AllowEmptyString()]
        [string] $StartError = '',

        [Parameter()]
        [int] $DurationMs = 0,

        [Parameter()]
        [AllowEmptyString()]
        [string] $StdOut = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $StdErr = '',

        [Parameter()]
        [ValidateRange(1, 200)]
        [int] $TailLineLimit = 40
    )

    return [pscustomobject]@{
        ExitCode   = $ExitCode
        TimedOut   = $TimedOut
        StartFailed = $StartFailed
        StartError = $StartError
        DurationMs = $DurationMs
        StdOutTail = @(Get-DotfilesOutputTail -Text $StdOut -LineLimit $TailLineLimit)
        StdErrTail = @(Get-DotfilesOutputTail -Text $StdErr -LineLimit $TailLineLimit)
    }
}

function New-DotfilesExternalCommandStartFailureResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Stopwatch] $Stopwatch,

        [Parameter(Mandatory = $true)]
        [System.Exception] $Exception,

        [Parameter()]
        [ValidateRange(1, 200)]
        [int] $TailLineLimit = 40
    )

    if ($Stopwatch.IsRunning) {
        $Stopwatch.Stop()
    }

    return New-DotfilesExternalCommandResult `
        -ExitCode $null `
        -StartFailed $true `
        -StartError $Exception.Message `
        -DurationMs ([int] $Stopwatch.ElapsedMilliseconds) `
        -TailLineLimit $TailLineLimit
}

function Stop-DotfilesExternalCommandProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Process] $Process
    )

    if ($Process.HasExited) {
        return
    }

    try {
        $Process.Kill($true)
        return
    }
    catch {
    }

    try {
        $Process.Kill()
    }
    catch {
    }
}

function Invoke-DotfilesExternalCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $FilePath,

        [Parameter()]
        [string[]] $ArgumentList = @(),

        [Parameter()]
        [ValidateSet('Inherit', 'Capture')]
        [string] $OutputMode = 'Inherit',

        [Parameter()]
        [ValidateRange(1, 200)]
        [int] $TailLineLimit = 40,

        [Parameter()]
        [ValidateRange(1, 86400)]
        [int] $TimeoutSeconds = 120
    )

    $timeoutMs = [Math]::Max(1, $TimeoutSeconds) * 1000
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    if ($OutputMode -eq 'Inherit') {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $FilePath
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $false
        $startInfo.RedirectStandardError = $false
        $startInfo.CreateNoWindow = $false

        foreach ($argument in $ArgumentList) {
            [void] $startInfo.ArgumentList.Add($argument)
        }

        $process = [System.Diagnostics.Process]::new()
        $process.StartInfo = $startInfo

        try {
            try {
                [void] $process.Start()
            }
            catch {
                return New-DotfilesExternalCommandStartFailureResult `
                    -Stopwatch $stopwatch `
                    -Exception $_.Exception `
                    -TailLineLimit $TailLineLimit
            }

            $exited = $process.WaitForExit($timeoutMs)
            $stopwatch.Stop()

            if (-not $exited) {
                Stop-DotfilesExternalCommandProcess -Process $process
                $process.WaitForExit()

                return New-DotfilesExternalCommandResult `
                    -ExitCode $null `
                    -TimedOut $true `
                    -DurationMs ([int] $stopwatch.ElapsedMilliseconds) `
                    -TailLineLimit $TailLineLimit
            }

            return New-DotfilesExternalCommandResult `
                -ExitCode $process.ExitCode `
                -DurationMs ([int] $stopwatch.ElapsedMilliseconds) `
                -TailLineLimit $TailLineLimit
        }
        finally {
            $process.Dispose()
        }
    }

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $FilePath
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true

    foreach ($argument in $ArgumentList) {
        [void] $startInfo.ArgumentList.Add($argument)
    }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo

    try {
        try {
            [void] $process.Start()
        }
        catch {
            return New-DotfilesExternalCommandStartFailureResult `
                -Stopwatch $stopwatch `
                -Exception $_.Exception `
                -TailLineLimit $TailLineLimit
        }

        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        $exited = $process.WaitForExit($timeoutMs)
        $stopwatch.Stop()

        if (-not $exited) {
            Stop-DotfilesExternalCommandProcess -Process $process
            $process.WaitForExit()
        }

        $stdout = $stdoutTask.GetAwaiter().GetResult()
        $stderr = $stderrTask.GetAwaiter().GetResult()

        if (-not $exited) {
            return New-DotfilesExternalCommandResult `
                -ExitCode $null `
                -TimedOut $true `
                -DurationMs ([int] $stopwatch.ElapsedMilliseconds) `
                -StdOut $stdout `
                -StdErr $stderr `
                -TailLineLimit $TailLineLimit
        }

        return New-DotfilesExternalCommandResult `
            -ExitCode $process.ExitCode `
            -DurationMs ([int] $stopwatch.ElapsedMilliseconds) `
            -StdOut $stdout `
            -StdErr $stderr `
            -TailLineLimit $TailLineLimit
    }
    finally {
        $process.Dispose()
    }
}

function Format-DotfilesExternalCommandFailureDetail {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $CommandName,

        [Parameter()]
        [AllowNull()]
        [Nullable[int]] $ExitCode,

        [Parameter()]
        [bool] $TimedOut = $false,

        [Parameter()]
        [bool] $StartFailed = $false,

        [Parameter()]
        [AllowEmptyString()]
        [string] $StartError = '',

        [Parameter()]
        [int] $TimeoutSeconds = 0,

        [Parameter()]
        [object[]] $StdOutTail = @(),

        [Parameter()]
        [object[]] $StdErrTail = @()
    )

    $detail = if ($StartFailed) {
        if ([string]::IsNullOrWhiteSpace($StartError)) {
            "$CommandName failed to start."
        }
        else {
            "$CommandName failed to start: $StartError"
        }
    }
    elseif ($TimedOut) {
        if ($TimeoutSeconds -gt 0) {
            "$CommandName timed out after ${TimeoutSeconds}s."
        }
        else {
            "$CommandName timed out."
        }
    }
    else {
        "$CommandName exited with code $ExitCode."
    }
    $tail = @($StdErrTail + $StdOutTail | Where-Object { -not [string]::IsNullOrWhiteSpace([string] $_) } | Select-Object -First 6)

    if ($tail.Count -gt 0) {
        $detail = "$detail $($tail -join ' | ')"
    }

    return $detail
}

function Get-DotfilesPowerShellOutputTail {
    [CmdletBinding()]
    param(
        [Parameter()]
        [object[]] $Output = @(),

        [Parameter()]
        [ValidateRange(1, 200)]
        [int] $LineLimit = 40
    )

    $text = @(
        foreach ($item in @($Output)) {
            if ($null -eq $item) {
                continue
            }

            if ($item -is [System.Management.Automation.ErrorRecord]) {
                $item.Exception.Message
                continue
            }

            [string] $item
        }
    ) -join [Environment]::NewLine

    return @(Get-DotfilesOutputTail -Text $text -LineLimit $LineLimit)
}

function Format-DotfilesPowerShellCommandFailureDetail {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.ErrorRecord] $ErrorRecord,

        [Parameter()]
        [object[]] $Output = @()
    )

    $detail = $ErrorRecord.Exception.Message
    $tail = @(
        Get-DotfilesPowerShellOutputTail -Output $Output |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string] $_) } |
            Select-Object -First 6
    )

    if ($tail.Count -gt 0) {
        $detail = "$detail $($tail -join ' | ')"
    }

    return $detail
}

function Invoke-DotfilesWingetInstall {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Extension,

        [Parameter()]
        [ValidateSet('Inherit', 'Capture')]
        [string] $CommandOutputMode = 'Inherit'
    )

    $winget = Get-Command winget -ErrorAction SilentlyContinue

    if ($null -eq $winget) {
        return New-DotfilesExtensionResult -Extension $Extension -Status 'error' -Detail 'winget is not available on PATH.'
    }

    $install = Get-DotfilesObjectPropertyValue -Object $Extension -Name 'install'
    $packageId = Get-DotfilesObjectPropertyValue -Object $install -Name 'id'

    if ([string]::IsNullOrWhiteSpace($packageId)) {
        return New-DotfilesExtensionResult -Extension $Extension -Status 'error' -Detail 'winget package id is not defined.'
    }

    if ($PSCmdlet.ShouldProcess($packageId, "Install winget package for $($Extension.id)")) {
        $timeoutSeconds = 900
        $commandResult = Invoke-DotfilesExternalCommand `
            -FilePath $winget.Source `
            -ArgumentList @(
                'install',
                '--id', $packageId,
                '--exact',
                '--source', 'winget',
                '--accept-package-agreements',
                '--accept-source-agreements',
                '--disable-interactivity'
            ) `
            -OutputMode $CommandOutputMode `
            -TimeoutSeconds $timeoutSeconds

        if ($commandResult.TimedOut -or $commandResult.ExitCode -ne 0) {
            $detail = Format-DotfilesExternalCommandFailureDetail `
                -CommandName 'winget' `
                -ExitCode $commandResult.ExitCode `
                -TimedOut $commandResult.TimedOut `
                -StartFailed $commandResult.StartFailed `
                -StartError $commandResult.StartError `
                -TimeoutSeconds $timeoutSeconds `
                -StdOutTail $commandResult.StdOutTail `
                -StdErrTail $commandResult.StdErrTail

            return New-DotfilesExtensionResult -Extension $Extension -Status 'error' -Detail $detail
        }

        return New-DotfilesExtensionResult -Extension $Extension -Status 'installed' -Detail "Installed winget package $packageId."
    }

    return New-DotfilesExtensionResult -Extension $Extension -Status 'would-install' -Detail "Would install winget package $packageId."
}

function Invoke-DotfilesPowerShellModuleInstall {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Extension,

        [Parameter()]
        [ValidateSet('Inherit', 'Capture')]
        [string] $CommandOutputMode = 'Inherit'
    )

    $install = Get-DotfilesObjectPropertyValue -Object $Extension -Name 'install'
    $moduleName = Get-DotfilesObjectPropertyValue -Object $install -Name 'name'

    if ([string]::IsNullOrWhiteSpace($moduleName)) {
        return New-DotfilesExtensionResult -Extension $Extension -Status 'error' -Detail 'PowerShell module name is not defined.'
    }

    if ($PSCmdlet.ShouldProcess($moduleName, "Install PowerShell module for $($Extension.id)")) {
        $capturedOutput = @()

        try {
            if ($CommandOutputMode -eq 'Capture') {
                $capturedOutput = @(
                    Install-Module -Name $moduleName -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop *>&1
                )
            }
            else {
                Install-Module -Name $moduleName -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
            }

            return New-DotfilesExtensionResult -Extension $Extension -Status 'installed' -Detail "Installed PowerShell module $moduleName."
        }
        catch {
            $detail = if ($CommandOutputMode -eq 'Capture') {
                Format-DotfilesPowerShellCommandFailureDetail -ErrorRecord $_ -Output $capturedOutput
            }
            else {
                $_.Exception.Message
            }

            return New-DotfilesExtensionResult -Extension $Extension -Status 'error' -Detail $detail
        }
    }

    return New-DotfilesExtensionResult -Extension $Extension -Status 'would-install' -Detail "Would install PowerShell module $moduleName."
}

function Install-DotfilesExtension {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Catalog,

        [Parameter(Mandatory = $true)]
        [object] $Extension,

        [Parameter()]
        [ValidateSet('Inherit', 'Capture')]
        [string] $CommandOutputMode = 'Inherit'
    )

    $detection = Get-DotfilesExtensionDetection -Catalog $Catalog -Extension $Extension

    if ($detection.Found) {
        return New-DotfilesExtensionResult -Extension $Extension -Status 'exists' -Source $detection.Source -Detail $detection.Detail
    }

    $install = Get-DotfilesObjectPropertyValue -Object $Extension -Name 'install'
    $installMethod = Get-DotfilesObjectPropertyValue -Object $install -Name 'method'

    if ($null -eq $install -or [string]::IsNullOrWhiteSpace($installMethod)) {
        return New-DotfilesExtensionResult -Extension $Extension -Status 'manual' -Detail 'No automatic installation rule is defined.'
    }

    switch ($installMethod) {
        'winget' {
            return Invoke-DotfilesWingetInstall -Extension $Extension -CommandOutputMode $CommandOutputMode -WhatIf:$WhatIfPreference
        }

        'powershell-module' {
            return Invoke-DotfilesPowerShellModuleInstall -Extension $Extension -CommandOutputMode $CommandOutputMode -WhatIf:$WhatIfPreference
        }

        default {
            return New-DotfilesExtensionResult -Extension $Extension -Status 'manual' -Detail "Unsupported install method '$installMethod'."
        }
    }
}
