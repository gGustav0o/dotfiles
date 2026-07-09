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

    if ($null -eq $manifest.extensions) {
        throw "Dotfiles extension manifest does not contain an extensions array: $fullPath"
    }

    return $manifest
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
    $byId = @{}

    foreach ($extension in @(ConvertTo-DotfilesArray -Value $manifest.extensions)) {
        if ([string]::IsNullOrWhiteSpace($extension.id)) {
            throw "Dotfiles extension manifest contains an extension without id: $manifestPath"
        }

        if ($byId.ContainsKey($extension.id)) {
            throw "Dotfiles extension manifest contains duplicate extension id '$($extension.id)': $manifestPath"
        }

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
        $command = Get-Command $detectCommand -ErrorAction SilentlyContinue

        if ($null -ne $command) {
            return [pscustomobject]@{
                Found  = $true
                Source = $command.Source
                Detail = $command.Source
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
            Detail = "Command '$detectCommand' is not available on PATH."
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

function New-DotfilesExternalCommandResult {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [Nullable[int]] $ExitCode,

        [Parameter()]
        [bool] $TimedOut = $false,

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
        DurationMs = $DurationMs
        StdOutTail = @(Get-DotfilesOutputTail -Text $StdOut -LineLimit $TailLineLimit)
        StdErrTail = @(Get-DotfilesOutputTail -Text $StdErr -LineLimit $TailLineLimit)
    }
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
            [void] $process.Start()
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
        [void] $process.Start()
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
        [int] $TimeoutSeconds = 0,

        [Parameter()]
        [object[]] $StdOutTail = @(),

        [Parameter()]
        [object[]] $StdErrTail = @()
    )

    $detail = if ($TimedOut) {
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
