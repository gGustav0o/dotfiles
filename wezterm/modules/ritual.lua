local wezterm = require 'wezterm'

local M = {}

local active = false

local function normalize(value)
  return string.lower(value or '')
end

function M.register_events()
  wezterm.on('user-var-changed', function(window, pane, name, value)
    if name ~= 'dotfiles_ritual_active' then
      return
    end

    local normalized = normalize(value)
    active = normalized == 'on' or normalized == 'true' or normalized == '1'
  end)
end

function M.apply_to_config(config)
  config.keys = config.keys or {}
  M.register_events()

  table.insert(config.keys, {
    key = 'g',
    mods = 'CTRL|ALT',
    action = wezterm.action_callback(function(window, pane)
      if active then
        active = false
        window:perform_action(wezterm.action.SendKey({ key = 'c', mods = 'CTRL' }), pane)
        return
      end

      active = true
      pane:send_text('ritual\r')
    end),
  })
end

return M
