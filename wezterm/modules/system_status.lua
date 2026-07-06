local wezterm = require 'wezterm'

local M = {}

local colors = {
  background = '#21182e',
  foreground = '#c9c2d3',
  accent = '#73f4e2',
  warning = '#f2c35b',
  critical = '#ff6b86',
}

local cpu_temperature_cache = {
  checked_at = 0,
  value = nil,
}

local cpu_temperature_cache_seconds = 30

local windows_cpu_temperature_script = [=[
function Add-TemperatureNodeValue {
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
            Add-TemperatureNodeValue -Node $child -Path $nextPath -Values $Values
        }
    }
}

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
        Add-TemperatureNodeValue -Node $data -Path '' -Values $values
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

if ($filteredValues.Count -gt 0) {
    [math]::Round(($filteredValues | Measure-Object -Average).Average)
}
]=]

local linux_cpu_temperature_script = [[
for type_file in /sys/class/thermal/thermal_zone*/type; do
  [ -r "$type_file" ] || continue
  zone_dir="${type_file%/type}"
  temp_file="$zone_dir/temp"
  [ -r "$temp_file" ] || continue
  zone_type=$(cat "$type_file")

  case "$zone_type" in
    *x86_pkg_temp*|*coretemp*|*k10temp*|*cpu*|*CPU*)
      value=$(cat "$temp_file")
      case "$value" in ''|*[!0-9]*) continue ;; esac
      if [ "$value" -gt 1000 ]; then
        value=$((value / 1000))
      fi
      if [ "$value" -gt 0 ] && [ "$value" -lt 130 ]; then
        echo "$value"
        exit 0
      fi
      ;;
  esac
done
]]

local function render_text_segment(text, color)
  return {
    { Foreground = { Color = color or colors.foreground } },
    { Background = { Color = colors.background } },
    { Text = ' ' .. text .. ' ' },
  }
end

local function parse_temperature(output)
  local raw_value = tostring(output or ''):match('[-+]?%d+%.?%d*')
  local value = tonumber(raw_value)

  if value == nil or value <= 0 or value >= 130 then
    return nil
  end

  return math.floor(value + 0.5)
end

local function run_child_process(command)
  if not wezterm.run_child_process then
    return nil
  end

  local ok, success, stdout = pcall(wezterm.run_child_process, command)

  if not ok or not success then
    return nil
  end

  return stdout
end

local function read_windows_cpu_temperature()
  local commands = {
    { 'pwsh', '-NoLogo', '-NoProfile', '-NonInteractive', '-Command', windows_cpu_temperature_script },
    { 'powershell.exe', '-NoLogo', '-NoProfile', '-NonInteractive', '-Command', windows_cpu_temperature_script },
  }

  for _, command in ipairs(commands) do
    local value = parse_temperature(run_child_process(command))

    if value ~= nil then
      return value
    end
  end

  return nil
end

local function read_linux_cpu_temperature()
  return parse_temperature(run_child_process({ 'sh', '-lc', linux_cpu_temperature_script }))
end

local function read_cpu_temperature()
  local target = wezterm.target_triple or ''

  if target:find('windows', 1, true) then
    return read_windows_cpu_temperature()
  end

  if target:find('linux', 1, true) then
    return read_linux_cpu_temperature()
  end

  return nil
end

local function get_cpu_temperature()
  local now = os.time()

  if now - cpu_temperature_cache.checked_at < cpu_temperature_cache_seconds then
    return cpu_temperature_cache.value
  end

  cpu_temperature_cache.checked_at = now
  cpu_temperature_cache.value = read_cpu_temperature()

  return cpu_temperature_cache.value
end

function M.render_time_segment()
  return render_text_segment(wezterm.strftime('%H:%M'), colors.accent)
end

local function get_battery_percentage()
  if not wezterm.battery_info then
    return nil
  end

  local ok, batteries = pcall(wezterm.battery_info)

  if not ok or batteries == nil or #batteries == 0 then
    return nil
  end

  local charge = 0
  local count = 0

  for _, battery in ipairs(batteries) do
    if battery.state_of_charge ~= nil then
      charge = charge + battery.state_of_charge
      count = count + 1
    end
  end

  if count == 0 then
    return nil
  end

  local percentage = math.floor((charge / count) * 100 + 0.5)

  if percentage < 0 then
    return 0
  end

  if percentage > 100 then
    return 100
  end

  return percentage
end

function M.render_battery_segment()
  local percentage = get_battery_percentage()

  if percentage == nil then
    return {}
  end

  local color = colors.foreground

  if percentage <= 20 then
    color = colors.critical
  elseif percentage <= 40 then
    color = colors.warning
  end

  return render_text_segment('BAT ' .. percentage .. '%', color)
end

function M.render_cpu_temperature_segment()
  local temperature = get_cpu_temperature()

  if temperature == nil then
    return {}
  end

  local color = colors.foreground

  if temperature >= 90 then
    color = colors.critical
  elseif temperature >= 75 then
    color = colors.warning
  end

  return render_text_segment('CPU ' .. temperature .. 'C', color)
end

return M
