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
            IsArray = $false
            Count = 0
            Detail = 'File is missing.'
        }
    }

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [pscustomobject]@{
            Exists = $true
            Valid = $false
            IsArray = $false
            Count = 0
            Detail = 'Path exists but is not a file.'
        }
    }

    try {
        $value = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -NoEnumerate -ErrorAction Stop
        $isArray = $value -is [System.Array]
        $count = if ($isArray) { $value.Count } elseif ($null -eq $value) { 0 } else { 1 }

        return [pscustomobject]@{
            Exists = $true
            Valid = $true
            IsArray = $isArray
            Count = $count
            Detail = "Valid JSON; entries=$count."
        }
    }
    catch {
        return [pscustomobject]@{
            Exists = $true
            Valid = $false
            IsArray = $false
            Count = 0
            Detail = "Invalid JSON: $($_.Exception.Message)"
        }
    }
}

function Test-AgentCompileCommandsFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $state = Test-AgentJsonFile -Path $Path

    if (-not $state.Exists) {
        return [pscustomobject]@{
            Exists = $false
            Valid = $false
            Ready = $false
            Count = 0
            Path = $Path
            Detail = 'File is missing.'
        }
    }

    if (-not $state.Valid) {
        return [pscustomobject]@{
            Exists = $true
            Valid = $false
            Ready = $false
            Count = 0
            Path = $Path
            Detail = $state.Detail
        }
    }

    if (-not $state.IsArray) {
        return [pscustomobject]@{
            Exists = $true
            Valid = $true
            Ready = $false
            Count = $state.Count
            Path = $Path
            Detail = 'Expected compile_commands.json to be a JSON array.'
        }
    }

    return [pscustomobject]@{
        Exists = $true
        Valid = $true
        Ready = $state.Count -gt 0
        Count = $state.Count
        Path = $Path
        Detail = if ($state.Count -gt 0) { "Valid compile_commands.json; entries=$($state.Count)." } else { 'compile_commands.json is empty.' }
    }
}

function Get-AgentCompileCommandsPaths {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    return [pscustomobject]@{
        Generated = Join-Path $RepositoryRoot 'build\code-intel\compile_commands.json'
        Root = Join-Path $RepositoryRoot 'compile_commands.json'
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
    $paths = Get-AgentCompileCommandsPaths -RepositoryRoot $RepositoryRoot
    $generatedState = Test-AgentCompileCommandsFile -Path $paths.Generated
    $rootState = Test-AgentCompileCommandsFile -Path $paths.Root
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
        -Status $(if (-not $IsCMakeProject) { 'not-applicable' } elseif (-not $generatedState.Exists) { 'missing' } elseif ($generatedState.Ready) { 'found' } else { 'fail' }) `
        -Detail $generatedState.Detail `
        -Path $paths.Generated `
        -Recommendation $(if ($IsCMakeProject -and -not $generatedState.Exists) { 'Run configure before relying on clangd/Serena.' } else { '' })))

    $results.Add((New-AgentRepositoryDoctorResult `
        -Id 'root-compile-commands' `
        -Name 'Root compile_commands' `
        -Status $(if (-not $IsCMakeProject) { 'not-applicable' } elseif (-not $rootState.Exists) { 'missing' } elseif ($rootState.Ready) { 'found' } else { 'fail' }) `
        -Detail $rootState.Detail `
        -Path $paths.Root `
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

function Test-AgentCodeIntelConfigurePresetReady {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter()]
        [bool] $RequiresVcpkg = $false
    )

    $presetsPath = Join-Path $RepositoryRoot 'CMakePresets.json'

    if (-not (Test-Path -LiteralPath $presetsPath)) {
        return [pscustomobject]@{
            Ready = $false
            Target = $presetsPath
            Detail = 'CMakePresets.json is missing. Run agent-repo ensure-presets first.'
        }
    }

    try {
        $presetFile = Get-Content -LiteralPath $presetsPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        return [pscustomobject]@{
            Ready = $false
            Target = $presetsPath
            Detail = "CMakePresets.json is not valid JSON: $($_.Exception.Message)"
        }
    }

    $configurePreset = Get-AgentCMakeNamedPreset -PresetFile $presetFile -CollectionName 'configurePresets' -Name 'code-intel'

    if ($null -eq $configurePreset) {
        return [pscustomobject]@{
            Ready = $false
            Target = $presetsPath
            Detail = 'The code-intel configure preset is missing. Run agent-repo ensure-presets first.'
        }
    }

    $compatibility = Test-AgentCodeIntelConfigurePresetCompatible -Preset $configurePreset -RequiresVcpkg:$RequiresVcpkg

    if (-not $compatibility.Compatible) {
        return [pscustomobject]@{
            Ready = $false
            Target = $presetsPath
            Detail = "The code-intel configure preset is not compatible: $($compatibility.Issues -join '; ')."
        }
    }

    return [pscustomobject]@{
        Ready = $true
        Target = $presetsPath
        Detail = 'The code-intel configure preset is ready.'
    }
}

function Test-AgentCodeIntelBuildPresetReady {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter()]
        [bool] $RequiresVcpkg = $false
    )

    $configureReady = Test-AgentCodeIntelConfigurePresetReady `
        -RepositoryRoot $RepositoryRoot `
        -RequiresVcpkg:$RequiresVcpkg

    if (-not $configureReady.Ready) {
        return $configureReady
    }

    $presetsPath = Join-Path $RepositoryRoot 'CMakePresets.json'

    try {
        $presetFile = Get-Content -LiteralPath $presetsPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        return [pscustomobject]@{
            Ready = $false
            Target = $presetsPath
            Detail = "CMakePresets.json is not valid JSON: $($_.Exception.Message)"
        }
    }

    $buildPreset = Get-AgentCMakeNamedPreset -PresetFile $presetFile -CollectionName 'buildPresets' -Name 'code-intel'

    if ($null -eq $buildPreset) {
        return [pscustomobject]@{
            Ready = $false
            Target = $presetsPath
            Detail = 'The code-intel build preset is missing. Run agent-repo ensure-presets first.'
        }
    }

    $configurePresetName = Get-AgentCMakePresetPropertyValue -Object $buildPreset -Name 'configurePreset'

    if ($configurePresetName -ne 'code-intel') {
        return [pscustomobject]@{
            Ready = $false
            Target = $presetsPath
            Detail = "The code-intel build preset points to configurePreset '$configurePresetName', expected 'code-intel'."
        }
    }

    return [pscustomobject]@{
        Ready = $true
        Target = $presetsPath
        Detail = 'The code-intel build preset is ready.'
    }
}

function Test-AgentCodeIntelTestPresetReady {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter()]
        [bool] $RequiresVcpkg = $false
    )

    $configureReady = Test-AgentCodeIntelConfigurePresetReady `
        -RepositoryRoot $RepositoryRoot `
        -RequiresVcpkg:$RequiresVcpkg

    if (-not $configureReady.Ready) {
        return $configureReady
    }

    $presetsPath = Join-Path $RepositoryRoot 'CMakePresets.json'

    try {
        $presetFile = Get-Content -LiteralPath $presetsPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        return [pscustomobject]@{
            Ready = $false
            Target = $presetsPath
            Detail = "CMakePresets.json is not valid JSON: $($_.Exception.Message)"
        }
    }

    $testPreset = Get-AgentCMakeNamedPreset -PresetFile $presetFile -CollectionName 'testPresets' -Name 'code-intel'

    if ($null -eq $testPreset) {
        return [pscustomobject]@{
            Ready = $false
            Target = $presetsPath
            Detail = 'The code-intel test preset is missing. Run agent-repo ensure-presets first.'
        }
    }

    $configurePresetName = Get-AgentCMakePresetPropertyValue -Object $testPreset -Name 'configurePreset'

    if ($configurePresetName -ne 'code-intel') {
        return [pscustomobject]@{
            Ready = $false
            Target = $presetsPath
            Detail = "The code-intel test preset points to configurePreset '$configurePresetName', expected 'code-intel'."
        }
    }

    return [pscustomobject]@{
        Ready = $true
        Target = $presetsPath
        Detail = 'The code-intel test preset is ready.'
    }
}

function Test-AgentCTestCommandReady {
    [CmdletBinding()]
    param()

    $ctest = Get-Command ctest -ErrorAction SilentlyContinue

    if ($null -eq $ctest) {
        return [pscustomobject]@{
            Ready = $false
            Target = ''
            Detail = 'ctest is not available on PATH. Ensure the CMake bin directory is on PATH.'
        }
    }

    return [pscustomobject]@{
        Ready = $true
        Target = $ctest.Source
        Detail = 'ctest is available on PATH.'
    }
}

function Test-AgentGeneratedCompileCommands {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $paths = Get-AgentCompileCommandsPaths -RepositoryRoot $RepositoryRoot
    $state = Test-AgentCompileCommandsFile -Path $paths.Generated

    return [pscustomobject]@{
        Exists = $state.Exists
        Valid = $state.Valid
        Ready = $state.Ready
        Count = $state.Count
        Path = $paths.Generated
        Detail = $state.Detail
    }
}

function Get-AgentCompileCommandsPublishState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $paths = Get-AgentCompileCommandsPaths -RepositoryRoot $RepositoryRoot
    $generated = Test-AgentCompileCommandsFile -Path $paths.Generated
    $root = Test-AgentCompileCommandsFile -Path $paths.Root
    $sameContent = $false

    if (
        $generated.Exists -and
        $root.Exists -and
        (Test-Path -LiteralPath $paths.Generated -PathType Leaf) -and
        (Test-Path -LiteralPath $paths.Root -PathType Leaf)
    ) {
        $generatedHash = Get-FileHash -LiteralPath $paths.Generated -Algorithm SHA256
        $rootHash = Get-FileHash -LiteralPath $paths.Root -Algorithm SHA256
        $sameContent = $generatedHash.Hash -eq $rootHash.Hash
    }

    return [pscustomobject]@{
        Generated = $generated
        Root = $root
        SameContent = $sameContent
        Source = $paths.Generated
        Target = $paths.Root
    }
}

function Copy-AgentCompileCommandsToRoot {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $state = Get-AgentCompileCommandsPublishState -RepositoryRoot $RepositoryRoot
    $commandLine = 'Copy-Item build\code-intel\compile_commands.json compile_commands.json -Force'

    if (-not $state.Generated.Ready) {
        return [pscustomobject]@{
            Id = 'publish-compile-commands'
            Status = 'blocked'
            Target = $state.Target
            Detail = "Generated compile_commands.json is not ready: $($state.Generated.Detail)"
            Command = $commandLine
            Source = $state.Source
            Entries = $state.Generated.Count
        }
    }

    if ($state.Root.Ready -and $state.SameContent) {
        return [pscustomobject]@{
            Id = 'publish-compile-commands'
            Status = 'skipped'
            Target = $state.Target
            Detail = "Repository root compile_commands.json is already up to date; entries=$($state.Root.Count)."
            Command = $commandLine
            Source = $state.Source
            Entries = $state.Root.Count
        }
    }

    if (-not (Invoke-AgentShouldProcess -Cmdlet $PSCmdlet -Target $state.Target -Action 'Publish generated compile_commands.json to repository root')) {
        return [pscustomobject]@{
            Id = 'publish-compile-commands'
            Status = 'would-apply'
            Target = $state.Target
            Detail = "Would copy generated compile_commands.json to repository root; entries=$($state.Generated.Count)."
            Command = $commandLine
            Source = $state.Source
            Entries = $state.Generated.Count
        }
    }

    Copy-Item -LiteralPath $state.Source -Destination $state.Target -Force

    $updated = Get-AgentCompileCommandsPublishState -RepositoryRoot $RepositoryRoot

    if ($updated.Root.Ready -and $updated.SameContent) {
        return [pscustomobject]@{
            Id = 'publish-compile-commands'
            Status = 'applied'
            Target = $updated.Target
            Detail = "Published compile_commands.json to repository root; entries=$($updated.Root.Count)."
            Command = $commandLine
            Source = $updated.Source
            Entries = $updated.Root.Count
        }
    }

    return [pscustomobject]@{
        Id = 'publish-compile-commands'
        Status = 'failed'
        Target = $updated.Target
        Detail = "Copied compile_commands.json, but verification failed: $($updated.Root.Detail)"
        Command = $commandLine
        Source = $updated.Source
        Entries = $updated.Root.Count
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

    if (Invoke-AgentShouldProcess -Cmdlet $PSCmdlet -Target $presetsPath -Action 'Write code-intel CMake presets') {
        Set-Content -LiteralPath $presetsPath -Value ($json + [Environment]::NewLine) -Encoding utf8
    }

    return [pscustomobject]@{
        Id = 'cmake-presets'
        Status = if ($WhatIfPreference) { 'would-apply' } else { 'applied' }
        Target = $presetsPath
        Detail = if ($PlanStatus -eq 'would-create') { 'CMakePresets.json created with code-intel presets.' } else { 'CMakePresets.json merged with code-intel presets.' }
    }
}

function Invoke-AgentCMakeConfigureCodeIntel {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $buildDirectory = Join-Path $RepositoryRoot 'build\code-intel'
    $commandLine = 'cmake --preset code-intel'
    $cmake = Get-Command cmake -ErrorAction SilentlyContinue

    if ($null -eq $cmake) {
        return [pscustomobject]@{
            Id = 'cmake-configure'
            Status = 'failed'
            Target = $buildDirectory
            Detail = 'cmake is not available on PATH.'
            Command = $commandLine
            CompileCommandsPath = Join-Path $buildDirectory 'compile_commands.json'
            CompileCommandsStatus = 'missing'
        }
    }

    if (-not (Invoke-AgentShouldProcess -Cmdlet $PSCmdlet -Target $buildDirectory -Action $commandLine)) {
        return [pscustomobject]@{
            Id = 'cmake-configure'
            Status = 'would-apply'
            Target = $buildDirectory
            Detail = 'Would run CMake configure with the code-intel preset.'
            Command = $commandLine
            CompileCommandsPath = Join-Path $buildDirectory 'compile_commands.json'
            CompileCommandsStatus = 'not-checked'
        }
    }

    Push-Location $RepositoryRoot

    try {
        $result = Invoke-DotfilesExternalCommand `
            -FilePath $cmake.Source `
            -ArgumentList @('--preset', 'code-intel') `
            -OutputMode Inherit `
            -TimeoutSeconds 1800
    }
    finally {
        Pop-Location
    }

    if ($result.TimedOut -or $result.ExitCode -ne 0) {
        return [pscustomobject]@{
            Id = 'cmake-configure'
            Status = 'failed'
            Target = $buildDirectory
            Detail = "cmake configure failed with exit code $($result.ExitCode)."
            Command = $commandLine
            CompileCommandsPath = Join-Path $buildDirectory 'compile_commands.json'
            CompileCommandsStatus = 'not-checked'
        }
    }

    $database = Test-AgentGeneratedCompileCommands -RepositoryRoot $RepositoryRoot
    $databaseStatus = if ($database.Ready) { 'found' } else { 'missing' }

    return [pscustomobject]@{
        Id = 'cmake-configure'
        Status = if ($databaseStatus -eq 'found') { 'applied' } else { 'failed' }
        Target = $buildDirectory
        Detail = if ($databaseStatus -eq 'found') { "CMake configure completed; generated compile_commands entries=$($database.Count)." } else { "CMake configure completed, but generated compile_commands.json is not ready: $($database.Detail)" }
        Command = $commandLine
        CompileCommandsPath = $database.Path
        CompileCommandsStatus = $databaseStatus
    }
}

function Invoke-AgentCMakeBuildCodeIntel {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $buildDirectory = Join-Path $RepositoryRoot 'build\code-intel'
    $commandLine = 'cmake --build --preset code-intel'
    $cmake = Get-Command cmake -ErrorAction SilentlyContinue

    if ($null -eq $cmake) {
        return [pscustomobject]@{
            Id = 'cmake-build'
            Status = 'failed'
            Target = $buildDirectory
            Detail = 'cmake is not available on PATH.'
            Command = $commandLine
            ExitCode = $null
        }
    }

    if (-not (Invoke-AgentShouldProcess -Cmdlet $PSCmdlet -Target $buildDirectory -Action $commandLine)) {
        return [pscustomobject]@{
            Id = 'cmake-build'
            Status = 'would-apply'
            Target = $buildDirectory
            Detail = 'Would run CMake build with the code-intel preset.'
            Command = $commandLine
            ExitCode = $null
        }
    }

    Push-Location $RepositoryRoot

    try {
        $result = Invoke-DotfilesExternalCommand `
            -FilePath $cmake.Source `
            -ArgumentList @('--build', '--preset', 'code-intel') `
            -OutputMode Inherit `
            -TimeoutSeconds 1800
    }
    finally {
        Pop-Location
    }

    return [pscustomobject]@{
        Id = 'cmake-build'
        Status = if (-not $result.TimedOut -and $result.ExitCode -eq 0) { 'applied' } else { 'failed' }
        Target = $buildDirectory
        Detail = if (-not $result.TimedOut -and $result.ExitCode -eq 0) { 'CMake build completed.' } elseif ($result.TimedOut) { 'cmake build timed out.' } else { "cmake build failed with exit code $($result.ExitCode)." }
        Command = $commandLine
        ExitCode = $result.ExitCode
    }
}

function Invoke-AgentCMakeTestCodeIntel {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $buildDirectory = Join-Path $RepositoryRoot 'build\code-intel'
    $commandLine = 'ctest --preset code-intel'
    $ctest = Get-Command ctest -ErrorAction SilentlyContinue

    if ($null -eq $ctest) {
        return [pscustomobject]@{
            Id = 'cmake-test'
            Status = 'failed'
            Target = $buildDirectory
            Detail = 'ctest is not available on PATH.'
            Command = $commandLine
            ExitCode = $null
        }
    }

    if (-not (Invoke-AgentShouldProcess -Cmdlet $PSCmdlet -Target $buildDirectory -Action $commandLine)) {
        return [pscustomobject]@{
            Id = 'cmake-test'
            Status = 'would-apply'
            Target = $buildDirectory
            Detail = 'Would run CTest with the code-intel preset.'
            Command = $commandLine
            ExitCode = $null
        }
    }

    Push-Location $RepositoryRoot

    try {
        $result = Invoke-DotfilesExternalCommand `
            -FilePath $ctest.Source `
            -ArgumentList @('--preset', 'code-intel') `
            -OutputMode Inherit `
            -TimeoutSeconds 1800
    }
    finally {
        Pop-Location
    }

    return [pscustomobject]@{
        Id = 'cmake-test'
        Status = if (-not $result.TimedOut -and $result.ExitCode -eq 0) { 'applied' } else { 'failed' }
        Target = $buildDirectory
        Detail = if (-not $result.TimedOut -and $result.ExitCode -eq 0) { 'CTest completed.' } elseif ($result.TimedOut) { 'ctest timed out.' } else { "ctest failed with exit code $($result.ExitCode)." }
        Command = $commandLine
        ExitCode = $result.ExitCode
    }
}
