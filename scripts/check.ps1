<#
.SYNOPSIS
Runs read-only validation checks for the terminal dotfiles repository.

.DESCRIPTION
Validates PowerShell syntax, profile module references, WezTerm configuration,
Oh My Posh configuration, and current install target state.

The script does not create, move, delete, or modify repository files. Some checks
use temporary fixtures. Install target checks are warnings by default so the
repository can be checked before installation. Use -StrictInstallState to make
missing or conflicting live links fail.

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
$extensionsLibrary = Join-Path $scriptRoot 'lib\extensions.ps1'

. $linksLibrary
. $pathsLibrary
. $extensionsLibrary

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

function Test-ExtensionManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    try {
        $manifest = Read-DotfilesExtensionManifest -Path $Path
        $diagnostics = @(Get-DotfilesExtensionManifestDiagnostics -Manifest $manifest -Path $Path)
    }
    catch {
        return New-CheckResult -Name 'Extension manifest' -Status 'fail' -Detail $_.Exception.Message
    }

    $errors = @($diagnostics | Where-Object { $_.Severity -eq 'error' })
    $warnings = @($diagnostics | Where-Object { $_.Severity -eq 'warn' })

    if ($errors.Count -gt 0) {
        $detail = @(
            $errors |
                Select-Object -First 8 |
                ForEach-Object { "$($_.Path) [$($_.Code)]: $($_.Detail)" }
        ) -join ' | '

        return New-CheckResult -Name 'Extension manifest' -Status 'fail' -Detail $detail
    }

    if ($warnings.Count -gt 0) {
        $detail = @(
            $warnings |
                Select-Object -First 8 |
                ForEach-Object { "$($_.Path) [$($_.Code)]: $($_.Detail)" }
        ) -join ' | '

        return New-CheckResult -Name 'Extension manifest' -Status 'warn' -Detail $detail
    }

    return New-CheckResult -Name 'Extension manifest' -Status 'pass' -Detail "Validated $Path"
}

function Resolve-ProfilePathString {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [string] $ProfileRoot
    )

    if ([System.IO.Path]::IsPathRooted($Path)) {
        return Resolve-DotfilesFullPath -Path $Path
    }

    return Resolve-DotfilesFullPath -Path (Join-Path $ProfileRoot $Path)
}

function Resolve-ProfileValueAst {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.Language.Ast] $Ast,

        [Parameter(Mandatory = $true)]
        [hashtable] $KnownVariables
    )

    if ($Ast -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        return [pscustomobject]@{
            Supported = $true
            Value     = $Ast.Value
            Detail    = $null
        }
    }

    if ($Ast -is [System.Management.Automation.Language.VariableExpressionAst]) {
        $name = $Ast.VariablePath.UserPath

        if ($KnownVariables.ContainsKey($name)) {
            return [pscustomobject]@{
                Supported = $true
                Value     = $KnownVariables[$name]
                Detail    = $null
            }
        }

        return [pscustomobject]@{
            Supported = $false
            Value     = $null
            Detail    = "Unsupported variable '$($Ast.Extent.Text)'."
        }
    }

    return [pscustomobject]@{
        Supported = $false
        Value     = $null
        Detail    = "Unsupported expression '$($Ast.Extent.Text)'."
    }
}

function Get-CommandArgumentAst {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.Language.CommandAst] $CommandAst,

        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    for ($index = 1; $index -lt $CommandAst.CommandElements.Count; $index++) {
        $element = $CommandAst.CommandElements[$index]

        if ($element -isnot [System.Management.Automation.Language.CommandParameterAst]) {
            continue
        }

        if (-not [string]::Equals($element.ParameterName, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $nextIndex = $index + 1

        if ($nextIndex -lt $CommandAst.CommandElements.Count) {
            return $CommandAst.CommandElements[$nextIndex]
        }

        return $null
    }

    return $null
}

function Resolve-ProfileJoinPathCommandAst {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.Language.CommandAst] $CommandAst,

        [Parameter(Mandatory = $true)]
        [hashtable] $KnownVariables
    )

    $pathParts = @()
    $namedPath = Get-CommandArgumentAst -CommandAst $CommandAst -Name 'Path'
    $namedChildPath = Get-CommandArgumentAst -CommandAst $CommandAst -Name 'ChildPath'

    if ($null -ne $namedPath) {
        $pathResult = Resolve-ProfileValueAst -Ast $namedPath -KnownVariables $KnownVariables

        if (-not $pathResult.Supported) {
            return $pathResult
        }

        $pathParts += $pathResult.Value

        if ($null -ne $namedChildPath) {
            $childPathResult = Resolve-ProfileValueAst -Ast $namedChildPath -KnownVariables $KnownVariables

            if (-not $childPathResult.Supported) {
                return $childPathResult
            }

            $pathParts += $childPathResult.Value
        }
    }
    else {
        for ($index = 1; $index -lt $CommandAst.CommandElements.Count; $index++) {
            $element = $CommandAst.CommandElements[$index]

            if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
                $index++
                continue
            }

            $partResult = Resolve-ProfileValueAst -Ast $element -KnownVariables $KnownVariables

            if (-not $partResult.Supported) {
                return $partResult
            }

            $pathParts += $partResult.Value
        }
    }

    if ($pathParts.Count -eq 0) {
        return [pscustomobject]@{
            Supported = $false
            Value     = $null
            Detail    = 'Join-Path has no supported path arguments.'
        }
    }

    $resolvedPath = $pathParts[0]

    for ($index = 1; $index -lt $pathParts.Count; $index++) {
        $resolvedPath = Join-Path $resolvedPath $pathParts[$index]
    }

    return [pscustomobject]@{
        Supported = $true
        Value     = $resolvedPath
        Detail    = $null
    }
}

function Resolve-ProfileDotSourcePathAst {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.Language.Ast] $Ast,

        [Parameter(Mandatory = $true)]
        [hashtable] $KnownVariables,

        [Parameter(Mandatory = $true)]
        [string] $ProfileRoot
    )

    if ($Ast -is [System.Management.Automation.Language.ParenExpressionAst]) {
        $pipelineElements = @($Ast.Pipeline.PipelineElements)

        if ($pipelineElements.Count -eq 1) {
            return Resolve-ProfileDotSourcePathAst -Ast $pipelineElements[0] -KnownVariables $KnownVariables -ProfileRoot $ProfileRoot
        }
    }

    if ($Ast -is [System.Management.Automation.Language.CommandExpressionAst]) {
        return Resolve-ProfileDotSourcePathAst -Ast $Ast.Expression -KnownVariables $KnownVariables -ProfileRoot $ProfileRoot
    }

    if ($Ast -is [System.Management.Automation.Language.CommandAst]) {
        $commandName = $Ast.GetCommandName()

        if ([string]::Equals($commandName, 'Join-Path', [System.StringComparison]::OrdinalIgnoreCase)) {
            $joinPathResult = Resolve-ProfileJoinPathCommandAst -CommandAst $Ast -KnownVariables $KnownVariables

            if (-not $joinPathResult.Supported) {
                return $joinPathResult
            }

            return [pscustomobject]@{
                Supported = $true
                Value     = Resolve-ProfilePathString -Path $joinPathResult.Value -ProfileRoot $ProfileRoot
                Detail    = $null
            }
        }
    }

    $valueResult = Resolve-ProfileValueAst -Ast $Ast -KnownVariables $KnownVariables

    if (-not $valueResult.Supported) {
        return $valueResult
    }

    return [pscustomobject]@{
        Supported = $true
        Value     = Resolve-ProfilePathString -Path $valueResult.Value -ProfileRoot $ProfileRoot
        Detail    = $null
    }
}

function Get-ProfileDotSourceReferences {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $ProfilePath
    )

    $profileFullPath = Resolve-DotfilesFullPath -Path $ProfilePath
    $profileRoot = Split-Path -Parent $profileFullPath
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($profileFullPath, [ref] $tokens, [ref] $errors)
    $knownVariables = @{
        profileRoot  = $profileRoot
        PSScriptRoot = $profileRoot
    }

    $dotSourceCommands = @($ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.CommandAst] -and
        $node.InvocationOperator -eq [System.Management.Automation.Language.TokenKind]::Dot
    }, $true))

    foreach ($command in $dotSourceCommands) {
        $pathAst = if ($command.CommandElements.Count -gt 0) {
            $command.CommandElements[0]
        }
        else {
            $null
        }

        if ($null -eq $pathAst) {
            [pscustomobject]@{
                Line         = $command.Extent.StartLineNumber
                RelativePath = $command.Extent.Text
                FullPath     = $null
                Exists       = $false
                Supported    = $false
                Detail       = 'Dot-source command has no path expression.'
            }
            continue
        }

        if (
            $pathAst -is [System.Management.Automation.Language.VariableExpressionAst] -and
            $pathAst.VariablePath.UserPath -eq 'profileLoadScript'
        ) {
            [pscustomobject]@{
                Line         = $command.Extent.StartLineNumber
                RelativePath = '$profileLoadScript'
                FullPath     = $null
                Exists       = $true
                Supported    = $true
                Detail       = 'Profile loader scriptblock invocation.'
            }
            continue
        }

        $pathResult = Resolve-ProfileDotSourcePathAst -Ast $pathAst -KnownVariables $knownVariables -ProfileRoot $profileRoot

        [pscustomobject]@{
            Line         = $command.Extent.StartLineNumber
            RelativePath = if ($pathResult.Supported) {
                [System.IO.Path]::GetRelativePath($profileRoot, $pathResult.Value)
            }
            else {
                $pathAst.Extent.Text
            }
            FullPath     = $pathResult.Value
            Exists       = $pathResult.Supported -and (Test-Path -LiteralPath $pathResult.Value)
            Supported    = $pathResult.Supported
            Detail       = $pathResult.Detail
        }
    }
}

function Get-ProfileLoaderModuleReferences {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $ProfilePath
    )

    $profileFullPath = Resolve-DotfilesFullPath -Path $ProfilePath
    $profileRoot = Split-Path -Parent $profileFullPath
    $loaderPath = Join-Path $profileRoot 'modules\profile-loader.ps1'

    if (-not (Test-Path -LiteralPath $loaderPath)) {
        return @(
            [pscustomobject]@{
                Line         = 0
                RelativePath = 'modules\profile-loader.ps1'
                FullPath     = $loaderPath
                Exists       = $false
                Supported    = $true
                Detail       = 'Profile loader file is missing.'
            }
        )
    }

    try {
        . $loaderPath
        $specs = @(Get-DotfilesProfileModuleSpecs)
    }
    catch {
        return @(
            [pscustomobject]@{
                Line         = 0
                RelativePath = 'modules\profile-loader.ps1'
                FullPath     = $loaderPath
                Exists       = $false
                Supported    = $false
                Detail       = "Cannot read profile loader module specs: $($_.Exception.Message)"
            }
        )
    }

    return @(
        foreach ($spec in $specs) {
            $fullPath = Resolve-ProfilePathString -Path $spec.RelativePath -ProfileRoot $profileRoot

            [pscustomobject]@{
                Line         = 0
                RelativePath = $spec.RelativePath
                FullPath     = $fullPath
                Exists       = Test-Path -LiteralPath $fullPath
                Supported    = $true
                Detail       = "Declared by modules\profile-loader.ps1 as '$($spec.Name)'."
            }
        }
    )
}

function Resolve-CheckPowerShellRunner {
    [CmdletBinding()]
    param()

    $currentRunnerName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
    $currentRunner = Join-Path $PSHOME $currentRunnerName

    if (Test-Path -LiteralPath $currentRunner -PathType Leaf) {
        return $currentRunner
    }

    foreach ($name in @('pwsh', 'powershell.exe')) {
        $runner = Get-Command $name -ErrorAction SilentlyContinue

        if ($null -ne $runner -and (Test-Path -LiteralPath $runner.Source -PathType Leaf)) {
            return $runner.Source
        }
    }

    return ''
}

function Invoke-CpuTemperatureProbe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $ProbeScript
    )

    if (-not (Test-Path -LiteralPath $ProbeScript)) {
        return $null
    }

    $runner = Resolve-CheckPowerShellRunner

    if ([string]::IsNullOrWhiteSpace($runner)) {
        return $null
    }

    $commandResult = Invoke-DotfilesExternalCommand `
        -FilePath $runner `
        -ArgumentList @(
            '-NoLogo',
            '-NoProfile',
            '-NonInteractive',
            '-File', $ProbeScript
        ) `
        -OutputMode Capture `
        -TimeoutSeconds 15

    if ($commandResult.TimedOut -or $commandResult.ExitCode -ne 0) {
        return $null
    }

    $rawValue = ($commandResult.StdOutTail | Select-Object -First 1)
    $temperature = 0

    if (-not [int]::TryParse([string] $rawValue, [ref] $temperature)) {
        return $null
    }

    if ($temperature -le 0 -or $temperature -ge 130) {
        return $null
    }

    return $temperature
}

function Test-PowerShellScriptCheck {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $ScriptPath,

        [Parameter()]
        [string[]] $ArgumentList = @(),

        [Parameter()]
        [ValidateRange(1, 3600)]
        [int] $TimeoutSeconds = 120
    )

    if (-not (Test-Path -LiteralPath $ScriptPath -PathType Leaf)) {
        return New-CheckResult -Name $Name -Status 'fail' -Detail "Missing test script: $ScriptPath"
    }

    $runner = Resolve-CheckPowerShellRunner

    if ([string]::IsNullOrWhiteSpace($runner)) {
        return New-CheckResult -Name $Name -Status 'fail' -Detail 'PowerShell runner is not available.'
    }

    $scriptArguments = @(
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-File', $ScriptPath
    ) + @($ArgumentList)

    try {
        $commandResult = Invoke-DotfilesExternalCommand `
            -FilePath $runner `
            -ArgumentList $scriptArguments `
            -OutputMode Capture `
            -TailLineLimit 80 `
            -TimeoutSeconds $TimeoutSeconds
    }
    catch {
        return New-CheckResult -Name $Name -Status 'fail' -Detail $_.Exception.Message
    }

    if ($commandResult.TimedOut -or $commandResult.ExitCode -ne 0) {
        $detail = Format-DotfilesExternalCommandFailureDetail `
            -CommandName $Name `
            -ExitCode $commandResult.ExitCode `
            -TimedOut $commandResult.TimedOut `
            -StartFailed $commandResult.StartFailed `
            -StartError $commandResult.StartError `
            -TimeoutSeconds $TimeoutSeconds `
            -StdOutTail $commandResult.StdOutTail `
            -StdErrTail $commandResult.StdErrTail

        return New-CheckResult -Name $Name -Status 'fail' -Detail $detail
    }

    $summary = @(
        $commandResult.StdOutTail |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string] $_) } |
            Select-Object -Last 1
    )
    $detail = if ($summary.Count -gt 0) { [string] $summary[0] } else { "Passed: $ScriptPath" }

    return New-CheckResult -Name $Name -Status 'pass' -Detail $detail
}

function Test-AgentRepoWorkflowTests {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    return Test-PowerShellScriptCheck `
        -Name 'Agent repo workflow tests' `
        -ScriptPath (Join-Path $RepositoryRoot 'scripts\agents\test-agent-repo.ps1') `
        -TimeoutSeconds 120
}

function Test-AgentRepoReadme {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    return Test-PowerShellScriptCheck `
        -Name 'Agent repo README' `
        -ScriptPath (Join-Path $RepositoryRoot 'scripts\agents\update-agent-repo-readme.ps1') `
        -ArgumentList @('-Check') `
        -TimeoutSeconds 30
}

function Test-AgentRepoCliTests {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    return Test-PowerShellScriptCheck `
        -Name 'Agent repo CLI tests' `
        -ScriptPath (Join-Path $RepositoryRoot 'scripts\agents\test-agent-repo-cli.ps1') `
        -TimeoutSeconds 120
}

function Test-ExtensionsLibraryTests {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    return Test-PowerShellScriptCheck `
        -Name 'Extensions library tests' `
        -ScriptPath (Join-Path $RepositoryRoot 'scripts\test-extensions.ps1') `
        -TimeoutSeconds 120
}

function Test-CpuTemperatureSensor {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $ProbeScript
    )

    $temperature = Invoke-CpuTemperatureProbe -ProbeScript $ProbeScript

    if ($null -eq $temperature) {
        return New-CheckResult -Name 'CPU temperature sensor' -Status 'warn' -Detail 'No supported CPU temperature provider found. On Windows, start LibreHardwareMonitor/OpenHardwareMonitor with WMI enabled, enable LibreHardwareMonitor Remote Web Server on port 8085, or expose MSAcpi_ThermalZoneTemperature.'
    }

    return New-CheckResult -Name 'CPU temperature sensor' -Status 'pass' -Detail "Current CPU temperature sample: ${temperature}C"
}
function Test-ExternalCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string[]] $ArgumentList,

        [Parameter()]
        [string[]] $AdditionalPath = @(),

        [Parameter()]
        [ValidateSet('fail', 'warn')]
        [string] $UnavailableStatus = 'fail',

        [Parameter()]
        [ValidateRange(1, 3600)]
        [int] $TimeoutSeconds = 30
    )

    $commandInfo = Resolve-DotfilesExternalCommand -Name $Name -AdditionalPath $AdditionalPath

    if (-not $commandInfo.Found) {
        return New-CheckResult -Name $Name -Status $UnavailableStatus -Detail $commandInfo.Detail
    }

    $commandResult = Invoke-DotfilesExternalCommand `
        -FilePath $commandInfo.Source `
        -ArgumentList $ArgumentList `
        -OutputMode Capture `
        -TimeoutSeconds $TimeoutSeconds

    if ($commandResult.TimedOut -or $commandResult.ExitCode -ne 0) {
        $detail = Format-DotfilesExternalCommandFailureDetail `
            -CommandName $Name `
            -ExitCode $commandResult.ExitCode `
            -TimedOut $commandResult.TimedOut `
            -StartFailed $commandResult.StartFailed `
            -StartError $commandResult.StartError `
            -TimeoutSeconds $TimeoutSeconds `
            -StdOutTail $commandResult.StdOutTail `
            -StdErrTail $commandResult.StdErrTail

        return New-CheckResult -Name $Name -Status 'fail' -Detail $detail
    }

    return New-CheckResult -Name $Name -Status 'pass' -Detail $commandInfo.Source
}

function Get-OhMyPoshExecutableCandidatePath {
    [CmdletBinding()]
    param()

    $roots = @(
        $env:LOCALAPPDATA,
        $env:ProgramFiles,
        ${env:ProgramFiles(x86)}
    )

    return @(
        foreach ($root in $roots) {
            if ([string]::IsNullOrWhiteSpace($root)) {
                continue
            }

            Join-Path $root 'Programs\oh-my-posh\bin\oh-my-posh.exe'
            Join-Path $root 'oh-my-posh\bin\oh-my-posh.exe'
        }
    )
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
    $sourceState = Get-DotfilesPathState -Path $sourceFull

    if ($null -ne $sourceState.Error) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status 'fail' -Detail "Cannot inspect repository profile: $($sourceState.Error)"
    }

    if (-not $sourceState.Exists) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status 'fail' -Detail "Repository profile is missing: $sourceFull"
    }

    if (Test-DotfilesSamePath -Left $sourceFull -Right $targetFull) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status 'pass' -Detail 'Active profile points directly at the repository profile.'
    }

    $targetState = Get-DotfilesPathState -Path $targetFull

    if ($null -ne $targetState.Error) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status $statusOnMismatch -Detail "Cannot inspect active profile: $($targetState.Error)"
    }

    if (-not $targetState.Exists) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status $statusOnMismatch -Detail "Active profile is not installed: $targetFull"
    }

    $targetItem = $targetState.Item

    if ($targetItem.PSIsContainer) {
        return New-CheckResult -Name 'Active PowerShell profile' -Status $statusOnMismatch -Detail "Active profile path is a directory: $targetFull"
    }

    try {
        $content = Get-Content -LiteralPath $targetFull -Raw -ErrorAction Stop
    }
    catch {
        return New-CheckResult -Name 'Active PowerShell profile' -Status $statusOnMismatch -Detail "Cannot read active profile: $($_.Exception.Message)"
    }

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

    $targetState = Get-DotfilesPathState -Path $targetFull

    if ($null -ne $targetState.Error) {
        return New-CheckResult -Name 'Active WezTerm entrypoint' -Status $statusOnMismatch -Detail "Cannot inspect active config entrypoint: $($targetState.Error)"
    }

    if (-not $targetState.Exists) {
        return New-CheckResult -Name 'Active WezTerm entrypoint' -Status $statusOnMismatch -Detail "Active config entrypoint is not installed: $targetFull"
    }

    $targetItem = $targetState.Item

    if ($targetItem.PSIsContainer) {
        return New-CheckResult -Name 'Active WezTerm entrypoint' -Status $statusOnMismatch -Detail "Active config entrypoint is a directory: $targetFull"
    }

    try {
        $content = Get-Content -LiteralPath $targetFull -Raw -ErrorAction Stop
    }
    catch {
        return New-CheckResult -Name 'Active WezTerm entrypoint' -Status $statusOnMismatch -Detail "Cannot read active config entrypoint: $($_.Exception.Message)"
    }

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

function Test-WezTermGeneratedPathModule {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $target = Get-DotfilesWezTermSourcePathModulePath -RepositoryRoot $RepositoryRoot

    try {
        $expected = New-DotfilesWezTermSourcePathModuleContent -RepositoryRoot $RepositoryRoot
    }
    catch {
        return New-CheckResult -Name 'WezTerm path data' -Status 'fail' -Detail $_.Exception.Message
    }

    if (-not (Test-Path -LiteralPath $target)) {
        return New-CheckResult -Name 'WezTerm path data' -Status 'fail' -Detail "Generated path module is missing: $target"
    }

    try {
        $actual = Get-Content -Raw -LiteralPath $target -ErrorAction Stop
    }
    catch {
        return New-CheckResult -Name 'WezTerm path data' -Status 'fail' -Detail "Cannot read generated path module: $($_.Exception.Message)"
    }

    $normalizedActual = $actual -replace "`r`n", "`n"
    $normalizedExpected = $expected -replace "`r`n", "`n"

    if ($normalizedActual -ne $normalizedExpected) {
        return New-CheckResult -Name 'WezTerm path data' -Status 'fail' -Detail "Generated path module is stale: $target"
    }

    return New-CheckResult -Name 'WezTerm path data' -Status 'pass' -Detail "Generated from dotfiles.paths: $target"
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

    if ($null -ne $linkInfo.Error) {
        $status = if ($Strict) { 'fail' } else { 'warn' }
        return New-CheckResult -Name $Name -Status $status -Detail "Cannot inspect target: $($linkInfo.Error)"
    }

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

$results.Add((Test-ExtensionManifest -Path (Join-Path $repoRoot 'dotfiles.extensions.json')))

$moduleReferences = @(
    Get-ProfileDotSourceReferences -ProfilePath $paths.Source.PowerShellProfile
    Get-ProfileLoaderModuleReferences -ProfilePath $paths.Source.PowerShellProfile
)
$unsupportedModules = @($moduleReferences | Where-Object { -not $_.Supported })
$missingModules = @($moduleReferences | Where-Object { $_.Supported -and -not $_.Exists })

if ($unsupportedModules.Count -gt 0) {
    $unsupported = $unsupportedModules | ForEach-Object { "$($_.RelativePath) on line $($_.Line): $($_.Detail)" }
    Add-CheckResult -Results $results -Name 'PowerShell profile modules' -Status 'fail' -Detail ($unsupported -join '; ')
}
elseif ($missingModules.Count -eq 0 -and $moduleReferences.Count -gt 0) {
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
$results.Add((Test-WezTermGeneratedPathModule -RepositoryRoot $repoRoot))
$results.Add((Test-ExtensionsLibraryTests -RepositoryRoot $repoRoot))
$results.Add((Test-AgentRepoReadme -RepositoryRoot $repoRoot))
$results.Add((Test-AgentRepoWorkflowTests -RepositoryRoot $repoRoot))
$results.Add((Test-AgentRepoCliTests -RepositoryRoot $repoRoot))

if (Test-Path -LiteralPath $paths.Source.WezTermConfig) {
    $weztermResult = Test-ExternalCommand `
        -Name 'wezterm' `
        -ArgumentList @('--config-file', $paths.Source.WezTermConfig, 'show-keys', '--lua') `
        -TimeoutSeconds 30
    $results.Add((New-CheckResult -Name 'WezTerm config' -Status $weztermResult.Status -Detail $weztermResult.Detail))
}
else {
    Add-CheckResult -Results $results -Name 'WezTerm config' -Status 'fail' -Detail "Missing config file: $($paths.Source.WezTermConfig)"
}

$results.Add((Test-CpuTemperatureSensor -ProbeScript $paths.Source.CpuTemperatureProbe))

if (Test-Path -LiteralPath $paths.Source.OhMyPoshConfig) {
    try {
        Get-Content -Raw -LiteralPath $paths.Source.OhMyPoshConfig | ConvertFrom-Json | Out-Null
        Add-CheckResult -Results $results -Name 'Oh My Posh JSON' -Status 'pass' -Detail $paths.Source.OhMyPoshConfig
    }
    catch {
        Add-CheckResult -Results $results -Name 'Oh My Posh JSON' -Status 'fail' -Detail $_.Exception.Message
    }

    $ohMyPoshResult = Test-ExternalCommand `
        -Name 'oh-my-posh' `
        -ArgumentList @('config', 'export', '--config', $paths.Source.OhMyPoshConfig, '--format', 'json') `
        -AdditionalPath @(Get-OhMyPoshExecutableCandidatePath) `
        -UnavailableStatus 'warn' `
        -TimeoutSeconds 30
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
