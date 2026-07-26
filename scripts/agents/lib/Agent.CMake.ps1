#requires -Version 7.0

Set-StrictMode -Version Latest

function Test-AgentJsonFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{
            Exists = $false
            Valid = $false
            Count = 0
            Detail = 'File is missing.'
        }
    }

    try {
        $value = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $count = if ($value -is [System.Array]) { $value.Count } else { 1 }

        return [pscustomobject]@{
            Exists = $true
            Valid = $true
            Count = $count
            Detail = "Valid JSON; entries=$count."
        }
    }
    catch {
        return [pscustomobject]@{
            Exists = $true
            Valid = $false
            Count = 0
            Detail = "Invalid JSON: $($_.Exception.Message)"
        }
    }
}

function Get-AgentCMakeCodeIntelDoctorResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter()]
        [bool] $IsCMakeProject = $true
    )

    $buildDirectory = Join-Path $RepositoryRoot 'build\code-intel'
    $generatedDatabase = Join-Path $buildDirectory 'compile_commands.json'
    $rootDatabase = Join-Path $RepositoryRoot 'compile_commands.json'
    $generatedState = Test-AgentJsonFile -Path $generatedDatabase
    $rootState = Test-AgentJsonFile -Path $rootDatabase
    $results = New-Object System.Collections.Generic.List[object]

    $results.Add((New-AgentRepositoryDoctorResult `
        -Id 'code-intel-build-dir' `
        -Name 'Code-intel build dir' `
        -Status $(if (-not $IsCMakeProject) { 'not-applicable' } elseif (Test-Path -LiteralPath $buildDirectory) { 'found' } else { 'missing' }) `
        -Detail $(if (Test-Path -LiteralPath $buildDirectory) { 'build/code-intel exists.' } else { 'build/code-intel is missing.' }) `
        -Path $buildDirectory `
        -Recommendation $(if ($IsCMakeProject -and -not (Test-Path -LiteralPath $buildDirectory)) { 'agent-repo init-cpp can configure this build tree later.' } else { '' })))

    $results.Add((New-AgentRepositoryDoctorResult `
        -Id 'generated-compile-commands' `
        -Name 'Generated compile_commands' `
        -Status $(if (-not $IsCMakeProject) { 'not-applicable' } elseif (-not $generatedState.Exists) { 'missing' } elseif ($generatedState.Valid -and $generatedState.Count -gt 0) { 'found' } else { 'fail' }) `
        -Detail $generatedState.Detail `
        -Path $generatedDatabase `
        -Recommendation $(if ($IsCMakeProject -and -not $generatedState.Exists) { 'Run configure before relying on clangd/Serena.' } else { '' })))

    $results.Add((New-AgentRepositoryDoctorResult `
        -Id 'root-compile-commands' `
        -Name 'Root compile_commands' `
        -Status $(if (-not $IsCMakeProject) { 'not-applicable' } elseif (-not $rootState.Exists) { 'missing' } elseif ($rootState.Valid -and $rootState.Count -gt 0) { 'found' } else { 'fail' }) `
        -Detail $rootState.Detail `
        -Path $rootDatabase `
        -Recommendation $(if ($IsCMakeProject -and -not $rootState.Exists) { 'Copy build/code-intel/compile_commands.json to the repository root after configure.' } else { '' })))

    return @($results.ToArray())
}

function Get-AgentCMakePresetPropertyValue {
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

function Get-AgentCMakeNamedPreset {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        $PresetFile,

        [Parameter(Mandatory = $true)]
        [string] $CollectionName,

        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    $items = Get-AgentCMakePresetPropertyValue -Object $PresetFile -Name $CollectionName

    foreach ($item in @($items)) {
        if ((Get-AgentCMakePresetPropertyValue -Object $item -Name 'name') -eq $Name) {
            return $item
        }
    }

    return $null
}

function Test-AgentCodeIntelConfigurePresetCompatible {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Preset,

        [Parameter()]
        [bool] $RequiresVcpkg = $false
    )

    $issues = New-Object System.Collections.Generic.List[string]
    $generator = Get-AgentCMakePresetPropertyValue -Object $Preset -Name 'generator'
    $binaryDir = Get-AgentCMakePresetPropertyValue -Object $Preset -Name 'binaryDir'
    $cacheVariables = Get-AgentCMakePresetPropertyValue -Object $Preset -Name 'cacheVariables'

    if ($generator -ne 'Ninja') {
        $issues.Add("generator is '$generator', expected 'Ninja'")
    }

    if ($binaryDir -ne '${sourceDir}/build/code-intel') {
        $issues.Add("binaryDir is '$binaryDir', expected '`$`{sourceDir`}/build/code-intel'")
    }

    if ($null -eq $cacheVariables) {
        $issues.Add('cacheVariables is missing')
    }
    else {
        $exportCompileCommands = Get-AgentCMakePresetPropertyValue -Object $cacheVariables -Name 'CMAKE_EXPORT_COMPILE_COMMANDS'

        if ($exportCompileCommands -ne 'ON' -and $exportCompileCommands -ne $true) {
            $issues.Add("CMAKE_EXPORT_COMPILE_COMMANDS is '$exportCompileCommands', expected 'ON'")
        }

        if ($RequiresVcpkg) {
            $toolchain = Get-AgentCMakePresetPropertyValue -Object $cacheVariables -Name 'CMAKE_TOOLCHAIN_FILE'

            if ([string]::IsNullOrWhiteSpace([string] $toolchain)) {
                $issues.Add('CMAKE_TOOLCHAIN_FILE is missing while vcpkg.json exists')
            }
        }
    }

    return [pscustomobject]@{
        Compatible = $issues.Count -eq 0
        Issues = @($issues.ToArray())
    }
}

function Get-AgentCodeIntelPresetPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter()]
        [bool] $IsCMakeProject = $true,

        [Parameter()]
        [bool] $RequiresVcpkg = $false
    )

    $presetsPath = Join-Path $RepositoryRoot 'CMakePresets.json'

    if (-not $IsCMakeProject) {
        return [pscustomobject]@{
            Status = 'blocked'
            Target = $presetsPath
            Detail = 'CMakeLists.txt is missing; code-intel preset planning is not applicable.'
            Command = ''
        }
    }

    if (-not (Test-Path -LiteralPath $presetsPath)) {
        return [pscustomobject]@{
            Status = 'would-create'
            Target = $presetsPath
            Detail = 'Would create CMakePresets.json with code-intel configure/build/test presets.'
            Command = ''
        }
    }

    try {
        $presetFile = Get-Content -LiteralPath $presetsPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        return [pscustomobject]@{
            Status = 'blocked'
            Target = $presetsPath
            Detail = "CMakePresets.json is not valid JSON: $($_.Exception.Message)"
            Command = ''
        }
    }

    $configurePreset = Get-AgentCMakeNamedPreset -PresetFile $presetFile -CollectionName 'configurePresets' -Name 'code-intel'
    $buildPreset = Get-AgentCMakeNamedPreset -PresetFile $presetFile -CollectionName 'buildPresets' -Name 'code-intel'
    $testPreset = Get-AgentCMakeNamedPreset -PresetFile $presetFile -CollectionName 'testPresets' -Name 'code-intel'

    if ($null -eq $configurePreset) {
        return [pscustomobject]@{
            Status = 'would-merge'
            Target = $presetsPath
            Detail = 'Would merge missing code-intel configure/build/test presets into existing CMakePresets.json.'
            Command = ''
        }
    }

    $compatibility = Test-AgentCodeIntelConfigurePresetCompatible -Preset $configurePreset -RequiresVcpkg:$RequiresVcpkg

    if (-not $compatibility.Compatible) {
        return [pscustomobject]@{
            Status = 'blocked'
            Target = $presetsPath
            Detail = "Existing code-intel configure preset conflicts: $($compatibility.Issues -join '; ')."
            Command = ''
        }
    }

    $missingRelated = @()

    if ($null -eq $buildPreset) {
        $missingRelated += 'buildPreset'
    }

    if ($null -eq $testPreset) {
        $missingRelated += 'testPreset'
    }

    if ($missingRelated.Count -gt 0) {
        return [pscustomobject]@{
            Status = 'would-merge'
            Target = $presetsPath
            Detail = "code-intel configure preset is compatible; would add missing related presets: $($missingRelated -join ', ')."
            Command = ''
        }
    }

    return [pscustomobject]@{
        Status = 'skipped'
        Target = $presetsPath
        Detail = 'Existing code-intel presets look compatible.'
        Command = ''
    }
}

function New-AgentCodeIntelConfigurePreset {
    [CmdletBinding()]
    param(
        [Parameter()]
        [bool] $RequiresVcpkg = $false
    )

    $cacheVariables = [ordered]@{
        CMAKE_BUILD_TYPE = 'Debug'
        CMAKE_EXPORT_COMPILE_COMMANDS = 'ON'
    }

    if ($RequiresVcpkg) {
        $cacheVariables.CMAKE_TOOLCHAIN_FILE = '$env{VCPKG_ROOT}/scripts/buildsystems/vcpkg.cmake'
        $cacheVariables.VCPKG_TARGET_TRIPLET = 'x64-windows'
    }

    return [ordered]@{
        name = 'code-intel'
        displayName = 'Code intelligence: MSVC + Ninja'
        generator = 'Ninja'
        binaryDir = '${sourceDir}/build/code-intel'
        cacheVariables = $cacheVariables
    }
}

function New-AgentCodeIntelBuildPreset {
    [CmdletBinding()]
    param()

    return [ordered]@{
        name = 'code-intel'
        configurePreset = 'code-intel'
    }
}

function New-AgentCodeIntelTestPreset {
    [CmdletBinding()]
    param()

    return [ordered]@{
        name = 'code-intel'
        configurePreset = 'code-intel'
        output = [ordered]@{
            outputOnFailure = $true
        }
    }
}

function New-AgentCodeIntelPresetDocument {
    [CmdletBinding()]
    param(
        [Parameter()]
        [bool] $RequiresVcpkg = $false
    )

    return [ordered]@{
        version = 3
        cmakeMinimumRequired = [ordered]@{
            major = 3
            minor = 20
            patch = 0
        }
        configurePresets = @(
            New-AgentCodeIntelConfigurePreset -RequiresVcpkg:$RequiresVcpkg
        )
        buildPresets = @(
            New-AgentCodeIntelBuildPreset
        )
        testPresets = @(
            New-AgentCodeIntelTestPreset
        )
    }
}

function ConvertTo-AgentJsonArray {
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

function Set-AgentObjectPropertyValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Object,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter()]
        [AllowNull()]
        $Value
    )

    $property = $Object.PSObject.Properties[$Name]

    if ($null -eq $property) {
        $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value
        return
    }

    $property.Value = $Value
}

function Add-AgentCMakeNamedPresetIfMissing {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $PresetFile,

        [Parameter(Mandatory = $true)]
        [string] $CollectionName,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        $Preset
    )

    if ($null -ne (Get-AgentCMakeNamedPreset -PresetFile $PresetFile -CollectionName $CollectionName -Name $Name)) {
        return $false
    }

    $items = @(
        ConvertTo-AgentJsonArray -Value (Get-AgentCMakePresetPropertyValue -Object $PresetFile -Name $CollectionName)
    )
    Set-AgentObjectPropertyValue -Object $PresetFile -Name $CollectionName -Value @($items + $Preset)

    return $true
}

function Merge-AgentCodeIntelPresetDocument {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $PresetFile,

        [Parameter()]
        [bool] $RequiresVcpkg = $false
    )

    $version = Get-AgentCMakePresetPropertyValue -Object $PresetFile -Name 'version'

    if ($null -eq $version -or [int] $version -lt 3) {
        Set-AgentObjectPropertyValue -Object $PresetFile -Name 'version' -Value 3
    }

    if ($null -eq (Get-AgentCMakePresetPropertyValue -Object $PresetFile -Name 'cmakeMinimumRequired')) {
        Set-AgentObjectPropertyValue `
            -Object $PresetFile `
            -Name 'cmakeMinimumRequired' `
            -Value ([ordered]@{
                major = 3
                minor = 20
                patch = 0
            })
    }

    [void] (Add-AgentCMakeNamedPresetIfMissing `
        -PresetFile $PresetFile `
        -CollectionName 'configurePresets' `
        -Name 'code-intel' `
        -Preset (New-AgentCodeIntelConfigurePreset -RequiresVcpkg:$RequiresVcpkg))

    [void] (Add-AgentCMakeNamedPresetIfMissing `
        -PresetFile $PresetFile `
        -CollectionName 'buildPresets' `
        -Name 'code-intel' `
        -Preset (New-AgentCodeIntelBuildPreset))

    [void] (Add-AgentCMakeNamedPresetIfMissing `
        -PresetFile $PresetFile `
        -CollectionName 'testPresets' `
        -Name 'code-intel' `
        -Preset (New-AgentCodeIntelTestPreset))

    return $PresetFile
}

function Set-AgentCodeIntelPresetsFile {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter(Mandatory = $true)]
        [ValidateSet('would-create', 'would-merge')]
        [string] $PlanStatus,

        [Parameter()]
        [bool] $RequiresVcpkg = $false
    )

    $presetsPath = Join-Path $RepositoryRoot 'CMakePresets.json'

    if ($PlanStatus -eq 'would-create') {
        $document = New-AgentCodeIntelPresetDocument -RequiresVcpkg:$RequiresVcpkg
    }
    else {
        $document = Get-Content -LiteralPath $presetsPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $document = Merge-AgentCodeIntelPresetDocument -PresetFile $document -RequiresVcpkg:$RequiresVcpkg
    }

    $json = $document | ConvertTo-Json -Depth 20

    if ($PSCmdlet.ShouldProcess($presetsPath, 'Write code-intel CMake presets')) {
        Set-Content -LiteralPath $presetsPath -Value ($json + [Environment]::NewLine) -Encoding utf8
    }

    return [pscustomobject]@{
        Id = 'cmake-presets'
        Status = if ($WhatIfPreference) { 'would-apply' } else { 'applied' }
        Target = $presetsPath
        Detail = if ($PlanStatus -eq 'would-create') { 'CMakePresets.json created with code-intel presets.' } else { 'CMakePresets.json merged with code-intel presets.' }
    }
}
