<#
.SYNOPSIS
Reads a CPU temperature sample for terminal status integrations.

.DESCRIPTION
Prints one rounded Celsius value to stdout when a supported temperature
provider is available. Prints nothing and exits with code 1 when no supported
provider is available.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest

$script:IsWindowsPlatform = if ($null -ne (Get-Variable -Name IsWindows -ErrorAction SilentlyContinue)) {
    $IsWindows
}
else {
    $env:OS -eq 'Windows_NT'
}

$script:IsLinuxPlatform = if ($null -ne (Get-Variable -Name IsLinux -ErrorAction SilentlyContinue)) {
    $IsLinux
}
else {
    $false
}

function Add-DotfilesTemperatureValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[double]] $Values,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        $Value
    )

    if ($null -eq $Value) {
        return
    }

    $temperature = [double] $Value

    if ($temperature -gt 0 -and $temperature -lt 130) {
        $Values.Add($temperature)
    }
}

function Add-DotfilesHardwareMonitorNodeTemperature {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Node,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Path = '',

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[double]] $Values
    )

    $textProperty = $Node.PSObject.Properties['Text']
    $valueProperty = $Node.PSObject.Properties['Value']
    $sensorIdProperty = $Node.PSObject.Properties['SensorId']

    $name = if ($null -eq $textProperty) { '' } else { [string] $Node.Text }
    $nextPath = if ([string]::IsNullOrWhiteSpace($Path)) { $name } else { "$Path/$name" }
    $valueText = if ($null -eq $valueProperty) { '' } else { [string] $Node.Value }
    $sensorId = if ($null -eq $sensorIdProperty) { '' } else { [string] $sensorIdProperty.Value }

    $temperatureMatch = [regex]::Match($valueText, '([-+]?\d+(?:[\.,]\d+)?)\s*(?:\xB0)?\s*C')
    $isCpuSensor = $sensorId -match '/(?:amd|intel)?cpu/' -or (
        $nextPath -match 'CPU|Tctl|Tdie|Ryzen|Intel' -and
        $nextPath -notmatch 'GPU|NVIDIA|GeForce'
    )

    if ($temperatureMatch.Success) {
        Write-Verbose "Temperature node: $nextPath = $valueText; cpu=$isCpuSensor"
    }

    if ($temperatureMatch.Success -and $isCpuSensor) {
        $temperature = [double]::Parse(
            $temperatureMatch.Groups[1].Value.Replace(',', '.'),
            [System.Globalization.CultureInfo]::InvariantCulture
        )
        Add-DotfilesTemperatureValue -Values $Values -Value $temperature
    }

    try {
        $children = @($Node.Children)
    }
    catch {
        $children = @()
    }

    foreach ($child in $children) {
        if ($null -ne $child) {
            Add-DotfilesHardwareMonitorNodeTemperature -Node $child -Path $nextPath -Values $Values
        }
    }
}

function Add-DotfilesWindowsHardwareMonitorWmiTemperatures {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[double]] $Values
    )

    foreach ($namespace in @('root\LibreHardwareMonitor', 'root\OpenHardwareMonitor')) {
        try {
            Get-CimInstance -Namespace $namespace -ClassName Sensor -ErrorAction Stop |
                Where-Object {
                    $_.SensorType -eq 'Temperature' -and
                    ($_.Name -match 'CPU|Package|Core|Tctl|Tdie' -or $_.Identifier -match '/cpu') -and
                    $null -ne $_.Value
                } |
                ForEach-Object {
                    Add-DotfilesTemperatureValue -Values $Values -Value $_.Value
                }
        }
        catch {
            Write-Verbose "Unable to read $namespace temperature sensors: $($_.Exception.Message)"
        }
    }
}

function Add-DotfilesWindowsHardwareMonitorWebTemperatures {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[double]] $Values
    )

    try {
        $data = Invoke-RestMethod -Uri 'http://127.0.0.1:8085/data.json' -TimeoutSec 2 -ErrorAction Stop
        Add-DotfilesHardwareMonitorNodeTemperature -Node $data -Values $Values
    }
    catch {
        Write-Verbose "Unable to read LibreHardwareMonitor web sensor data: $($_.Exception.Message)"
    }
}

function Add-DotfilesWindowsAcpiThermalZoneTemperatures {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[double]] $Values
    )

    try {
        Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop |
            Where-Object { $null -ne $_.CurrentTemperature } |
            ForEach-Object {
                Add-DotfilesTemperatureValue -Values $Values -Value (($_.CurrentTemperature - 2732) / 10)
            }
    }
    catch {
        Write-Verbose "Unable to read Windows ACPI thermal zones: $($_.Exception.Message)"
    }
}

function Add-DotfilesLinuxThermalZoneTemperatures {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[double]] $Values
    )

    $typeFiles = @(Get-ChildItem -Path '/sys/class/thermal/thermal_zone*/type' -File -ErrorAction SilentlyContinue)

    foreach ($typeFile in $typeFiles) {
        try {
            $zoneType = Get-Content -LiteralPath $typeFile.FullName -Raw -ErrorAction Stop

            if ($zoneType -notmatch 'x86_pkg_temp|coretemp|k10temp|cpu|CPU') {
                continue
            }

            $tempFile = Join-Path $typeFile.DirectoryName 'temp'

            if (-not (Test-Path -LiteralPath $tempFile)) {
                continue
            }

            $rawValue = (Get-Content -LiteralPath $tempFile -Raw -ErrorAction Stop).Trim()

            if ($rawValue -notmatch '^\d+$') {
                continue
            }

            $temperature = [double]::Parse($rawValue, [System.Globalization.CultureInfo]::InvariantCulture)

            if ($temperature -gt 1000) {
                $temperature = $temperature / 1000
            }

            Add-DotfilesTemperatureValue -Values $Values -Value $temperature
        }
        catch {
            Write-Verbose "Unable to read Linux thermal zone '$($typeFile.FullName)': $($_.Exception.Message)"
        }
    }
}

function Get-DotfilesCpuTemperatureSample {
    [CmdletBinding()]
    param()

    $values = [System.Collections.Generic.List[double]]::new()

    if ($script:IsWindowsPlatform) {
        Add-DotfilesWindowsHardwareMonitorWmiTemperatures -Values $values
        Write-Verbose "Temperature values after HardwareMonitor WMI: $($values.Count)"

        if ($values.Count -eq 0) {
            Add-DotfilesWindowsHardwareMonitorWebTemperatures -Values $values
            Write-Verbose "Temperature values after HardwareMonitor web: $($values.Count)"
        }

        if ($values.Count -eq 0) {
            Add-DotfilesWindowsAcpiThermalZoneTemperatures -Values $values
            Write-Verbose "Temperature values after Windows ACPI: $($values.Count)"
        }
    }
    elseif ($script:IsLinuxPlatform) {
        Add-DotfilesLinuxThermalZoneTemperatures -Values $values
        Write-Verbose "Temperature values after Linux thermal zones: $($values.Count)"
    }

    if ($values.Count -eq 0) {
        return $null
    }

    return [math]::Round(($values | Measure-Object -Average).Average)
}

if ($MyInvocation.InvocationName -eq '.') {
    return
}

$temperature = Get-DotfilesCpuTemperatureSample

if ($null -eq $temperature) {
    exit 1
}

[Console]::Out.WriteLine([string] $temperature)
