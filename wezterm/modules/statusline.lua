local wezterm = require 'wezterm'

local M = {}

local function append_segment(target, segment)
  if segment == nil then
    return
  end

  for _, item in ipairs(segment) do
    table.insert(target, item)
  end
end

local function normalize_providers(providers)
  if providers == nil then
    return {}
  end

  if providers.render_segment then
    return { dragon_pet = providers }
  end

  return providers
end

function M.apply_to_config(config, providers)
  local status_providers = normalize_providers(providers)
  local system_status = status_providers.system_status
  local identity = status_providers.identity
  local dragon_pet = status_providers.dragon_pet

  config.status_update_interval = 500

  wezterm.on('update-right-status', function(window, pane)
    local right_status = {}

    if system_status then
      append_segment(right_status, system_status.render_time_segment())
      append_segment(right_status, system_status.render_cpu_temperature_segment())
      append_segment(right_status, system_status.render_battery_segment())
    end

    if identity and identity.render_segment then
      append_segment(right_status, identity.render_segment(window, pane))
    end

    if dragon_pet and dragon_pet.render_segment then
      append_segment(right_status, dragon_pet.render_segment(window, pane))
    end

    if #right_status == 0 then
      window:set_right_status('')
      return
    end

    window:set_right_status(wezterm.format(right_status))
  end)
end

return M
