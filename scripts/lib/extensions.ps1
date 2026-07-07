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

    $output = & $runner.Source -NoLogo -NoProfile -NonInteractive -File $probeScript 2>$null

    if ($LASTEXITCODE -ne 0) {
        return $null
    }

    $temperature = 0
    $rawValue = [string]($output | Select-Object -First 1)

    if (-not [int]::TryParse($rawValue, [ref] $temperature)) {
        return $null
    }

    if ($temperature -le 0 -or $temperature -ge 130) {
        return $null
    }

    return $temperature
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

    if (-not [string]::IsNullOrWhiteSpace($detectCommand)) {
        $command = Get-Command $detectCommand -ErrorAction SilentlyContinue

        return [pscustomobject]@{
            Found  = $null -ne $command
            Source = if ($null -eq $command) { $null } else { $command.Source }
            Detail = if ($null -eq $command) { "Command '$detectCommand' is not available on PATH." } else { $command.Source }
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

function Invoke-DotfilesWingetInstall {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Extension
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
        & $winget.Source install --id $packageId --exact --accept-package-agreements --accept-source-agreements

        if ($LASTEXITCODE -ne 0) {
            return New-DotfilesExtensionResult -Extension $Extension -Status 'error' -Detail "winget exited with code $LASTEXITCODE."
        }

        return New-DotfilesExtensionResult -Extension $Extension -Status 'installed' -Detail "Installed winget package $packageId."
    }

    return New-DotfilesExtensionResult -Extension $Extension -Status 'would-install' -Detail "Would install winget package $packageId."
}

function Invoke-DotfilesPowerShellModuleInstall {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Extension
    )

    $install = Get-DotfilesObjectPropertyValue -Object $Extension -Name 'install'
    $moduleName = Get-DotfilesObjectPropertyValue -Object $install -Name 'name'

    if ([string]::IsNullOrWhiteSpace($moduleName)) {
        return New-DotfilesExtensionResult -Extension $Extension -Status 'error' -Detail 'PowerShell module name is not defined.'
    }

    if ($PSCmdlet.ShouldProcess($moduleName, "Install PowerShell module for $($Extension.id)")) {
        try {
            Install-Module -Name $moduleName -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop
            return New-DotfilesExtensionResult -Extension $Extension -Status 'installed' -Detail "Installed PowerShell module $moduleName."
        }
        catch {
            return New-DotfilesExtensionResult -Extension $Extension -Status 'error' -Detail $_.Exception.Message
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
        [object] $Extension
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
            return Invoke-DotfilesWingetInstall -Extension $Extension -WhatIf:$WhatIfPreference
        }

        'powershell-module' {
            return Invoke-DotfilesPowerShellModuleInstall -Extension $Extension -WhatIf:$WhatIfPreference
        }

        default {
            return New-DotfilesExtensionResult -Extension $Extension -Status 'manual' -Detail "Unsupported install method '$installMethod'."
        }
    }
}
