<#
.SYNOPSIS
Runs read-only validation checks for the terminal dotfiles repository.

.DESCRIPTION
Validates PowerShell syntax, profile module references, WezTerm configuration,
Oh My Posh configuration, and current install target state.

The script does not create, move, delete, or modify files. Install target checks
are warnings by default so the repository can be checked before installation.
Use -StrictInstallState to make missing or conflicting live links fail.

.PARAMETER StrictInstallState
Treats missing or conflicting installed links as failures instead of warnings.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\check.ps1

Runs the standard repository and configuration checks.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\check.ps1 -StrictInstallState

Runs checks and fails if the expected live config links are not installed.
#>
[CmdletBinding()]
param(
    [Parameter()]
    [switch] $StrictInstallState
)

Set-StrictMode -Version Latest

$scriptRoot = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptRoot
$linksLibrary = Join-Path $scriptRoot 'lib\links.ps1'
$pathsLibrary = Join-Path $scriptRoot 'lib\paths.ps1'

. $linksLibrary
. $pathsLibrary

function New-CheckResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('pass', 'warn', 'fail')]
        [string] $Status,

        [Parameter(Mandatory = $true)]
        [string] $Detail
    )

    return [pscustomobject]@{
        Name   = $Name
        Status = $Status
        Detail = $Detail
    }
}

function Add-CheckResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Results,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('pass', 'warn', 'fail')]
        [string] $Status,

        [Parameter(Mandatory = $true)]
        [string] $Detail
    )

    $Results.Add((New-CheckResult -Name $Name -Status $Status -Detail $Detail))
}

function Test-PowerShellSyntax {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $Paths
    )

    $failedFiles = @()

    foreach ($path in $Paths) {
        $tokens = $null
        $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($path, [ref] $tokens, [ref] $errors) | Out-Null

        if ($errors.Count -gt 0) {
            $messages = $errors | ForEach-Object { "$($_.Extent.StartLineNumber): $($_.Message)" }
            $failedFiles += "$path [$($messages -join '; ')]"
        }
    }

    return $failedFiles
}

function Get-ProfileModuleReferences {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $ProfilePath
    )

    $profileRoot = Split-Path -Parent (Resolve-DotfilesFullPath -Path $ProfilePath)
    $references = @()

    Select-String -Path $ProfilePath -Pattern 'Join-Path' | ForEach-Object {
        if ($_.Line -match "'([^']+)'") {
            $relativePath = $Matches[1]
            $fullPath = Join-Path $profileRoot $relativePath
            $references += [pscustomobject]@{
                Line         = $_.LineNumber
                RelativePath = $relativePath
                FullPath     = $fullPath
                Exists       = Test-Path -LiteralPath $fullPath
            }
        }
    }

    return $references
}

function Add-CpuTemperatureNodeValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Node,

        [AllowEmptyString()]
        [string] $Path,

        [AllowEmptyCollection()]
        [System.Collections.Generic.List[double]] $Values
    )

    $name = [string] $Node.Text
    $nextPath = if ([string]::IsNullOrWhiteSpace($Path)) { $name } else { "$Path/$name" }
    $valueText = [string] $Node.Value
    $sensorIdProperty = $Node.PSObject.Properties['SensorId']
    $sensorId = if ($null -eq $sensorIdProperty) { '' } else { [string] $sensorIdProperty.Value }

    $temperatureMatch = [regex]::Match($valueText, '([-+]?\d+(?:[\.,]\d+)?)\s*°?\s*C')
    $isCpuSensor = $sensorId -match '/(?:amd|intel)?cpu/' -or (
        $nextPath -match 'CPU|Tctl|Tdie|Ryzen|Intel' -and
        $nextPath -notmatch 'GPU|NVIDIA|Radeon|GeForce'
    )

    if ($temperatureMatch.Success -and $isCpuSensor) {
        $Values.Add([double]::Parse($temperatureMatch.Groups[1].Value.Replace(',', '.'), [System.Globalization.CultureInfo]::InvariantCulture))
    }

    foreach ($child in @($Node.Children)) {
        if ($null -ne $child) {
            Add-CpuTemperatureNodeValue -Node $child -Path $nextPath -Values $Values
        }
    }
}

function Get-CpuTemperatureSample {
    [CmdletBinding()]
    param()

    $values = [System.Collections.Generic.List[double]]::new()

    foreach ($namespace in @('root\LibreHardwareMonitor', 'root\OpenHardwareMonitor')) {
        try {
            Get-CimInstance -Namespace $namespace -ClassName Sensor -ErrorAction Stop |
                Where-Object {
                    $_.SensorType -eq 'Temperature' -and
                    ($_.Name -match 'CPU|Package|Core|Tctl|Tdie' -or $_.Identifier -match '/cpu') -and
                    $null -ne $_.Value
                } |
                ForEach-Object { $values.Add([double] $_.Value) }
        }
        catch {
        }
    }

    if ($values.Count -eq 0) {
        try {
            $data = Invoke-RestMethod -Uri 'http://127.0.0.1:8085/data.json' -TimeoutSec 2 -ErrorAction Stop
            Add-CpuTemperatureNodeValue -Node $data -Path '' -Values $values
        }
        catch {
        }
    }

    if ($values.Count -eq 0) {
        try {
            Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop |
                Where-Object { $null -ne $_.CurrentTemperature } |
                ForEach-Object { $values.Add(($_.CurrentTemperature - 2732) / 10) }
        }
        catch {
        }
    }

    $filteredValues = @($values | Where-Object { $_ -gt 0 -and $_ -lt 130 })

    if ($filteredValues.Count -eq 0) {
        return $null
    }

    return [math]::Round(($filteredValues | Measure-Object -Average).Average)
}

function Test-CpuTemperatureSensor {
    [CmdletBinding()]
    param()

    if (-not $IsWindows) {
        return New-CheckResult -Name 'CPU temperature sensor' -Status 'warn' -Detail 'Sensor availability check is currently implemented for Windows only.'
    }

    $temperature = Get-CpuTemperatureSample

    if ($null -eq $temperature) {
        return New-CheckResult -Name 'CPU temperature sensor' -Status 'warn' -Detail 'No supported CPU temperature provider found. Start LibreHardwareMonitor/OpenHardwareMonitor with WMI enabled, enable LibreHardwareMonitor Remote Web Server on port 8085, or expose MSAcpi_ThermalZoneTemperature.'
    }

    return New-CheckResult -Name 'CPU temperature sensor' -Status 'pass' -Detail "Current CPU temperature sample: ${temperature}C"
}
function Test-ExternalCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [scriptblock] $Command
    )

    $commandInfo = Get-Command $Name -ErrorAction SilentlyContinue

    if ($null -eq $commandInfo) {
        return New-CheckResult -Name $Name -Status 'fail' -Detail 'Command is not available on PATH.'
    }

    try {
        & $Command *> $null

        if ($LASTEXITCODE -ne 0) {
            return New-CheckResult -Name $Name -Status 'fail' -Detail "Command exited with code $LASTEXITCODE."
        }

        return New-CheckResult -Name $Name -Status 'pass' -Detail $commandInfo.Source
    }
    catch {
        return New-CheckResult -Name $Name -Status 'fail' -Detail $_.Exception.Message
    }
}

function Convert-DotfilesPathToLuaLiteralValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    return (Resolve-DotfilesFullPath -Path $Path).Replace('\', '/')
}

function Get-DotfilesManagedBlockRanges {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Content,

        [Parameter(Mandatory = $true)]
        [string] $BeginMarker,

        [Parameter(Mandatory = $true)]
        [string] $EndMarker
    )

    $ranges = @()
    $lines = $Content -split '\r?\n'
    $startLine = $null

    for ($index = 0; $index -lt $lines.Count; $index++) {
        $lineNumber = $index + 1
        $line = $lines[$index]

        if ($null -eq $startLine -and $line.Contains($BeginMarker)) {
            $startLine = $lineNumber
            continue
        }

        if ($null -ne $startLine -and $line.Contains($EndMarker)) {
            $ranges += [pscustomobject]@{
                Start = $startLine
                End   = $lineNumber
            }
            $startLine = $null
        }
    }

    if ($null -ne $startLine) {
        $ranges += [pscustomobject]@{
            Start = $startLine
            End   = $lines.Count
        }
    }

    return @($ranges)
}

function Test-DotfilesLineInRange {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $LineNumber,

        [Parameter()]
        [object[]] $Ranges = @()
    )

    foreach ($range in @($Ranges)) {
        if ($LineNumber -ge $range.Start -and $LineNumber -le $range.End) {
            return $true
        }
    }

    return $false
}

function Get-UnmanagedPowerShellProfileRisks {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Content,

        [Parameter()]
        [object[]] $ManagedRanges = @()
    )

    $risks = @()
    $lines = $Content -split '\r?\n'

    for ($index = 0; $index -lt $lines.Count; $index++) {
        $lineNumber = $index + 1

        if (Test-DotfilesLineInRange -LineNumber $lineNumber -Ranges $ManagedRanges) {
            continue
        }

        if ($lines[$index].TrimStart().StartsWith('#')) {
            continue
        }

        if ($lines[$index] -match '\bSet-PSReadLineOption\b') {
            $risks += [pscustomobject]@{
                Name = 'Set-PSReadLineOption'
                Line = $lineNumber
            }
        }
    }

    return @($risks)
}

function Test-PowerShellManagedProfileLoaderLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Content,

        [Parameter()]
        [object[]] $ManagedRanges = @(),

        [Parameter(Mandatory = $true)]
        [string] $SourceProfile
    )

    $lines = $Content -split '\r?\n'
    $escapedSource = [regex]::Escape($SourceProfile.Replace("'", "''"))
    $loaderPattern = "^\s*\.\s*'$escapedSource'\s*(?:#.*)?$"

    for ($index = 0; $index -lt $lines.Count; $index++) {
        $lineNumber = $index + 1

        if (-not (Test-DotfilesLineInRange -LineNumber $lineNumber -Ranges $ManagedRanges)) {
            continue
        }

        if ($lines[$index] -match $loaderPattern) {
            return $true
        }
    }

    return $false
}

function Test-PowerShellProfileEntrypoint {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $SourceProfile,

        [Parameter(Mandatory = $true)]
        [string] $TargetProfile,

        [Parameter(Mandatory = $true)]
        [bool] $Strict
    )

    $sourceFull = Resolve-DotfilesFullPath -Path $SourceProfile
    $targetFull = Resolve-DotfilesFullPath -Path $TargetProfile
    $statusOnMismatch = if ($Strict) { 'fail' } else { 'warn' }

    if (-not (Test-Path -LiteralPath $sourceFull)) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status 'fail' -Detail "Repository profile is missing: $sourceFull"
    }

    if (Test-DotfilesSamePath -Left $sourceFull -Right $targetFull) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status 'pass' -Detail 'Active profile points directly at the repository profile.'
    }

    if (-not (Test-Path -LiteralPath $targetFull)) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status $statusOnMismatch -Detail "Active profile is not installed: $targetFull"
    }

    $targetItem = Get-Item -LiteralPath $targetFull -Force

    if ($targetItem.PSIsContainer) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status $statusOnMismatch -Detail "Active profile path is a directory: $targetFull"
    }

    $content = Get-Content -LiteralPath $targetFull -Raw
    $beginMarker = '# >>> dotfiles managed profile loader >>>'
    $endMarker = '# <<< dotfiles managed profile loader <<<'
    $managedRanges = @(Get-DotfilesManagedBlockRanges -Content $content -BeginMarker $beginMarker -EndMarker $endMarker)
    $hasManagedBlock = $managedRanges.Count -gt 0 -and $content.Contains($beginMarker) -and $content.Contains($endMarker)
    $hasExpectedLoader = Test-PowerShellManagedProfileLoaderLine -Content $content -ManagedRanges $managedRanges -SourceProfile $sourceFull

    if (-not $hasManagedBlock -or -not $hasExpectedLoader) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status $statusOnMismatch -Detail "Active profile does not load repository profile: $targetFull"
    }

    $risks = @(Get-UnmanagedPowerShellProfileRisks -Content $content -ManagedRanges $managedRanges)

    if ($risks.Count -gt 0) {
        $riskLines = ($risks | ForEach-Object { "$($_.Name) on line $($_.Line)" }) -join '; '
        return New-CheckResult -Name 'Active PowerShell profile' -Status 'warn' -Detail "Managed loader is correct, but active profile contains unmanaged PSReadLine configuration outside the loader block: $riskLines"
    }

    return New-CheckResult -Name 'Active PowerShell profile' -Status 'pass' -Detail "Managed loader points to $sourceFull"
}

function Test-WezTermEntrypoint {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $SourceConfig,

        [Parameter(Mandatory = $true)]
        [string] $SourceDirectory,

        [Parameter(Mandatory = $true)]
        [string] $TargetConfig,

        [Parameter(Mandatory = $true)]
        [bool] $Strict
    )

    $sourceFull = Resolve-DotfilesFullPath -Path $SourceConfig
    $sourceDirectoryFull = Resolve-DotfilesFullPath -Path $SourceDirectory
    $targetFull = Resolve-DotfilesFullPath -Path $TargetConfig
    $statusOnMismatch = if ($Strict) { 'fail' } else { 'warn' }

    if (Test-DotfilesSamePath -Left $sourceFull -Right $targetFull) {
        return New-CheckResult -Name 'Active WezTerm entrypoint' -Status 'pass' -Detail 'WEZTERM_CONFIG_FILE points directly at the repository config.'
    }

    if (-not (Test-Path -LiteralPath $targetFull)) {
        return New-CheckResult -Name 'Active WezTerm entrypoint' -Status $statusOnMismatch -Detail "Active config entrypoint is not installed: $targetFull"
    }

    $targetItem = Get-Item -LiteralPath $targetFull -Force

    if ($targetItem.PSIsContainer) {
        return New-CheckResult -Name 'Active WezTerm entrypoint' -Status $statusOnMismatch -Detail "Active config entrypoint is a directory: $targetFull"
    }

    $content = Get-Content -LiteralPath $targetFull -Raw
    $expectedConfig = Convert-DotfilesPathToLuaLiteralValue -Path $sourceFull
    $expectedDirectory = Convert-DotfilesPathToLuaLiteralValue -Path $sourceDirectoryFull
    $hasManagedMarker = $content.Contains('-- >>> dotfiles managed wezterm loader >>>')
    $hasExpectedConfig = $content.Contains($expectedConfig)
    $hasExpectedDirectory = $content.Contains($expectedDirectory)

    if ($hasManagedMarker -and $hasExpectedConfig -and $hasExpectedDirectory) {
        return New-CheckResult -Name 'Active WezTerm entrypoint' -Status 'pass' -Detail "Loader points to $sourceFull"
    }

    return New-CheckResult -Name 'Active WezTerm entrypoint' -Status $statusOnMismatch -Detail "Active config entrypoint does not load repository config: $targetFull"
}
function Test-InstallTarget {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Source,

        [Parameter(Mandatory = $true)]
        [string] $Target,

        [Parameter(Mandatory = $true)]
        [bool] $Strict
    )

    $sourceFull = Resolve-DotfilesFullPath -Path $Source
    $targetFull = Resolve-DotfilesFullPath -Path $Target
    $linkInfo = Get-DotfilesLinkInfo -Path $targetFull

    if (-not $linkInfo.Exists) {
        $status = if ($Strict) { 'fail' } else { 'warn' }
        return New-CheckResult -Name $Name -Status $status -Detail "Target is not installed: $targetFull"
    }

    if (Test-DotfilesLinkTarget -Path $targetFull -ExpectedTarget $sourceFull) {
        return New-CheckResult -Name $Name -Status 'pass' -Detail "Target links to $sourceFull"
    }

    $status = if ($Strict) { 'fail' } else { 'warn' }
    return New-CheckResult -Name $Name -Status $status -Detail "Target exists but does not link to $sourceFull"
}

$results = New-Object System.Collections.Generic.List[object]
$paths = Get-DotfilesPathSet -RepositoryRoot $repoRoot

$powerShellFiles = @(
    Get-ChildItem -Path $paths.Source.PowerShell -Filter '*.ps1' -File -Recurse
    Get-ChildItem -Path $paths.Source.Scripts -Filter '*.ps1' -File -Recurse
) | Select-Object -ExpandProperty FullName

$blockedPowerShellFiles = @(
    foreach ($file in $powerShellFiles) {
        $zone = Get-Item -LiteralPath $file -Stream Zone.Identifier -ErrorAction SilentlyContinue

        if ($null -ne $zone) {
            $file
        }
    }
)

if ($blockedPowerShellFiles.Count -eq 0) {
    Add-CheckResult -Results $results -Name 'PowerShell blocked files' -Status 'pass' -Detail 'No Zone.Identifier streams found on PowerShell files.'
}
else {
    Add-CheckResult -Results $results -Name 'PowerShell blocked files' -Status 'fail' -Detail ($blockedPowerShellFiles -join ' | ')
}

$syntaxFailures = @(Test-PowerShellSyntax -Paths $powerShellFiles)

if ($syntaxFailures.Count -eq 0) {
    Add-CheckResult -Results $results -Name 'PowerShell syntax' -Status 'pass' -Detail "Parsed $($powerShellFiles.Count) files."
}
else {
    Add-CheckResult -Results $results -Name 'PowerShell syntax' -Status 'fail' -Detail ($syntaxFailures -join ' | ')
}

$moduleReferences = @(Get-ProfileModuleReferences -ProfilePath $paths.Source.PowerShellProfile)
$missingModules = @($moduleReferences | Where-Object { -not $_.Exists })

if ($missingModules.Count -eq 0 -and $moduleReferences.Count -gt 0) {
    Add-CheckResult -Results $results -Name 'PowerShell profile modules' -Status 'pass' -Detail "Resolved $($moduleReferences.Count) module references."
}
elseif ($moduleReferences.Count -eq 0) {
    Add-CheckResult -Results $results -Name 'PowerShell profile modules' -Status 'fail' -Detail 'No module references were found in the profile loader.'
}
else {
    $missing = $missingModules | ForEach-Object { "$($_.RelativePath) on line $($_.Line)" }
    Add-CheckResult -Results $results -Name 'PowerShell profile modules' -Status 'fail' -Detail ($missing -join '; ')
}

$results.Add((Test-PowerShellProfileEntrypoint -SourceProfile $paths.Source.PowerShellProfile -TargetProfile $paths.Install.PowerShellProfile -Strict ([bool] $StrictInstallState)))

if (Test-Path -LiteralPath $paths.Source.WezTermConfig) {
    $weztermResult = Test-ExternalCommand -Name 'wezterm' -Command {
        wezterm --config-file $paths.Source.WezTermConfig show-keys --lua
    }
    $results.Add((New-CheckResult -Name 'WezTerm config' -Status $weztermResult.Status -Detail $weztermResult.Detail))
}
else {
    Add-CheckResult -Results $results -Name 'WezTerm config' -Status 'fail' -Detail "Missing config file: $($paths.Source.WezTermConfig)"
}

$results.Add((Test-CpuTemperatureSensor))

if (Test-Path -LiteralPath $paths.Source.OhMyPoshConfig) {
    try {
        Get-Content -Raw -LiteralPath $paths.Source.OhMyPoshConfig | ConvertFrom-Json | Out-Null
        Add-CheckResult -Results $results -Name 'Oh My Posh JSON' -Status 'pass' -Detail $paths.Source.OhMyPoshConfig
    }
    catch {
        Add-CheckResult -Results $results -Name 'Oh My Posh JSON' -Status 'fail' -Detail $_.Exception.Message
    }

    $ohMyPoshResult = Test-ExternalCommand -Name 'oh-my-posh' -Command {
        oh-my-posh config export --config $paths.Source.OhMyPoshConfig --format json
    }
    $results.Add((New-CheckResult -Name 'Oh My Posh config' -Status $ohMyPoshResult.Status -Detail $ohMyPoshResult.Detail))
}
else {
    Add-CheckResult -Results $results -Name 'Oh My Posh config' -Status 'fail' -Detail "Missing config file: $($paths.Source.OhMyPoshConfig)"
}

if (Test-Path -LiteralPath $paths.Source.TerminalTheme) {
    Add-CheckResult -Results $results -Name 'Repository media asset' -Status 'pass' -Detail $paths.Source.TerminalTheme
}
else {
    Add-CheckResult -Results $results -Name 'Repository media asset' -Status 'fail' -Detail "Missing media asset: $($paths.Source.TerminalTheme)"
}

$results.Add((Test-InstallTarget -Name 'Installed WezTerm link' -Source $paths.Source.WezTerm -Target $paths.Install.WezTerm -Strict ([bool] $StrictInstallState)))
$results.Add((Test-WezTermEntrypoint -SourceConfig $paths.Source.WezTermConfig -SourceDirectory $paths.Source.WezTerm -TargetConfig $paths.Install.WezTermEntrypoint -Strict ([bool] $StrictInstallState)))
$results.Add((Test-InstallTarget -Name 'Installed Oh My Posh link' -Source $paths.Source.OhMyPosh -Target $paths.Install.OhMyPosh -Strict ([bool] $StrictInstallState)))
Write-Host ''
Write-Host 'Check results'
$results | Format-Table -AutoSize Name, Status, Detail

$failed = @($results | Where-Object { $_.Status -eq 'fail' })

if ($failed.Count -gt 0) {
    exit 1
}
